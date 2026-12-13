# Working PIN / CE decryption on bronco (OrangeFox recovery)

> Ported from the AERA device tree: hardware bring-up facts below apply
> unchanged; AERA-UI operational details (the `aera` CLI, plugin store,
> live-transition markers) do not -- OrangeFox equivalents are noted
> where they differ.

Everything needed to reproduce it, in the order it matters. Verified on a cold
boot: TWRP accepts the lock-screen PIN, unlocks CE, mounts `/data/user/0`.

Target: Motorola ThinkPhone ("bronco", SM8475), Android 17 ROM (infinity,
`motorola/bronco_g`), FBE with `wrappedkey_v0`, spblob **v3**, SPU-backed
gatekeeper (`vendor.gatekeeper.is_security_level_spu=1`).

---

## 0. TL;DR — everything that must be true

**1. The critical one — `/dev/qsee_ipc_irq_spss` must be `0660 system:drmrpc`.**
Recovery's ueventd does not apply the vendor node rules, so it defaults to
`0600 root:root`; `qseecomd` (uid `system`) cannot open it, the SPL/SPU IPC never
comes up, and the gatekeeper TA answers `ERROR_RETRY_TIMEOUT` (`-2`) to *every*
verify — correct PIN, wrong PIN, both handles, any boot mode, any service order.
Do it **before `qseecomd` starts** (top of `spss-start.sh`):

```sh
chown system drmrpc /dev/qsee_ipc_irq_spss
chmod 0660        /dev/qsee_ipc_irq_spss
```

**2.** `on early-init: write /sys/fs/selinux/enforce 0`.

**3.** Device nodes: `/dev/qseecom`, `/dev/smcinvoke` = `system drmrpc 0660`;
`/dev/spcom`, `/dev/spss_utils` = `system system 0660`; `/dev/ion` = `system
system 0664`. Do not rely on the vendor `ueventd.rc` — set them explicitly.

Keep the **whole** recovery `ueventd.rc` rule set as well. Packaging a trimmed
copy dropped block-device rules and KeyMint still started, but the TA then
rejected the wrapped metadata keyblob with `-8` (and `-33` after restarting
`qseecomd`) while the same keyblob decrypted fine on the known-good image. Cold
and warm boots decrypt consistently once the rule set matches the working tree;
do not prune it to "only the nodes that look relevant".

**4.** VINTF manifest declares AIDL `keystore2`, `keymint`, `sharedsecret`,
`secureclock` + HIDL `gatekeeper@1.0`. It must **not** declare HIDL keymaster.

**5.** Start in this order:
`qseecomd` → `spss-start.sh` (node fix → real persist rw → `spdaemon`+`sec_nvm`
→ spdaemon attaches the SPSS → ADSP via sysfs → wait `SW_INIT_DONE` →
`bronco.spss.ready`) → `spu` HALs + `gatekeeperd` → `prepdecrypt` → `crypto.ready`
→ `keymint` (system libs first) → `listeners.registered` → `keystore2` +
`gatekeeper-hal` (as root).

**6.** Ship a `keystore2.rc` override that starts keystore2 on
`vendor.sys.listeners.registered=true`, not `late-init`.

**7.** `prepdecrypt.sh` copies the ROM's real security-patch level before KeyMint
starts; `crypto-start.sh` provides the retry path, creates
`/data/misc/gatekeeper`, and starts WLAN only after `/data` is mounted.

**8.** `ssgtzd` starts opportunistically once `/vendor` is mounted — never gate
the gatekeeper HAL on it (TWRP mounts `/vendor` after its startup decrypt, that
deadlocks the UI).

**9.** Verify with the decoder in §4: `-2` = IPC broken, `-30` = proof compared
and wrong, `0` + 69-byte token = success.

---

## 1. The chain being set up

