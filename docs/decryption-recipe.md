# Decryption recipe

PIN/CE unlock for user 0 on bronco. Verified on cold boot: the PIN unlocks
CE and `/data/user/0` mounts. Target: FBE `wrappedkey_v0`, SPU-backed
gatekeeper, Android 17 ROMs.

## Requirements

1. **`/dev/qsee_ipc_irq_spss` must be `0660 system:drmrpc`, fixed before
   `qseecomd` starts.** Root-only `0600` breaks SPL→SPU IPC and every
   credential check returns `-2`, right or wrong:
   ```sh
   chown system drmrpc /dev/qsee_ipc_irq_spss
   chmod 0660 /dev/qsee_ipc_irq_spss
   ```
2. SELinux permissive from early-init:
   `on early-init: write /sys/fs/selinux/enforce 0`.
3. Device nodes: `/dev/qseecom`, `/dev/smcinvoke` → `system drmrpc 0660`;
   `/dev/spcom`, `/dev/sp_kernel`, `/dev/sp_ssr`, `/dev/spss_utils`,
   `/dev/ufs-bsg0` → `system system 0660`. Recovery ueventd does not apply
   the vendor rules — set them explicitly and keep the full rule set; do
   not prune it.
4. VINTF manifest declares AIDL `keystore2`, `keymint`, `sharedsecret`,
   `secureclock` and HIDL `gatekeeper@1.0`. Never declare HIDL keymaster:
   keystore2 then waits forever on the legacy wrapper.
   Declarations must be in `/system/etc/vintf/manifest.xml` (recovery merges
   fragments as a device manifest); delete the stock keystore2 fragment.
5. KeyMint loads `/system/lib64` libbinder first (vendor VNDK binder
   registers on `/dev/vndbinder`, where keystore2 never looks).
   Gatekeeper HAL runs as root. `ssgtzd` is opportunistic only — TWRP mounts
   `/vendor` after its decrypt, so gating on it deadlocks.
6. Ship a `keystore2.rc` override starting keystore2 on
   `vendor.sys.listeners.registered=true`, not `late-init`.
7. `prepdecrypt.sh` copies the ROM's real security-patch levels before
   KeyMint starts; placeholder levels make the keyblob upgrade fail.
8. `spss-start.sh`: fix the SPSS node, mount persist read-write at
   `/mnt/vendor/persist`, start `spdaemon` + `sec_nvm` (spdaemon attaches
   the SPSS — do not write `start` yourself), start the ADSP from sysfs,
   wait for `SW_INIT_DONE`, then set `bronco.spss.ready=1`.
9. `crypto-start.sh`: retry path (restart keymint/keystore2, then recovery),
   create `/data/misc/gatekeeper`, and start WLAN only after `/data` mounts.
   Before flashing, release `/vendor` with `setprop bronco.release.mounts 1`
   (`release-mounts.sh`); persist stays mounted and is bind-exposed at
   `/persist` so `sec_nvm` keeps its transaction state.

## Startup order

```
early-init   SELinux permissive
fs           persist rw · SPSS node fix · qseecomd · spss-start → bronco.spss.ready
             prepdecrypt → crypto.ready → keymint → listeners.registered
             → keystore2 + gatekeeper HAL
TWRP         metadata key via keystore2/keymint → /data
PIN          gatekeeperd → gatekeeper HAL → TA → auth token → /data/user/0
```

## Failure decoder

| TA status | Meaning | Likely cause |
|---|---|---|
| `-45` | SPU not reachable | SPSS never started |
| `-2` | `ERROR_RETRY_TIMEOUT` | SPL/SPU IPC broken (SPSS node permissions) |
| `-30` | `KM_ERROR_VERIFICATION_FAILED` | Proof compared and wrong — healthy for a wrong PIN |
| `0` + 69-byte token | Verified | CE unlock proceeds |

## Files

- `twrp/recovery/root/init.recovery.qcom.rc` — services and triggers
- `twrp/recovery/root/system/bin/{spss-start,prepdecrypt,crypto-start,ssgtzd-start}.sh`
- `twrp/recovery/root/system/bin/{qseecomd,spdaemon,sec_nvm,gatekeeperd,`
  `android.hardware.gatekeeper@1.0-service-qti,`
  `android.hardware.security.keymint-service-qti,vendor.qti.spu@2.0-service}`
  — ramdisk copies of the vendor daemons
- `twrp/recovery/root/system/etc/vintf/manifest.xml`
- `twrp/recovery/root/system/etc/init/keystore2.rc`

## Verify

```sh
getprop bronco.spss.ready        # 1
getprop init.svc.keymint-qti     # running
getprop init.svc.keystore2       # running
getprop init.svc.gatekeeper-hal  # running
grep -E ' /data/user' /proc/mounts   # after entering the PIN
```
