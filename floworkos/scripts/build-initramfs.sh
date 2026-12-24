#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
FLOWCODE_DIR=${FLOWCODE_DIR:-"$(dirname -- "$ROOT_DIR")/FlowCode"}
KERNEL_BUILD=${KERNEL_BUILD:-"$ROOT_DIR/build/kernel"}
BUSYBOX=${BUSYBOX:-$(command -v busybox || true)}
BUILD_DIR="$ROOT_DIR/build"
FLOW_TOOL_DIR="$BUILD_DIR/flowcode-bin"
FLOW_APP="$BUILD_DIR/flowcode-hello"
FLOW_FS_READ="$BUILD_DIR/flowcode-fs-read"
FLOW_FS_ERROR="$BUILD_DIR/flowcode-fs-error"
FLOW_FS_PERSIST="$BUILD_DIR/flowcode-persist"
FLOW_CONSOLE="$BUILD_DIR/floworkos-console"
CPIO_LIST="$BUILD_DIR/initramfs.list"
INITRAMFS="$BUILD_DIR/initramfs.cpio"

if [ -z "$BUSYBOX" ] || [ ! -x "$BUSYBOX" ]; then
	printf 'A runnable BusyBox binary is required; set BUSYBOX=/path/to/busybox.\n' >&2
	exit 1
fi
if ! command -v file >/dev/null 2>&1 || ! file "$BUSYBOX" | grep -q 'statically linked'; then
	printf 'BusyBox must be statically linked; install or select busybox-static.\n' >&2
	exit 1
fi
if [ ! -f "$FLOWCODE_DIR/bin/flow" ]; then
	printf 'FlowCode CLI not found: %s/bin/flow\n' "$FLOWCODE_DIR" >&2
	exit 1
fi
if [ ! -x "$KERNEL_BUILD/scripts/gen_init_cpio" ]; then
	printf 'Kernel initramfs generator not found. Build the kernel first.\n' >&2
	exit 1
fi
if [ ! -f "$ROOT_DIR/rootfs/init" ]; then
	printf 'Init script not found: %s/rootfs/init\n' "$ROOT_DIR" >&2
	exit 1
fi

mkdir -p "$BUILD_DIR"
mkdir -p "$FLOW_TOOL_DIR"
cp -R "$FLOWCODE_DIR/bin/." "$FLOW_TOOL_DIR/"
find "$FLOW_TOOL_DIR" -maxdepth 1 -type f -exec chmod u+x {} +
"$FLOW_TOOL_DIR/flowc" build "$ROOT_DIR/examples/hello.flow" \
	-o "$FLOW_APP" --native
"$FLOW_TOOL_DIR/flowc" build "$ROOT_DIR/examples/fs-read.flow" \
	-o "$FLOW_FS_READ" --native
"$FLOW_TOOL_DIR/flowc" build "$ROOT_DIR/examples/fs-error.flow" \
	-o "$FLOW_FS_ERROR" --native
"$FLOW_TOOL_DIR/flowc" build "$ROOT_DIR/examples/fs-persist.flow" \
	-o "$FLOW_FS_PERSIST" --native
"$FLOW_TOOL_DIR/flowc" build "$ROOT_DIR/examples/console.flow" \
	-o "$FLOW_CONSOLE" --native

cat > "$CPIO_LIST" <<EOF
dir /bin 0755 0 0
dir /dev 0755 0 0
nod /dev/console 0600 0 0 c 5 1
dir /proc 0555 0 0
dir /sys 0555 0 0
file /bin/busybox $BUSYBOX 0755 0 0
slink /bin/sh busybox 0777 0 0
slink /bin/mount busybox 0777 0 0
slink /bin/ls busybox 0777 0 0
slink /bin/cat busybox 0777 0 0
slink /bin/uname busybox 0777 0 0
slink /bin/poweroff busybox 0777 0 0
slink /bin/reboot busybox 0777 0 0
file /bin/flowcode-hello $FLOW_APP 0755 0 0
file /bin/flowcode-fs-read $FLOW_FS_READ 0755 0 0
file /bin/flowcode-fs-error $FLOW_FS_ERROR 0755 0 0
file /bin/flowcode-persist $FLOW_FS_PERSIST 0755 0 0
file /bin/floworkos-console $FLOW_CONSOLE 0755 0 0
file /floworkos-fs-fixture.txt $ROOT_DIR/examples/fs-fixture.txt 0644 0 0
file /init $ROOT_DIR/rootfs/init 0755 0 0
EOF

"$KERNEL_BUILD/scripts/gen_init_cpio" -t 0 -o "$INITRAMFS" "$CPIO_LIST"
gzip -n -c "$INITRAMFS" > "$INITRAMFS.gz"
printf 'Initramfs: %s.gz\n' "$INITRAMFS"
