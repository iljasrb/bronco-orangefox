# OrangeFox Recovery — Motorola ThinkPhone (bronco)

Device tree for OrangeFox R12 (`fox_16.0-new` code via the
`fox_16.0_experimental` manifest, Android 16 base) on the Motorola
ThinkPhone (`bronco`, SM8475 / taro). The experimental branch is required
for WLAN: stable `fox_16.0` has no WLAN backend, `fox_16.0-new` ships the
full `fox_wifi` stack. There is no `fox_17.0`.

- Device: `bronco`, codename `twrp_bronco`
- Recovery: ramdisk-only image (header v4, 100 MiB, `kernel_size=0`); the
  bootloader pairs it with the active slot's `boot` kernel and `vendor_boot`
  vendor ramdisk, exactly like stock recovery
- Maintainer: [@iljasrb](https://github.com/iljasrb)
- Status: **bring-up** — first build pending on-device verification.
  "Beta-style" USB behaviour by design: `OF_ADVANCED_SECURITY` is
  deliberately unset, so adb/MTP work at boot without toggling in the UI.

Ported from the proven AERA device tree (`bronco-aera-recovery`): the
hardware-enablement layer (TEE/SPU decryption chain, WLAN bring-up, MTP over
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
| Connectivity | adb, MTP (FunctionFS), Wi-Fi (QCA6490) with zip installs while connected |
| fastbootd | `getvar`, physical + logical partitions, `fetch`, live and cold entry |
| Extras | Terminal (ttyd), flashlight (channel 1), OrangeFox addons/themes |
| Rendering | minui on DRM (software); no Adreno userspace in the ramdisk |

## Requirements

- Synced `fox_16.0_experimental` checkout (`repo init -u https://gitlab.com/OrangeFox/Manifest.git -b fox_16.0_experimental`, shallow/minimal sync is enough)
- Linux host with the AOSP build dependencies, `zip`, `readelf`

## Build

```sh
FOX_DIR=~/fox_16.0 ./build.sh
```

`build.sh` installs this tree to `$FOX_DIR/device/motorola/bronco`, applies
the patches from `patches/` to the OrangeFox repositories, and runs
`lunch twrp_bronco-bp2a-eng && mka adbd recoveryimage`.

Options: `--patches-only`, `--clean`, `--ccache`, `--jobs N`, `--sync`.
After the build it verifies the crypto/WLAN binary closure in the ramdisk
(`readelf` NEEDED audit) and writes sha256 sidecars next to the artifacts.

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
twrp/recovery/root/         ramdisk overlay (init rc, crypto, WLAN, spss)
recovery/                   device partition lib (format-data deferral)
patches/                    local changes applied to OrangeFox repos
docs/                       device notes, decryption recipe, fastbootd, wifi
scripts/dev/                on-device helpers (vendor pull, state capture)
```

## Credits

OrangeFox, TWRP, and the LineageOS bronco/sm8475 trees this port started
from. Hardware bring-up knowledge carried over from the AERA bronco tree.
