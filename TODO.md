# TODO

Open work in priority order. Items are verified on device by attaching the
phone (`adb` in Android or recovery) and running `scripts/dev/capture-state.sh`.

## Bring-up verification (release blockers)

- [ ] First `fox_16.0` build completes; crypto closure audit in `build.sh` passes
- [ ] Boot to UI at 1080x2400, touch works (if touch modules stay unloaded,
      revisit `TW_LOAD_VENDOR_MODULES` with `touchscreen_mmi`/`goodix_brl_mmi`)
- [ ] Metadata (DE) decryption on first pass, no recovery restart loop
- [ ] CE unlock: PIN, password, pattern (user 0) on Infinity/HalcyonOS A17
- [ ] Repeat decrypt after in-recovery restart (known AERA limitation; fix or document)
- [ ] Wi-Fi: scan/connect, factory MAC (`wifimacaddr=`), zip install while connected
- [ ] MTP over FunctionFS + adb at boot (no `OF_ADVANCED_SECURITY`)
- [ ] fastbootd: live entry from UI, cold entry, `getvar`, logical flash/fetch
- [ ] Format Data via pending-format restart; settings/backup writes survive reboot (checkpoint remount)
- [ ] ADB sideload of a ROM OTA; active slot switches after install
- [ ] Battery percentage is real (ADSP via `spss-start.sh`, legacy services)

## Haptics (FF-only vibrator)

State: not working. PM8350B `qcom-hv-haptics` exposes `FF_CONSTANT` on
`/dev/input/event3`; there is no timed_output/leds vibrator node and no
vibrator HAL in recovery. OrangeFox `vibrate()` (minuitwrp/events.cpp)
tries timed_output, leds/vibrator, then an AIDL vibrator service.

Plan: small AIDL vibrator HAL in this tree (mondrian pattern:
`device/xiaomi/mondrian/haptics/`) that opens the FF event device lazily
and pulses `FF_CONSTANT`, registered as `android.hardware.vibrator.IVibrator/default`
with `TW_SUPPORT_INPUT_AIDL_HAPTICS`. Fallback if the HAL proves too much:
an FF branch in `vibrate()` as a clean patch. Verify button/keyboard
haptics in the UI and that a missing device degrades silently.

## WLAN backend alignment with fox_16.0-new

Resolved at the manifest level: this tree builds against
`fox_16.0_experimental` (bootable/recovery, vendor/recovery and system/core
from `fox_16.0-new`), whose Rust `fox_wifi` backend sets
`sys.fox.wlan.up=1` and waits for `init.svc.wpa_supplicant`. The init rc
now implements that trigger via `wlan-start.sh` and the
`/vendor/bin/recovery/wpa_supplicant` service. Still to verify on device:
scan/connect from the UI, factory MAC, hotspot (`OF_WLAN_AP`), and that a
WLAN toggle cycle (backend `ctl.stop` + re-enable) restarts cleanly.

## TWRP alongside (phase 2)

Separate pristine TWRP sync (not this fox_16.0 checkout), vanilla UI, same
hardware feature set, equal release quality. The device tree should be
structured so the ramdisk overlay and patches can be shared or ported
without the FOX layer. Scheduled after OrangeFox passes the matrix above.

## Known limitations to re-check here

- Qualcomm Boot Control HAL ported from stable (GPT/UFS slot switching);
  on-device ROM OTA slot-switch test on this variant is still pending
- fastbootd `fetch` only allows `vendor_boot{,_a,_b}` (upstream AOSP hardcoded
  whitelist in `system/core/fastboot/device/commands.cpp`
  `kAllowedPartitions`): host-side `fastboot fetch boot_a|vbmeta_a|...` fails
  even though the bootloader is unlocked and recovery adb is root. Patch our
  fastbootd build to allow fetching regular partitions (boot/dtbo/vbmeta/
  vendor_boot and slot suffixes at minimum) and verify from host
- `fastboot -w` and `getvar partition-size:userdata` while userdata is mapped
- Sideload restart drops Wi-Fi (wlan-bootstrap re-runs via crypto-start)
- Metadata decrypt wedge after aborted experiments (recoverable via Android boot)
- Secondary users / work profiles, logical-partition write in fastbootd
