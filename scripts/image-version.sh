#!/bin/bash
# Print the release name of an os-image, e.g. "orbylis-desktop-27.0-x86_64", taken from VERSION_ID in the
# image's /usr/lib/os-release (written by the orbylis-release package) so it never needs editing by hand.
#   scripts/image-version.sh [image]            -> orbylis-desktop-27.0-x86_64
#   scripts/image-version.sh --version [image]  -> 27.0
set -euo pipefail
ONLY_VERSION=0
if [ "${1:-}" = "--version" ]; then ONLY_VERSION=1; shift; fi
IMAGE=${1:-${IMAGE:-ghcr.io/orbylis/os-image:latest}}
PODMAN=${PODMAN:-podman}
VERSION=${VERSION:-$($PODMAN run --rm --pull=never --entrypoint cat "$IMAGE" /usr/lib/os-release 2>/dev/null \
    | sed -n 's/^VERSION_ID=//p' | tr -d '"')}
[ -n "$VERSION" ] || { echo "cannot read VERSION_ID from $IMAGE (pull it first, or set VERSION)" >&2; exit 1; }
if [ "$ONLY_VERSION" = 1 ]; then echo "$VERSION"; else echo "orbylis-desktop-$VERSION-$(uname -m)"; fi
