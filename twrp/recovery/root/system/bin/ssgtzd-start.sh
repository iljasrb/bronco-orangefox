#!/system/bin/sh
# Start QTI's Secure Services Gateway daemon when /vendor appears.
#
# The TEE-backed credential path on SPU platforms expects ssgtzd running
# next to keymint and the gatekeeper HAL. In recovery /vendor is a tmpfs
# until TWRP mounts the real vendor logical partition, so the binary only
# appears part-way through startup. This is opportunistic and bounded:
# nothing may wait on this script (gating the gatekeeper HAL on it deadlocks
# the UI, because TWRP mounts /vendor only after its startup decrypt).
LOG=/tmp/ssgtzd-start.log
: > "$LOG"
log() { echo "ssgtzd-start: $*" >> "$LOG"; }

mkdir -p /data/vendor/qwes
chown system:system /data/vendor/qwes 2>/dev/null

# Thirty seconds is long enough for TWRP's startup vendor mount.
i=0
while [ ! -x /vendor/bin/ssgtzd ] && [ "$i" -lt 150 ]; do
    sleep 0.2
    i=$((i + 1))
done
if [ ! -x /vendor/bin/ssgtzd ]; then
    log "/vendor/bin/ssgtzd never appeared"
    exit 0
fi

setprop ctl.start ssgtzd
i=0
while [ ! -S /dev/socket/ssgtzd ] && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
done
log "ssgtzd socket: $([ -S /dev/socket/ssgtzd ] && echo up || echo missing)"
