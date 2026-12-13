#!/usr/bin/env bash
# Pull the *matching* Android 16 vendor TEE/KeyMint stack off the running phone.
# The public bronco dump is Android 15; qseecomd from it exits 255 against the
# A16 kernel, so recovery needs the phone's own blobs.
#
# Run with the phone booted into Android (not recovery), USB debugging on,
# root available (KernelSU: `su`).
set -euo pipefail

out="${1:-$HOME/Projects/bronco-orangefox-recovery/vendor-tee-a16}"
tmp=/data/local/tmp/tee.tgz
mkdir -p "$out"

echo "== device =="
adb shell getprop ro.build.fingerprint
adb shell getprop ro.vendor.build.fingerprint || true

adb shell 'su -c "
set -e
cd /
rm -f $tmp
tar czf $tmp \
  vendor/bin/qseecomd \
  vendor/bin/hw \
  vendor/lib64 \
  vendor/lib \
  vendor/etc/init \
  vendor/etc/vintf \
  vendor/etc/selinux \
  2>/dev/null || true
chmod 666 $tmp
"'
adb pull "$tmp" "$out/tee.tgz"
adb shell "su -c 'rm -f $tmp'" || true
tar xzf "$out/tee.tgz" -C "$out"
echo "== extracted to $out =="
ls "$out/vendor/bin/hw" 2>/dev/null | head -40
