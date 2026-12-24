#!/usr/bin/env python3
import os
import signal
import socket
import subprocess
import struct
import tempfile
import time
from pathlib import Path

root = Path(__file__).resolve().parent.parent
build = root / "build"
kernel = build / "kernel/arch/x86/boot/bzImage"
rootfs = build / "slint-rootfs.ext4"
log = build / "qemu-slint-kms.log"
qemu = os.environ.get("QEMU", "qemu-system-x86_64")
qemu_data_dir = os.environ.get("QEMU_DATA_DIR")
qemu_bios = os.environ.get("QEMU_BIOS")
qemu_vga_rom = os.environ.get("QEMU_VGA_ROM")
library_path = os.environ.get("LD_LIBRARY_PATH")

if not kernel.is_file() or not rootfs.is_file():
    raise SystemExit("Run scripts/build-slint-prototype.sh before testing Slint KMS.")

env = os.environ.copy()
if library_path:
    env["LD_LIBRARY_PATH"] = library_path


class VNCClient:
    def __init__(self, socket_path: Path, process: subprocess.Popen):
        self.socket = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.socket.settimeout(5)
        deadline = time.monotonic() + 10
        while True:
            if process.poll() is not None:
                raise RuntimeError("QEMU exited before its VNC socket became ready.")
            try:
                self.socket.connect(str(socket_path))
                break
            except (FileNotFoundError, ConnectionRefusedError):
                if time.monotonic() >= deadline:
                    raise TimeoutError("Timed out connecting to QEMU's VNC socket.")
                time.sleep(0.05)

        version = self._read_exact(12)
        if not version.startswith(b"RFB "):
            raise RuntimeError(f"QEMU returned an invalid VNC greeting: {version!r}")
        self.socket.sendall(b"RFB 003.008\n")

        security_type_count = self._read_exact(1)[0]
        if security_type_count == 0:
            reason_size = struct.unpack(">I", self._read_exact(4))[0]
            reason = self._read_exact(reason_size).decode("utf-8", errors="replace")
            raise RuntimeError(f"QEMU VNC connection rejected: {reason}")
        security_types = self._read_exact(security_type_count)
        if 1 not in security_types:
            raise RuntimeError(
                f"QEMU VNC requires unsupported security types: {security_types!r}"
            )
        self.socket.sendall(b"\x01")
        security_result = struct.unpack(">I", self._read_exact(4))[0]
        if security_result != 0:
            raise RuntimeError("QEMU VNC security negotiation failed.")

        self.socket.sendall(b"\x01")
        server_init = self._read_exact(24)
        self.width, self.height = struct.unpack(">HH", server_init[:4])
        name_size = struct.unpack(">I", server_init[20:24])[0]
        self._read_exact(name_size)

    def _read_exact(self, size: int) -> bytes:
        result = bytearray()
        while len(result) < size:
            chunk = self.socket.recv(size - len(result))
            if not chunk:
                raise RuntimeError("QEMU closed the VNC connection.")
            result.extend(chunk)
        return bytes(result)

    def send_key(self, keysym: int) -> None:
        self.socket.sendall(struct.pack(">BBHI", 4, 1, 0, keysym))
        time.sleep(0.1)
        self.socket.sendall(struct.pack(">BBHI", 4, 0, 0, keysym))

    def click(self, x: int, y: int) -> None:
        if not 0 <= x < self.width or not 0 <= y < self.height:
            raise ValueError("VNC pointer coordinates are outside the guest framebuffer.")
        self.socket.sendall(struct.pack(">BBHH", 5, 0, x, y))
        time.sleep(0.1)
        self.socket.sendall(struct.pack(">BBHH", 5, 1, x, y))
        time.sleep(0.1)
        self.socket.sendall(struct.pack(">BBHH", 5, 0, x, y))

    def close(self) -> None:
        self.socket.close()

def read_log() -> str:
    return log.read_text(errors="replace")


def wait_for_output(
    process: subprocess.Popen,
    needles: tuple[str, ...],
    timeout: float,
) -> str:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        output = read_log()
        if any(needle in output for needle in needles):
            return output
        if process.poll() is not None:
            stderr = process.stderr.read().decode(errors="replace")
            raise RuntimeError(f"QEMU exited early: {stderr}\n{output}")
        time.sleep(0.1)
    raise TimeoutError(f"Guest did not produce {needles!r}:\n{read_log()[-4000:]}")


