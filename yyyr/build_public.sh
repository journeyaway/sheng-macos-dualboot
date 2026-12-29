#!/usr/bin/env bash
# Build only the public, device-independent components required by
# yyyr-p/sheng-mac-boot-selector:
#   * selector.bin
#   * SILICIUM_UEFI_MACUI.fd
#
# The device-specific boot payload (UNXNFAT1 with the macOS kernel and
# installation seed) and the stock HyperOS boot image are deliberately NOT
# inputs to this script. They stay on the operator's computer.
set -euo pipefail

workspace=${1:?Usage: bash yyyr/build_public.sh BUILD_WORKSPACE}
mkdir -p "$workspace"
workspace=$(cd "$workspace" && pwd)

# Pinned sources. UniXNU, UniXNU-sheng and uefi-sheng match the official
# UniXNU-sheng v1.1.1 baseline. yyyr is the selector implementation.
UNIXNU_SHA=e839161d2405ef2fcb4bea26ba72e6203aabc1bf
UEFI_SHENG_SHA=f8cd5789f33614fabee0901fbb512b050efbaa58
UNIXNU_SHENG_SHA=9214e84fac52828652912210aa9cd185063a399b
YYYR_SHA=23e3f9002c18a5e6e0845900ff9e0131c49ba395

checkout_pinned() {
    local path=$1 url=$2 revision=$3
    if [[ -e "$path/.git" ]]; then
        if [[ $(git -C "$path" rev-parse HEAD) != "$revision" ]]; then
            printf 'Existing checkout %s is not at %s\n' "$path" "$revision" >&2
            exit 1
        fi
        return
    fi
    if [[ -e "$path" ]]; then
        printf 'Unexpected existing path: %s\n' "$path" >&2
        exit 1
    fi
    mkdir -p "$path"
    git -C "$path" init -q
    git -C "$path" remote add origin "$url"
    git -C "$path" fetch --depth 1 origin "$revision"
    git -C "$path" checkout -q --detach FETCH_HEAD
    if [[ $(git -C "$path" rev-parse HEAD) != "$revision" ]]; then
        printf 'Checkout %s did not land on %s\n' "$path" "$revision" >&2
        exit 1
    fi
}

checkout_pinned "$workspace/UniXNU" \
    https://github.com/UniXNU/UniXNU.git "$UNIXNU_SHA"
checkout_pinned "$workspace/UniXNU-sheng" \
    https://github.com/UniXNU/UniXNU-sheng.git "$UNIXNU_SHENG_SHA"
checkout_pinned "$workspace/uefi-sheng" \
    https://github.com/UniXNU/uefi-sheng.git "$UEFI_SHENG_SHA"
checkout_pinned "$workspace/yyyr" \
    https://github.com/yyyr-p/sheng-mac-boot-selector.git "$YYYR_SHA"

# Local UEFI menu extension: read the tablet's physical Volume Up/Down and
# Power keys so they navigate/confirm the yyyr menu without a USB keyboard.
test -f "$bundle/uefi-hwkeys.patch"
git -C "$workspace/yyyr" apply --check "$bundle/uefi-hwkeys.patch"
git -C "$workspace/yyyr" apply "$bundle/uefi-hwkeys.patch"

# UniXNUPkg needs only the DarwinBoot submodule. uefi-sheng needs its EDK2
# and firmware submodules for the AArch64 UEFI build.
git -C "$workspace/UniXNU" submodule update --init --depth 1 drivers/DarwinBoot
git -C "$workspace/uefi-sheng" submodule update --init --recursive --depth 1

test -f "$workspace/UniXNU/package/UniXNUPkg/Library/UniXNULib/Boot.c"
test -f "$workspace/UniXNU/drivers/DarwinBoot/DarwinBootPkg/Driver/DarwinBoot.c"
test -f "$workspace/UniXNU-sheng/board.toml"
test -f "$workspace/UniXNU-sheng/scripts/import-sheng-uefi.py"
test -f "$workspace/uefi-sheng/Platforms/Xiaomi/shengPkg/sheng.dsc"
test -f "$workspace/uefi-sheng/Mu_Basecore/BaseTools/Source/Python/build/build.py"

