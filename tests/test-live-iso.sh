#!/bin/bash
# The live system: built from the signed package repository, pinned by digest, and carrying the OS image's trust.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $1" >&2; exit 1; }
containerfile="$root/live/Containerfile"

mkdir -p "$tmp/bin" "$tmp/os/ci" "$tmp/os/rootfs/etc/containers/registries.d" "$tmp/os/rootfs/usr/share/orbylis/keys"
touch "$tmp/os/ci/write-orbylis-repo.sh" "$tmp/os/rootfs/etc/containers/policy.json" \
    "$tmp/os/rootfs/etc/containers/registries.d/orbylis.yaml" "$tmp/os/rootfs/usr/share/orbylis/keys/orbylis-packages.gpg"
digest=sha256:$(printf 'c%.0s' $(seq 64))
cat > "$tmp/bin/skopeo" <<'FAKE'
#!/bin/bash
echo "$DIGEST"
FAKE
cat > "$tmp/bin/podman" <<'FAKE'
#!/bin/bash
echo "$*" >> "$LOG"
[ "$1" != build ] || exit 42   # far enough: only the build's arguments are checked
FAKE
chmod +x "$tmp/bin/"*
build() { : > "$tmp/log"; DIGEST=$digest LOG="$tmp/log" PATH="$tmp/bin:$PATH" PODMAN=podman PULL=0 ISO_NAME=x.iso VERSION=27.0 \
    "$root/scripts/build-live-iso.sh" "$tmp/out" >/dev/null 2>"$tmp/err"; }

status=0; OS_SRC="$tmp/os" build || status=$?
[ "$status" = 42 ] || { cat "$tmp/err" >&2; fail "did not get to the build"; }
grep -q -- "--build-arg ORBYLIS_REPO_IMAGE=ghcr.io/orbylis/orbylis-repo@$digest " "$tmp/log" || fail "the repository is not pinned by digest"
grep -q -- "--build-context os-src=$tmp/os " "$tmp/log" || fail "the os-image checkout is not given to the build"
status=0; OS_SRC="$tmp/os" ORBYLIS_REPO_IMAGE=ghcr.io/orbylis/orbylis-repo:27.0 build || status=$?
grep -q -- "ORBYLIS_REPO_IMAGE=ghcr.io/orbylis/orbylis-repo@$digest " "$tmp/log" || fail "a release's repository is not pinned"
if OS_SRC="$tmp/none" build; then fail "built without an os-image checkout"; fi
! grep -q '^build' "$tmp/log" || fail "started a build without an os-image checkout"

code="$(grep -v '^[[:space:]]*#' "$containerfile")"
! grep -qE 'pantheon-repo|PANTHEON|gpgcheck=0\\n' <<<"$code" || fail "the abandoned unsigned repository is still used"
! grep -rq 'pantheon-repo' "$root/scripts" "$root/.github" "$root/Makefile" || fail "pantheon-repo is still referred to"
grep -q 'from=os-src,source=ci' <<<"$code" && grep -q '/ci/write-orbylis-repo.sh' <<<"$code" || fail "not set up by os-image's script"
for file in etc/containers/policy.json etc/containers/registries.d/orbylis.yaml usr/share/orbylis/keys/; do
    grep -qE "^COPY --from=os-src rootfs/$file " <<<"$code" || fail "the live system does not get $file"
done
for check in orbylis-os.pub orbylis-os-backup.pub orbylis-models.pub 'default\[0\].type == "reject"' 'use-sigstore-attachments: true'; do
    grep -q "$check" <<<"$code" || fail "the build does not assert $check"
done
echo "test-live-iso: ok"
