#
# Copyright (C) 2024 The Android Open Source Project
#
# SPDX-License-Identifier: Apache-2.0
#

DEVICE_PATH := device/motorola/bronco

# Ramdisk overlay lives under twrp/recovery/root (OrangeFox convention).
# Must use $(DEVICE_PATH) (persistent := here): $(LOCAL_PATH) in device.mk
# is empty by the time a deferred += expansion is evaluated.
TARGET_RECOVERY_DEVICE_DIRS += $(DEVICE_PATH)/twrp

ALLOW_MISSING_DEPENDENCIES := true

# Platform / SoC (SM8475, waipio family)
TARGET_BOARD_PLATFORM := taro
TARGET_BOARD_PLATFORM_GPU := qcom-adreno730
QCOM_BOARD_PLATFORMS += taro

# Architecture
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-2a-dotprod
TARGET_ARCH_SUFFIX := _64
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_ABI2 :=
TARGET_CPU_VARIANT := generic
TARGET_CPU_VARIANT_RUNTIME := kryo385

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv8-2a
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := generic
TARGET_2ND_CPU_VARIANT_RUNTIME := kryo385

TARGET_USES_UEFI := true
ENABLE_CPUSETS := true
ENABLE_SCHEDBOOST := true

# Bootloader
BOARD_VENDOR := motorola
TARGET_BOOTLOADER_BOARD_NAME := bronco
TARGET_NO_BOOTLOADER := true
TARGET_NO_RADIOIMAGE := true
TARGET_OTA_ASSERT_DEVICE := bronco

# Kernel
# Motorola ships the recovery partition as a ramdisk with no kernel of its own;
# the bootloader pairs it with the boot partition's kernel and the vendor_boot
# vendor ramdisk (which carries the kernel modules). See README.md.
BOARD_BOOT_HEADER_VERSION := 4
BOARD_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOT_HEADER_VERSION)
# build-recoveryimage-target does NOT read BOARD_MKBOOTIMG_ARGS; without this
# the image comes out header v0 and the bootloader rejects it.
BOARD_RECOVERY_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOT_HEADER_VERSION)
BOARD_HEADER_SIZE := 1584
BOARD_KERNEL_BASE := 0x00000000
BOARD_KERNEL_PAGESIZE := 4096
BOARD_KERNEL_IMAGE_NAME := kernel
BOARD_RAMDISK_USE_LZ4 := true
BOARD_USES_GENERIC_KERNEL_IMAGE := true
TARGET_KERNEL_ARCH := arm64
BOARD_EXCLUDE_KERNEL_FROM_RECOVERY_IMAGE := true

BOARD_BOOTCONFIG += \
    androidboot.hardware=qcom \
    androidboot.memcg=1 \
    androidboot.usbcontroller=a600000.dwc3

# Partitions
AB_OTA_UPDATER := true
AB_OTA_PARTITIONS += \
    boot \
    dtbo \
    product \
    recovery \
    system \
    system_ext \
    vbmeta \
    vbmeta_system \
    vendor \
    vendor_dlkm \
    vendor_boot

BOARD_BOOTIMAGE_PARTITION_SIZE := 100663296
BOARD_DTBOIMG_PARTITION_SIZE := 25165824
BOARD_RECOVERYIMAGE_PARTITION_SIZE := 104857600
BOARD_VENDOR_BOOTIMAGE_PARTITION_SIZE := 100663296
BOARD_FLASH_BLOCK_SIZE := 262144

BOARD_SUPER_PARTITION_SIZE := 7333740544
BOARD_SUPER_PARTITION_GROUPS := mot_dp_group
BOARD_MOT_DP_GROUP_SIZE := 7329546240
BOARD_MOT_DP_GROUP_PARTITION_LIST := product system system_ext vendor vendor_dlkm

# Filesystems
TARGET_USERIMAGES_USE_EXT4 := true
TARGET_USERIMAGES_USE_F2FS := true
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_USERDATAIMAGE_FILE_SYSTEM_TYPE := f2fs
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_USES_VENDOR_DLKMIMAGE := true
BOARD_VENDOR_DLKMIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_VENDOR := vendor
TARGET_COPY_OUT_VENDOR_DLKM := vendor_dlkm
BOARD_USES_METADATA_PARTITION := true
TARGET_USES_MKE2FS := true

# Recovery
TARGET_RECOVERY_FSTAB := $(DEVICE_PATH)/recovery.fstab
TARGET_RECOVERY_QCOM_RTC_FIX := true
TARGET_RECOVERY_PIXEL_FORMAT := RGBX_8888
BOARD_HAS_NO_SELECT_BUTTON := true
RECOVERY_SDCARD_ON_DATA := true

