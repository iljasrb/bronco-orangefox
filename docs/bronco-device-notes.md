# bronco device notes

Motorola ThinkPhone (bronco, SM8475). New variant: hardware facts apply
unchanged; WLAN is covered in [wifi-support.md](wifi-support.md).

## Identity

- Codename `bronco`; SoC SM8475 (Snapdragon 8+ Gen 1, `taro`), Adreno 730
- Panel 1080x2400; backlight `/sys/class/backlight/panel0-backlight/brightness`
- A/B slots plus a dedicated `recovery` partition; 4 KB pages, header v4

## Recovery image

Motorola ships `recovery` as a kernel-less ramdisk. The bootloader pairs it
with the active slot's `boot` kernel and the `vendor_boot` vendor ramdisk
(modules). Therefore:

- `BOARD_EXCLUDE_KERNEL_FROM_RECOVERY_IMAGE := true`
- `BOARD_RECOVERY_MKBOOTIMG_ARGS += --header_version 4` (the recovery image
  target ignores `BOARD_MKBOOTIMG_ARGS`)
- `PRODUCT_MAX_PAGE_SIZE_SUPPORTED := 4096`
- `OF_AB_DEVICE_WITH_RECOVERY_PARTITION := 1`
- Flash `recovery_<slot>`, never `boot`. `fastboot boot` cannot work (no kernel).

## Partitions

- Super (group `mot_dp_group`): `system`, `system_ext`, `product`, `vendor`,
  `vendor_dlkm` (ext4 or erofs; vendor* are erofs on stock)
- `boot`/`vendor_boot` 100663296, `recovery` 104857600, `dtbo` 25165824
- `metadata`: ext4, wrappedkey, first-stage mount
- `userdata`: f2fs, FBE with keydirectory under `/metadata/vold`, quota,
  reserved 128M, checkpoint=fs (Virtual A/B)
- No `/cache`; `/tmp` is ramdisk

## Boot control

The bootloader selects slots from GPT attributes and the UFS boot LUN
(Qualcomm scheme). The generic AOSP HAL only updates `/misc`, so slot
switches through it never reach the bootloader and the old slot boots and
discards the pending update as a rollback. Ship
`android.hardware.boot-service.qti.recovery` as the only Boot Control HAL:
the installer, the UI, and fastbootd all see the bootloader's slot.

## Decryption

Full recipe: [decryption-recipe.md](decryption-recipe.md). Essentials:

- qseecomd must be the phone's own A16 blob, with its `dlopen`ed libraries
  (`librpmb`, `libssd`, `libspl`, `libops`, `libqisl`, …)
- Boot the SPU: fix `/dev/qsee_ipc_irq_spss` to `system drmrpc 0660`, run
  `spdaemon` + `sec_nvm` from `spss-start.sh`
- KeyMint uses system libbinder (not the vendor VNDK copy) and runs as
  `system`; mirror vendor libs into `/system/lib64` and add the
  `*_platform.so` SONAME aliases in `BoardConfig`
- SELinux permissive in recovery (`on early-init` in `init.recovery.qcom.rc`)

## USB

Configfs-only controller (`a600000.dwc3`), only `ffs.adb`/`ffs.fastboot`
functions. Recovery sets `sys.usb.configfs=1` and the controller property.
MTP works over FunctionFS (`ffs.mtp` + `ffs.adb`, gated on both ready
properties, with an adb fallback); sideload sets its own config.

## Hardware

- Battery: the charger stack runs on the ADSP. `spss-start.sh` mounts the
  modem partition as firmware and boots the ADSP remoteproc; without it the
  capacity reading is fake. Do not set `TW_CUSTOM_BATTERY_PATH`.
- Flashlight: rear LED channel 1. Write torch before switch
  (`OF_FL_PATH1`/`OF_FL_PATH2` in `BoardConfig.mk`).
- Haptics: PM8350B FF device on `/dev/input/event3`; no legacy timed_output
  node, and no vibrator HAL is wired up yet (see TODO).

## Build notes

- Overlay convention: `twrp/recovery/root` with
  `TARGET_RECOVERY_DEVICE_DIRS += $(DEVICE_PATH)/twrp`; a plain
  `recovery/root` overlay is silently skipped
- Do not enable `OF_ADVANCED_SECURITY` (kills adb/MTP at boot)
- The recovery staging root is not cleaned incrementally; delete it when
  overlay files are removed
- Vendor blobs: `scripts/dev/pull-vendor-tee.sh` pulls the phone's A16 TEE
  stack; `scripts/dev/fetch-decryption-blobs.sh` is the older A15 closure
  (history only)
