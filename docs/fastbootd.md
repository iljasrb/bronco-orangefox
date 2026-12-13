# fastbootd on bronco (OrangeFox recovery)

> Ported from the AERA device tree: hardware bring-up facts below apply
> unchanged; AERA-UI operational details (the `aera` CLI, plugin store,
> live-transition markers) do not -- OrangeFox equivalents are noted
> where they differ.

Status: **working** on build #40 (2026-10-28). `fastboot devices` reports the
device as `fastbootd`, `getvar is-userspace` is `yes`, physical and logical
partition metadata is served, and a 96 MB physical partition survives a
fetch → flash → fetch round-trip byte-identically.

## Two ways in

| Entry | How | Behaviour |
| --- | --- | --- |
| Live (UI) | `Reboot → Fastbootd`, or `adb shell aera transition fastboot` | 220 ms fade, then `fastbootd` starts on the same boot. `/data` stays decrypted; leaving returns to the same recovery session with users and storage intact. The CLI form needs the UI session (AERA RPC FIFOs exist once the UI is up); at the decrypt page only the UI entry is available. |
| Cold | `adb reboot fastboot`, `fastboot reboot-fastboot`, or the UI fallback | Normal `boot-fastboot` BCB. A fresh recovery process starts, unlocks super and starts `fastbootd`. |

The live path runs `RecoveryEnterFastbootd()`: it detaches USB, unmaps the
super/logical devices (`PartitionManager.Unmap_Super_Devices(true)`), sets
`sys.usb.config.aera_fastbootd=1` plus `sys.usb.config=fastboot`, and lets
init.rc start the `fastbootd` service. `fastbootd` re-maps logical partitions
on demand through liblp, so nothing in super needs to stay mapped.

Leaving with the UI calls `RecoveryLeaveFastbootd()`, which re-creates the
super devices and replays `post.decrypt.modules`; returning from a cold session
(`fastboot reboot recovery`) behaves like any other recovery boot and asks for
the PIN once.

The live hand-off needs `/vendor` unmounted. On boots where recovery itself (or
`ssgtzd`/`qseecomd`/the SPU and gatekeeper HALs) already mapped vendor
libraries, the unmap cannot succeed. In that case the engine logs
`live fastbootd failed; rebooting to cold fastbootd` and writes
`sys.powerctl=reboot,fastboot`, so init writes the `boot-fastboot` BCB and the
phone lands in cold fastbootd a few seconds later. It deliberately does not
unwind the LVGL/EGL context first: that teardown aborted after a failed hand-off
and restarted recovery instead of switching modes (build #40 behaviour, fixed in
#41 and verified: `aera.crash_counter` stays 0).

## What was broken

1. **No boot control HAL** — `fastbootd` needs
   `android.hardware.boot.IBootControl`. The vendor image only ships the QTI
   AIDL HAL, which recovery does not start, and the AOSP HIDL fallback needs
   `bootctrl.*.so` that this vendor image does not have. `device.mk` now adds
   `android.hardware.boot-service.default_recovery` (AOSP AIDL HAL over
   `/misc`); the module's own VINTF fragment
   (`/system/etc/vintf/manifest/android.hardware.boot-service.default.xml`)
   declares it, and the device tree overrides its rc with
   `seclabel u:r:recovery:s0` because the module's `hal_bootctl_default` domain
   does not exist in the recovery sepolicy.
2. **Blocking HAL lookups** — `FastbootDevice`'s constructor called
   `AServiceManager_waitForService()` for health and `getService()` for the
   HIDL fastboot HAL. Neither exists in recovery, so the daemon hung before
   opening FunctionFS: the device vanished from the host with no USB device at
   all. Fixed by `patches/fastbootd-hal-nonblocking.patch`
   (`checkService()` / `tryGetService()`).
3. **Live hand-off while super is mapped** — OrangeFox's
   `process_fastbootd_mode()` unmaps super, which fails while the dm-backed
   `/vendor`/`/vendor_dlkm` are mounted and pinned by vendor services.
   `patches/recovery-release-vendor-mounts.patch` runs
   `release-mounts.sh` (lazy detach) before the unmap.

## Verified (AERA build #40; re-verify on OrangeFox)

```
$ fastboot devices
ZY22JQ7XL7   fastbootd
$ fastboot getvar is-userspace      -> yes
$ fastboot getvar current-slot      -> b
$ fastboot getvar partition-size:boot_b  -> 0x6000000
$ fastboot getvar is-logical:system_b    -> yes
$ fastboot getvar all               -> 415 lines, 99 partition-size entries

$ fastboot fetch vendor_boot_a /tmp/vb_a.img      # 96 MB, 2.7 s
$ fastboot flash vendor_boot_a /tmp/vb_a.img      # OKAY
$ fastboot fetch vendor_boot_a /tmp/vb_a_after.img
md5 1b577af231220049f8615aacefd05aa1  (identical before/after)
```

The fetch above used `vendor_boot_a` (the inactive slot) deliberately: flashing
a partition back with its own content proves the write path without changing
anything. `fetch` on the device is restricted to `vendor_boot*`, so a *logical*
partition could not be read back for the same round-trip. `is-logical:system_b`
and `partition-size:system_b` succeed, which means liblp mapped the dm device;
a logical write was not exercised because no ROM image was available.

Also verified: entry from the UI and from `adb reboot fastboot`, returning to
recovery with `/data/user/0` mounted and the user list populated, and
`fastboot reboot-fastboot` (live → cold) followed by `fastboot reboot recovery`.

## Limits

- **`userdata` cannot be opened** while `/data` is decrypted, in both entry
  modes: recovery maps the raw partition through dm-crypt for metadata
  encryption, so `getvar partition-size:userdata` and `fastboot -w` fail with
  `Could not open partition`. Use the recovery UI to wipe/format `/data`.
- No health HAL in the ramdisk, so `getvar battery-voltage`/`battery-soc` fail.
  Watch the battery in the UI before a long flash.
- Fastboot-over-Wi-Fi exists in the AERA UI (`tcp` selector) but was not
  re-tested in this build; USB fastbootd is the verified transport.

## Debug

```sh
adb shell aera transition fastboot      # live entry
cat /tmp/recovery.log | grep -i fastboot
adb logcat -b all -v time | grep -i -E "fastboot|BootControl"
```

`AERA live fastbootd: service active; UI display context preserved.` in
`/tmp/recovery.log` marks a successful live entry; `live fastbootd failed;
rebooting to cold fastbootd` marks the fallback.

One test wedged fastbootd after `fastboot getvar all | head -20`: the host
closed the pipe while the daemon was still writing INFO responses, and it never
answered again until reboot. A full `getvar all` (415 lines) is fine — redirect
it to a file instead of truncating it.