```
PIN ── TWRP vold ── gatekeeperd (AIDL) ── vendor gatekeeper HAL (HIDL 1.0) ─┐
                                                                          ├─ QSEECom ─ TEE
metadata key ── keystore2 (AIDL) ── keymint (AIDL) ────────────────────────┘        │
                                                                                   │
                     TEE gatekeeper TA ── SPL ── /dev/qsee_ipc_irq_spss ── SPU (SPSS)
                                                                                   │
                                   spdaemon / sec_nvm / spu HALs ── spcom ──────────┘
```

Both the credential check and the metadata key unwrap go through QSEECom into
the TEE; the gatekeeper TA's credential check is SPU-backed, and the SPU needs
the SPL IPC to be alive.

---

## 2. Hard requirements checklist

### 2.1 Boot / ramdisk

* Recovery partition holds a **ramdisk only**; the bootloader supplies the
  kernel from the `boot` partition and the vendor ramdisk (modules) from
  `vendor_boot`. Do not try to put a kernel in `recovery`.
* The ramdisk must contain the crypto binaries it starts (see §5); `/vendor/bin`
  does **not** exist until TWRP mounts the real vendor partition.

### 2.2 SELinux

`on early-init: write /sys/fs/selinux/enforce 0`.

Reason: recovery's policy does not grant the `recovery` domain the
keystore2/keymint connections that `system` policy grants to keystore/vold;
keystore2 then falls back to the legacy HIDL keymaster wrapper, which cannot
unwrap a `wrappedkey_v0` metadata key (`KEY_REQUIRES_UPGRADE` →
`INVALID_ARGUMENT`) and `/data` never mounts.

### 2.3 Device nodes (the part that is easy to get wrong)

| node | owner / mode | why |
|---|---|---|
| `/dev/qseecom` | `system drmrpc 0660` | qseecomd ↔ TEE |
| `/dev/smcinvoke` | `system drmrpc 0660` | TEE invoke path |
| **`/dev/qsee_ipc_irq_spss`** | **`system drmrpc 0660`** | **SPL ↔ SPU IRQ; root-only breaks the gatekeeper TA** |
| `/dev/spcom` | `system system 0660` | spdaemon / sec_nvm ↔ SPU |
| `/dev/spss_utils` | `system system 0660` | SPSS bring-up |
| `/dev/ion` | `system system 0664` | shared buffers |

`/vendor/etc/ueventd.rc` lists all of these, but **recovery's ueventd does not
apply it**. Set the ones you need explicitly (the reference trees do the same
for `/dev/qseecom`). Symptom when the SPU node is wrong:

```
E SPL: Failed to open file [/dev/qsee_ipc_irq_spss], ret [-1]
```

### 2.4 VINTF manifest (`/system/etc/vintf/manifest.xml`)

Declare exactly:

```xml
<hal format="aidl"><name>android.system.keystore2</name>
    <fqname>IKeystoreService/default</fqname></hal>
<hal format="aidl"><name>android.hardware.security.keymint</name>
    <fqname>IKeyMintDevice/default</fqname>
    <fqname>IRemotelyProvisionedComponent/default</fqname></hal>
<hal format="aidl"><name>android.hardware.security.sharedsecret</name>
    <fqname>ISharedSecret/default</fqname></hal>
<hal format="aidl"><name>android.hardware.security.secureclock</name>
    <fqname>ISecureClock/default</fqname></hal>
<hal format="hidl"><name>android.hardware.gatekeeper</name>
    <transport>hwbinder</transport><fqname>@1.0::IGatekeeper/default</fqname></hal>
```

**Do not declare the HIDL keymaster HAL.** If it is declared, keystore2 chooses
the legacy HIDL keymaster backend and then waits forever for
`android.hardware.keymaster@4.0::IKeymasterDevice/default` inside TWRP's first
decrypt — the device sits on the splash logo with no UI.

### 2.5 Services and their triggers

