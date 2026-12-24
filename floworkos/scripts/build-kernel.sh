#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
KERNEL_SRC=${KERNEL_SRC:-"$ROOT_DIR/src/linux-7.4"}
KERNEL_BUILD=${KERNEL_BUILD:-"$ROOT_DIR/build/kernel"}
KERNEL_CONFIG=${KERNEL_CONFIG:-"$ROOT_DIR/configs/linux-7.4-x86_64.config"}
JOBS=${JOBS:-$(getconf _NPROCESSORS_ONLN)}

for tool in make gcc flex bison bc perl pkg-config sha256sum tar; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		printf 'Missing required build tool: %s\n' "$tool" >&2
		exit 1
	fi
done
if ! pkg-config --exists libelf openssl; then
	printf 'Missing kernel build development libraries: libelf-dev and libssl-dev.\n' >&2
	exit 1
fi

if [ ! -f "$KERNEL_SRC/Makefile" ]; then
	if [ "$KERNEL_SRC" = "$ROOT_DIR/src/linux-7.4" ] && [ -f "$ROOT_DIR/linux-7.4.tar.xz" ]; then
		printf '%s  %s\n' \
			'59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6' \
			"$ROOT_DIR/linux-7.4.tar.xz" | sha256sum -c -
		mkdir -p "$ROOT_DIR/src"
		tar -xJf "$ROOT_DIR/linux-7.4.tar.xz" -C "$ROOT_DIR/src"
	fi
fi

if [ ! -f "$KERNEL_SRC/Makefile" ]; then
	printf 'Linux source tree not found: %s\n' "$KERNEL_SRC" >&2
	printf 'Extract linux-7.4.tar.xz under %s/src first.\n' "$ROOT_DIR" >&2
	exit 1
fi

mkdir -p "$KERNEL_BUILD"
if [ -f "$KERNEL_CONFIG" ]; then
	cp "$KERNEL_CONFIG" "$KERNEL_BUILD/.config"
else
	make -C "$KERNEL_SRC" O="$KERNEL_BUILD" x86_64_defconfig
fi
"$KERNEL_SRC/scripts/config" --file "$KERNEL_BUILD/.config" \
	--enable CONFIG_BLK_DEV_INITRD \
	--enable CONFIG_RD_GZIP \
	--enable CONFIG_DEVTMPFS \
	--enable CONFIG_DEVTMPFS_MOUNT \
	--enable CONFIG_SERIAL_8250 \
	--enable CONFIG_SERIAL_8250_CONSOLE \
	--enable CONFIG_VIRTIO_PCI \
	--enable CONFIG_VIRTIO_BLK \
	--enable CONFIG_VIRTIO_NET \
	--enable CONFIG_DRM_BOCHS \
	--enable CONFIG_EXT4_FS \
	--enable CONFIG_PROC_FS \
	--enable CONFIG_SYSFS \
	--enable CONFIG_TMPFS \
	--enable CONFIG_BINFMT_ELF
make -C "$KERNEL_SRC" O="$KERNEL_BUILD" olddefconfig
make -C "$KERNEL_SRC" O="$KERNEL_BUILD" -j"$JOBS" bzImage

printf 'Kernel image: %s\n' "$KERNEL_BUILD/arch/x86/boot/bzImage"
