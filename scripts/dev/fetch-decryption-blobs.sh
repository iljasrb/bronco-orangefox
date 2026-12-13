#!/usr/bin/env bash
# Fetch the QTI FBE decryption runtime for bronco recovery.
#
# Pulls qseecomd + gatekeeper + keymint and their full shared-library
# dependency closure out of the public Motorola bronco vendor dump and installs
# them under twrp/recovery/root/vendor/. Requires readelf (binutils).
#
# AOSP libs already in the OrangeFox recovery ramdisk are skipped on purpose:
# bundling a copy under /vendor/lib64 would shadow them via LD_LIBRARY_PATH.
set -euo pipefail

readonly root_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly dest="$root_dir/device/motorola/bronco/recovery/root/vendor"
readonly proj="Van-Firmware-Dumps%2Fmotorola%2Fbronco"
readonly ref="user-15-STB3S2HV-V1-ST19.1-c75d6e-release-keys-12116"
readonly base="https://gitlab.com/api/v4/projects/$proj/repository/files"
readonly stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

readonly -a skip=(
  libc.so libm.so libdl.so liblog.so libcutils.so libutils.so libbase.so
  libhardware.so libhidlbase.so libhidltransport.so libhwbinder.so libbinder.so
  libbinder_ndk.so libc++.so libstdc++.so ld-android.so libcrypto.so
  libcrypto_utils.so libz.so liblzma.so liblz4.so libpng.so libsepol.so
  libselinux.so libsync.so libion.so libdmabufheap.so libgralloctypes.so
  libprocessgroup.so libnl.so libexpat.so libtinyxml2.so libjsoncpp.so
  libsqlite.so libext2fs.so libsparse.so libfec.so libgsi.so libziparchive.so
  libkeyutils.so libasyncio.so libpackagelistparser.so libbootloader_message.so
  libfusesideload.so libadbd_auth.so libadbd_fs.so libfs_mgr.so libfs_avb.so
  libavb.so libmetricslogger.so libnativehelper.so libprotobuf-cpp-lite.so
  libprotobuf-cpp-full.so liblp.so libsnapshot.so libsnapshot_cow.so
  libunwindstack.so libbacktrace.so
)

is_skipped() {
  local n="$1"
  [[ "$n" == android.hardware.security.*-V1-ndk* ]] && return 0
  for s in "${skip[@]}"; do [[ "$n" == "$s" ]] && return 0; done
  return 1
}

urlencode() { python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1],safe=''))" "$1"; }

fetch() {
  local vpath="$1" cat="$2" name out enc code
  name="$(basename "$vpath")"; out="$stage/$cat/$name"
  [[ -f "$out" ]] && return 0
  mkdir -p "$(dirname "$out")"
  enc="$(urlencode "$vpath")"
  code="$(curl -sS -m 60 -o "$out" -w '%{http_code}' "$base/$enc/raw?ref=$ref")"
  [[ "$code" == "200" ]] || { rm -f "$out"; return 1; }
}

fetch_lib() {
  fetch "vendor/lib64/$1" "lib64" && { echo lib64; return 0; }
  fetch "vendor/lib64/hw/$1" "lib64/hw" && { echo lib64/hw; return 0; }
  return 1
}

mkdir -p "$stage/lib64/hw" "$stage/bin/hw"
fetch "vendor/bin/qseecomd" bin
fetch "vendor/bin/hw/android.hardware.gatekeeper@1.0-service-qti" bin/hw
fetch "vendor/bin/hw/android.hardware.security.keymint-service-qti" bin/hw

queue=(
  "$stage/bin/hw/android.hardware.gatekeeper@1.0-service-qti"
  "$stage/bin/hw/android.hardware.security.keymint-service-qti"
  "$stage/bin/qseecomd"
)
missing=()
while ((${#queue[@]})); do
  f="${queue[0]}"; queue=("${queue[@]:1}")
  while read -r dep; do
    [[ -z "$dep" ]] && continue
    is_skipped "$dep" && continue
    [[ -f "$stage/lib64/$dep" || -f "$stage/lib64/hw/$dep" ]] && continue
    if cat="$(fetch_lib "$dep")"; then queue+=("$stage/$cat/$dep"); else missing+=("$dep"); fi
  done < <(readelf -d "$f" 2>/dev/null | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p')
done

if ((${#missing[@]})); then
  printf 'note: not in vendor dump (expected from the recovery build): %s\n' \
    "$(printf '%s ' "${missing[@]}" | tr ' ' '\n' | sort -u | tr '\n' ' ')"
fi

install -D -m 0755 "$stage/bin/qseecomd" "$dest/bin/qseecomd"
install -D -m 0755 "$stage/bin/hw/android.hardware.gatekeeper@1.0-service-qti" \
  "$dest/bin/hw/android.hardware.gatekeeper@1.0-service-qti"
install -D -m 0755 "$stage/bin/hw/android.hardware.security.keymint-service-qti" \
  "$dest/bin/hw/android.hardware.security.keymint-service-qti"
while IFS= read -r lib; do
  install -D -m 0644 "$lib" "$dest/${lib#"$stage"/}"
done < <(find "$stage/lib64" -type f)

printf 'installed decryption blobs under %s\n' "$dest"
