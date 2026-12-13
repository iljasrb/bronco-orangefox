#!/usr/bin/env bash
# Build a sideload smoke-test package for OrangeFox on bronco.
#
# The package is deliberately dependency-free: META-INF/com/google/android/
# update-binary is a plain shell script, not an edify binary. TWRP extracts it
# and execs it with:
#
#   $1 = recovery API version
#   $2 = status fd (write "ui_print <text>" + "ui_print" to it to show a line
#        on the recovery console)
#   $3 = path to the zip being installed
#
# So no updater binary has to be shipped, and the package stays tiny.
set -eo pipefail

root_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
out_zip="$root_dir/out/sideload-test-bronco.zip"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/META-INF/com/google/android"

cat > "$work/META-INF/com/google/android/update-binary" <<'SCRIPT'
#!/sbin/sh
# OrangeFox sideload smoke test for bronco.
# Prints a banner, then sleeps so the whole sideload can be watched.
OUTFD="$2"

ui_print() {
    echo "ui_print $1" >&"$OUTFD"
    echo "ui_print" >&"$OUTFD"
}

set_progress() {
    echo "set_progress $1" >&"$OUTFD"
}

echo "sideload-test: update-binary running (api=$1 fd=$2 zip=$3)"

ui_print "=========================================="
ui_print " bronco sideload test package"
ui_print "=========================================="
ui_print "recovery API : $1"
ui_print "package      : $3"
set_progress 0.10

i=1
while [ "$i" -le 10 ]; do
    ui_print "sideload tick $i/10  (sleeping 1s)"
    set_progress "$(echo "0.$((i * 8 + 10))" | cut -c1-4)"
    echo "sideload-test: tick $i"
    sleep 1
    i=$((i + 1))
done

set_progress 1.0
ui_print "=========================================="
ui_print " sideload test COMPLETE"
ui_print "=========================================="
echo "sideload-test: done"
exit 0
SCRIPT

# Kept for tooling that expects the classic filename; the shell update-binary
# above is what actually runs.
printf 'ui_print("sideload test (shell update-binary is authoritative)");\n' \
    > "$work/META-INF/com/google/android/updater-script"

python3 - "$work" "$out_zip" <<'PY'
import os, sys, zipfile
work, out = sys.argv[1], sys.argv[2]
os.makedirs(os.path.dirname(out), exist_ok=True)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for base, _, files in os.walk(work):
        for f in sorted(files):
            p = os.path.join(base, f)
            z.write(p, os.path.relpath(p, work))
print(f"wrote {out} ({os.path.getsize(out)} bytes)")
PY

echo
echo "Sideload it with:   adb sideload $out_zip"
echo "Enter sideload mode first from the recovery UI (Advanced -> ADB Sideload),"
echo "or via RPC:"
echo "  printf '%s' '{\"v\":1,\"op\":\"sideload\",\"args\":{}}' > /system/bin/foxin"
