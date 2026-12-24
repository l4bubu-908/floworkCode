#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT_DIR/scripts/build-kernel.sh"
"$ROOT_DIR/scripts/build-initramfs.sh"
"$ROOT_DIR/scripts/test-boot.sh"
"$ROOT_DIR/scripts/build-rootfs.sh"
ROOTFS_IMAGE="$ROOT_DIR/build/rootfs.ext4" \
	PERSISTENCE_EXPECT=FLOWORKOS_PERSISTENCE_CREATED \
		"$ROOT_DIR/scripts/test-boot.sh"
ROOTFS_IMAGE="$ROOT_DIR/build/rootfs.ext4" \
	PERSISTENCE_EXPECT=FLOWORKOS_PERSISTENCE_RETAINED \
		"$ROOT_DIR/scripts/test-boot.sh"
ROOTFS_IMAGE="$ROOT_DIR/build/rootfs.ext4" \
	"$ROOT_DIR/scripts/test-drm.sh"
python3 "$ROOT_DIR/scripts/test-console.py"
