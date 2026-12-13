#!/usr/bin/env bash
# Dump decryption-relevant state from the connected phone into logs/<tag>/.
#   ./capture-state.sh <tag>
set -u
tag=${1:?usage: capture-state.sh <tag>}
root=$(cd "$(dirname "$0")/../.." && pwd)
out=$root/logs/$(date +%Y%m%d-%H%M%S)-$tag
mkdir -p "$out"
q() { printf '\n### %s\n' "$1" >>"$out/state.txt"; shift; adb shell "$@" >>"$out/state.txt" 2>&1; }
{
    echo "adb: $(adb devices | awk 'NR==2{print $1, $2}')"
    echo "time: $(date -Is)"
} >"$out/state.txt"
q "identity" 'getprop ro.build.flavor; getprop ro.build.version.sdk; getprop ro.boot.slot_suffix; getprop init.svc.recovery; getprop sys.usb.state'
q "crypto services" 'getprop init.svc.qseecomd; getprop init.svc.keymint-qti; getprop init.svc.keystore2; getprop init.svc.gatekeeper-hal; getprop bronco.spss.ready; getprop crypto.ready'
q "boot logs" 'cat /tmp/crypto-start.log /tmp/spss-start.log /tmp/prepdecrypt.log /tmp/wlan-start.log 2>/dev/null | head -40'
q "mounts" 'grep -E "dm-|/data|/metadata" /proc/mounts'
q "dm devices" 'dmsetup ls --tree 2>/dev/null; dmsetup info -c 2>/dev/null | head -12'
q "proc kmsg" 'dmesg | tail -25'
q "tee services" 'ps -A -o name | grep -E "gatekeeper|keystore|keymint|qseecom|spdaemon|ssgtzd|vold" '
q "crypto state" 'getprop | grep -Ei "crypto|decrypt|vold.decrypt" | head -20'
q "spblob" 'ls -l /data/system_de/0/spblob 2>/dev/null | head -5'
q "data" 'df -h /data /sdcard 2>/dev/null | tail -3; ls /data/media/0 2>/dev/null | head -5'
adb shell 'cat /tmp/recovery.log' >"$out/recovery.log" 2>/dev/null
echo "$out"
