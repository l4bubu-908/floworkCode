#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
KERNEL_BUILD=${KERNEL_BUILD:-"$ROOT_DIR/build/kernel"}
INITRAMFS=${INITRAMFS:-"$ROOT_DIR/build/initramfs.cpio.gz"}
ROOTFS_IMAGE=${ROOTFS_IMAGE:-}
PERSISTENCE_EXPECT=${PERSISTENCE_EXPECT:-}
QEMU=${QEMU:-qemu-system-x86_64}
QEMU_DATA_DIR=${QEMU_DATA_DIR:-}
QEMU_BIOS=${QEMU_BIOS:-}
QEMU_DISPLAY_DEVICE=${QEMU_DISPLAY_DEVICE:-}
DRM_EXPECT=${DRM_EXPECT:-}
TIMEOUT=${TIMEOUT:-45}
LOG="$ROOT_DIR/build/qemu-serial.log"
QEMU_LOG="$ROOT_DIR/build/qemu.log"
FSCK_LOG="$ROOT_DIR/build/e2fsck.log"

if ! command -v "$QEMU" >/dev/null 2>&1; then
	printf 'QEMU executable not found: %s\n' "$QEMU" >&2
	exit 1
fi
if [ ! -s "$KERNEL_BUILD/arch/x86/boot/bzImage" ]; then
	printf 'Kernel image not found. Run scripts/build-kernel.sh first.\n' >&2
	exit 1
fi
if [ -n "$ROOTFS_IMAGE" ] && [ ! -s "$ROOTFS_IMAGE" ]; then
	printf 'Root filesystem image not found: %s\n' "$ROOTFS_IMAGE" >&2
	exit 1
fi
if [ -n "$ROOTFS_IMAGE" ] && ! command -v e2fsck >/dev/null 2>&1; then
	printf 'e2fsck is required to recover the root image after the QEMU smoke test.\n' >&2
	exit 1
fi
if [ -z "$ROOTFS_IMAGE" ] && [ ! -s "$INITRAMFS" ]; then
	printf 'Initramfs not found. Run scripts/build-initramfs.sh first.\n' >&2
	exit 1
fi

: > "$LOG"
: > "$QEMU_LOG"
set +e
set -- \
	-machine q35,accel=tcg \
	-m 1024 -smp 2 \
	-kernel "$KERNEL_BUILD/arch/x86/boot/bzImage"
if [ -n "$QEMU_DISPLAY_DEVICE" ]; then
	set -- "$@" -device "$QEMU_DISPLAY_DEVICE"
fi
if [ -n "$ROOTFS_IMAGE" ]; then
	set -- "$@" \
		-drive "file=$ROOTFS_IMAGE,format=raw,if=virtio" \
		-append 'console=ttyS0,115200 root=/dev/vda rootfstype=ext4 rw rootwait init=/init loglevel=7'
else
	set -- "$@" \
		-initrd "$INITRAMFS" \
		-append 'console=ttyS0,115200 rdinit=/init loglevel=7'
fi
set -- "$@" \
	-display none -vga none -serial "file:$LOG" -monitor none \
	-no-reboot -no-shutdown
if [ -n "$QEMU_DATA_DIR" ]; then
	set -- -L "$QEMU_DATA_DIR" "$@"
fi
if [ -n "$QEMU_BIOS" ]; then
	set -- -bios "$QEMU_BIOS" "$@"
fi
timeout --signal=TERM "$TIMEOUT" "$QEMU" "$@" >"$QEMU_LOG" 2>&1
qemu_status=$?
set -e

if [ "$qemu_status" -ne 0 ] && [ "$qemu_status" -ne 124 ]; then
	cat "$QEMU_LOG" >&2
	printf 'QEMU exited unexpectedly with status %s.\n' "$qemu_status" >&2
	exit "$qemu_status"
fi

if [ -n "$ROOTFS_IMAGE" ]; then
	READY_MARKER=FLOWORKOS_ROOTFS_OK
else
	READY_MARKER=FLOWORKOS_INITRAMFS_OK
fi
if ! grep -Fq "$READY_MARKER" "$LOG"; then
	cat "$QEMU_LOG" >&2
	cat "$LOG" >&2
	printf 'FloworkOS did not reach ready marker %s.\n' "$READY_MARKER" >&2
	exit 1
fi
if ! grep -Fq 'Halo FloworkOS dari FlowCode' "$LOG"; then
	cat "$LOG" >&2
	printf 'FlowCode test program did not run in the guest.\n' >&2
	exit 1
fi
if ! grep -Fq 'FLOWCODE_EXIT_ZERO_OK' "$LOG"; then
	cat "$LOG" >&2
	printf 'FlowCode test program did not exit successfully.\n' >&2
	exit 1
fi
if ! grep -Fq 'FloworkOS fixture for the FlowCode fs.read smoke test.' "$LOG" ||
	! grep -Fq 'FLOWCODE_FS_READ_OK' "$LOG" ||
	! grep -Fq 'FLOWCODE_FS_READ_EXIT_ZERO_OK' "$LOG"; then
	cat "$LOG" >&2
	printf 'FlowCode could not read its initramfs fixture successfully.\n' >&2
	exit 1
fi
if ! grep -Fq 'FLOWCODE_MISSING_FILE_ERR_OK' "$LOG"; then
	cat "$LOG" >&2
	printf 'FlowCode did not handle the expected missing-file error.\n' >&2
	exit 1
fi
if ! grep -Fq 'FLOWCODE_FS_ERROR_EXIT_ZERO_OK' "$LOG"; then
	cat "$LOG" >&2
	printf 'FlowCode missing-file case did not exit successfully.\n' >&2
	exit 1
fi
if [ -n "$DRM_EXPECT" ] && ! grep -Fqi "$DRM_EXPECT" "$LOG"; then
	cat "$LOG" >&2
	printf 'Expected DRM driver output was not found: %s\n' "$DRM_EXPECT" >&2
	exit 1
fi
if [ -n "$ROOTFS_IMAGE" ]; then
	if ! grep -Eq 'FLOWORKOS_PERSISTENCE_(CREATED|RETAINED)' "$LOG"; then
		cat "$LOG" >&2
		printf 'FloworkOS did not report persistent storage status.\n' >&2
		exit 1
	fi
	if [ -n "$PERSISTENCE_EXPECT" ] && ! grep -Fq "$PERSISTENCE_EXPECT" "$LOG"; then
		cat "$LOG" >&2
		printf 'Expected persistence marker was not found: %s\n' "$PERSISTENCE_EXPECT" >&2
		exit 1
	fi
	set +e
	e2fsck -p "$ROOTFS_IMAGE" >"$FSCK_LOG" 2>&1
	fsck_status=$?
	set -e
	if [ "$fsck_status" -gt 1 ]; then
		cat "$FSCK_LOG" >&2
		printf 'e2fsck could not recover the root filesystem image.\n' >&2
		exit "$fsck_status"
	fi
fi

printf 'QEMU boot smoke test passed; serial log: %s\n' "$LOG"
