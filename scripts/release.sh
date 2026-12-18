#!/usr/bin/env bash
# Publish a recovery image as a GitHub release.
#
# Usage: scripts/release.sh <version> <channel> <revision> <image> [notes-file]
#
#   version     OrangeFox version, e.g. R12.0-Beta
#   channel     stable | new — the branch the build came from
#   revision    build counter within version+channel (2 -> r2)
#   image       recovery .img to attach (img only, nothing else)
#   notes-file  optional; each non-empty line becomes a changelog bullet
#               (plain lines are bulleted automatically). Default: "Initial
#               release." for the first release of a version+channel,
#               otherwise a pointer to the commit log.
#
# Creates the tag <version>-<channel>-r<revision> at HEAD (HEAD must already
# be pushed), writes the release description from the template below, uploads
# the image with the gh CLI and verifies the uploaded asset's sha256 against
# the local file. Releases are full releases, never pre-releases; the release
# title defaults to the tag, so the whole description lives in the body.
#
# Environment:
#   BUILD_DATE=YYYY-MM-DD  override the build date in the description
#   DRY_RUN=1              print the description and exit, publish nothing

set -euo pipefail

die() { echo "release.sh: $*" >&2; exit 1; }

[ $# -ge 4 ] || die "usage: scripts/release.sh <version> <channel> <revision> <image> [notes-file]"

version=$1
channel=$2
revision=$3
image=$4
notes=${5:-}

case "$channel" in
    stable|new) ;;
    *)          die "channel must be stable or new" ;;
esac

[[ "$revision" =~ ^[0-9]+$ ]] || die "revision must be a number"
[ -f "$image" ] || die "image not found: $image"
case "$image" in
    *.img) ;;
    *)     die "only .img images are attached" ;;
esac
image=$(readlink -f "$image")
[ -z "$notes" ] || [ -f "$notes" ] || die "notes file not found: $notes"

command -v gh >/dev/null || die "gh CLI not found"
gh auth status >/dev/null 2>&1 || die "gh is not authenticated"

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$root"

tag="${version}-${channel}-r${revision}"

# The tag points at HEAD, so HEAD must exist on the remote.
git branch -r --contains HEAD 2>/dev/null | grep -q . \
    || die "HEAD is not pushed to any remote branch; push first"

build_date=${BUILD_DATE:-$(date +%F)}
package=$(basename "$image")
display_version=${version//-/ }

notes_file=$(mktemp)
trap 'rm -f "$notes_file"' EXIT
{
    echo "OrangeFox ${display_version} (unofficial) for the Motorola ThinkPhone (bronco)."
    echo "${channel^} branch r${revision}, built ${build_date}."
    echo
    echo "Package: ${package}"
    echo
    echo "Changelog since the last release:"
    if [ -n "$notes" ]; then
        grep -v '^[[:space:]]*$' "$notes" | sed 's/^\([^-*[:space:]]\)/- \1/'
    elif gh release list --limit 100 | grep -q "^${version}-${channel}-r"; then
        echo "- See the commit log since the previous release."
    else
        echo "- Initial release."
    fi
} >"$notes_file"

if [ "${DRY_RUN:-0}" = "1" ]; then
    cat "$notes_file"
    exit 0
fi

if gh release view "$tag" >/dev/null 2>&1; then
    die "release $tag already exists"
fi

gh release create "$tag" "$image" \
    --target "$(git rev-parse HEAD)" \
    --notes-file "$notes_file"

# Verify the uploaded asset is byte-identical to the local file.
local_sha=$(sha256sum "$image" | cut -d' ' -f1)
remote_sha=$(gh release view "$tag" --json assets \
    --jq ".assets[] | select(.name == \"${package}\") | .digest" | sed 's/^sha256://')
if [ -n "$remote_sha" ] && [ "$remote_sha" != "$local_sha" ]; then
    die "checksum mismatch after upload (local ${local_sha}, remote ${remote_sha})"
fi

owner=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
echo "Published: https://github.com/${owner}/releases/tag/${tag}"
