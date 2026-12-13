# WiFi in recovery (QCA6490)

> Ported from the AERA device tree: hardware bring-up facts below apply
> unchanged; AERA-UI operational details (the `aera` CLI, plugin store,
> live-transition markers) do not -- OrangeFox equivalents are noted
> where they differ.

Status: **working** on `bronco` (verified on build #38+, 2026-10-28). The QCA6490
driver loads after decryption, `wlan0` appears with the factory MAC, and the
AERA Wi-Fi UI scans/connects/DHCPs. DNS and native TCP probes work.

Build #38 changed the design: everything WLAN needs now runs from RAM, so
`/vendor` and `/vendor_dlkm` are unmounted before `wlan0` appears and stay
unmounted. That is what lets a zip install mount `/vendor` while Wi-Fi stays
connected. `wlan-start.log` reports firmware, stable MAC, `qca_cld3`,
`cnss fs_ready`, `wlan0 is up, mac=f8:ef:5d:42:88:9e`, and
`vendor mounts released: vendor=0 dlkm=0`.
The Wi-Fi interface is administratively up but has no carrier until the user
enables Wi-Fi and connects; auto-enable/auto-connect remain off by default.

## How it works

The recovery has no `vendor_boot` control: bronco's stock vendor ramdisk runs
`/lib/modules/modules.load.recovery` in first-stage init, which loads
`icnss2`, `cnss2`, `cnss_utils`, `wlan_firmware_service`, `cnss_nl`,
`cnss_prealloc` and `cnss_plat_ipc_qmi_svc` **before `/vendor` exists**. Those
modules cannot be unloaded and reloaded:

```
cnss: PCI device ID mismatch ... probe error -5
```

Reloading after `/vendor` is mounted is therefore not an option. Instead:

1. TWRP starts normally; `/data` is decrypted and mounted.
2. `crypto-start.sh` waits for `/data`, then starts the disabled
   `wlan-bootstrap` service (`wlan-start.sh`). WLAN must not come up before the
   metadata key upgrade, or `/data` never mounts.
3. `wlan-start.sh`:
   - mounts the vendor images **read-only at private paths** (`/tmp/wlan-vendor`,
     `/tmp/wlan-dlkm`) so they never occupy `/vendor`;
   - mounts the `modem` partition at `/firmware` (handles the stale mount left
     by `spss-start.sh`);
   - stages the WLAN config and MAC in a tmpfs `/vendor`
     (`/vendor/firmware/wlan/qca_cld/qca6490`) and prepares the stable MAC
     (see below);
   - starts `cnss-daemon` (from the ramdisk, not `/vendor`) **before** writing
     `/sys/kernel/cnss/fs_ready`, so calibration runs and `wlan0` appears;
   - loads `qca_cld3_qca6490.ko` with `fwpath=/vendor/firmware` and
     `rmnet_wlan.ko`; the `cnss2` core is already loaded;
   - unmounts the private vendor mounts (the module, config and MAC are in RAM
     by then);
   - brings `wlan0` up and starts `wpa_supplicant` with the control socket in
     `/tmp/recovery/sockets` (owned by `wifi`).

   Ordering matters twice: `fs_ready` before the host driver probes, and the
   config/MAC present under `/vendor/firmware` with an explicit `fwpath` — the
   module's default `fwpath` is empty, and the vendor image only carries
   symlinks there.

OrangeFox's `fox_wifi` backend starts the supplicant on demand via
`sys.fox.wlan.up=1` when the UI toggles Wi-Fi; our init block for that
property runs `wlan-bootstrap` (usually already completed at boot).
`init.recovery.qcom.rc` declares the `wpa_supplicant`, `cnss-daemon` and
`wlan-bootstrap` services.

## Stable MAC

The bootloader exposes the factory address in the kernel command line
(`wifimacaddr=f8:ef:5d:42:88:9e,...`). Both paths use it, so recovery and
Android present the same MAC:

- `Wlan::PrepareStableMacFirmware()` (TWRP side) writes
  `/mnt/vendor/persist/qca6490/wlan_mac.bin` and prepares the vendor config.
- `wlan-start.sh` bind-mounts a private `WCNSS_qcom_cfg.ini` with
  `read_mac_addr_from_mac_file=1` over the read-only vendor file and writes a
  fallback `wlan_mac.bin` before `qca_cld3` loads.

Current address: `f8:ef:5d:42:88:9e`.

## DNS and "Test connection"

Recovery has no `netd`, so DHCP only publishes DNS servers as properties
(`net.wlan0.dns1`, ...). libc's resolver reads `/etc/resolv.conf`, which did
not exist, so names failed even though TCP worked. `wlan.cpp` now:

- installs `/system/etc/resolv.conf` whenever a connected link is observed
  (`EnsureResolverFile()`, using DHCP DNS + `1.1.1.1`/`8.8.8.8` fallbacks);
- probes `1.1.1.1:443` and resolves `bing.com` with native sockets
  (`ProbeTcp()` / `ResolveHostname()`), instead of executing
  `busybox ping` (which does not exist in this recovery).

"Test connection" therefore reports `Internet: OK` and `DNS: OK` on a working
link.

## Plugin catalogue / updater downloads

AERA's plugin store, updater, font and root-provider downloaders execute
`busybox wget`. bronco uses toybox, and the AERA build script removes
`/sbin/busybox`, so catalogue downloads failed with "Could not download the
AERA plugin catalog" even with working Wi-Fi.

`build.sh` installs AERA's vendored static busybox at `/system/bin/busybox`
(the downloaders' documented fallback path). It has been present since build #8
and remains in build #13; after a cold boot `/system/bin/busybox` is present and
the plugin catalogue can download. This also fixes update and font downloads. Busybox
reports that its TLS certificate validation is not implemented; catalog
authenticity still comes from the Ed25519 signature, and plugin payloads are
checked against their signed hashes.

## Why the network can look "forgotten"

Credentials are persistent: `AeraSecrets` stores them in
`/data/media/0/AERA/wifi.json` (currently `marie 5G`, WPA3). They are not lost
on reboot or after flashing recovery.

What *is* session-scoped:

- `/tmp/wlan/saved.txt` and supplicant's network blocks are recreated at
  runtime; `/vendor/etc/wifi/wpa_supplicant.conf` is read-only and contains no
  networks;
- the Wi-Fi UI starts with `tw_wlan_enabled = 0` until it is toggled;
- `of_wlan_auto_enable` and `of_wlan_auto_connect` default to `0`.

So after a cold boot the UI shows Wi-Fi off, and enabling it does not
automatically rejoin the saved AP. That is a preference, not data loss. Turn on
**Wi-Fi → Wi-Fi settings → Auto-enable / Auto-connect** to make recovery
re-enable the radio and reconnect `last_ssid` at boot. With auto-connect on,
`RecoveryRunWifi(kEnable)` calls `Wlan::ConnectSaved()` and uses the encrypted
credentials.

Disable/Enable within one session still leaves the old IPv4 address and route
until a new DHCP lease is applied (`StopDhcp()` is a no-op in this AERA
baseline); the next successful connection replaces them.

## WPA3 transition networks

The scan list labels any BSS advertising SAE as WPA3. `marie 5G` advertises
`WPA2-PSK+SAE`; the UI selected `SAE`, associated successfully and negotiated
`key_mgmt=SAE`, so no fallback was needed. A WPA2-only AP is still connected
with `WPA-PSK`.

## Files

- `device/motorola/bronco/twrp/twrp/recovery/root/system/bin/wlan-start.sh` — bring-up
- `device/motorola/bronco/twrp/twrp/recovery/root/system/bin/crypto-start.sh` — starts it
  after `/data`
- `device/motorola/bronco/twrp/twrp/recovery/root/init.recovery.qcom.rc` — services
- Factory MAC: `wlan-start.sh` stages the `wifimacaddr=` MAC itself (the
  AERA-era `wlan.cpp` factory-MAC patch has no OrangeFox counterpart; the
  OF WLAN UI is re-checked against the fox_16.0 backend when it lands)
- `build.sh` — installs the patches and the busybox downloader if present

## Comparison with infiniti (OnePlus 15)

Infiniti is more declarative: a 41-line `init.recovery.wifi.rc` reacts to
`post.decrypt.modules`, loads its WLAN module chain through
post-decrypt module loading, writes `fs_ready`, waits for `wlan0`, and starts a
`disabled` supplicant service. It also includes a 235-line QRTR/QMI helper that
asks the modem's DMS for the MAC because its DMS is offline in recovery.

Bronco cannot use that shape unchanged:

- its `cnss2` stack is loaded by the stock vendor ramdisk before `/vendor`, and
  a reload fails, so the module ordering has to be repaired imperatively;
- its firmware lives on the `modem` partition under paths that must be mounted
  after `/vendor`, with retries;
- its factory MAC is available from `wifimacaddr=`, so the DMS helper is not
  needed;
- `cnss-daemon` must bind a socket under `/data/vendor/wifi` after decryption;
  it and its library closure run from `/system/bin` in the ramdisk, not from
  `/vendor`.

The device-specific complexity is isolated in `wlan-start.sh` with timeouts and
a persistent log (`/tmp/wlan-start.log`), and the shared recovery changes
(resolver, native probes, UI switch) live in upstreamable patches. That is a
reasonable trade-off: functionally complete, slightly less clean than
infiniti's declarative flow, but the difference is imposed by the vendor boot
image rather than by the implementation.

## Debug commands

```sh
cat /tmp/wlan-start.log
cat /sys/class/net/wlan0/address
wpa_cli -i wlan0 -p /tmp/recovery/sockets status
wpa_cli -i wlan0 -p /tmp/recovery/sockets scan_results
ifconfig wlan0
cat /etc/resolv.conf
cat /data/media/0/AERA/early-wifi.json
```
