# fastbootd

Userspace fastboot in recovery. Verified: live and cold entry, `getvar`,
`current-slot`, `fetch vendor_boot`.

## Entry

| Entry | How |
|---|---|
| Live | Reboot → Fastboot in the UI (same boot; `/vendor` is lazily released first) |
| Cold | `adb reboot fastboot` or `fastboot reboot-fastboot` |

Logical partitions are re-mapped on demand through liblp.

## Limits

- `userdata` cannot be opened while `/data` is decrypted (dm-crypt mapped):
  `getvar partition-size:userdata` and `fastboot -w` fail. Wipe/format from
  the recovery UI instead.
- No health HAL in the ramdisk: battery `getvar`s fail. Check charge in the UI.
- `fetch` allows only `vendor_boot*` (upstream allowlist).
- Slot queries go through the Qualcomm Boot Control HAL, the same service
  the installer uses, so the reported slot matches the bootloader's GPT/UFS
  slot attributes.

## Debug

```sh
adb reboot fastboot
fastboot getvar is-userspace   # yes
fastboot getvar current-slot
grep -i fastboot /tmp/recovery.log
```