| service | binary | user / group | started when |
|---|---|---|---|
| `qseecomd` | `/system/bin/qseecomd` | root, `drmrpc` | `on fs` |
| `spss-spu` (script) | `/system/bin/spss-start.sh` | root | `on fs` |
| `ssgtzd` | `/vendor/bin/ssgtzd` | `system system inet` | from `ssgtzd-start.sh` once `/vendor` is mounted |
| `crypto-prep` | `prepdecrypt.sh` | root | `on fs` |
| `crypto-bootstrap` | `crypto-start.sh` | root | `on fs` |
| `keymint-qti` | `/system/bin/android.hardware.security.keymint-service-qti` | `system system drmrpc` | `on property:crypto.ready=1` |
| `spdaemon` | `/system/bin/spdaemon` | `system system` | from `spss-start.sh` |
| `sec_nvm` | `/system/bin/sec_nvm` | `system system` | from `spss-start.sh` |
| `spu_service` / `spuservice` | `/system/bin/vendor.qti.spu@{1.1,2.0}-service` | `system system` | `on property:bronco.spss.ready=1` |
| `gatekeeperd` | `/system/bin/gatekeeperd /data/misc/gatekeeper` | `system system` | `on property:bronco.spss.ready=1` |
| `gatekeeper-hal` | `/system/bin/android.hardware.gatekeeper@1.0-service-qti` | **root**, `root drmrpc` | `on property:vendor.sys.listeners.registered=true` |
| `keystore2` | `/system/bin/keystore2 /tmp/misc/keystore` | root, `keystore readproc log` | `on property:vendor.sys.listeners.registered=true` (override of `keystore2.rc`) |

Notes:

* **keymint must run with `/system/lib64` first** in `LD_LIBRARY_PATH`; the
  vendor `libbinder.so` is a VNDK build that registers on `/dev/vndbinder`, and
  keystore2 then waits forever on `/dev/binder`.
* **gatekeeper HAL runs as root**; as uid 1000 it aborts in
  `QSEECom_start_app` in recovery.
* **`ssgtzd` must not gate the gatekeeper HAL** (see §6.4).
* `keystore2` must not start before KeyMint has registered (see §6.1).

### 2.6 SPU / SPSS bring-up (`spss-start.sh`)

1. Fix `/dev/qsee_ipc_irq_spss` (§0).
2. Mount the **real persist partition read-write** at `/mnt/vendor/persist`
   (sec_nvm updates NVM transaction counters); create `iar_db/` and `secnvm/`.
3. Mount the modem partition at `/firmware` (ADSP firmware) and
   `/vendor/firmware_mnt`.
4. `setprop persist.vendor.enable_spu true`.
5. Start `spdaemon` + `sec_nvm` and **let spdaemon attach the SPSS** — do not
   write `start` to the SPSS remoteproc yourself. Stock's signature:

   ```
   spdaemon: remoteproc0: attaching to 188101c.remoteproc-spss
   spdaemon: qcom_spss ...: PBL_DONE - 1st phase loading completed ok
   spdaemon: qcom_spss ...: SW_INIT_DONE - 2nd phase loading completed ok
   spdaemon: spcom: FW loading process is complete
   ```

   Only the ADSP is started from sysfs (`3000000.remoteproc-adsp`), because the
   charger stack lives there.
6. Wait for `SW_INIT_DONE`, then `setprop bronco.spss.ready 1`.

`spdaemon` will still print `Initial SP initialization failed. ret [-11|-12]` and
`going to sleep for a day` — **that is normal on this platform, Android does the
same**. It is not a failure indicator.

### 2.7 Patch levels before KeyMint (`prepdecrypt.sh`)

Mount the installed ROM's `vendor`/`system` images read-only, copy
`ro.vendor.build.security_patch`, `ro.build.version.release` and
`ro.build.version.security_patch` over the recovery placeholders, then
`setprop crypto.ready 1`. KeyMint uses the vendor patch level when it upgrades
the hardware-wrapped keyblob; with placeholder values the upgrade is rejected
and `/data` stays unmountable.

### 2.8 Retry path (`crypto-start.sh`)

Wait for TWRP's startup to finish, then:

