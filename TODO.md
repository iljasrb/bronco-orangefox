# TODO

Open work in priority order. Items are verified on device by attaching the
phone (`adb` in Android or recovery) and running `scripts/dev/capture-state.sh`.

## Bring-up verification (release blockers)

- [ ] First `fox_16.0` build completes; crypto closure audit in `build.sh` passes
- [ ] Boot to UI at 1080x2400, touch works (if touch modules stay unloaded,
      revisit `TW_LOAD_VENDOR_MODULES` with `touchscreen_mmi`/`goodix_brl_mmi`)
- [x] Metadata (DE) decryption on first pass, no recovery restart loop
- [x] CE unlock: PIN (user 0) on Infinity/HalcyonOS A17 - password/pattern same code path, still to spot-check
- [x] Repeat decrypt after in-recovery restart - verified on stable (decrypts again, checkpoint marker survives)
- [ ] MTP over FunctionFS + adb at boot (no `OF_ADVANCED_SECURITY`)
- [x] fastbootd: live entry from UI, cold entry, `getvar`, fetch vendor_boot (flash untested)
- [ ] Format Data via pending-format restart (DESTRUCTIVE - not yet executed on user data); checkpoint persistence verified via marker round-trip
- [x] ADB sideload smoke package (update-binary ran to completion); real ROM OTA + slot switch untested
- [x] Battery percentage is real (ADSP via `spss-start.sh`, legacy services)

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

## WLAN

Intentionally absent in stable: OrangeFox stable (`fox_16.0`) has no WLAN
backend/UI at all. Use the sibling `bronco-orangefox-new-recovery`
(`fox_16.0-new`) build for Wi-Fi. Porting TWRP's `wlan.cpp` backend into
stable is possible future work, not planned for the first stable release.

## TWRP alongside (phase 2)

Separate pristine TWRP sync (not this fox_16.0 checkout), vanilla UI, same
hardware feature set, equal release quality. The device tree should be
structured so the ramdisk overlay and patches can be shared or ported
without the FOX layer. Scheduled after OrangeFox passes the matrix above.

## Known limitations to re-check here

- `fastboot -w` and `getvar partition-size:userdata` while userdata is mapped
- Sideload restart behaviour (re-test on stable)
- Metadata decrypt wedge after aborted experiments (recoverable via Android boot)
- Secondary users / work profiles, logical-partition write in fastbootd
