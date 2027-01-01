#!/bin/bash
# Build the Orbylis Desktop network-install ISO.
#
#   IMAGE=ghcr.io/orbylis/os-image:latest scripts/build-live-iso.sh [outdir]
#
# Needs podman (root or rootless), skopeo, a checkout of orbylis/os-image (OS_SRC, default ../os-image) and ~10 GB of free disk. Output: <outdir>/orbylis-desktop-<VERSION_ID>-x86_64.iso
#
# The ISO holds only a small live system (a squashfs of live/Containerfile: the installer and what it needs).
# The operating system is downloaded from the registry during installation. IMAGE is used to read VERSION_ID;
# the ISO installs, and installed systems track, IMGREF (default os-image:<VERSION_ID>, the matching release stream).
# The live system's packages come from ORBYLIS_REPO_IMAGE (default orbylis-repo:latest; a release branch's is
# orbylis-repo:<version>), pinned here by digest; OS_SRC gives the signing keys and the signature policy.
set -euo pipefail

IMAGE=${IMAGE:-ghcr.io/orbylis/os-image:latest}
ORBYLIS_REPO_IMAGE=${ORBYLIS_REPO_IMAGE:-ghcr.io/orbylis/orbylis-repo:latest}
OUT=${1:-$PWD/output/iso}
HERE=$(cd "$(dirname "$0")/.." && pwd)
LIVE_TAG=localhost/orbylis-live:build
PODMAN=${PODMAN:-podman}
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
OS_SRC=${OS_SRC:-$HERE/../os-image}
[ -f "$OS_SRC/rootfs/etc/containers/policy.json" ] && [ -f "$OS_SRC/ci/write-orbylis-repo.sh" ] || {
    echo "build-live-iso: no os-image checkout at $OS_SRC (set OS_SRC)" >&2; exit 1; }
OS_SRC=$(cd "$OS_SRC" && pwd)

# The repository by digest, so that what the build reads is one fixed image
case $ORBYLIS_REPO_IMAGE in
    *@sha256:* | localhost/*) ;;
    *)  digest=$(skopeo inspect --no-tags --format '{{.Digest}}' "docker://$ORBYLIS_REPO_IMAGE")
        [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "build-live-iso: no digest for $ORBYLIS_REPO_IMAGE" >&2; exit 1; }
        ORBYLIS_REPO_IMAGE=${ORBYLIS_REPO_IMAGE%:*}@$digest ;;
esac

if [ "${PULL:-1}" = 1 ]; then $PODMAN pull -q "$IMAGE" >/dev/null; fi

# Name the ISO after the VERSION_ID inside the image unless ISO_NAME is given
ISO_NAME=${ISO_NAME:-$(PODMAN=$PODMAN "$HERE/scripts/image-version.sh" "$IMAGE").iso}
VERSION=${VERSION:-$(PODMAN=$PODMAN "$HERE/scripts/image-version.sh" --version "$IMAGE")}
IMGREF=${IMGREF:-ghcr.io/orbylis/os-image:$VERSION}

echo ">> Building the installer live system (installs $IMGREF, packages from $ORBYLIS_REPO_IMAGE)"
$PODMAN build -f "$HERE/live/Containerfile" --build-arg "IMGREF=$IMGREF" \
    --build-arg "ORBYLIS_REPO_IMAGE=$ORBYLIS_REPO_IMAGE" --build-arg "OS_IMAGE=$IMAGE" \
    --build-arg "ORBYLIS_REPO_GPGCHECK=${ORBYLIS_REPO_GPGCHECK:-1}" --build-context "os-src=$OS_SRC" -t "$LIVE_TAG" "$HERE"

WORK=${WORK:-$(mktemp -d "$OUT/work.XXXXXX")}; mkdir -p "$WORK"
trap '[ "${KEEP_WORK:-0}" = 1 ] || $PODMAN unshare rm -rf "$WORK" 2>/dev/null || rm -rf "$WORK"' EXIT

echo ">> Exporting the live image"
$PODMAN save --format oci-archive -o "$WORK/live.tar" "$LIVE_TAG"

echo ">> Assembling the ISO (squashfs, UEFI boot)"
$PODMAN run --rm --privileged --security-opt label=disable \
    -v "$WORK":/work \
    -v "$OUT":/out \
    -v "$HERE/scripts/assemble-iso.sh":/assemble-iso.sh:ro \
    -e LIVE_TAG="$LIVE_TAG" -e ISO_NAME="$ISO_NAME" \
    quay.io/fedora/fedora:45 /assemble-iso.sh

echo ">> $OUT/$ISO_NAME"
ls -lh "$OUT/$ISO_NAME"