* if `/data` is mounted → nothing to do;
* else stop keystore2/keymint, wait for `crypto.ready`, start keymint, wait for
  `vendor.sys.listeners.registered`, start keystore2, restart `recovery`.

Afterwards: `mkdir -p /data/misc/gatekeeper`, `chown system:system`, restart
`gatekeeperd` (it `chdir()`s there and exits if it is missing), and only then
start WLAN (`wlan-bootstrap`) — bringing the QCA6490 up before the metadata key
upgrade makes that upgrade fail.

---

## 3. Boot order (what actually happens)

```
early-init   SELinux permissive
fs           modem fw mount · persist rw · [node fix] · qseecomd · spss-start
             ├─ spdaemon + sec_nvm  → spdaemon attaches the SPSS
             ├─ ADSP start
             └─ wait SW_INIT_DONE → bronco.spss.ready=1
             prepdecrypt → crypto.ready=1 → keymint → listeners.registered
                                         → keystore2 + gatekeeper HAL
             crypto-start waits for TWRP, fixes /data/misc/gatekeeper
TWRP         first Decrypt_Data → metadata key (keystore2 → keymint) → /data
PIN          gatekeeperd → gatekeeper HAL → TA → auth token → keystore2
             → /data/user/0 mounted
```

---

## 4. Failure-mode decoder

| TA status | meaning | most likely cause |
|---|---|---|
| `-45` | SPU not reachable | SPSS never started / spdaemon+sec_nvm not running |
| **`-2`** | `ERROR_RETRY_TIMEOUT` | **SPU IPC broken: SPL did not start (`/dev/qsee_ipc_irq_spss`)** |
| `-30` | `KM_ERROR_VERIFICATION_FAILED` | TA compared the proof and it was wrong (wrong PIN, wrong handle, wrong scrypt params) — this is *healthy* behaviour |
| `0`, 69-byte token | verified | CE unlock proceeds |

`-30` is **not** `INVALID_NONCE` (that is `-52`); a wrong PIN must produce `-30`.

---

## 5. Files (device tree)

```
twrp/recovery/root/init.recovery.qcom.rc            # services + triggers (§2.5)
twrp/recovery/root/system/bin/spss-start.sh         # node fix, persist, SPSS (§0, §2.6)
twrp/recovery/root/system/bin/prepdecrypt.sh        # patch levels → crypto.ready (§2.7)
twrp/recovery/root/system/bin/crypto-start.sh       # retry path, gatekeeperd, WLAN (§2.8)
twrp/recovery/root/system/bin/ssgtzd-start.sh       # opportunistic ssgtzd
twrp/recovery/root/system/bin/{qseecomd,spdaemon,sec_nvm,
    android.hardware.gatekeeper@1.0-service-qti,
    android.hardware.security.keymint-service-qti,
    vendor.qti.hardware.qseecom@1.0-service,
    vendor.qti.spu@1.1-service, vendor.qti.spu@2.0-service,
    gatekeeperd}                               # ramdisk copies of the vendor daemons
twrp/recovery/root/system/etc/vintf/manifest.xml    # §2.4
twrp/recovery/root/system/etc/init/keystore2.rc     # keystore2 start trigger (§6.1)
twrp/recovery/root/etc/twrp.flags                   # flags used by the recovery build
```

---

## 6. The traps we hit, and how to recognise them

### 6.1 keystore2 / KeyMint race → splash-screen hang

`system/core/rootdir/etc/init/keystore2.rc` starts keystore2 at `late-init`; in
recovery KeyMint only starts on `crypto.ready`. If keystore2 wins, it cannot
find the AIDL KeyMint service, falls back to the HIDL keymaster wrapper and
waits forever for `android.hardware.keymaster@4.0::IKeymasterDevice/default`
*inside TWRP's first `Decrypt_Data()`* — logo forever, `/data` never mounts.

Fix: ship `twrp/recovery/root/system/etc/init/keystore2.rc` that starts keystore2 on
`property:vendor.sys.listeners.registered=true`.

