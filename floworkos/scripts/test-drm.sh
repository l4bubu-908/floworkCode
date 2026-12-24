#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
ROOTFS_IMAGE=${ROOTFS_IMAGE:-"$ROOT_DIR/build/rootfs.ext4"}
QEMU_DISPLAY_DEVICE=${QEMU_DISPLAY_DEVICE:-bochs-display}
if [ -n "${QEMU_VGA_ROM:-}" ]; then
	QEMU_DISPLAY_DEVICE="$QEMU_DISPLAY_DEVICE,romfile=$QEMU_VGA_ROM"
fi

if [ ! -s "$ROOTFS_IMAGE" ]; then
	printf 'Root filesystem image not found. Run scripts/build-rootfs.sh first.\n' >&2
	exit 1
fi

QEMU_DISPLAY_DEVICE="$QEMU_DISPLAY_DEVICE" \
	DRM_EXPECT=bochs-drm \
	ROOTFS_IMAGE="$ROOTFS_IMAGE" \
		"$ROOT_DIR/scripts/test-boot.sh"
