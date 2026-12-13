# bronco device notes (Motorola ThinkPhone)
> Stable variant: hardware facts below apply unchanged. WLAN sections
> describe the original AERA/-new bring-up; stable has no WLAN backend.


Everything device-specific that was learned building OrangeFox R12.0 for this
phone, kept so it does not have to be rediscovered.

## Identity

| | |
|---|---|
| Marketing name | ThinkPhone by motorola (2023) |
| Codename | `bronco` |
| SoC | SM8475 (Snapdragon 8+ Gen 1), Qualcomm `taro` / waipio family, Adreno 730 |
| Panel | 1080x2400, backlight `/sys/class/backlight/panel0-backlight/brightness` |
| A/B | yes, **and** a dedicated `recovery` partition |
| Kernel | 4 KB pages, header v4 boot images |
| Upstream reference | `LineageOS/android_device_motorola_bronco` (+ `-sm8475-common`), `OrangeFox/device/sm84xx-common` |

## Recovery partition layout (the important quirk)

Motorola ships `recovery` as a **kernel-less ramdisk**:

```
unpack_bootimg stock-recovery.img
  kernel_size: 0
  ramdisk_size: 16748917
  header version: 4
```

The bootloader boots the recovery ramdisk with the **boot partition's kernel**
and the `vendor_boot` vendor ramdisk (which has all `.ko` modules). Therefore:

- `BOARD_EXCLUDE_KERNEL_FROM_RECOVERY_IMAGE := true` — build a kernel-less image.
- `OF_AB_DEVICE_WITH_RECOVERY_PARTITION := 1` — flash/handle `recovery` as its
  own partition instead of recovery-in-boot.
- The recovery tree ships **no kernel and no modules**; the platform supplies
  both.
- `BOARD_RECOVERY_MKBOOTIMG_ARGS += --header_version 4` is required: AOSP's
  `build-recoveryimage-target` ignores `BOARD_MKBOOTIMG_ARGS`.
- `PRODUCT_MAX_PAGE_SIZE_SUPPORTED := 4096`, otherwise the 16 KB ELF-alignment
  check rejects prebuilts such as `magiskboot`.

**Flash to the active slot's `recovery`, never `boot`:**

```sh
fastboot flash recovery_<slot> recovery.img
```

`fastboot boot recovery.img` cannot work — there is no kernel in the image.
Stock recovery reference: header v4, `kernel_size=0`, `ramdisk_size=16748917`,
AVB hash footer only (`Algorithm: NONE`), sha256
`0a3220da0a33b69b85897d859d33c2badcfd399547950092966beb9a5c15d63d`.
A copy of the A13 stock image is in `backup/stock-recovery_b.img`.

## Partition table (from BoardConfig / stock fstab)

- Logical (super group `mot_dp_group`, size 7329546240, super 7333740544):
  `system`, `system_ext`, `product`, `vendor`, `vendor_dlkm`.
  `system`/`system_ext`/`product`/`vendor`/`vendor_dlkm` can be ext4 or erofs;
  vendor and vendor_dlkm are erofs on stock.
- `boot` 100663296, `vendor_boot` 100663296, `recovery` 104857600,
  `dtbo` 25165824, block size 262144.
- `metadata` — ext4, `wrappedkey`, first-stage mount.
- `userdata` — f2fs, `fileencryption=ice,wrappedkey`,
  `keydirectory=/metadata/vold/metadata_encryption`, `quota`,
  `reservedsize=128M`, `checkpoint=fs` → Virtual A/B.
- `misc` — raw.
- No `/cache`; `/tmp` is ramdisk and is lost on reboot.

TWRP flags (`twrp/recovery/root/system/etc/twrp.flags`) additionally expose
`boot`/`recovery`/`vendor_boot`/`dtbo`/`vbmeta`/`vbmeta_system` (slotselect,
flashable), `firmware` (modem vfat, ro), `persist`, `modem`, `dsp`, EFS
(`modemst1/2`, `fsc`, `fsg`), `/storage` (data/media bind), and `usb_otg`.

## Decryption / TEE chain (this is the hard part)

Verified working chain in recovery:

```
qseecomd
  -> spss remoteproc (SPU)  -> spdaemon (sets spcom pil_called)
  -> sec_nvm (SPU cryptoapp server connects)
  -> keymint (AIDL, runs as system)
  -> keystore2
  -> gatekeeper (HIDL 1.0 passthrough) + gatekeeperd + SPU HAL 1.1/2.0
  -> /data mounts (FBE metadata/DE), no-lock CE decryption works
```

Facts that cost the most time:

