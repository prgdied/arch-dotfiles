#!/bin/sh
# Install or update Pokedaisy (GB / GBC / GBA / DS) into ~/.local/share/pokedaisy/app.
#   install-pokedaisy.sh                 download the latest Linux build from pokedaisy.com
#   install-pokedaisy.sh FILE.zip        use a downloaded pokedaisy-linux-x86_64.zip
# Saves and states are not in the app folder (they live in ~/Games), so updating is safe.
set -eu
APP="$HOME/.local/share/pokedaisy/app"
SITE="https://pokedaisy.com"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

zip=${1:-}
version=""
if [ -z "$zip" ]; then
    path=$(curl -fsSL -m 20 "$SITE/" | grep -o '/dl/v[0-9.]*/pokedaisy-linux-x86_64\.zip' | head -1)
    [ -n "$path" ] || { echo "Couldn't find the download link on $SITE"; exit 1; }
    echo "Downloading $SITE$path"
    curl -fsSL -m 300 -o "$tmp/pokedaisy.zip" "$SITE$path"
    zip="$tmp/pokedaisy.zip"
    version=$(echo "$path" | grep -o 'v[0-9.]*[0-9]')
fi

mkdir -p "$tmp/x"
bsdtar -xf "$zip" -C "$tmp/x"
bin=$(find "$tmp/x" -maxdepth 3 -type f -name pokedaisy-linux | head -1)
[ -n "$bin" ] || { echo "$zip has no pokedaisy-linux binary"; exit 1; }
src=$(dirname "$bin")
rm -rf "$src/roms" "$src/saves" "$src/states" "$src/launch.sh" "$src/launch.log"   # handheld launcher bits

rm -rf "$APP.new" && mkdir -p "$(dirname "$APP")" && cp -a "$src" "$APP.new"
rm -rf "$APP" && mv "$APP.new" "$APP"
chmod +x "$APP/pokedaisy-linux"
[ -n "$version" ] && echo "$version" > "$APP/VERSION"
echo "Pokedaisy ${version:-} installed in $APP"
