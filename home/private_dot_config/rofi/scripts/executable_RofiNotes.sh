#!/usr/bin/env bash
# Configuration
folder="$HOME/Documents/Notes/"
mkdir -p "$folder"

# foot as before (a normal tiled window), else whatever terminal ~/scripts/rofi/lib/open-window finds
launch_note() {
    local ed; ed=$(command -v nvim || command -v "${EDITOR:-vi}" || echo vi)
    if [[ -n $WAYLAND_DISPLAY ]] && command -v foot >/dev/null; then
        setsid foot "$ed" "$1" >/dev/null 2>&1 &
    else
        setsid ~/scripts/rofi/lib/open-window -s 1000x700 "${1##*/}" "$ed" "$1" >/dev/null 2>&1 &
    fi
    disown
}

# When rofi calls with no args, list options
if [[ -z "$*" ]]; then
    echo "New note (timestamp)"
    cd "$folder" || exit 1
    # unsorted notes first, then the ones in folders (not the generated Systems / Repos / Topics pages)
    find . -maxdepth 1 -name "*.md" -type f -printf "%f\n" 2>/dev/null | sort -r
    find . -mindepth 2 -name "*.md" -type f -not -path "*/.*" -not -path "./Computers/Systems/*" \
        -not -path "./Computers/Repos/*" -not -path "./*/Topics/*" -printf "%P\n" 2>/dev/null | sort
    exit 0
fi

# Handle selection
choice="$*"

# Special case for timestamp note
if [[ "$choice" == "New note (timestamp)" ]]; then
    name="$(date +%F_%H-%M-%S)"
    launch_note "$folder$name.md"
    exit 0
fi

# Check if the selected note exists (existing note)
if [[ -f "$folder$choice" ]]; then
    launch_note "$folder$choice"
    exit 0
fi

# Create new note with typed name
name=$(echo "$choice" | tr -d '/\\' | tr ' ' '_')
name="${name%.md}"  # Remove .md if user added it
launch_note "$folder$name.md"
exit 0
