#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
FLOWCODE_DIR=${FLOWCODE_DIR:-"$(dirname -- "$ROOT_DIR")/FlowCode"}
SLINT_CXX_SDK=${SLINT_CXX_SDK:-"$HOME/.local/slint-cpp/1.19.1"}
BUILD_DIR="$ROOT_DIR/build"
GUI_ROOTFS="$BUILD_DIR/slint-rootfs"
GUI_IMAGE="$BUILD_DIR/slint-rootfs.ext4"
HOST_PROJECT="$FLOWCODE_DIR/examples/phase4/task_counter_host"
APP_DIR="$FLOWCODE_DIR/examples/phase4/task_counter"
HOST_BIN="$BUILD_DIR/slint-host/flowcode_slint_host"
WORKER_BIN="$BUILD_DIR/flowcode-task-counter-worker"
SLINT_LIB="$SLINT_CXX_SDK/lib"
KMS_UI="$ROOT_DIR/examples/slint-kms-demo.slint"

for tool in cmake c++ ldd python3 mkfs.ext4 truncate; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		printf 'Missing Slint prototype build tool: %s\n' "$tool" >&2
		exit 1
	fi
done
if [ ! -f "$SLINT_CXX_SDK/lib/cmake/Slint/SlintConfig.cmake" ]; then
	printf 'Slint C++ SDK 1.19.1 was not found: %s\n' "$SLINT_CXX_SDK" >&2
	exit 1
fi
if [ ! -f "$FLOWCODE_DIR/bin/flowc" ] ||
	[ ! -f "$HOST_PROJECT/CMakeLists.txt" ] ||
	[ ! -f "$APP_DIR/worker.flow" ] ||
	[ ! -f "$KMS_UI" ] ||
	[ ! -f "$ROOT_DIR/rootfs/init-slint" ]; then
	printf 'FlowCode Slint host, task-counter app, or FloworkOS init files are missing.\n' >&2
	exit 1
fi
for path in /etc/fonts /usr/share/fontconfig \
	/usr/share/fonts/truetype/dejavu /usr/share/xkeyboard-config-2; do
	if [ ! -d "$path" ]; then
		printf 'Missing Slint LinuxKMS runtime data: %s\n' "$path" >&2
		exit 1
	fi
done

"$ROOT_DIR/scripts/build-rootfs.sh"

"$BUILD_DIR/flowcode-bin/flowc" build "$APP_DIR/worker.flow" \
	-o "$WORKER_BIN" --native
cmake -S "$HOST_PROJECT" -B "$BUILD_DIR/slint-host" \
	-DCMAKE_PREFIX_PATH="$SLINT_CXX_SDK" \
	-DCMAKE_BUILD_TYPE=Release
cmake --build "$BUILD_DIR/slint-host" --parallel "${JOBS:-2}"
LD_LIBRARY_PATH="$SLINT_LIB${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
	"$HOST_BIN" --ui-smoke "$WORKER_BIN" "$KMS_UI"

rm -rf "$GUI_ROOTFS"
mkdir -p "$GUI_ROOTFS"
cp -a "$BUILD_DIR/rootfs/." "$GUI_ROOTFS/"
mkdir -p "$GUI_ROOTFS/usr/lib" "$GUI_ROOTFS/usr/bin" \
	"$GUI_ROOTFS/usr/share/floworkos" \
	"$GUI_ROOTFS/usr/share/fonts/truetype" "$GUI_ROOTFS/usr/share/X11" \
	"$GUI_ROOTFS/lib64" \
	"$GUI_ROOTFS/var/cache/fontconfig"
cp "$HOST_BIN" "$GUI_ROOTFS/usr/bin/flowcode_slint_host"
cp "$WORKER_BIN" "$GUI_ROOTFS/usr/bin/flowcode-task-counter-worker"
cp "$KMS_UI" \
	"$GUI_ROOTFS/usr/share/floworkos/slint-kms-demo.slint"
cp "$ROOT_DIR/rootfs/init-slint" "$GUI_ROOTFS/init-slint"
chmod 0755 "$GUI_ROOTFS/usr/bin/flowcode_slint_host" \
	"$GUI_ROOTFS/usr/bin/flowcode-task-counter-worker" \
	"$GUI_ROOTFS/init-slint"

cp -a /etc/fonts "$GUI_ROOTFS/etc/"
cp -a /usr/share/fontconfig "$GUI_ROOTFS/usr/share/"
cp -a /usr/share/fonts/truetype/dejavu \
	"$GUI_ROOTFS/usr/share/fonts/truetype/"
cp -a /usr/share/xkeyboard-config-2 "$GUI_ROOTFS/usr/share/"
ln -sfn ../xkeyboard-config-2 "$GUI_ROOTFS/usr/share/X11/xkb"
if [ -d /usr/share/libinput ]; then
	cp -a /usr/share/libinput "$GUI_ROOTFS/usr/share/"
fi

LD_LIBRARY_PATH="$SLINT_LIB${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
	python3 - "$HOST_BIN" "$GUI_ROOTFS" <<'PY'
import os
import shutil
import subprocess
import sys
from pathlib import Path

host, rootfs = map(Path, sys.argv[1:])
result = subprocess.run(["ldd", str(host)], text=True, capture_output=True, check=True)
libraries = []
for line in result.stdout.splitlines():
    if "=>" in line:
        target = line.split("=>", 1)[1].strip().split()[0]
        if target == "not":
            raise SystemExit(f"Unresolved Slint host dependency: {line.strip()}")
        if target.startswith("/"):
            libraries.append(Path(target))
    elif line.lstrip().startswith("/"):
        libraries.append(Path(line.strip().split()[0]))

for library in libraries:
    if library.name == "ld-linux-x86-64.so.2":
        destination = rootfs / "lib64" / library.name
    else:
        destination = rootfs / "usr/lib" / library.name
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(library, destination, follow_symlinks=True)
PY

truncate -s "${SLINT_ROOTFS_SIZE:-512M}" "$GUI_IMAGE"
mkfs.ext4 -F -q -d "$GUI_ROOTFS" "$GUI_IMAGE"
printf 'Slint LinuxKMS prototype root filesystem: %s\n' "$GUI_IMAGE"
