#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BUSYBOX=${BUSYBOX:-$(command -v busybox || true)}
BUILD_DIR="$ROOT_DIR/build"
ROOTFS_DIR="$BUILD_DIR/rootfs"
ROOTFS_IMAGE="$BUILD_DIR/rootfs.ext4"
ROOTFS_INIT="$ROOT_DIR/rootfs/init-rootfs"

for tool in mkfs.ext4 truncate; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		printf 'Missing required rootfs image tool: %s\n' "$tool" >&2
		exit 1
	fi
done
if [ -z "$BUSYBOX" ] || [ ! -x "$BUSYBOX" ]; then
	printf 'A runnable BusyBox binary is required; set BUSYBOX=/path/to/busybox.\n' >&2
	exit 1
fi
if [ ! -f "$ROOTFS_INIT" ]; then
	printf 'Root filesystem init script not found: %s\n' "$ROOTFS_INIT" >&2
	exit 1
fi

"$ROOT_DIR/scripts/build-initramfs.sh"

mkdir -p "$ROOTFS_DIR/bin" "$ROOTFS_DIR/dev" "$ROOTFS_DIR/etc" \
	"$ROOTFS_DIR/proc" "$ROOTFS_DIR/root" "$ROOTFS_DIR/sys" "$ROOTFS_DIR/tmp" \
	"$ROOTFS_DIR/usr/bin" "$ROOTFS_DIR/var/lib/floworkos"
cp "$BUSYBOX" "$ROOTFS_DIR/bin/busybox"
cp "$BUILD_DIR/flowcode-hello" "$ROOTFS_DIR/bin/flowcode-hello"
cp "$BUILD_DIR/flowcode-fs-read" "$ROOTFS_DIR/bin/flowcode-fs-read"
cp "$BUILD_DIR/flowcode-fs-error" "$ROOTFS_DIR/bin/flowcode-fs-error"
cp "$BUILD_DIR/flowcode-persist" "$ROOTFS_DIR/bin/flowcode-persist"
cp "$BUILD_DIR/floworkos-console" "$ROOTFS_DIR/bin/floworkos-console"
cp "$ROOT_DIR/examples/fs-fixture.txt" "$ROOTFS_DIR/floworkos-fs-fixture.txt"
cp "$ROOTFS_INIT" "$ROOTFS_DIR/init"
chmod 0755 "$ROOTFS_DIR/bin/busybox" "$ROOTFS_DIR/bin/flowcode-hello" \
	"$ROOTFS_DIR/bin/flowcode-fs-read" "$ROOTFS_DIR/bin/flowcode-fs-error" \
	"$ROOTFS_DIR/bin/flowcode-persist" "$ROOTFS_DIR/bin/floworkos-console" \
	"$ROOTFS_DIR/init"

for applet in sh mount ls cat uname poweroff reboot; do
	ln -sfn busybox "$ROOTFS_DIR/bin/$applet"
done

truncate -s "${ROOTFS_SIZE:-256M}" "$ROOTFS_IMAGE"
mkfs.ext4 -F -q -d "$ROOTFS_DIR" "$ROOTFS_IMAGE"
printf 'Ext4 root filesystem: %s\n' "$ROOTFS_IMAGE"
