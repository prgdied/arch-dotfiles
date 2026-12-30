#!/usr/bin/env bash
# Put the free books from list.txt into a folder: get-guides.sh DIR [FROM_DIR]
# Files that are there already (or in FROM_DIR, e.g. the offline ISO) aren't downloaded again; every file is checked
# against its sha256 (or, for "pdf" in the list, that it is a PDF). A book that can't be had is skipped with a message (exit code 1), the rest still arrives.
set -uo pipefail
here=$(dirname "$(realpath "$0")"); dir=${1:?usage: get-guides.sh DIR [FROM_DIR]}; from=${2:-}
mkdir -p "$dir" || exit 1
ok() {
    [[ -f $1 ]] || return 1
    if [[ $2 == pdf ]]; then [[ $(head -c 5 "$1") == %PDF- ]]; else [[ $(sha256sum < "$1") == "$2  -" ]]; fi
}
missing=0
while IFS='|' read -r name sum url; do
    [[ -z $name || $name == \#* ]] && continue
    ok "$dir/$name" "$sum" && continue
    if [[ -n $from ]] && ok "$from/$name" "$sum"; then cp "$from/$name" "$dir/$name"; continue; fi
    if [[ ${GUIDES_OFFLINE:-no} != yes ]] && curl -fsSL --retry 2 --connect-timeout 15 --max-time 180 -o "$dir/.part" "$url" && ok "$dir/.part" "$sum"; then
        mv "$dir/.part" "$dir/$name"; chmod 644 "$dir/$name"
    else
        rm -f "$dir/.part"; echo "guide not available (or changed at its source): $name" >&2; missing=1
    fi
done < "$here/list.txt"
exit $missing
