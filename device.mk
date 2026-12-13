#
# Copyright (C) 2024 The Android Open Source Project
#
# SPDX-License-Identifier: Apache-2.0
#

LOCAL_PATH := device/motorola/bronco

# Ramdisk overlay lives under twrp/recovery/root (OrangeFox convention).
TARGET_RECOVERY_DEVICE_DIRS += $(LOCAL_PATH)/twrp

PRODUCT_USE_DYNAMIC_PARTITIONS := true
PRODUCT_VIRTUAL_AB_OTA := true

# fastbootd
# The AOSP AIDL boot-control HAL reads /misc through libboot_control and lives
# entirely on /system, so fastbootd does not need the vendor boot HAL (or a
# mounted /vendor) to resolve the current slot.
PRODUCT_PACKAGES += \
    android.hardware.boot-service.default_recovery \
    android.hardware.fastboot@1.1-impl-mock \
    fastbootd

# FUSE passthrough
PRODUCT_PROPERTY_OVERRIDES += \
    persist.sys.fuse.passthrough.enable=true

# Device partition hooks (recovery/partition.cpp, format-data deferral)
PRODUCT_SOONG_NAMESPACES += $(LOCAL_PATH)
