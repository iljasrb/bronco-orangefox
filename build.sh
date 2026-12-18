#!/usr/bin/env bash
# Build OrangeFox recovery for bronco.
#
#   FOX_DIR=~/fox_16.0 ./build.sh [options]
#
# Installs this tree into $FOX_DIR/device/motorola/bronco, applies the patches
# in patches/, and builds recoveryimage.
set -eo pipefail
# not -u: AOSP's envsetup.sh/lunch reference unbound variables (TOP).

readonly root_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly fox_dir="${FOX_DIR:?set FOX_DIR to a synced fox_16.0 checkout}"
readonly dest_tree="$fox_dir/device/motorola/bronco"

jobs="$(nproc)"
clean=false
if command -v ccache >/dev/null 2>&1; then
    enable_ccache=true
else
    enable_ccache=false
fi
patches_only=false
sync_checkout=false

usage() {
    cat <<EOF
Usage: FOX_DIR=... $0 [options]

Options:
  -j, --jobs N       Build with N jobs (default: $(nproc))
      --clean        Remove the fox_16.0 out/ tree before building
      --ccache       Enable ccache (default when installed)
      --no-ccache    Disable ccache for this build
      --patches-only Install the device tree and apply patches, then stop
      --sync         Update the fox_16.0 checkout with repo sync first
  -h, --help         Show this help
EOF
}

while (($#)); do
    case "$1" in
        -j|--jobs)
            jobs="${2:?--jobs needs a value}"
            shift 2
            ;;
        --clean)
            clean=true
            shift
            ;;
        --ccache)
            enable_ccache=true
            shift
            ;;
        --no-ccache)
            enable_ccache=false
            shift
            ;;
        --patches-only)
            patches_only=true
            shift
            ;;
        --sync)
            sync_checkout=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            printf 'Unknown option: %s\n' "$1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || {
    printf 'Invalid job count: %s\n' "$jobs" >&2
    exit 2
}

[[ -f "$fox_dir/build/envsetup.sh" ]] || {
    printf 'FOX_DIR (%s) is not a synced fox_16.0 checkout\n' "$fox_dir" >&2
    exit 1
}

# This tree builds against OrangeFox stable (fox_16.0 manifest). The -new
# variant lives in bronco-orangefox-new-recovery. Flip the checkout with:
#   repo init -b fox_16.0 && repo sync --force-sync <changed projects>
grep -qF 'name="bootable/Recovery" remote="OrangeFox" revision="fox_16.0"' \
    "$fox_dir/.repo/manifests/fox.xml" || {
    printf 'FOX_DIR manifest is not OrangeFox stable (fox_16.0); see README flip instructions.\n' >&2
    exit 1
}

export LC_ALL=C

bootctrl_project=hardware/qcom-caf/bootctrl
if [[ ! -f "$fox_dir/$bootctrl_project/aidl/Android.bp" ]]; then
    mkdir -p "$fox_dir/.repo/local_manifests"
    cp "$root_dir/manifests/bronco-bootctrl.xml" "$fox_dir/.repo/local_manifests/"
    if ! $sync_checkout && ! $patches_only; then
        printf 'Syncing the Qualcomm boot-control HAL ...\n'
        (cd "$fox_dir" && repo sync -c -d --no-clone-bundle --no-tags "$bootctrl_project")
    fi
fi

if $sync_checkout; then
    if command -v repo >/dev/null 2>&1; then
        printf 'Syncing fox_16.0 checkout at %s ...\n' "$fox_dir"
        (cd "$fox_dir" && repo sync -c -d -j"$jobs" --no-clone-bundle --no-tags)
    else
        printf 'repo is not installed; update %s manually or install repo.\n' \
            "$fox_dir" >&2
        exit 1
    fi
fi

if $clean; then
    printf 'Removing %s/out ...\n' "$fox_dir"
    rm -rf "$fox_dir/out"
fi

if $enable_ccache; then
    if command -v ccache >/dev/null 2>&1; then
        export USE_CCACHE=1
        export CCACHE_EXEC="$(command -v ccache)"
        export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
        printf 'ccache enabled: %s (%s)\n' "$CCACHE_EXEC" "$CCACHE_DIR"
    else
        printf 'ccache requested but not installed; continuing without it.\n' >&2
    fi
fi

tree_files=(
    Android.mk
    AndroidProducts.mk
    BoardConfig.mk
    device.mk
    twrp_bronco.mk
    recovery.fstab
    system.prop
    vendorsetup.sh
    recovery
    twrp
)