- **qseecomd must be the phone's own A16 blob.** The A15 blob from the public
  dump exits 255 against the A16 kernel. It also needs its `dlopen`ed libs
  (`librpmb`, `libssd`, `libspl`, `libdrmtime`, `libops`, `libGPreqcancel*`,
  `libqisl`), which a `readelf NEEDED` closure misses.
- **The SPU must be booted and `pil_called` signalled.** Recovery leaves
  `188101c.remoteproc-spss` detached. `spss-start.sh` writes `start` to the
  remoteproc; `spdaemon` then signals `pil_called`; `sec_nvm` makes the SPU-side
  `cryptoapp` server connect. Without all three, keymint reports
  `SPU is not available`, gatekeeper `verify_legacy` returns `-45`, and
  keystore2 reports `KEY_USER_NOT_AUTHENTICATED`.
- **Do not just `stop/start keymint`** after booting the SPU: keystore2 caches
  its binder and dies with `DEAD_OBJECT`. Reboot (or restart keystore2 too).
- **`/dev/spss_utils` is only needed by some vendor services**; the path that
  worked is remoteproc + spdaemon + sec_nvm.
- **Device node ownership must match stock** (`twrp/recovery/root/vendor/etc/ueventd.rc`):
  - `/dev/qseecom`, `/dev/smcinvoke` → `system drmrpc 0660`
  - `/dev/spcom`, `/dev/sp_kernel`, `/dev/sp_ssr`, `/dev/spss_utils`,
    `/dev/ufs-bsg0`, `/dev/dma_heap/qcom,qseecom{,-ta}`, `/dev/0:0:0:49476`
    → `system system 0660`
- **keymint runs as `system`** once the above rules exist. Running it as root
  was only a workaround for `crw------- root` nodes.
- **KeyMint must load the system `libbinder`, not `/vendor/lib64/libbinder.so`.**
  The vendor VNDK copy defaults `ProcessState` to `/dev/vndbinder`, so
  `AServiceManager_addService()` registers with vndservicemanager. KeyMint's
  service names are only in `service_contexts` (not `vndservice_contexts`), so
  registration fails with `Failed CHECK in addService` and keystore2 waits
  forever on `/dev/binder`. `init.recovery.qcom.rc` puts
  `/system/lib64:/system/lib` before the vendor paths for `keymint-qti`. This
  was the build #12 regression; build #13 fixes it and mounts `/data` on the
  first pass.
- **VINTF manifests are needed in both `/system/etc/vintf/manifest.xml` and
  `/vendor/etc/vintf/manifest.xml`.** Recovery merges `/system/etc/vintf/manifest/*`
  and treats it as a *device* manifest; hwservicemanager validates HIDL
  registration against a single `manifest.xml`. Delete the stock
  `android.system.keystore2-service.xml` fragment — it is `type="framework"`
  and nulls the whole manifest.
- **Mirror vendor libs into `/system/lib64`** in `BOARD_RECOVERY_IMAGE_PREPARE`:
  recovery's default dlopen namespace does not search `/vendor/lib64` for
  `android.hardware.gatekeeper@1.0-impl-qti.so`.
- **`libsqlite.so` must be added** to `RECOVERY_LIBRARY_SOURCE_FILES`, keystore2
  links it and TWRP's prebuilt lib list omits it.
- **`task_profiles.json` must be copied** from `$(TARGET_OUT_ETC)`, otherwise
  logd SIGABRTs and every libbase log reason disappears.
- **Keymint needs the `*_platform.so` SONAME aliases** (frozen AIDL libs are
  shipped as `-V1-ndk.so`): keymint, secureclock, sharedsecret.
- **`android.hardware.gatekeeper@1.0-impl-qti.so` needs legacy hw_get_module
  aliases**: `gatekeeper.default.so`, `gatekeeper.qcom.so`,
  `gatekeeper.taro.so`.
- **Run SELinux permissive early**: `on early-init: write /sys/fs/selinux/enforce 0`.
  The recovery policy does not grant the keystore2/keymint service and
  keystore2_key connections, and dropping `avc denied` noise is worth it.

### PIN (CE user 0) decryption: superseded

**This section used to say PIN decryption was impossible. It is not.** The
working setup is written up in [decryption-recipe.md](decryption-recipe.md) and
is what the tree now ships: PIN/CE unlock works from build #25 on, verified on
a cold boot.

The earlier diagnosis here was wrong on one point. The vendor's HIDL gatekeeper
is not the blocker; what made every PIN get `ERROR_RETRY_TIMEOUT (-2)`, right or
wrong, was `/dev/qsee_ipc_irq_spss` being left `0600 root:root` by recovery's
ueventd. `qseecomd` runs as `system`, could not open it, the SPL/SPU IPC never
came up, and the gatekeeper TA answered `-2` to everything. Give it
`system:drmrpc 0660` before `qseecomd` starts, keep SELinux permissive, and get
the whole SPSS up before a credential is checked — then the TA compares the
proof and answers `-30` for a wrong PIN and `0` plus a token for a right one.

