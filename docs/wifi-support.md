# Wi-Fi in recovery

QCA6490 WLAN in the `-new` recovery. Status: working — `wlan0` comes up
with the factory MAC after decryption, and scan/connect/DHCP work.
Stable has no WLAN backend.

## How it works

The stock vendor ramdisk preloads the `cnss2` module stack before
`/vendor` exists, and it cannot be unloaded/reloaded. Bring-up therefore
runs from RAM and never mounts the real vendor partitions:

1. `crypto-start.sh` starts `wlan-start.sh` only after `/data` is mounted
   (WLAN before the metadata key upgrade breaks decryption).
2. `wlan-start.sh` mounts vendor images read-only at private paths,
   stages config and the stable MAC in a tmpfs `/vendor`, and starts
   `cnss-daemon` from the ramdisk before writing `fs_ready`.
3. Loads `qca_cld3_qca6490.ko` (`fwpath=/vendor/firmware`) and
   `rmnet_wlan.ko`; unmounts the private vendor mounts.
4. Brings `wlan0` up and starts `wpa_supplicant` (control socket in
   `/tmp/recovery/sockets`).
5. OrangeFox's `fox_wifi` backend starts the supplicant on demand
   (`sys.fox.wlan.up=1`); the init trigger runs `wlan-bootstrap`.

## Notes

- MAC: taken from the bootloader's `wifimacaddr=` command line, the same
  address Android uses. No DMS lookup needed.
- DNS: recovery has no `netd`; DHCP DNS properties are published into
  `/etc/resolv.conf` by the recovery WLAN layer.
- Saved credentials persist in `/data`; radio enable/auto-connect are
  session preferences and default to off.
- WPA3 (SAE) networks associate directly; WPA2-only APs use WPA-PSK.
- A static busybox is shipped at `/system/bin/busybox` for downloaders
  that shell out to `busybox wget`.

## Files

- `twrp/recovery/root/system/bin/wlan-start.sh` — bring-up
- `twrp/recovery/root/system/bin/crypto-start.sh` — starts it after `/data`
- `twrp/recovery/root/init.recovery.qcom.rc` — WLAN services

## Debug

```sh
cat /tmp/wlan-start.log
cat /sys/class/net/wlan0/address
wpa_cli -i wlan0 -p /tmp/recovery/sockets status
cat /etc/resolv.conf
```
