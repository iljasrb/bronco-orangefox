# TODO

Open work in priority order. Items are verified on device by attaching the
phone (`adb` in Android or recovery) and running `scripts/dev/capture-state.sh`.

## Bring-up verification (release blockers)

- [x] First `fox_16.0` build completes; crypto closure audit in `build.sh` passes
- [x] Boot to UI at 1080x2400, touch works (no explicit module list needed)
- [x] Metadata (DE) decryption on first pass, no recovery restart loop
- [x] CE unlock: PIN (user 0) on Infinity/HalcyonOS A17 - password/pattern same code path, still to spot-check
- [x] Repeat decrypt after in-recovery restart - verified on stable (decrypts again, checkpoint marker survives)
- [x] MTP over FunctionFS + adb at boot (no `OF_ADVANCED_SECURITY`)
- [x] fastbootd: live entry from UI, cold entry, `getvar`, fetch vendor_boot (flash untested)
- [x] Format Data in-session (AOSP discard + fresh metadata; no restart) - verified on device; Android recreates fs/keys on boot. Pending-restart path remains as fallback in format-pending.sh
- [x] Full Infinity OTA over Infinity via OrangeFox. Slot A booted and merged all five snapshots.
- [x] Halcyon-to-Infinity full OTA via OrangeFox with the Qualcomm Boot Control HAL. The bootloader selected A and Infinity completed the snapshot merge. See [the OTA investigation](docs/ota-flash-failure-writeout.md).
- [x] Clean stable source build (`fox_16.0`) includes the Qualcomm Boot Control HAL (`vendor.boot-qti` running, generic HAL absent); image flashed to both recovery slots and used for the Halcyon and Infinity OTA tests above.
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

- Fresh-/metadata flash falls back to destructive direct writes: on a just-formatted
  /metadata (`/metadata/ota` absent, normally created by Android init), the snapshot
  manager lock fails (`Open failed: /metadata/ota`), `PrepareSnapshotPartitionsForUpdate`
  fails and update_engine overwrites the target slot directly — destroying the other
  slot's extents ("Slot B may be unbootable until update finishes!"). Verified on
  device 2026-12-14 (Halcyon B destroyed by Infinity direct write; Halcyon reflash
  restored boot). Initialize `/metadata/ota` (0750 root:system, matching Android init)
  on mounted metadata before snapshot setup. Require an explicit choice before
  a full OTA falls back to reusing the source slot's extents.
- fastbootd `fetch` only allows `vendor_boot{,_a,_b}` (upstream AOSP hardcoded
  whitelist in `system/core/fastboot/device/commands.cpp`
  `kAllowedPartitions`): host-side `fastboot fetch boot_a|vbmeta_a|...` fails
  even though the bootloader is unlocked and recovery adb is root. Patch our
  fastbootd build to allow fetching regular partitions (boot/dtbo/vbmeta/
  vendor_boot and slot suffixes at minimum) and verify from host
- `fastboot -w` and `getvar partition-size:userdata` while userdata is mapped
- Sideload restart behaviour (re-test on stable)
- Metadata decrypt wedge after aborted experiments (recoverable via Android boot)
- Secondary users / work profiles, logical-partition write in fastbootd