What still holds from below: metadata (DE) decryption on this stock build needs
the A16 keystore2 upgrade-NONCE patch, and the KeyMint `libbinder` ordering in
`init.recovery.qcom.rc`. Pattern and password unlock are untested (same code
path as the PIN). Secondary users and work profiles are untested.

<details><summary>The superseded analysis, kept for its evidence</summary>

bronco's vendor ships **only HIDL gatekeeper** (`android.hardware.gatekeeper@1.0-service-qti`);
there is no AIDL gatekeeper HAL on the phone either. Verified: not a lockout, not a proof-format bug
(a raw-credential fallback patch was tried and rejected identically), not a
truncated PIN, not Weaver (this device uses `secdis`).

**With no screen lock, `/data` decrypts fully.** On this stock build
(`motorola/bronco_g:16/W1TBS36H.1-63-2-9`) metadata (DE) decryption needs the
A16 keystore2 upgrade-NONCE patch: without it,
`upgrade_keyblob_if_required_with(key_id=None)` returns `INVALID_ARGUMENT` and
`/data` never mounts (OrangeFox session 18, reproduced by AERA). With that patch
and the KeyMint `libbinder` fix from build #13, DE decryption and the no-lock CE
path work on the first pass.

</details>

Rom-side caveat (A17 ROM builds): metadata keyblob is Keymaster-4 format and
on newer vold/keystore2 the TA refuses the upgrade
(`KEY_REQUIRES_UPGRADE` → `INVALID_ARGUMENT`), so DE decryption can fail even
before the PIN. This is a ROM/vold mismatch, not a device-tree bug.

## USB

bronco has a **configfs-only** USB controller (`a600000.dwc3`) and exposes only
`ffs.adb`/`ffs.fastboot`. There is no legacy `android0` gadget. Recovery needs:

```
setprop sys.usb.configfs 1
setprop sys.usb.controller ${ro.boot.usbcontroller}
```

