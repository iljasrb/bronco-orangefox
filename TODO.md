# TODO

Open work in priority order. Verify on device with the phone attached
(`adb` in Android or recovery, `scripts/dev/capture-state.sh`).

## Verified

- [x] Build completes; crypto library closure passes the `build.sh` audit
- [x] Boots to UI (1080x2400), touch works
- [x] Metadata (DE) decryption on first pass, including after restart
- [x] CE unlock with PIN (user 0) on Android 17 ROMs; password/pattern use
      the same code path and still want a spot-check
- [x] MTP over FunctionFS and adb at boot
- [x] fastbootd: live and cold entry, `getvar`, `fetch vendor_boot`
- [x] Format Data in-session (AOSP discard + fresh metadata)
- [x] Full OTA installs and slot switching with the Qualcomm Boot
      Control HAL (`vendor.boot-qti`): the bootloader selects the new slot
      and the snapshot merge completes
- [x] Real battery percentage (ADSP via `spss-start.sh`)

## Open

- [ ] Haptics: PM8350B FF vibrator (`qcom-hv-haptics`, `/dev/input/event3`)
      is not wired up; needs a small AIDL vibrator HAL or a `vibrate()`
      fallback, degrading silently when absent
- [ ] Fresh-metadata OTA: create `/metadata/ota` (0750 root:system) on
      mounted metadata before snapshot setup, and require a choice before
      a full OTA falls back to direct writes over the source slot
- [x] Wipe after a ROM install: `Format_Data` merges the pending update
      into the installed slot before touching /data (the recovery session
      still runs from the old slot). Verified on device both directions
      (Halcyon -> B, VoltageOS -> A) plus InfinityX with a recovery reboot
      before the wipe; install also mirrors the recovery image into the
      installed slot and Format Data lands on the completion page
- [ ] fastbootd `fetch`: allow regular partitions beyond `vendor_boot*`
      (upstream whitelist in `system/core/fastboot/device/commands.cpp`)
- [ ] `fastboot -w` and `getvar partition-size:userdata` while mapped
- [ ] Sideload restart behaviour on stable
- [ ] Metadata decrypt wedge after aborted experiments (recoverable by
      booting Android)
- [ ] Secondary users / work profiles; logical-partition writes in fastbootd

## Later

- WLAN: intentionally absent in stable (no backend in `fox_16.0`); use the
  `-new` tree for Wi-Fi
