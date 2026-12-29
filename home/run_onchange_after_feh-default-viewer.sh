#!/bin/sh
# Make feh-dir.desktop (scripts/feh-open.sh: opens the image with its whole folder) the
# default image viewer, replacing Dolphin's "Open with → feh" entries (feh-N.desktop,
# plain `feh FILE`, which can't flip to the next image). Rerun: bump the version below.
# version 1
command -v feh >/dev/null || exit 0
command -v xdg-mime >/dev/null || exit 0
for t in image/jpeg image/png image/webp image/gif image/bmp image/tiff; do
    xdg-mime default feh-dir.desktop "$t"
done
command -v update-desktop-database >/dev/null && update-desktop-database "$HOME/.local/share/applications" 2>/dev/null
exit 0
