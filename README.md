# bronco — OrangeFox R12.0 (stable)

OrangeFox recovery for the Motorola ThinkPhone (`bronco`, sm8475/taro) on the
stable `fox_16.0` manifest (classic OrangeFox UI). Ramdisk-only image
(header v4, no kernel — bootloader pairs it with the active slot's boot
kernel and vendor_boot modules, like stock recovery).

The `new` branch is the same device tree on the experimental
`fox_16.0-new` manifest (Slint UI, WLAN/dashboard). This branch
intentionally has no WLAN: stable OrangeFox has no WLAN backend.

```
BoardConfig.mk   partitions, decryption, OF/TW flags
device.mk        dynamic partitions, fastbootd, ion/dmabufheap
twrp_bronco.mk   product makefile (lunch twrp_bronco-bp2a-eng)
twrp/            ramdisk overlay: init crypto chain, WLAN-less bring-up, blobs
recovery/        partition lib (deferred Format Data across recovery restart)
patches/         one patch per repo, applied by build.sh after every sync
build.sh         installs the tree into a synced checkout, applies patches, builds
docs/            device notes, decryption recipe, fastbootd notes
```

```bash
repo init --depth=1 -u https://gitlab.com/OrangeFox/Manifest.git -b fox_16.0
repo sync -c -j12 --no-clone-bundle --no-tags
FOX_DIR=~/fox_16.0 ./build.sh
fastboot flash recovery_a out/target/product/bronco/OrangeFox-R12.0-Beta-bronco.img
fastboot flash recovery_b out/target/product/bronco/OrangeFox-R12.0-Beta-bronco.img
fastboot reboot recovery
```

The build wrapper syncs the pinned Qualcomm Boot Control HAL if the checkout
lacks it. On Bronco, this service updates the GPT and UFS slot settings used
by the bootloader during an OTA.

See `docs/bronco-device-notes.md` for the hardware facts (decryption chain,
panel, flashlight channel, battery) and `TODO.md` for open work.
