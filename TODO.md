# TODO

Open work in priority order. Verify on device with the phone attached
(`adb` in Android or recovery, `scripts/dev/capture-state.sh`).

## Open

- [ ] First `fox_16.0-new` build completes; crypto closure audit passes
- [ ] Boot to UI, touch works
- [ ] Metadata (DE) decryption on first pass, no recovery restart loop
- [ ] CE unlock (PIN/password/pattern, user 0) on Android 17 ROMs
- [ ] Repeat decrypt after in-recovery restart
- [ ] Wi-Fi: scan/connect, factory MAC, zip install while connected;
      a WLAN toggle cycle restarts cleanly
- [ ] fastbootd: live and cold entry, `getvar`, logical flash/fetch
- [ ] Format Data via pending-format restart; settings persist across reboot
- [ ] ADB sideload of a ROM OTA; active slot switches after install
      (Qualcomm Boot Control HAL is ported from stable; on-device test
      on this variant is still pending)
- [ ] Real battery percentage
- [ ] Haptics: PM8350B FF vibrator (`qcom-hv-haptics`, `/dev/input/event3`)
      is not wired up; needs a small AIDL vibrator HAL or a `vibrate()`
      fallback, degrading silently when absent

## Known limitations

- fastbootd `fetch` allows only `vendor_boot*` (upstream allowlist in
  `system/core/fastboot/device/commands.cpp`)
- `fastboot -w` and `getvar partition-size:userdata` fail while mapped
- Sideload restart drops Wi-Fi until the next bootstrap
- Metadata decrypt can wedge after aborted experiments (recoverable by
  booting Android)
- Secondary users / work profiles untested

## Later

- TWRP alongside: separate pristine sync, shared ramdisk overlay and patches
