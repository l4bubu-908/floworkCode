#!/usr/bin/env python3
import os
import signal
import subprocess
import time
from pathlib import Path

root = Path(__file__).resolve().parent.parent
build = root / "build"
kernel = build / "kernel/arch/x86/boot/bzImage"
rootfs = build / "slint-rootfs.ext4"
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


def run_guest(name: str, with_drm: bool, mode: tuple[int, int] | None = None) -> None:
    guest_log = build / f"qemu-slint-{name}.log"
    args = [
        qemu,
        "-machine", "q35,accel=tcg",
        "-m", "1024",
        "-smp", "2",
        "-kernel", str(kernel),
        "-drive", f"file={rootfs},format=raw,if=virtio",
        "-append", "console=ttyS0,115200 root=/dev/vda rootfstype=ext4 rw rootwait init=/init-slint loglevel=7",
    ]
    if with_drm:
        display = "bochs-display"
        if mode:
            display += f",xres={mode[0]},yres={mode[1]}"
        if qemu_vga_rom:
            display += f",romfile={qemu_vga_rom}"
        args += ["-device", display]
    args += [
        "-device", "qemu-xhci,id=xhci",
        "-device", "usb-kbd,id=keyboard,bus=xhci.0",
        "-device", "usb-tablet,id=tablet,bus=xhci.0",
        "-display", "none",
        "-vga", "none",
        "-serial", f"file:{guest_log}",
        "-monitor", "none",
        "-no-reboot",
        "-no-shutdown",
    ]
    if qemu_data_dir:
        args[1:1] = ["-L", qemu_data_dir]
    if qemu_bios:
        args[1:1] = ["-bios", qemu_bios]

    guest_log.write_text("")
    proc = subprocess.Popen(args, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)

    def read_log() -> str:
        return guest_log.read_text(errors="replace")

    def wait_for_output(needles: tuple[str, ...], timeout: float) -> str:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            output = read_log()
            if any(needle in output for needle in needles):
                return output
            if proc.poll() is not None:
                stderr = proc.stderr.read().decode(errors="replace")
                raise RuntimeError(f"QEMU exited early: {stderr}\n{output}")
            time.sleep(0.1)
        raise TimeoutError(f"Guest did not produce {needles!r}:\n{read_log()[-4000:]}")

    try:
        output = wait_for_output(("FLOWORKOS_SLINT_KMS_READY",), 30)
        if with_drm:
            if "Initialized bochs-drm" not in output:
                output = wait_for_output(("Initialized bochs-drm",), 5)
            output = wait_for_output(("Using Software renderer",), 30)
            render_marker = f"Rendering at {mode[0]}x{mode[1]}" if mode else "Rendering at "
            output = wait_for_output(
                (render_marker, "FLOWORKOS_SLINT_KMS_EXIT_ERROR"),
                15,
            )
            if "FLOWORKOS_SLINT_KMS_EXIT_ERROR" in output:
                raise RuntimeError(f"Slint KMS app exited with an error:\n{output[-4000:]}")
            for marker in ("input: QEMU QEMU USB Keyboard", "input: QEMU QEMU USB Tablet"):
                if marker not in output:
                    raise RuntimeError(f"QEMU guest did not enumerate input device {marker!r}.")
            if mode:
                print(f"Slint LinuxKMS rendered at {mode[0]}x{mode[1]}.")
            else:
                print("Slint LinuxKMS rendered with the FlowCode worker and QEMU input devices.")
        else:
            output = wait_for_output(("FLOWORKOS_SLINT_KMS_EXIT_ERROR",), 30)
            output = wait_for_output(("FLOWORKOS_CONSOLE_READY",), 10)
            if "FLOWORKOS_SLINT_KMS_EXIT_OK" in output:
                raise RuntimeError("Slint unexpectedly started without a DRM device.")
            print("Slint DRM failure reported and guest returned to the FlowCode console.")
    finally:
        if proc.poll() is None:
            os.kill(proc.pid, signal.SIGTERM)
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                os.kill(proc.pid, signal.SIGKILL)
                proc.wait()

        fsck = subprocess.run(["e2fsck", "-p", str(rootfs)], capture_output=True, text=True)
        if fsck.returncode > 1:
            raise SystemExit(fsck.stdout + fsck.stderr)


run_guest("kms", with_drm=True)
run_guest("alternate-mode", with_drm=True, mode=(1024, 768))
run_guest("no-drm", with_drm=False)
