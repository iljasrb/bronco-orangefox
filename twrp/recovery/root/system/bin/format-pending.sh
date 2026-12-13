#!/system/bin/sh
# Format Data for metadata-encrypted /data, AOSP-style.
#
#   format-pending.sh mark     record the request on /metadata (pending path)
#   format-pending.sh take     format userdata if a request is recorded
#   format-pending.sh inplace  discard userdata + fresh /metadata, now
#
# AOSP/Lineage recovery (recovery_utils/roots.cpp format_volume) handles
# metadata-encrypted userdata without mkfs: it discards the raw block
# device (wipe_block_device) and formats /metadata, letting vold create
# the filesystem and keyblob on next Android boot. A pre-made bare f2fs
# is exactly what Android rejects ("Can't load Android system. Your data
# may be corrupt"), so neither mode ever mkfs's userdata.
#
# Metadata encryption keeps userdata mapped through dm-default-key; the
# discard ioctl works on the raw device regardless (AOSP relies on the
# same), so 'inplace' needs no restart. 'mark'/'take' remain as the
# fallback path if the in-place discard ever fails.

META=/dev/block/by-name/metadata
USERDATA=/dev/block/by-name/userdata
MNT=/mnt/metadata
MARKER=$MNT/format-pending

do_format() {
    # Same sequence as AOSP's wipe_block_device() (ext4_utils/wipe.cpp):
    # secure discard, then discard, and only if both fail write 4096 zero
    # bytes. A byte loop over 234 GB takes minutes and hangs recovery.
    if blkdiscard -s $USERDATA 2>/dev/null; then
        echo "format-pending: userdata secure-discarded" > /dev/kmsg 2>/dev/null
    elif blkdiscard $USERDATA 2>/dev/null; then
        echo "format-pending: userdata discarded" > /dev/kmsg 2>/dev/null
    else
        dd if=/dev/zero of=$USERDATA bs=4096 count=1 2>/dev/null || return 1
        echo "format-pending: userdata discard failed, wrote zero superblock" > /dev/kmsg 2>/dev/null
    fi
    sync
    # /metadata must end up as a *fresh* filesystem, not a half-destroyed
    # one. Zeroing the ext4 superblock leaves old keyring blobs intact and
    # vold then cannot set metadata encryption up (Android reboots to
    # recovery ~30 s into boot with no log). Stock recovery formats it.
    umount /metadata 2>/dev/null
    umount $MNT 2>/dev/null
    mkdir -p /mnt/newmeta
    if mke2fs -t ext4 -F -b 4096 -I 512 -L metadata $META >/dev/null 2>&1; then
        echo "format-pending: metadata formatted as ext4" > /dev/kmsg 2>/dev/null
    else
        # Fallback: vold formats it on first boot anyway, but a zeroed
        # keyring area is the difference between booting and not booting.
        dd if=/dev/zero of=$META bs=1M count=16 2>/dev/null || return 1
        echo "format-pending: metadata zeroed (mke2fs failed)" > /dev/kmsg 2>/dev/null
    fi
    # Nothing may be left asking the bootloader for a recovery boot.
    dd if=/dev/zero of=/dev/block/by-name/misc bs=1024 count=1 2>/dev/null
    # Persistent record: /persist survives a data wipe and shows up in logs
    # pulled after the reboot.
    mkdir -p /mnt/persist
    if mount -t ext4 -o rw /dev/block/by-name/persist /mnt/persist 2>/dev/null; then
        echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) formatted userdata and invalidated /metadata" \
            >> /mnt/persist/format-pending.log
        sync
        umount /mnt/persist
    fi
    sync
}

case "$1" in
mark)
    # Format_Data mounts /metadata (rw) before Wipe_Encryption for the VAB
    # pending-merge check, and a second mount of the same block device
    # fails EBUSY. Reuse the live mount when there is one.
    if grep -q ' /metadata ' /proc/mounts; then
        : > /metadata/format-pending || exit 1
        sync
        exit 0
    fi
    mkdir -p $MNT
    mount -t ext4 -o rw $META $MNT || exit 1
    : > $MARKER || { umount $MNT; exit 1; }
    sync
    umount $MNT
    ;;
take)
    mkdir -p $MNT
    mount -t ext4 -o ro $META $MNT >/dev/null 2>&1 || exit 1
    if [ ! -f $MARKER ]; then
        umount $MNT
        exit 1
    fi
    umount $MNT
    do_format || exit 1
    ;;
inplace)
    # In-session AOSP-style format: ensure /metadata is unmounted (TWRP
    # mounted it for the VAB check), discard + format, signal success to
    # the patched Wipe_Encryption via /tmp/format-done.
    grep -q ' /metadata ' /proc/mounts && umount /metadata 2>/dev/null
    grep -q ' /metadata ' /proc/mounts && umount -l /metadata 2>/dev/null
    do_format || exit 1
    : > /tmp/format-done || exit 1
    sync
    ;;
*)
    echo "usage: $0 mark|take|inplace" >&2
    exit 2
    ;;
esac
