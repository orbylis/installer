#!/bin/bash
# usage: prune-releases.sh <new tag> <base name, e.g. orbylis-desktop-27.0-x86_64> <downloads.json URL>
# The development version keeps one installer. Once the website offers <new tag>, every OLDER release of the same
# version (the same file names) is deleted, tag and all. Nothing is deleted if the website does not get there.
# With "-" for the URL there is nothing to wait for.
# Env: WAIT_TRIES (default 60), WAIT_SECONDS (default 20)
set -euo pipefail
tag=${1:?new tag} base=${2:?base name} url=${3:?downloads.json URL}
[[ $base =~ ^[A-Za-z0-9._-]+$ ]] || { echo "prune: odd base name: $base" >&2; exit 1; }

# "-": the website does not offer this branch's builds
offered=
[ "$url" != - ] || offered=$tag
for ((i = 0; i < ${WAIT_TRIES:-60}; i++)); do
    [ "$offered" != "$tag" ] || break
    offered=$(curl -fsS "$url?$RANDOM" | jq -r .version) || offered=
    [ "$offered" != "$tag" ] || break
    sleep "${WAIT_SECONDS:-20}"
done
if [ "$offered" != "$tag" ]; then
    echo "::warning::the website does not offer $tag yet (it has '$offered'): older releases are kept"
    exit 0
fi

releases=$(gh api --paginate "repos/$GITHUB_REPOSITORY/releases?per_page=100" --jq '.[]' | jq -s .)
old=$(jq -r --arg tag "$tag" --arg base "$base" '
    (map(select(.tag_name == $tag)) | first) as $new
    | if $new == null then error("the new release is not listed") else . end
    | .[] | select(.tag_name != $tag and .created_at <= $new.created_at)
    | select(any(.assets[]; .name | startswith($base + "."))) | .tag_name' <<<"$releases")
for t in $old; do
    echo "deleting $t"
    gh release delete "$t" -R "$GITHUB_REPOSITORY" --cleanup-tag --yes
done
