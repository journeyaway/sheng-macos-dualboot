#!/usr/bin/env bash
# Check out the exact UniXNU v1.0.1 sources and apply the dual-boot patches.
set -euo pipefail

bundle=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "${1:?Usage: bash prepare-sources.sh BUILD_WORKSPACE}"
workspace=$(cd "$1" && pwd)
core="$workspace/UniXNU"
device="$workspace/UniXNU-sheng"
uefi="$workspace/uefi-sheng"
native="$workspace/NativeMetal"

checkout() {
    local path=$1 name=$2 revision=$3
    if [[ ! -e "$path/.git" ]]; then
        if [[ -e "$path" ]]; then
            printf 'Expected a dedicated Git checkout at %s\n' "$path" >&2
            exit 1
        fi
        git init -q "$path"
        git -C "$path" remote add origin "https://github.com/UniXNU/$name.git"
        git -C "$path" fetch --depth 1 origin "$revision"
        git -C "$path" switch --detach FETCH_HEAD
    fi
    if [[ $(git -C "$path" rev-parse HEAD) != "$revision" ]]; then
        printf 'Expected %s at %s\n' "$revision" "$path" >&2
        exit 1
    fi
}

queue_patch() {
    local repo=$1 patch="$bundle/patches/$2"
    if git -C "$repo" apply -R --check "$patch" 2>/dev/null; then
        printf 'Already applied %s\n' "$2"
    else
        git -C "$repo" apply --check "$patch"
        patch_repos[patch_count]="$repo"
        patches[patch_count]="$patch"
        patch_count=$((patch_count + 1))
    fi
}

# UniXNU-sheng v1.0.1, with its pinned companions.
checkout "$core" UniXNU e839161d2405ef2fcb4bea26ba72e6203aabc1bf
checkout "$device" UniXNU-sheng 9214e84fac52828652912210aa9cd185063a399b
checkout "$uefi" uefi-sheng f8cd5789f33614fabee0901fbb512b050efbaa58
checkout "$native" NativeMetal 6e484f522ef620d1fa93a58a32f3f27ea054b43e

git -C "$core" submodule update --init --recursive --depth 1
if [[ ! -e "$device/drivers/ShengUfs/.git" ]]; then
    git -C "$device" submodule update --init --recursive --depth 1
fi
ufs="$device/drivers/ShengUfs"
if [[ $(git -C "$ufs" rev-parse HEAD) != d9cdb02ce0f9a601224612cbbc791dc71c101801 ]]; then
    printf 'Unexpected ShengUfs revision\n' >&2
    exit 1
fi
gop="$core/drivers/GopFramebuffer"
if [[ $(git -C "$gop" rev-parse HEAD) != 526b52c107b3ed530683c0ae14dde0e400f4d24b ]]; then
    printf 'Unexpected GopFramebuffer revision\n' >&2
    exit 1
fi

patch_repos=()
patches=()
patch_count=0
queue_patch "$core" core.patch
queue_patch "$device" device.patch
queue_patch "$ufs" sheng-ufs.patch
queue_patch "$gop" gopframebuffer.patch
for ((index = 0; index < patch_count; index++)); do
    git -C "${patch_repos[index]}" apply "${patches[index]}"
done

if grep -q 'sheng_display_standby_mmio_ready' "$gop/NativeLegacyDisplay.cpp"; then
    printf 'GopFramebuffer still references the removed standby MMIO hook\n' >&2
    exit 1
fi