# The sheng vendor DXE modules are extracted from the pinned official fastboot
# package by the device repository's firmware preflight. They are generated in
# the runner's temporary workspace and are never committed to this repository.
export UNIXNU_UEFI="$workspace/uefi-sheng"
export UNIXNU_DEVICE="$workspace/UniXNU-sheng"
(
    cd "$workspace/UniXNU-sheng"
    python3 scripts/download-sheng-firmware.py
    python3 scripts/extract-sheng-firmware.py --delete-archive
    python3 scripts/import-sheng-uefi.py
)
test -f "$workspace/uefi-sheng/Binaries/sheng/manifest.json"
test -f "$workspace/uefi-sheng/Binaries/sheng/MdeModulePkg/Universal/DevicePathDxe/DevicePathDxe.inf"

# EDK2's posix wrappers use Bash 4+ features (BASH_SOURCE[-1]); macOS's
# /bin/bash is 3.2. Also build the BaseTools C host utilities explicitly,
# since yyyr's builder invokes EDK2's build.py without the usual setup step.
BASH_PREFIX=$(brew --prefix bash)
BISON_PREFIX=$(brew --prefix bison)
export PATH="$BASH_PREFIX/bin:$BISON_PREFIX/bin:$PATH"
export EDK_TOOLS_PATH="$workspace/uefi-sheng/Mu_Basecore/BaseTools"
export PYTHON_COMMAND=python3
hash -r
bash --version | head -n 1
make -C "$EDK_TOOLS_PATH/Source/C" -j4
test -x "$EDK_TOOLS_PATH/Source/C/bin/GenSec"

LLVM_PREFIX=$(brew --prefix llvm)
LLD_PREFIX=$(brew --prefix lld)
export LLVM_BIN="$LLVM_PREFIX/bin"
export LLD_BIN="$LLD_PREFIX/bin"
export CLANG_AARCH64="$LLVM_PREFIX/bin/clang"
export PATH="$LLVM_PREFIX/bin:$LLD_PREFIX/bin:$PATH"

python3 -m pip install --disable-pip-version-check --quiet pillow

# The menu's SF Pro bitmap headers are generated from the macOS system font.
# No Apple font file is copied into the repository or release.
SF_FONT=${SF_FONT:-/System/Library/Fonts/SFNS.ttf}
if [[ ! -f "$SF_FONT" ]]; then
    SF_FONT=$(find /System/Library/Fonts /Library/Fonts -type f \
        \( -iname 'SFNS*.ttf' -o -iname 'SFNS*.otf' \) 2>/dev/null | head -n 1 || true)
fi
if [[ -z "$SF_FONT" || ! -f "$SF_FONT" ]]; then
    printf 'SF Pro font not found. Available SF fonts:\n' >&2
    find /System/Library/Fonts /Library/Fonts -maxdepth 1 -type f -iname 'SF*' 2>/dev/null | head -n 40 >&2 || true
    exit 1
fi

printf 'SF font: %s\n' "$SF_FONT"
printf 'UniXNU: %s\nuefi-sheng: %s\nyyyr: %s\n' \
    "$UNIXNU_SHA" "$UEFI_SHENG_SHA" "$YYYR_SHA"

cd "$workspace/yyyr"
# Omitting --stock-boot and --base-uefi intentionally stops after the
# selector and UEFI firmware are built, before the final boot.img packing step.
bash scripts/build.sh \
    --unixnu "$workspace/UniXNU" \
    --uefi-sheng "$workspace/uefi-sheng" \
    --mu-basecore "$workspace/uefi-sheng/Mu_Basecore" \
    --sf-font "$SF_FONT" \
    --ram-gb 16

test -s "$workspace/yyyr/build/selector/selector.bin"
test -s "$workspace/yyyr/build/SILICIUM_UEFI_MACUI.fd"
wc -c \
    "$workspace/yyyr/build/selector/selector.bin" \
    "$workspace/yyyr/build/SILICIUM_UEFI_MACUI.fd"
printf 'Public yyyr components built successfully.\n'
