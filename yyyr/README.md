# yyyr `sheng` boot-selector public components

This directory builds only the device-independent parts of
[`yyyr-p/sheng-mac-boot-selector`](https://github.com/yyyr-p/sheng-mac-boot-selector):

* `selector.bin` — the bare-metal AArch64 selector;
* `SILICIUM_UEFI_MACUI.fd` — the rebuilt UEFI firmware with the Tahoe-style
  graphical boot selector.

The current installed boot image's UEFI payload (`BootShim + UNXNFAT1`, which
contains the device-specific macOS kernel/installation seed) and the stock
HyperOS `boot_a` image are **not** stored in this repository. The public build
job therefore stops before the final `boot.img` packing step.

## Trigger the cloud build

The workflow is `yyyr-boot-selector.yml`. From the repository owner's machine:

```bash
gh workflow run yyyr-boot-selector.yml -f runner=macos-26
# If macos-26 is queued for a long time, try the fallback host:
gh workflow run yyyr-boot-selector.yml -f runner=macos-15
gh run list --workflow yyyr-boot-selector.yml --limit 5
```

The workflow uses `macos-26`, Homebrew `llvm`/`lld`, Python Pillow, and the
pinned sources in `build_public.sh`. It needs no repository secrets. Its two
plaintext outputs are encrypted with the operator's age public key and placed
in a draft release named `yyyr-uefi-<run-id>-<attempt>`.

## Local packaging (never upload these inputs)

On the operator's computer, decrypt the two components and combine them with:

* the device-specific base UEFI payload extracted from the installed boot
  image, and
* the stock HyperOS `boot.img` from the matching official firmware.

`tools/pack_dualboot_img.py` from the yyyr repository performs the splice and
the lossless stock-kernel validation. The output is a single `boot_a` image
that is first tested with `fastboot boot` (RAM boot) before any persistent
flash.
