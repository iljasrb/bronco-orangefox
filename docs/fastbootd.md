# fastbootd on bronco (OrangeFox recovery)

> Ported from the AERA device tree: hardware bring-up facts below apply
> unchanged; AERA-UI operational details (the `aera` CLI, plugin store,
> live-transition markers) do not -- OrangeFox equivalents are noted
> where they differ.

Status: hardware facts below are from the AERA tree (verified there);
OrangeFox entry points differ and are being re-verified on the first
`fox_16.0-new` build. `fastboot devices` should report the device as
`fastbootd`, `getvar is-userspace` as `yes`.

## Two ways in

| Entry | How | Behaviour |
| --- | --- | --- |
| Live (UI) | OrangeFox `Reboot → Fastboot` (fastbootd) | `process_fastbootd_mode()` in twrp.cpp stops USB, lazily releases `/vendor`+`/vendor_dlkm` mounts (release-mounts patch), unmaps super, and starts the fastbootd surface on the same boot. |
| Cold | `adb reboot fastboot`, `fastboot reboot-fastboot` | Normal `boot-fastboot` BCB. A fresh recovery process starts, unlocks super and starts `fastbootd`. |

`fastbootd` re-maps logical partitions on demand through liblp, so nothing
in super needs to stay mapped. Leaving via `fastboot reboot recovery`
behaves like any other recovery boot and asks for the PIN once.

Vendor services pin `/vendor`/`/vendor_dlkm` for the whole boot, so the
live hand-off first runs `release-mounts.sh` (lazy detach; running
services keep their library mappings) — see
`patches/recovery-release-vendor-mounts.patch`. Blocked HAL lookups in
fastbootd itself are fixed by `patches/fastbootd-hal-nonblocking.patch`.

- **`userdata` cannot be opened** while `/data` is decrypted, in both entry
  modes: recovery maps the raw partition through dm-crypt for metadata
  encryption, so `getvar partition-size:userdata` and `fastboot -w` fail with
  `Could not open partition`. Use the recovery UI to wipe/format `/data`.
- No health HAL in the ramdisk, so `getvar battery-voltage`/`battery-soc` fail.
  Watch the battery in the UI before a long flash.
- Fastboot-over-Wi-Fi is untested; USB fastbootd is the transport to verify.

## Debug

```sh
# live entry: Reboot -> Fastboot in the UI, or cold:
adb reboot fastboot
cat /tmp/recovery.log | grep -i fastboot
adb logcat -b all -v time | grep -i -E "fastboot|BootControl"
fastboot getvar is-userspace
fastboot getvar current-slot
```
