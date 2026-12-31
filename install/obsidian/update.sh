#!/usr/bin/env bash
# Maintainer tool, not run by the installer: refresh the plugins and pages of the starter vault (vault/).
#   install/obsidian/update.sh            the versions pinned below
#   install/obsidian/update.sh --latest   the newest releases; prints the new pins to paste here
# Each file must match the checksum GitHub publishes with the release.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")"
PLUGINS=(
    "omnisearch scambier/obsidian-omnisearch 1.33.1"
    "homepage mirnovov/obsidian-homepage 4.6.1"
)
for line in "${PLUGINS[@]}"; do
    read -r id repo ver <<<"$line"
    api=https://api.github.com/repos/$repo/releases/tags/$ver
    [[ ${1:-} == --latest ]] && api=https://api.github.com/repos/$repo/releases/latest
    rel=$(curl -fsSL "$api")
    dir=vault/.obsidian/plugins/$id; mkdir -p "$dir"
    python3 -I -c '
import hashlib, json, sys, urllib.request
rel, folder = json.loads(sys.argv[1]), sys.argv[2]
want = ("main.js", "manifest.json", "styles.css")
files = {}
for a in rel["assets"]:
    if a["name"] in want:
        data = urllib.request.urlopen(a["browser_download_url"], timeout=60).read()
        if a["digest"] != "sha256:" + hashlib.sha256(data).hexdigest():
            sys.exit(a["name"] + ": wrong checksum, nothing changed")
        files[a["name"]] = data
if "main.js" not in files or "manifest.json" not in files:
    sys.exit("release is incomplete, nothing changed")
for name, data in files.items():
    open(folder + "/" + name, "wb").write(data)
' "$rel" "$dir"
    tag=$(python3 -I -c 'import json,sys; print(json.loads(sys.argv[1])["tag_name"])' "$rel")
    curl -fsSL -H 'Accept: application/vnd.github.raw' "https://api.github.com/repos/$repo/license?ref=$tag" -o "$dir/LICENSE"
    echo "    \"$id $repo $tag\""
done
# the pages (only in the private repo, where the generator lives)
gen=../../tools/obsidian/system-map.py
[[ ! -x $gen ]] || PYTHONDONTWRITEBYTECODE=1 "$gen" --vault vault --topics topics.toml --pages-only
