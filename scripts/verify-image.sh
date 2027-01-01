#!/bin/bash
# CI: before anything of the OS image is pulled, check that it is the one asked for and that our key signed it.
# Usage: IMAGE=... IMAGE_TAG=... IMAGE_DIGEST=... scripts/verify-image.sh <keys-dir>
#   IMAGE        ghcr.io/orbylis/os-image:<tag> or @<digest>
#   IMAGE_TAG    its dated tag, which must be that same image; "manual" for a run by hand, which has none
#   IMAGE_DIGEST if not empty, the digest it must have
#   keys-dir     rootfs/usr/share/orbylis/keys of a trusted os-image checkout
# Prints PINNED_IMAGE= and PINNED_DIGEST= lines; use only those from then on. Needs skopeo and cosign.
set -euo pipefail
keys=${1:?keys dir}
repo=ghcr.io/orbylis/os-image
fail() { echo "verify-image: $1" >&2; exit 1; }
[[ $IMAGE =~ ^ghcr\.io/orbylis/os-image(:[A-Za-z0-9._-]+|@sha256:[0-9a-f]{64})$ ]] || fail "not our OS image: $IMAGE"
[[ $IMAGE_TAG =~ ^[A-Za-z0-9._-]+$ ]] || fail "bad image tag"

digest_of() {
    local d
    d=$(skopeo inspect --no-tags --format '{{.Digest}}' "docker://$1") || fail "cannot read $1"
    [[ $d =~ ^sha256:[0-9a-f]{64}$ ]] || fail "no digest for $1"
    echo "$d"
}
case $IMAGE in
    *@*) digest=${IMAGE#*@} ;;
    *) digest=$(digest_of "$IMAGE") ;;
esac
[ -z "${IMAGE_DIGEST:-}" ] || [ "$IMAGE_DIGEST" = "$digest" ] || fail "$IMAGE is $digest, not $IMAGE_DIGEST"
if [ "$IMAGE_TAG" != manual ]; then
    tagged=$(digest_of "$repo:$IMAGE_TAG")
    [ "$tagged" = "$digest" ] || fail "the tag $IMAGE_TAG is $tagged, not $digest"
fi

for key in "$keys/orbylis-os.pub" "$keys/orbylis-os-backup.pub"; do
    if cosign verify --key "$key" "$repo@$digest" >/dev/null; then
        printf 'PINNED_IMAGE=%s@%s\nPINNED_DIGEST=%s\n' "$repo" "$digest" "$digest"
        exit 0
    fi
done
fail "$repo@$digest is not signed with our keys"
