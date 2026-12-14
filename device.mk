#
# Copyright (C) 2024 The Android Open Source Project
#
# SPDX-License-Identifier: Apache-2.0
#

LOCAL_PATH := device/motorola/bronco

# TARGET_RECOVERY_DEVICE_DIRS is set in BoardConfig.mk via $(DEVICE_PATH);
# using $(LOCAL_PATH) here expands to "/twrp" (deferred += after
# inherit-product restores LOCAL_PATH).

PRODUCT_USE_DYNAMIC_PARTITIONS := true
PRODUCT_VIRTUAL_AB_OTA := true

# The bootloader uses Qualcomm's GPT and UFS slot attributes. Keep its AIDL
# HAL in the recovery ramdisk so OTA installation and fastbootd see the same
# active slot, including with /vendor detached.
PRODUCT_PACKAGES += \
    android.hardware.boot-service.qti.recovery \
    android.hardware.fastboot@1.1-impl-mock \
    fastbootd

# libQSEEComAPI/spcom/keymaster utils allocate shared memory via ion/dmabufheap.
TARGET_RECOVERY_DEVICE_MODULES += \
    libion \
    libdmabufheap

RECOVERY_LIBRARY_SOURCE_FILES += \
    $(TARGET_OUT_SHARED_LIBRARIES)/libion.so \
    $(TARGET_OUT_SHARED_LIBRARIES)/libdmabufheap.so

# FUSE passthrough
PRODUCT_PROPERTY_OVERRIDES += \
    persist.sys.fuse.passthrough.enable=true

# Device partition hooks (recovery/partition.cpp, format-data deferral).
# Immediate expansion for the same deferred-+= reason as above.
PRODUCT_SOONG_NAMESPACES := $(strip $(PRODUCT_SOONG_NAMESPACES) $(LOCAL_PATH) hardware/qcom-caf/bootctrl)