### 6.2 HIDL keymaster declared in the recovery manifest

Same hang as 6.1, even with AIDL KeyMint present. Keep it out of the manifest.

### 6.3 Services pointing at `/vendor/bin`

In recovery `/vendor` contains only `etc/`, `lib64/`, `firmware_mnt/` until TWRP
mounts the real vendor partition. A service whose binary is
`/vendor/bin/hw/...` silently never starts. Ship the binary in the ramdisk
(`/system/bin`) or start it conditionally.

### 6.4 Gating the gatekeeper HAL on anything that needs `/vendor`

TWRP mounts `/vendor` **after** its startup decrypt. Gating the gatekeeper HAL
on `ssgtzd` (which lives in `/vendor/bin`) deadlocks: TWRP waits for the HAL,
the HAL waits for ssgtzd, ssgtzd waits for `/vendor`. Symptom: `gatekeeper-hal`
empty, `gatekeeperd` restarting, no UI. Start ssgtzd opportunistically; never
gate on it.

### 6.5 `/dev/qsee_ipc_irq_spss` root-only

See §0. Symptom: `SPL: Failed to open file [/dev/qsee_ipc_irq_spss], ret [-1]`
and `verify_legacy → resp->status: -2` for every credential. This one hid behind
weeks of plausible-but-wrong theories (throttle, boot mode, StrongBox, persist,
handle selection); the TA was never given a working IPC path at all.

---

## 7. Verification checklist

```sh
# nodes
ls -l /dev/qsee_ipc_irq_spss      # crw-rw---- system drmrpc
# SPL alive?
logcat -d | grep -c 'SPL.*Wait For Request'   # > 0
# SPU stack
getprop bronco.spss.ready           # 1
getprop init.svc.spdaemon         # running
getprop init.svc.sec_nvm          # running
# HALs
getprop init.svc.keymint-qti      # running
getprop init.svc.keystore2        # running
getprop init.svc.gatekeeper-hal   # running
# after entering the PIN
grep -E ' /data/user' /proc/mounts
grep Is_Decrypted /tmp/recovery.log
```

Healthy verify in logcat:

```
GatekeeperHalDevice: verify_legacy
GatekeeperHalDevice: ret: 0
GatekeeperHalDevice: resp->status: 0     # or -30 for a wrong PIN
```

---

## 8. Mounts: why zips fail, and the release switch

Two partitions are mounted by our scripts and then stay busy, which breaks
TWRP/ROM installers:

* `/vendor` — mounted by `wlan-start.sh`; `cnss-daemon` **executes** from
  `/vendor/bin`, so TWRP's "Unmounting Vendor..." fails with `EBUSY` and payload
  installs that need to replace `/vendor` cannot proceed.
* `/mnt/vendor/persist` — mounted rw by `spss-start.sh` for the SPU NVM.
  TWRP cannot mount the same device at `/persist`, so persist operations fail.
  This one must **not** be unmounted while `sec_nvm`/`spdaemon` run (risk of a
  half-written NVM transaction); instead the same mount is exposed at `/persist`
  with a bind mount, so TWRP's persist paths work.

Release `/vendor` before flashing:

```sh
setprop bronco.release.mounts 1      # stops wpa_supplicant + cnss-daemon, unmounts /vendor
```

`release-mounts.sh` logs to `/tmp/release-mounts.log` and sets
`bronco.mounts.released=1`. WiFi stays down until the next reboot (the daemons'
binaries live on the released partition).

Crypto start-up order that keeps this deterministic
(`crypto-start.sh`): WLAN is started **only if `/data` is already mounted**. On
the retry path the script restarts `recovery` and exits without touching
`/vendor`; otherwise a restarted TWRP finds keymaster 4.x declared in
`/vendor/etc/vintf/manifest.xml`, switches its metadata decryption to that
(unused) HAL and fails with `Unable to decrypt metadata encryption`.
