# OrangeFox Recovery (stable) — Motorola ThinkPhone (bronco)

Device tree for OrangeFox R12 stable (`fox_16.0` manifest, classic
TWRP-derived OrangeFox UI, Android 16 base) on the Motorola ThinkPhone
(`bronco`, SM8475 / taro). There is no `fox_17.0`.

This is the **stable variant** of the bronco OrangeFox tree. The sibling
tree `bronco-orangefox-new-recovery` builds the experimental
`fox_16.0-new` (Slint UI) variant with WLAN/dashboard; this stable variant
intentionally has **no WLAN** (stable OrangeFox has no WLAN backend) in
exchange for the mature classic OrangeFox UI. Both share the proven
hardware layer (decryption chain, scripts, blobs, most patches) and are
built from the same `fox_16.0` checkout by flipping the manifest
(see "Flipping variants" below).

- Device: `bronco`, codename `twrp_bronco`
- Recovery: ramdisk-only image (header v4, 100 MiB, `kernel_size=0`); the
  bootloader pairs it with the active slot's `boot` kernel and `vendor_boot`
  vendor ramdisk, exactly like stock recovery
- Maintainer: [@iljasrb](https://github.com/iljasrb)
- Status: **bring-up** — first build pending on-device verification.
  "Beta-style" USB behaviour by design: `OF_ADVANCED_SECURITY` is
  deliberately unset, so adb/MTP work at boot without toggling in the UI.

Ported from the proven AERA device tree (`bronco-aera-recovery`): the
hardware-enablement layer (TEE/SPU decryption chain, MTP over
FunctionFS, ADSP battery, fastbootd boot HAL) is carried over because
OrangeFox cannot decrypt or connect on this device without it. AERA-only
UI features (plugin store, LVGL/Adreno GPU renderer, browser/audio, root
manager catalog, in-recovery AERA updater) are **not** ported; OrangeFox's
own features (themes, app manager, addons, terminal, backup/restore, OTA)
are used instead.

## Features (target, verified on device one by one)

| | |
|---|---|
| Decryption | Metadata (FBE-DE) on boot, CE/user 0 via PIN, password or pattern |
| Storage | `/data`, internal storage, `/persist` bind mount, backup/restore, file manager |
| Install | Zip from internal storage or ADB sideload, ROM OTAs with dynamic partitions (virtual A/B), active slot switched after a successful A/B install |
| Connectivity | adb, MTP (FunctionFS) |
| fastbootd | `getvar`, physical + logical partitions, `fetch`, live and cold entry |
| Extras | Terminal, flashlight (channel 1), OrangeFox addons/themes, KernelSU root manager |
| Rendering | minui on DRM (software); no Adreno userspace in the ramdisk |

## Requirements

- Synced `fox_16.0` checkout in stable mode (see "Flipping variants"; shallow/minimal sync is enough)
- Linux host with the AOSP build dependencies, `zip`, `readelf`

## Build

```sh
FOX_DIR=~/fox_16.0 ./build.sh
```

`build.sh` installs this tree to `$FOX_DIR/device/motorola/bronco`, applies
the patches from `patches/` to the OrangeFox repositories, and runs
`lunch twrp_bronco-bp2a-eng && mka adbd recoveryimage`.

Options: `--patches-only`, `--clean`, `--ccache`, `--jobs N`, `--sync`.
After the build it verifies the crypto binary closure in the ramdisk
(`readelf` NEEDED audit) and writes sha256 sidecars next to the artifacts.

## Flipping variants (stable <-> -new)

Both variants share one checkout at `$FOX_DIR`. The manifest branch and
the local manifest in `.repo/local_manifests/` select the variant:

- **Stable (this tree):** `repo init -b fox_16.0`, local manifest
  `bronco-stable.xml` (clang/rust removals only; manual shallow clones).
- **-new:** `repo init -b fox_16.0_experimental`, local manifest
  `bronco-https.xml` (TestingHTTPS bootable/recovery + AOSP mdns/adb
  fallbacks + clang/rust removals).

After flipping, force-sync the projects whose remote/branch changed
(`bootable/recovery`, `system/core`, `vendor/recovery`,
`external/wpa_supplicant_8`, `external/rclone`, `external/fox-cargo`,
`external/libpng`, `external/mdnsresponder`, `packages/modules/adb`,
`external/dnsmasq`, `external/exfatprogs`, `external/fsck_msdos`,
`external/newfs_msdos`, `external/curl`, `external/exfat`,
`external/util-linux`, `external/7zip`, `external/pigz`), then run this
tree's `build.sh` (it guards on the stable manifest marker).

## Flash

Flash **both** slots — a ramdisk-only recovery flashed to one slot is lost
when an A/B OTA switches slots:

```sh
adb reboot bootloader
fastboot flash recovery_a <OrangeFox-bronco.img>
fastboot flash recovery_b <OrangeFox-bronco.img>
fastboot reboot recovery
```

`fastboot boot <img>` cannot work: there is no kernel in the image.

## Notes and limits

- Format Data is deferred across a recovery restart
  (`recovery/partition.cpp` + `format-pending.sh`): metadata encryption
  keeps userdata mapped through dm-default-key, so mkfs.f2fs cannot take
  the partition in a decrypted session. The UI shows an error, recovery
  restarts, and the format completes before the crypto chain maps userdata
  on the next boot. See `docs/bronco-device-notes.md`.
- Only the first decrypt per boot is guaranteed (same hardware constraint
  as the AERA tree); a restarted recovery may not remount an
  already-decrypted CE volume reliably.
- After a run of failed decrypt experiments, metadata decryption can wedge
  ("Unable to decrypt metadata encryption") until you boot Android once —
  Android normalises the wrapped keyblob in the TEE. The data is fine.
- `fastboot -w` / `getvar partition-size:userdata` fail while userdata is
  dm-mapped in fastbootd. Wipe data from the recovery UI instead.
- No audio output in recovery (no sound card is registered; this was an
  AERA browser feature and is not ported).
- Haptics are not yet wired up: bronco's PM8350B vibrator is FF-only and
  OrangeFox's stock vibrate paths don't drive it. See `TODO.md`.
- Secondary users / work profiles are untested.

## Layout

```
AndroidProducts.mk BoardConfig.mk device.mk twrp_bronco.mk
recovery.fstab system.prop vendorsetup.sh Android.mk
twrp/recovery/root/         ramdisk overlay (init rc, crypto, spss)
recovery/                   device partition lib (format-data deferral)
patches/                    local changes applied to OrangeFox repos
docs/                       device notes, decryption recipe, fastbootd, wifi
scripts/dev/                on-device helpers (vendor pull, state capture)
```

## Credits

OrangeFox, TWRP, and the LineageOS bronco/sm8475 trees this port started
from. Hardware bring-up knowledge carried over from the AERA bronco tree.
