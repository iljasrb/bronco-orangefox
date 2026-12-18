# Patches

Applied by `build.sh` to the `fox_16.0` (stable) checkout. The stable tree
shares this patch set with the -new variant; recovery patches were derived
against stable `bootable/recovery` (classic gui) sources.

| Patch | Repo | Why |
|---|---|---|
| `bootctrl-recovery-bionic-headers.patch` | hardware/qcom-caf/bootctrl | Use Bionic's UFS BSG headers when building the ramdisk without a kernel checkout |
| `keystore2-strip-nonce-from-upgrade.patch` | system/security/keystore2 | A16 keystore2 passes the operation NONCE to `upgradeKey()`; the vendor TA rejects it (`INVALID_ARGUMENT`) and A17 `/data` never mounts |
| `libhidl-recovery-passthrough-no-vintf-enforce.patch` | system/libhidl | Recovery resolves HIDL to passthrough; `ENFORCE_VINTF_MANIFEST` rejects the gatekeeper registration |
| `fastbootd-hal-nonblocking.patch` | system/core | fastbootd blocked on absent health/fastboot HALs before USB bring-up; device vanished from the host |
| `recovery-stop-charger.patch` | bootable/recovery | charger polls a health HAL recovery doesn't have (1 s block per try) |
| `recovery-brightness-log-throttle.patch` | bootable/recovery | `Set_Brightness` logged every fade frame |
| `recovery-sideload-stage-package.patch` | bootable/recovery | FUSE sideload has no random access; stage the package in tmpfs first |
| `recovery-release-vendor-mounts.patch` | bootable/recovery | Vendor services pin `/vendor`; lazily release it before installs and before the live fastbootd unmap |
| `twinstall-switch-slot-after-ota.patch` | bootable/recovery | Switch the active slot after a successful A/B zip install (update_engine does this itself, the zip path didn't); allow the forward merge on a later wipe and mirror the running recovery image into the installed slot |
| `recovery-merge-pending-update-before-wipe.patch` | bootable/recovery | A wipe in the session that installed the update must merge it into the installed slot first instead of destroying the CoW images under the new boot images |
| `recovery-snapshot-hal-layout.patch` | bootable/recovery | Recovery must see the same `LIBSNAPSHOT_USE_HAL` `DeviceInfo` layout as the libsnapshot modules it links |
| `recovery-wipe-clear-stale-action2.patch` | bootable/recovery | Clear a leftover `tw_has_action2` (from twrp CLI commands) so Format Data reaches the completion page instead of a stale page |
| `recovery-userdata-checkpoint.patch` | bootable/recovery | `make_f2fs` leaves userdata checkpoint-disabled; recovery writes were rolled back. Remount `/data` with `checkpoint=enable` once per process |
| `recovery-allow-internal-backup.patch` | bootable/recovery | Behind board flag `FOX_ALLOW_INTERNAL_BACKUP`: allow Internal Storage backups onto itself — exclude the destination Fox tree from the archive (no self-archiving), refresh size estimates before the free-space check, warn on screen and in the log |

## AERA patches deliberately not ported

- `aeraui-*` (decrypt touch gate, GPU readback scanout, power transition,
  preferences persistence, touch wake, update catalog URL, Wi-Fi toggle
  click, fastbootd live entry): AERA LVGL UI only; OrangeFox has its own
  UI paths for all of these. Revisit only if on-device testing shows the
  OF equivalent is broken (e.g. touch not waking a blanked screen).
- `recovery-format-data-unmount.patch`: superseded by the device-native
  pending-format mechanism (`recovery/partition.cpp` +
  `twrp/recovery/root/system/bin/format-pending.sh`).
- `recovery-wlan-factory-mac.patch` / `recovery-wlan-native-connectivity-test.patch`:
  those patched AERA-base `wlan.cpp`; fox_16.0's WLAN backend differs.
  Factory-MAC staging already happens in `wlan-start.sh`. Re-check the OF
  connectivity test on device (see TODO.md).
- `recovery-build-vars-redact.patch`: patched AERA's build script; the OF
  equivalent path leak, if any, is handled when artifacts are published.
