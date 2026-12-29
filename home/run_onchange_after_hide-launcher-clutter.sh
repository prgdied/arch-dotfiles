#!/bin/sh
# Hide app-menu (rofi) entries that come with dependencies and aren't apps you open.
# Copies each system .desktop file to ~/.local/share/applications with NoDisplay=true,
# so the program still works (file pickers, "open folder", D-Bus activation), it just
# isn't listed. Delete a copy there to show the app again.
#   lstopo                hwloc's CPU-topology viewer (dependency of onetbb)
#   org.gnome.Nautilus    GNOME Files: required by the GNOME file-picker portal
#   footclient/foot-server  foot's server mode (we use plain foot)
#   qv4l2/qvidcap         webcam test tools from v4l-utils
#   cups                  CUPS' web page; printers are in "Print Settings" (only hidden when that is there)
#   rofi/rofi-theme-selector  rofi itself (opened from the bar / keybinds)
dir="$HOME/.local/share/applications"
mkdir -p "$dir"
cups=; [ -f /usr/share/applications/system-config-printer.desktop ] && cups=cups
for name in $cups lstopo org.gnome.Nautilus footclient foot-server qv4l2 qvidcap rofi rofi-theme-selector; do
    src="/usr/share/applications/$name.desktop"
    dst="$dir/$name.desktop"
    [ -f "$src" ] || continue
    grep -q '^NoDisplay=true' "$dst" 2>/dev/null && continue
    # NoDisplay goes in the [Desktop Entry] group, right after its header
    sed '0,/^\[Desktop Entry\]/s//[Desktop Entry]\nNoDisplay=true/' "$src" > "$dst"
done