def run_input_test(name: str, input_type: str) -> None:
    display = "bochs-display"
    if qemu_vga_rom:
        display += f",romfile={qemu_vga_rom}"

    with tempfile.TemporaryDirectory(prefix="floworkos-qmp-") as temporary_directory:
        vnc_socket = Path(temporary_directory) / "vnc.sock"
        args = [
            qemu,
            "-machine", "q35,accel=tcg",
            "-m", "1024",
            "-smp", "2",
            "-kernel", str(kernel),
            "-drive", f"file={rootfs},format=raw,if=virtio",
            "-append", "console=ttyS0,115200 root=/dev/vda rootfstype=ext4 rw rootwait init=/init-slint loglevel=7",
            "-device", display,
            "-device", "qemu-xhci,id=xhci",
            "-device", "usb-kbd,id=keyboard,bus=xhci.0",
            "-device", "usb-tablet,id=tablet,bus=xhci.0",
            "-display", "none",
            "-vga", "none",
            "-serial", f"file:{log}",
            "-monitor", "none",
            "-vnc", f"unix:{vnc_socket}",
            "-no-reboot",
            "-no-shutdown",
        ]
        if qemu_data_dir:
            args[1:1] = ["-L", qemu_data_dir]
        if qemu_bios:
            args[1:1] = ["-bios", qemu_bios]

        log.write_text("")
        process = subprocess.Popen(
            args,
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
        )
        vnc = None
        try:
            output = wait_for_output(process, ("FLOWORKOS_SLINT_KMS_READY",), 30)
            if "Initialized bochs-drm" not in output:
                output = wait_for_output(process, ("Initialized bochs-drm",), 5)
            output = wait_for_output(process, ("Using Software renderer",), 30)
            output = wait_for_output(
                process,
                ("Rendering at 1280x800", "FLOWORKOS_SLINT_KMS_EXIT_ERROR"),
                15,
            )
            if "FLOWORKOS_SLINT_KMS_EXIT_ERROR" in output:
                raise RuntimeError(f"Slint KMS app exited with an error:\n{output[-4000:]}")
            if "Rendering at 1280x800" not in output:
                raise RuntimeError(f"Slint KMS did not render at 1280x800:\n{output[-4000:]}")
            for marker in (
                "input: QEMU QEMU USB Keyboard",
                "input: QEMU QEMU USB Tablet",
            ):
                if marker not in output:
                    raise RuntimeError(f"QEMU guest did not enumerate input device {marker!r}.")

            vnc = VNCClient(vnc_socket, process)
            if (vnc.width, vnc.height) != (1280, 800):
                raise RuntimeError(
                    f"VNC framebuffer is {vnc.width}x{vnc.height}, expected 1280x800."
                )
            if input_type == "pointer":
                vnc.click(640, 400)
            elif input_type == "keyboard":
                vnc.send_key(0xFF1B)
            else:
                raise ValueError(f"Unsupported input test: {input_type}")
            output = wait_for_output(
                process,
                ("FLOWORKOS_SLINT_KMS_EXIT_OK", "FLOWORKOS_SLINT_KMS_EXIT_ERROR"),
                15,
            )
            if "FLOWORKOS_SLINT_KMS_EXIT_ERROR" in output:
                raise RuntimeError(f"Slint KMS app exited with an error:\n{output[-4000:]}")
            if "FLOWORKOS_SLINT_KMS_EXIT_OK" not in output:
                raise RuntimeError(f"{name} input did not close the Slint application.")
            print(f"Slint LinuxKMS {name} input test passed.")
        finally:
            if vnc is not None:
                vnc.close()
            if process.poll() is None:
                os.kill(process.pid, signal.SIGTERM)
                try:
                    process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    os.kill(process.pid, signal.SIGKILL)
                    process.wait()

            fsck = subprocess.run(
                ["e2fsck", "-p", str(rootfs)],
                capture_output=True,
                text=True,
            )
            if fsck.returncode > 1:
                raise SystemExit(fsck.stdout + fsck.stderr)


run_input_test("pointer click", "pointer")
run_input_test("Escape key", "keyboard")
