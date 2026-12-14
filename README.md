# bronco — OrangeFox R12.0 (new)

OrangeFox recovery for the Motorola ThinkPhone (`bronco`, sm8475/taro) on the
experimental `fox_16.0-new` manifest (Slint UI, WLAN + dashboard), built from
the public `OrangeFox/bootable/Recovery` branch of the same name (the
manifest's SSH-only Testing remote needs a GitLab key). Ramdisk-only image
(header v4, no kernel — bootloader pairs it with the active slot's boot
kernel and vendor_boot modules, like stock recovery).

The `stable` branch is the classic-UI variant with no WLAN backend.

```
BoardConfig.mk   partitions, decryption, OF/TW flags
device.mk        dynamic partitions, fastbootd, ion/dmabufheap
twrp_bronco.mk   product makefile (lunch twrp_bronco-bp2a-eng)
twrp/            ramdisk overlay: init crypto chain, WLAN bring-up, blobs
recovery/        partition lib (deferred Format Data across recovery restart)
patches/         one patch per repo, applied by build.sh after every sync
build.sh         installs the tree into a synced checkout, applies patches, builds
docs/            device notes, decryption recipe, fastbootd + wifi notes
```

```bash
repo init --depth=1 -u https://gitlab.com/OrangeFox/Manifest.git -b fox_16.0_experimental
# local manifest: TestingHTTPS remote + AOSP mdns/adb fallbacks (see build.sh guards)
FOX_DIR=~/fox_16.0 ./build.sh
fastboot flash recovery_a out/target/product/bronco/OrangeFox-R12.0-Beta-bronco.img
fastboot flash recovery_b out/target/product/bronco/OrangeFox-R12.0-Beta-bronco.img
fastboot reboot recovery
```

The build wrapper syncs the pinned Qualcomm Boot Control HAL if the checkout
lacks it. On Bronco, this service updates the GPT and UFS slot settings used
by the bootloader during an OTA.

Decryption works first-pass (PIN/password/pattern, user 0) on Android 17
ROMs; Wi-Fi (QCA6490, factory MAC) works during installs. See
`docs/bronco-device-notes.md` for hardware facts and `TODO.md` for open work.
