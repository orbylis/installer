#!/bin/bash
# prune-releases.sh with stand-in gh and curl
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat > "$tmp/releases.json" <<'JSON'
[{"tag_name":"new","created_at":"2027-01-03T00:00:00Z","assets":[{"name":"orbylis-desktop-27.1-x86_64.iso"}]},
 {"tag_name":"newer","created_at":"2027-01-04T00:00:00Z","assets":[{"name":"orbylis-desktop-27.1-x86_64.iso"}]},
 {"tag_name":"old","created_at":"2027-01-02T00:00:00Z","assets":[{"name":"orbylis-desktop-27.1-x86_64.iso.part00"}]},
 {"tag_name":"stable","created_at":"2027-01-01T00:00:00Z","assets":[{"name":"orbylis-desktop-27.0-x86_64.iso"}]}]
JSON
cat > "$tmp/bin/gh" <<EOF2
#!/bin/sh
if [ "\$1" = api ]; then jq -c '.[]' "$tmp/releases.json"; else echo "\$3" >> "$tmp/deleted"; fi
EOF2
cat > "$tmp/bin/curl" <<EOF2
#!/bin/sh
cat "$tmp/site.json"
EOF2
chmod +x "$tmp/bin/"*
run() { : > "$tmp/deleted"; PATH="$tmp/bin:$PATH" GITHUB_REPOSITORY=orbylis/installer WAIT_TRIES=2 WAIT_SECONDS=0 \
    "$here/scripts/prune-releases.sh" new orbylis-desktop-27.1-x86_64 "${1:-https://example.invalid/downloads.json}" >/dev/null; }
expect() { [ "$(cat "$tmp/deleted")" = "$1" ] || { echo "FAIL $2: deleted '$(cat "$tmp/deleted")'"; exit 1; }; }

echo '{"version":"old"}' > "$tmp/site.json"; run; expect "" "the website still offers the old one"
echo 'not json' > "$tmp/site.json"; run; expect "" "the website is broken"
echo '{"version":"new"}' > "$tmp/site.json"; run; expect "old" "only older releases of the same version"
echo '{"version":"stable"}' > "$tmp/site.json"; run -; expect "old" "a branch the website does not offer"
echo PASS