# Format Data: userdata is held by the metadata dm-default-key mapping, so
# mkfs.f2fs cannot take it in a decrypted session. Format is deferred to the
# next recovery boot (twrp/recovery/partition.cpp PreWipeEncryption marks it,
# crypto-start.sh applies it before the crypto chain maps userdata).
# The device partition lib implements that mark-and-restart.
TARGET_RECOVERY_TWRP_LIB := libbronco_recovery_partition

# Decryption (FBE). The recovery runs the vendor's Android 16/17 TEE stack:
# qseecomd + AIDL keymint + HIDL gatekeeper + keystore2 + spdaemon/sec_nvm/SPU
# (see twrp/recovery/root/init.recovery.qcom.rc).
BOARD_USES_QCOM_FBE_DECRYPTION := true
TW_INCLUDE_CRYPTO := true
TW_INCLUDE_CRYPTO_FBE := true
TW_INCLUDE_FBE_METADATA_DECRYPT := true

# The Motorola keymint service links the *_platform.so SONAMEs. OrangeFox
# ships the frozen AIDL libs as -V1-ndk.so, so provide the platform aliases.
TARGET_RECOVERY_DEVICE_MODULES += android.hardware.security.keymint-V1-ndk
# keystore2 (which recovery's FBE decryption talks to) links libsqlite, but
# the prebuilt recovery lib list omits it.
RECOVERY_LIBRARY_SOURCE_FILES += $(TARGET_OUT_SHARED_LIBRARIES)/libsqlite.so
RECOVERY_LIBRARY_SOURCE_FILES += \
    $(TARGET_OUT_SHARED_LIBRARIES)/android.hardware.security.keymint-V1-ndk.so