install_tree() {
    local entry name keep
    if command -v rsync >/dev/null 2>&1; then
        mkdir -p "$dest_tree"
        for entry in "$dest_tree"/* "$dest_tree"/.[!.]*; do
            [[ -e "$entry" ]] || continue
            keep=false
            for name in "${tree_files[@]}"; do
                if [[ "$(basename "$entry")" == "$name" ]]; then
                    keep=true
                    break
                fi
            done
            $keep || rm -rf "$entry"
        done
        for name in "${tree_files[@]}"; do
            if [[ -d "$root_dir/$name" ]]; then
                # busybox is installed below, not part of the source tree.
                rsync -a --delete --exclude=recovery/root/system/bin/busybox \
                    "$root_dir/$name/" "$dest_tree/$name/"
            else
                rsync -a "$root_dir/$name" "$dest_tree/"
            fi
        done
    else
        rm -rf "$dest_tree"
        mkdir -p "$dest_tree"
        cp -a "${tree_files[@]/#/$root_dir/}" "$dest_tree"/
    fi
}

patch_repo() {
    local repo="$1"
    local patch="$2"
    local marker_file="$3"
    local marker="$4"
    local name
    name="$(basename "$patch")"

    if [[ -n "$marker_file" ]] &&
        grep -qF -- "$marker" "$repo/$marker_file" 2>/dev/null; then
        printf '  %-48s already applied\n' "$name"
        return 0
    fi
    if git -C "$repo" apply --reverse --check "$patch" >/dev/null 2>&1; then
        printf '  %-48s already applied\n' "$name"
        return 0
    fi
    if ! git -C "$repo" apply --check "$patch" >/dev/null 2>&1; then
        printf 'ERROR: %s no longer applies to %s\n' "$name" "$repo" >&2
        git -C "$repo" apply --check "$patch" >&2 || true
        exit 1
    fi
    git -C "$repo" apply "$patch"
    printf '  %-48s applied\n' "$name"
}

install_tree
printf 'Installed device tree at %s\n' "$dest_tree"

# clang/rust are manual shallow clones, excluded from repo sync (a full
# fetch would download their entire histories). Restore if a variant flip
# deleted them (repo sync deletes worktrees of removed projects).
ensure_manual_prebuilts() {
    if [ ! -x "$fox_dir/prebuilts/clang/host/linux-x86/clang-r547379/bin/clang" ]; then
        printf 'Restoring manual shallow clone: prebuilts/clang/host/linux-x86\n'
        rm -rf "$fox_dir/prebuilts/clang/host/linux-x86"
        git clone --depth=1 --branch android-16.0.0_r1 \
            https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86 \
            "$fox_dir/prebuilts/clang/host/linux-x86"
    fi
    if [ ! -d "$fox_dir/prebuilts/rust/bootstrap" ]; then
        printf 'Restoring manual shallow clone: prebuilts/rust\n'
        rm -rf "$fox_dir/prebuilts/rust"
        git clone --depth=1 --branch android-16.0.0_r1 \
            https://android.googlesource.com/platform/prebuilts/rust \
            "$fox_dir/prebuilts/rust"
    fi
}
ensure_manual_prebuilts

# Some OrangeFox download helpers call `busybox wget`. Install a vendored
# static busybox at the fallback path when the checkout provides one; when
# it does not, OrangeFox's own ramdisk busybox (if any) is left alone.
busybox_dest="$dest_tree/twrp/recovery/root/system/bin/busybox"
for busybox in \
    "$fox_dir/vendor/recovery/prebuilt/arm64/busybox" \
    "$fox_dir/vendor/twrp/prebuilt/arm64/busybox"; do
    if [[ -f "$busybox" ]]; then
        if ! cmp -s "$busybox" "$busybox_dest"; then
            install -D -m 0755 "$busybox" "$busybox_dest"
        fi
        break
    fi
done

for repo in system/security/keystore2 system/libhidl system/core \
    bootable/recovery; do
    git -C "$fox_dir/$repo" rev-parse --git-dir >/dev/null 2>&1 || {
        printf 'Missing git repository: %s\n' "$fox_dir/$repo" >&2
        exit 1
    }
done

ks2="$fox_dir/system/security/keystore2"
hidl="$fox_dir/system/libhidl"
core="$fox_dir/system/core"
recovery_mod="$fox_dir/bootable/recovery"

if [[ -f "$fox_dir/$bootctrl_project/gpt-utils/Android.bp" ]]; then
    patch_repo "$fox_dir/$bootctrl_project" \
        "$root_dir/patches/bootctrl-recovery-bionic-headers.patch" "" ""
fi

# A16 keystore2 sends the operation NONCE to KeyMint upgradeKey(); the vendor
# TA rejects it with INVALID_ARGUMENT and A17-encrypted /data does not mount.
patch_repo "$ks2" "$root_dir/patches/keystore2-strip-nonce-from-upgrade.patch" \
    src/utils.rs filtered_params

# Recovery resolves HIDL to passthrough; ENFORCE_VINTF_MANIFEST rejects the
# gatekeeper registration and the vendor HAL is unreachable.
#
# SECURITY: this disables a VINTF manifest check in libhidl. It is required
# for gatekeeper passthrough in recovery; never widen it beyond libhidl's
# default cflags block.
patch_repo "$hidl" \
    "$root_dir/patches/libhidl-recovery-passthrough-no-vintf-enforce.patch" \
    Android.bp 'libhidl still resolves'

# fastbootd resolves health/fastboot HALs while USB is still closed; recovery
# has neither, so the blocking waits hang the daemon and USB never enumerates.
patch_repo "$core" "$root_dir/patches/fastbootd-hal-nonblocking.patch" \
    fastboot/device/fastboot_device.cpp 'Never wait here: fastbootd is'

# charger polls a health HAL that recovery does not have (1 s block per try).
patch_repo "$recovery_mod" "$root_dir/patches/recovery-stop-charger.patch" \
    etc/init.rc 'Not started in recovery: charger polls'

# Fades call Set_Brightness per frame; throttle its logging.
patch_repo "$recovery_mod" \
    "$root_dir/patches/recovery-brightness-log-throttle.patch" \
    twrp-functions.cpp 'last_logged'

# Sideload serves the package over FUSE, which has no random access; the zip
# installer aborted mid-package. Stage it in tmpfs first.
patch_repo "$recovery_mod" \
    "$root_dir/patches/recovery-sideload-stage-package.patch" \
    twrpinstall/adb_install.cpp 'kLocalPackage'

# Vendor services pin /vendor for the whole boot; release it (lazily) before
# installs/sideload and before the live fastbootd hand-off unmaps super.
patch_repo "$recovery_mod" \
    "$root_dir/patches/recovery-release-vendor-mounts.patch" \
    twrpinstall/twinstall.cpp 'release-mounts.sh detaches it lazily'

# A VAB ROM install lands on the inactive slot; switch the active slot only
# after a successful install, the way update_engine does.
patch_repo "$recovery_mod" \
    "$root_dir/patches/twinstall-switch-slot-after-ota.patch" \
    twrpinstall/twinstall.cpp 'switching active slot to'

# A ROM zip installs into the inactive slot, but recovery keeps running from
# the old slot. A wipe there must merge the update into the installed slot
# first, otherwise /data and its CoW images die while the target slot keeps
# new boot images over the dynamic partitions of the old ROM.
patch_repo "$recovery_mod" \
    "$root_dir/patches/recovery-merge-pending-update-before-wipe.patch" \
    partitionmanager.cpp 'Merge_Pending_Update'

# libsnapshot compiles DeviceInfo with an extra HAL member behind
# LIBSNAPSHOT_USE_HAL (all of its modules build with it). Recovery includes the
# same header and constructs the class, so it must see the same layout, or it
# allocates a smaller object than the library initializes.
patch_repo "$recovery_mod" \
    "$root_dir/patches/recovery-snapshot-hal-layout.patch" \
    Android.mk 'LIBSNAPSHOT_USE_HAL'

# A twrp CLI command leaves tw_has_action2=1 with a "return to previous page"
# action2 behind. The wipe pages never reset it, so Format Data fired that
# stale action2 after completion and landed on the file manager instead of
# the wipe-complete page. Clear it on the wipe entries and after use.
patch_repo "$recovery_mod" \
    "$root_dir/patches/recovery-wipe-clear-stale-action2.patch" \
    "" ""

# make_f2fs leaves userdata checkpoint-disabled, so recovery writes (settings,
# backups) were rolled back on the next boot.
patch_repo "$recovery_mod" "$root_dir/patches/recovery-userdata-checkpoint.patch" \
    partition.cpp 'checkpoint_checked'

# Format Data on metadata-encrypted /data: mkfs cannot take the dm-mapped
# device. The device hook (recovery/partition.cpp) discards userdata and
# formats /metadata in-session (AOSP format_volume semantics); this patch
# treats that as a successful wipe instead of falling into mkfs.
patch_repo "$recovery_mod" "$root_dir/patches/format-data-inplace-discard.patch" \
    partition.cpp 'format-done'

# Backing up Internal Storage onto itself was refused outright (DJ9 check in
# RunBackup). Behind the board flag FOX_ALLOW_INTERNAL_BACKUP: exclude the
# destination Fox tree from the archive so tar cannot archive the backup while
# writing it, refresh the size estimates before the free-space check, and warn
# on screen and in the log.
patch_repo "$recovery_mod" "$root_dir/patches/recovery-allow-internal-backup.patch" \
    partitionmanager.cpp 'FOX_ALLOW_INTERNAL_BACKUP'


if $patches_only; then
    printf 'Device tree installed and patches applied; stopping before the build.\n'
    exit 0
fi

cd "$fox_dir"

export BUILD_USERNAME=orangefox
export BUILD_HOSTNAME=orangefox

export FOX_BUILD_DEVICE=bronco
# shellcheck disable=SC1091
source build/envsetup.sh
lunch twrp_bronco-bp2a-eng
# OrangeFox packaging (vendor/recovery OrangeFox_A16.sh) sources a
# product-local fox_env.sh; lunch's printconfig only writes
# /tmp/bronco/fox_env.sh. Bridge the two locations.
mkdir -p "$fox_dir/out/target/product/bronco"
cp /tmp/bronco/fox_env.sh "$fox_dir/out/target/product/bronco/fox_env.sh"
# Incremental staging roots are never pruned: files from the sibling
# variant's build (dashboard bundle, WLAN binaries, ...) would otherwise
# leak into this variant's ramdisk after a manifest flip. Force a clean
# re-install into both staging roots on every build.
rm -rf "$fox_dir/out/target/product/bronco/root" \
    "$fox_dir/out/target/product/bronco/recovery/root"
mka -j"$jobs" adbd recoveryimage

# The vendor TEE/WLAN userspace ships as a prebuilt closure in this tree; a
# missing dependency only shows up as a dead crypto service at runtime, so
# verify every NEEDED entry resolves inside the ramdisk.
recovery_root="$fox_dir/out/target/product/bronco/recovery/root"
command -v readelf >/dev/null 2>&1 || {
    printf 'readelf is required to verify the crypto library closure\n' >&2
    exit 1
}
missing_libs=$(for lib in "$recovery_root"/system/bin/qseecomd \
        "$recovery_root"/system/bin/spdaemon "$recovery_root"/system/bin/sec_nvm \
        "$recovery_root"/system/bin/gatekeeperd \
        "$recovery_root"/system/bin/cnss-daemon \
        "$recovery_root"/system/bin/android.hardware.security.keymint-service-qti \
        "$recovery_root"/system/bin/android.hardware.gatekeeper@1.0-service-qti \
        "$recovery_root"/system/bin/vendor.qti.spu@1.1-service \
        "$recovery_root"/system/bin/vendor.qti.spu@2.0-service \
        "$recovery_root"/vendor/lib64/*.so \
        "$recovery_root"/vendor/lib64/hw/*.so; do
    [[ -e "$lib" ]] || continue
    for needed in $(readelf -dW "$lib" 2>/dev/null | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p'); do
        for dir in "$recovery_root/vendor/lib64" "$recovery_root/vendor/lib64/hw" \
                "$recovery_root/system/lib64" "$recovery_root/system/lib64/cnss"; do
            [ -e "$dir/$needed" ] && continue 2
        done
        printf '%s needs %s\n' "$(basename "$lib")" "$needed"
    done
done)
[[ -z "$missing_libs" ]] || {
    printf 'Crypto library closure is incomplete in %s:\n%s\n' "$recovery_root" "$missing_libs" >&2
    exit 1
}

product_dir="$fox_dir/out/target/product/bronco"
image=$(ls -t "$product_dir"/*.img 2>/dev/null | head -1)
zip=$(ls -t "$product_dir"/*.zip 2>/dev/null | head -1)

for artifact in "$image" "$zip"; do
    [[ -n "$artifact" && -f "$artifact" ]] || continue
    ( cd "$product_dir" && sha256sum "$(basename "$artifact")" > "$(basename "$artifact").sha256" )
done

printf 'Recovery image: %s\n' "$image"
[[ -n "$zip" ]] && printf 'Installer zip: %s\n' "$zip"
