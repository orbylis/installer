#!/bin/bash
# scripts/verify-image.sh against a fake registry and cosign: what an installer may be built from.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/keys"
echo primary > "$tmp/keys/orbylis-os.pub"; echo backup > "$tmp/keys/orbylis-os-backup.pub"
good=sha256:$(printf 'a%.0s' $(seq 64)); other=sha256:$(printf 'b%.0s' $(seq 64))
cat > "$tmp/bin/skopeo" <<'FAKE'
#!/bin/bash
# skopeo inspect --no-tags --format {{.Digest}} docker://<ref>
case "${!#}" in
    docker://ghcr.io/orbylis/os-image:latest | docker://ghcr.io/orbylis/os-image:20270101) echo "$GOOD" ;;
    docker://ghcr.io/orbylis/os-image:20261231) echo "$OTHER" ;;
    *) exit 1 ;;
esac
FAKE
cat > "$tmp/bin/cosign" <<'FAKE'
#!/bin/bash
echo "$*" >> "$LOG"
[ "$1" = verify ] && [ "$2" = --key ] && [ "$(cat "$3")" = "${SIGNED_BY:-none}" ]
FAKE
chmod +x "$tmp/bin/"*
fail() { echo "FAIL: $1" >&2; exit 1; }
run() { # image tag digest
    : > "$tmp/log"
    out="$(LOG="$tmp/log" GOOD=$good OTHER=$other PATH="$tmp/bin:$PATH" IMAGE="$1" IMAGE_TAG="$2" IMAGE_DIGEST="$3" \
        "$root/scripts/verify-image.sh" "$tmp/keys" 2>"$tmp/err")"
}
name=ghcr.io/orbylis/os-image
pinned="PINNED_IMAGE=$name@$good
PINNED_DIGEST=$good"

export SIGNED_BY=primary
run "$name@$good" 20270101 "$good" || { cat "$tmp/err" >&2; fail "refused what os-image dispatches"; }
[ "$out" = "$pinned" ] || fail "printed: $out"
grep -q "^verify --key .*/orbylis-os.pub $name@$good\$" "$tmp/log" || fail "the digest was not verified"
run "$name:latest" manual "" || fail "refused a run by hand"
[ "$out" = "$pinned" ] || fail "a tag was not pinned: $out"
SIGNED_BY=backup run "$name:latest" manual "" || fail "refused the backup key"

if run "$name@$good" 20261231 "$good"; then fail "accepted a tag that is another image"; fi
if run "$name@$good" missing "$good"; then fail "accepted a tag the registry does not have"; fi
if run "$name@$good" 20270101 "$other"; then fail "accepted a digest that is not the image's"; fi
if run "$name:latest" manual "$other"; then fail "accepted a digest that is not the tag's"; fi
if run "ghcr.io/evil/os-image@$good" manual ""; then fail "accepted another repository"; fi
if SIGNED_BY=stranger run "$name@$good" 20270101 "$good"; then fail "accepted an image our keys did not sign"; fi
[ -z "$out" ] || fail "printed a refused image"

# The workflow verifies before it pulls or runs anything of the image
wf="$root/.github/workflows/build-images.yml"
verify=$(grep -n 'scripts/verify-image.sh' "$wf" | head -1 | cut -d: -f1)
pull=$(grep -n 'podman pull' "$wf" | head -1 | cut -d: -f1)
[ -n "$verify" ] && [ "$verify" -lt "$pull" ] || fail "the workflow does not verify before pulling"
if sed -n "$pull,\$p" "$wf" | grep -E '\$\{?IMAGE\b'; then fail "a step after the check uses the image as it was asked for"; fi
echo "test-verify-image: ok"
