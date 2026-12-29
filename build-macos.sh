#!/usr/bin/env bash
# Build macOS 27.3 (26C5035r) for Xiaomi Pad 6S Pro (sheng), 16 GB RAM,
# 16 KiB CPU pages, and a dedicated `unixnu` root partition, from UniXNU-sheng v1.1.1.
set -euo pipefail

if [[ $(uname -s) != Darwin ]]; then
    printf 'The macOS build requires Xcode, hdiutil, diskutil and aea on macOS.\n' >&2
    exit 1
fi
bundle=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
workspace=${1:?Usage: bash build-macos.sh BUILD_WORKSPACE}
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode_26.6.app/Contents/Developer}
python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))'
xcodebuild -version
for tool in aea compression_tool hdiutil diskutil dtc fdtget fdtput mformat mcopy ipsw git make ninja cmake zstd; do
    command -v "$tool" >/dev/null || { printf 'Missing build tool: %s\n' "$tool" >&2; exit 1; }
done

if [[ -z ${UNIXNU_UNIQUE_CHIP_ID:-} ]]; then
    read -rsp 'Platform seed (8 to 16 hex digits): ' UNIXNU_UNIQUE_CHIP_ID
    printf '\n'
fi
if [[ ! $UNIXNU_UNIQUE_CHIP_ID =~ ^[a-fA-F0-9]{8,16}$ || $UNIXNU_UNIQUE_CHIP_ID =~ ^0+$ ]]; then
    printf 'Platform seed must contain 8 to 16 nonzero hex digits.\n' >&2
    exit 1
fi
export UNIXNU_UNIQUE_CHIP_ID

bash "$bundle/prepare-sources.sh" "$workspace"
cd "$workspace/UniXNU"
export NATIVE_METAL_DIR="$workspace/NativeMetal"
export UNIXNU_NATIVEMETAL_DIR="$workspace/NativeMetal"
export UNIXNU_DATA_GIB="${UNIXNU_DATA_GIB:-450}"
target=out/sheng/macos-27.3-26C5035r/sheng_macos
if [[ ! -f $target/runtime/data.dbr && -z ${UNIXNU_LAB_PASSWORD:-} ]]; then
    read -rsp 'Initial macOS administrator password: ' UNIXNU_LAB_PASSWORD
    printf '\n'
    export UNIXNU_LAB_PASSWORD
fi

if [[ -z ${CLANG_BIN:-} ]]; then
    llvm=$(brew --prefix llvm)
    lld=$(brew --prefix lld)
    mkdir -p .cache/edk2-llvm
    for tool in clang llvm-lib llvm-rc llvm-nm llvm-objcopy; do
        ln -sfn "$llvm/bin/$tool" ".cache/edk2-llvm/$tool"
    done
    ln -sfn "$lld/bin/lld-link" .cache/edk2-llvm/lld-link
    export CLANG_BIN="$PWD/.cache/edk2-llvm/"
fi

# The official macOS lab workflow generates the signed root policies and the
# installation Data seed before packaging. v1.1.1 stores the per-window block
# tables in tree/build/verified-root-<window>/hashes.bin only when this step
# runs; the kernel embeds the matching signed headers, so it must precede the
# package build. Reusing the v1.0.1 flow here also keeps the 450 GiB seed.
export UNIXNU_ROOT="$PWD"
./unixnu defconfig sheng_macos_defconfig -D ../UniXNU-sheng --os macos-27
./unixnu fetch --os macos-27
python3 ../UniXNU-sheng/scripts/prepare-macos-install.py
for window in OS SystemOS App; do
    test -s "$target/tree/build/verified-root-$window/hashes.bin"
done

../UniXNU-sheng/scripts/package.sh \
    --os macos-27 --page-size 16k --ram 16gb \
    --gpu-backend native --unixnu "$PWD" \
    --uefi "$workspace/uefi-sheng" --init-data
python3 - "$target" <<'PY'
import json
import sys
from pathlib import Path

target = Path(sys.argv[1])
record = target / 'tree/build/sheng-source-storage/NativeUfs.command.json'
if not record.is_file():
    raise SystemExit('NativeUfs build record is missing')
command = json.loads(record.read_text())
if '-DUNIXNU_SHENG_ROOT_PARTITION="unixnu"' not in command:
    raise SystemExit('Refusing to package a boot image without the unixnu GPT target')
image = target / 'boot/boot-16gb.img'
if not image.is_file():
    image = target / 'boot/boot.img'
if not 0 < image.stat().st_size <= 201326592:
    raise SystemExit(f'The boot image exceeds the 192 MiB boot_a/boot_b partition: {image.stat().st_size} bytes')
PY
objects=()
for window in OS SystemOS App; do
    objects+=(--object "$window.vroot=$target/tree/build/verified-root-$window/hashes.bin")
done
./unixnu build userdata -D ../UniXNU-sheng --os macos-27 "${objects[@]}"
python3 - "$target/userdata/unixnu-root.json" <<'PY'
import json
import sys
from pathlib import Path

report = json.loads(Path(sys.argv[1]).read_text())
if report.get('target_partition') != 'unixnu':
    raise SystemExit('The root image does not target the unixnu partition')
if not report.get('flash_command', '').startswith('fastboot flash unixnu '):
    raise SystemExit('Unexpected flash command: ' + str(report.get('flash_command')))
if report['storage_required_bytes'] > report['userdata_bytes']:
    raise SystemExit('Root, Data and diagnostics do not fit the configured unixnu capacity')
print(f"unixnu root image: {report['image_bytes']} bytes, required {report['storage_required_bytes']} of {report['userdata_bytes']} bytes")
PY
printf 'Boot image: %s/%s/boot/boot-16gb.img\n' "$PWD" "$target"
printf 'Root image: %s/%s/userdata/unixnu-root.img\n' "$PWD" "$target"
printf 'Data seed: %s/%s/runtime/data.dbr\n' "$PWD" "$target"
