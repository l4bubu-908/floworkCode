#!/usr/bin/env python3
import os
import signal
import socket
import subprocess
import time
from pathlib import Path

root = Path(__file__).resolve().parent.parent
build = root / "build"
qemu = os.environ.get("QEMU", "qemu-system-x86_64")
kernel = build / "kernel/arch/x86/boot/bzImage"
rootfs = build / "rootfs.ext4"
qemu_data_dir = os.environ.get("QEMU_DATA_DIR")
qemu_bios = os.environ.get("QEMU_BIOS")
library_path = os.environ.get("LD_LIBRARY_PATH")

if not kernel.is_file() or not rootfs.is_file():
    raise SystemExit("Build the kernel and ext4 rootfs before testing the console.")

with socket.socket() as probe:
    probe.bind(("127.0.0.1", 0))
    port = probe.getsockname()[1]

args = [
    qemu,
    "-machine", "q35,accel=tcg",
    "-m", "1024",
    "-smp", "2",
    "-kernel", str(kernel),
    "-drive", f"file={rootfs},format=raw,if=virtio",
    "-append", "console=ttyS0,115200 root=/dev/vda rootfstype=ext4 rw rootwait init=/init loglevel=4",
    "-display", "none",
    "-vga", "none",
    "-serial", f"tcp:127.0.0.1:{port},server=on,wait=off",
    "-monitor", "none",
    "-no-reboot",
    "-no-shutdown",
]
if qemu_data_dir:
    args[1:1] = ["-L", qemu_data_dir]
if qemu_bios:
    args[1:1] = ["-bios", qemu_bios]

env = os.environ.copy()
if library_path:
    env["LD_LIBRARY_PATH"] = library_path

proc = subprocess.Popen(args, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
serial = None
data = bytearray()

def read_until(needle: bytes, timeout: float = 12.0) -> None:
    deadline = time.monotonic() + timeout
    while needle not in data and time.monotonic() < deadline:
        if proc.poll() is not None:
            stderr = proc.stderr.read().decode(errors="replace")
            raise RuntimeError(f"QEMU exited early: {stderr}")
        try:
            chunk = serial.recv(4096)
        except socket.timeout:
            continue
        if not chunk:
            break
        data.extend(chunk)
    if needle not in data:
        raise TimeoutError(f"Missing guest output {needle!r}: {bytes(data[-800:])!r}")

try:
    deadline = time.monotonic() + 12
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            raise RuntimeError(f"QEMU exited early: {proc.stderr.read().decode(errors='replace')}")
        try:
            serial = socket.create_connection(("127.0.0.1", port), timeout=1)
            break
        except OSError:
            time.sleep(0.1)
    if serial is None:
        raise TimeoutError("QEMU serial socket did not open.")

    serial.settimeout(0.5)
    read_until(b"FLOWORKOS_CONSOLE_READY")
    serial.sendall(b"help\n")
    read_until(b"commands: help, version, kernel, exit")
    serial.sendall(b"version\n")
    read_until(b"FloworkOS 0.1.0 (FlowCode console)")
    serial.sendall(b"kernel\n")
    read_until(b"Linux version 7.4.0")
    serial.sendall(b"exit\n")
    read_until(b"FLOWORKOS_CONSOLE_EXIT")
    print("FlowCode console QEMU interaction passed (help, version, kernel, exit).")
finally:
    if serial is not None:
        serial.close()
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
