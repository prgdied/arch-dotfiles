#!/bin/sh
# ~/Games: one place for ROMs, saves, states and BIOS files of every emulator.
# Emulators that can't be pointed elsewhere get symlinks into it.
# Runs on chezmoi apply whenever this file changes; never moves or deletes anything.
G="$HOME/Games"
for d in \
    roms/gb roms/gbc roms/gba roms/nds roms/n64 roms/snes roms/nes roms/genesis \
    roms/psp roms/dreamcast roms/gc roms/wii \
    saves/pokedaisy saves/retroarch saves/dolphin/GC saves/dolphin/Wii \
    states/pokedaisy states/retroarch bios
do
    mkdir -p "$G/$d"
done

# link TARGET LINK: only where nothing exists yet (an emulator that already made
# its own folder keeps it; move it into ~/Games by hand to switch)
link() {
    if [ -e "$2" ] || [ -L "$2" ]; then
        [ "$(readlink "$2")" = "$1" ] || echo "games-folders: $2 already exists, left as is (move it to $1 to use ~/Games)"
        return 0
    fi
    mkdir -p "$(dirname "$2")" && ln -s "$1" "$2"
}
link "$G/saves/dolphin/GC"  "$HOME/.local/share/dolphin-emu/GC"
link "$G/saves/dolphin/Wii" "$HOME/.local/share/dolphin-emu/Wii"
link "$G/saves/pokedaisy"   "$HOME/.local/share/pokedaisy/data/saves"
link "$G/states/pokedaisy"  "$HOME/.local/share/pokedaisy/data/states"