# Gatekeeper/keymint resolve some of their dependencies from the vendor tree,
# so the ramdisk keeps a copy of /vendor/lib64 under /system/lib64 (searched
# first). Graphics/Adreno libraries are not shipped: OrangeFox renders with
# minui on DRM, and the vendor gralloc closure is built against a newer
# libc++ than the ramdisk's, which breaks resolution if copied over it.
BOARD_RECOVERY_IMAGE_PREPARE += \
    rm -f $(TARGET_RECOVERY_ROOT_OUT)/system/etc/vintf/manifest/android.system.keystore2-service.xml; \
    cp -a -n $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib64/*.so $(TARGET_RECOVERY_ROOT_OUT)/system/lib64/ 2>/dev/null || true; \
    cp -f $(TARGET_OUT_ETC)/task_profiles.json $(TARGET_RECOVERY_ROOT_OUT)/system/etc/task_profiles.json; \
    ln -sf android.hardware.gatekeeper@1.0-impl-qti.so $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib64/hw/gatekeeper.default.so; \
    ln -sf android.hardware.gatekeeper@1.0-impl-qti.so $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib64/hw/gatekeeper.qcom.so; \
    ln -sf android.hardware.gatekeeper@1.0-impl-qti.so $(TARGET_RECOVERY_ROOT_OUT)/vendor/lib64/hw/gatekeeper.taro.so; \
    mkdir -p $(TARGET_RECOVERY_ROOT_OUT)/system/lib64; \
    ln -sf android.hardware.security.keymint-V1-ndk.so $(TARGET_RECOVERY_ROOT_OUT)/system/lib64/android.hardware.security.keymint-V1-ndk_platform.so; \
    ln -sf android.hardware.security.secureclock-V1-ndk.so $(TARGET_RECOVERY_ROOT_OUT)/system/lib64/android.hardware.security.secureclock-V1-ndk_platform.so; \
    ln -sf android.hardware.security.sharedsecret-V1-ndk.so $(TARGET_RECOVERY_ROOT_OUT)/system/lib64/android.hardware.security.sharedsecret-V1-ndk_platform.so

# Verified boot (unlocked bootloader; testkey is fine)
BOARD_AVB_ENABLE := true
BOARD_AVB_RECOVERY_KEY_PATH := external/avb/test/data/testkey_rsa4096.pem
BOARD_AVB_RECOVERY_ALGORITHM := SHA256_RSA4096
BOARD_AVB_RECOVERY_ROLLBACK_INDEX := 1
BOARD_AVB_RECOVERY_ROLLBACK_INDEX_LOCATION := 1

# Android crypto / AVB hacks
# These are recovery-image placeholders, not the installed ROM's values.
# prepdecrypt.sh loads the real OS/security patch levels from /system and
# /vendor before keymint starts (see init.recovery.qcom.rc), because KeyMint
# uses the vendor patch level when it upgrades the metadata keyblob.
PLATFORM_SECURITY_PATCH := 2099-12-31
VENDOR_SECURITY_PATCH := 2099-12-31
PLATFORM_VERSION := 16.1.0

# TWRP / OrangeFox UI
TW_THEME := portrait_hdpi
# GUI frame pacing: without this, the classic gui polls at TW_FRAMERATE
# default 30 (objects.hpp) and animations feel laggy on the 144Hz panel.
TW_FRAMERATE := 120
TW_DEVICE_VERSION := ThinkPhone
TW_SCREEN_BLANK_ON_BOOT := true
TW_INPUT_BLACKLIST := "hbtp_vm"
TW_USE_TOOLBOX := true
TW_EXCLUDE_APEX := true
TW_NO_LEGACY_PROPS := true
TW_NO_BIND_SYSTEM := true
TWRP_INCLUDE_LOGCAT := true
TARGET_USES_LOGD := true
TW_EXTRA_LANGUAGES := true

# Early settings caches must live on a filesystem readable before CE unlock.
# /data/recovery is DE storage, available as soon as metadata decryption
# mounts /data. Keep the misc/tool home on the normal sdcard path.
OF_SETTINGS_ROOT_DIRECTORY := /data/recovery
OF_MISCELLANEOUS_ROOT_DIRECTORY := /sdcard
OF_ALLOW_EARLY_SETTINGS_LOAD := 1

# bronco is A/B and also has a dedicated recovery partition.
OF_AB_DEVICE_WITH_RECOVERY_PARTITION := 1
OF_DEFAULT_KEYMASTER_VERSION := 4.1

# UI geometry (1080x2400). OF_SCREEN_H/OF_CLOCK_POS are live in stable
# (classic gui) and dead in fox_16.0-new (Slint); OF_SCREEN_H defaults to
# 1920 when unset, so it must be set here.
OF_MAINTAINER := @iljasrb
OF_SCREEN_H := 2400
OF_CLOCK_POS := 1
OF_STATUS_H := 96
OF_STATUS_INDENT_LEFT := 48
OF_STATUS_INDENT_RIGHT := 48
OF_QUICK_BACKUP_LIST := /data;/boot;/dtbo;/vbmeta;/vbmeta_system;/vendor_boot;

# Brightness (panel0-backlight)
TW_MAX_BRIGHTNESS := 4095
TW_DEFAULT_BRIGHTNESS := 2048
TW_BRIGHTNESS_PATH := "/sys/class/backlight/panel0-backlight/brightness"

# bronco has a configfs-only USB controller and no legacy android0 gadget, so
# TWRP's MTP cannot use /dev/mtp_usb (absent). init.recovery.qcom.rc drives
# MTP over FunctionFS instead. The real battery node is registered by the
# ADSP charger stack; spss-start.sh boots the ADSP so it appears.
# Recovery has no health HAL on bronco; the HIDL lookup blocks for a second
# per call inside the UI thread. Use the sysfs battery path instead.
OF_USE_LEGACY_BATTERY_SERVICES := 1
TW_USE_LEGACY_BATTERY_SERVICES := true

# Flashlight: two nodes, ORDER MATTERS -- torch first, switch second.
# leds-qti-flash only lets qti_flash_switch_enable() act on a channel after a
# torch write marks it configured. bronco's DT wires the rear flash to
# channel 1 (pm8350c_flash1/torch1/switch1).
OF_FL_PATH1 := /sys/class/leds/led:torch_1
OF_FL_PATH2 := /sys/class/leds/led:switch_1

# No WLAN in stable: OrangeFox stable has no WLAN backend/UI at all
# (fox_16.0-new only). The -new variant (bronco-orangefox-new-recovery)
# is the WLAN-equipped build; this tree intentionally omits it.

# OrangeFox features
OF_ENABLE_ALL_PARTITION_TOOLS := 1
OF_WIPE_METADATA_AFTER_DATAFORMAT := 1
TW_INCLUDE_RESETPROP := true
TW_INCLUDE_REPACKTOOLS := true

# Allow backing up Internal Storage onto itself (patches/
# recovery-allow-internal-backup.patch). The destination Fox tree is excluded
# from the archive so the backup cannot archive itself, size estimates are
# refreshed before the free-space check, and a warning is shown on screen and
# in the log. Without the flag RunBackup aborts such backups (DJ9 check).
FOX_ALLOW_INTERNAL_BACKUP := true