- MTP **works over FunctionFS** (build #46+). The kernel has no configfs MTP
  function (`CONFIG_USB_CONFIGFS_F_MTP` is off) and creates no `/dev/mtp_usb`,
  but TWRP's MTP stack can drive MTP entirely over FunctionFS: it opens
  `/dev/usb-ffs/mtp/ep0`, writes the descriptors itself and publishes
  `sys.usb.ffs.mtp.ready`. `init.recovery.qcom.rc` therefore creates
  `ffs.mtp` (functionfs refuses to mount an instance whose configfs function is
  missing), mounts it at `/dev/usb-ffs/mtp`, and binds the gadget as
  `f1=ffs.adb, f2=ffs.mtp` only once both `sys.usb.ffs.ready` and
  `sys.usb.ffs.mtp.ready` are 1. `mtp-fallback.sh` restores plain adb if MTP
  never becomes ready, so a failed MTP start can never leave the phone with no
  USB at all. `mass_storage,adb` is still collapsed to adb (no such function).
- Sideload works because it sets `sys.usb.config=sideload` itself.
- `adb push/pull` works out of the box (files land `root:media_rw 0666`).

## Battery

`/sys/class/power_supply/battery` is registered by the Qualcomm charger stack
(`qti_glink_charger` + `battery_charger` over glink), which runs on the **ADSP**.
Without the ADSP only `mmi_battery` exists (`capacity 100 / Unknown`), so the UI
shows a fake 100% (health HAL) or -1% (legacy reader). `spss-start.sh` mounts the
modem partition at `/firmware` (ueventd looks for `/firmware/image/adsp.mdt`)
and also at `/vendor/firmware_mnt`, then boots `3000000.remoteproc-adsp` and
`188101c.remoteproc-spss`. Do **not** set `TW_CUSTOM_BATTERY_PATH`.

## Flashlight

Rear flash is on **channel 1** (`pm8350c_flash1` / `pm8350c_torch1` /
`pm8350c_switch1`). `leds-qti-flash` only lets `qti_flash_switch_enable()` act
on a channel after a torch write marks it configured, so write **torch first,
switch second**:

```
OF_FL_PATH1 := /sys/class/leds/led:torch_1
OF_FL_PATH2 := /sys/class/leds/led:switch_1
```

A sysfs readback of `torch_N/brightness` is NOT proof the LED is driven (the
core writes back the requested value; only a driver-rewritten value, e.g.
500 → 250 mA clamp, proves the call got through).

## Haptics

The vibrator is the PM8350B `qcom-hv-haptics` driver, not the old
`CONFIG_LEDS_QPNP_VIBRATOR_LDO` sysfs interface. It registers
`qcom-hv-haptics` on `/dev/input/event3` and advertises `FF_CONSTANT`/`FF_GAIN`.
There is **no** `/sys/class/timed_output/vibrator` or
`/sys/class/leds/vibrator`, so the legacy TWRP write path always failed with
`Cannot find file /sys/class/timed_output/vibrator/enable`.

OrangeFox/TWRP's stock `vibrate()` tries timed_output, `/sys/class/leds/vibrator`,
and an AIDL vibrator service -- none of which exists for this FF device out of
the box, so haptics are **not yet wired up** in this tree. Options when adding
them: a small AIDL vibrator HAL in the device tree (the mondrian pattern) that
pulses `FF_CONSTANT` on this event device, or a fallback in
`minuitwrp/events.cpp`. The standalone FF effect above still works from an adb
shell for verification (prefer `FF_CONSTANT`: some HV haptics revisions reject
the translated `FF_RUMBLE` waveform at upload time).
exercises the same ioctl path as the backend.

## Build knobs that were real failures

- `BOARD_RECOVERY_MKBOOTIMG_ARGS += --header_version 4` (see above).
- `PRODUCT_MAX_PAGE_SIZE_SUPPORTED := 4096`.
- The OrangeFox overlay convention is `twrp/recovery/root` plus
  `TARGET_RECOVERY_DEVICE_DIRS += $(DEVICE_PATH)/twrp`; a bare
  `recovery/root` overlay is silently not copied.
- Do **not** enable OrangeFox's `OF_ADVANCED_SECURITY`: it stops `adbd` and
  forces MTP off at boot, so USB only appears after toggling it in the UI.
  This tree deliberately leaves it unset (Beta-style USB behaviour).
- `out/target/product/bronco/recovery/root` is not cleaned by incremental
  builds; files removed from the overlay stay in the ramdisk until that
  directory is deleted.

## Reproducing the vendor blob set

- `scripts/pull-vendor-tee.sh` — pulls the phone's own A16 vendor TEE stack
  (`/vendor/bin`, `/vendor/lib64`, init/vintf/selinux) over adb root.
- `scripts/fetch-decryption-blobs.sh` — rebuilds the A15 public-dump closure
  (history only; the A16 blobs are required).
- The resulting blobs live in `twrp/recovery/root/vendor/lib64` and
  `twrp/recovery/root/system/bin`.

## OrangeFox tree notes (this tree)

Built from `fox_16.0` with `lunch twrp_bronco-bp2a-eng` and
`mka adbd recoveryimage`, following the in-manifest reference trees
(`device/xiaomi/mondrian` + `device/xiaomi/sm84xx-common`):

- Ramdisk overlay at `twrp/recovery/root`, registered with
  `TARGET_RECOVERY_DEVICE_DIRS += $(DEVICE_PATH)/twrp` in `device.mk`
  (the OrangeFox convention; a plain `recovery/root` overlay is not picked
  up by the OF build).
- `vendorsetup.sh` exports `FOX_AB_DEVICE`, `FOX_VIRTUAL_AB_DEVICE`,
  `FOX_VANILLA_BUILD` and `OF_ENABLE_WLAN` for the `bronco` lunch target.
  `OF_ENABLE_WLAN` must be exported, not only set in BoardConfig, so
  Soong's libguitwrp picks up `-DOF_ENABLE_WLAN`.
- `OF_AB_DEVICE_WITH_RECOVERY_PARTITION := 1` (A/B + dedicated recovery).
- `OF_SETTINGS_ROOT_DIRECTORY := /data/recovery` with
  `OF_ALLOW_EARLY_SETTINGS_LOAD := 1`, so settings load from DE storage
  before CE unlock instead of being overwritten by session defaults.
- `OF_USE_LEGACY_BATTERY_SERVICES := 1` (numeric; orangefox.mk tests `1`).
- Format Data uses `TARGET_RECOVERY_TWRP_LIB` (`recovery/partition.cpp`):
  `PreWipeEncryption()` records a pending format and restarts recovery;
  the format itself happens in `format-pending.sh take` before the crypto
  chain maps userdata on the next boot.
- No `qcom_decrypt`/`qcom_decrypt_fbe` packages: the rc in this tree brings
  the proven keystore2/KeyMint chain up itself, and a second crypto driver
  racing it is a needless failure mode.
- No Adreno GPU closure: OrangeFox renders with minui on DRM. The vendor
  gralloc/EGL libraries were only for the AERA LVGL renderer and are not
  shipped (they also fail to resolve against the ramdisk libc++).
