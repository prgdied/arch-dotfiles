#!/usr/bin/env bash
# Umbriel with the touch fix: scroll the overview with a finger (a plain Umbriel opens whatever the finger lands on).
# Temporary, until Umbriel has it: https://github.com/noctalia-dev/umbriel/issues/1435
#   umbriel-touch.sh status          is the fix in, and is there something to do?
#   umbriel-touch.sh install         rebuild Arch's current Umbriel with the fix and install it (asks for your password)
#   umbriel-touch.sh build DIR       only build, and run Umbriel's own tests: puts the package in DIR (for the ISO)
#   umbriel-touch.sh offer           asks, but only when an update has replaced the fixed version (rofi "Update")
# Back to the official one: sudo pacman -S umbriel
#
# How: Arch's own recipe for the version in the repos + the *.patch here that fits. 1.1.1-1 becomes 1.1.1-1.1, so the
# next official version replaces it again. Ends with 3 and changes nothing when Umbriel already has the fix or no patch
# fits any more; the official package is then the right one.
set -uo pipefail
here=$(dirname "$(realpath "$0")")
issue=1435 repo=noctalia-dev/umbriel
work=${XDG_CACHE_HOME:-$HOME/.cache}/umbriel-touch
skipped=${XDG_STATE_HOME:-$HOME/.local/state}/umbriel-touch-skipped

say() { printf '\e[1;34m==>\e[0m %s\n' "$*"; }
die() { printf '\e[1;31m==>\e[0m %s\n' "$*" >&2; exit 1; }
useless() { say "$*"; say "Keeping the official Umbriel."; cd /; rm -rf "$work"; exit 3; }

official() { LC_ALL=C pacman -Si umbriel 2>/dev/null | sed -n 's/^Version *: //p' | head -1; }
installed() { pacman -Q umbriel 2>/dev/null | cut -d' ' -f2; }
fixed() { [[ ${1##*-} == *.* ]]; }          # our builds have a release number like 2.1

build() {   # OUT_DIR [notests]
    local out ver src p fit='' closed
    ver=$(official); [[ -n $ver ]] || die "No umbriel in the package databases (sudo pacman -Sy)."
    for p in git makepkg patch curl; do command -v $p >/dev/null || die "$p is missing (sudo pacman -S --needed base-devel git)."; done
    mkdir -p "$1" && out=$(realpath "$1") || exit 1
    rm -rf "$work"; mkdir -p "$work"/{gnupg,build,src}; chmod 700 "$work/gnupg"

    say "Umbriel $ver: getting Arch's recipe and the source"
    git -c advice.detachedHead=false clone -q --depth 1 --branch "${ver/:/-}" \
        https://gitlab.archlinux.org/archlinux/packaging/packages/umbriel.git "$work/recipe" 2>/dev/null || die "Couldn't get Arch's recipe for $ver."
    cd "$work/recipe" || exit 1
    # the developers' keys come with the recipe; kept apart from your own
    export GNUPGHOME=$work/gnupg PKGDEST=$out SRCDEST=$work/src BUILDDIR=$work/build
    gpg -q --import keys/pgp/*.asc 2>/dev/null
    sed -i -E 's/^pkgrel=([0-9]+)$/pkgrel=\1.1/' PKGBUILD
    grep -qE '^pkgrel=[0-9]+\.1$' PKGBUILD || die "Arch's recipe looks different now; this script needs an update."
    echo "options+=('!debug')" >> PKGBUILD
    # On your own PC without the tests: they take most of the building, and some depend on the machine (they fail
    # when you have an Umbriel config, or on some graphics drivers)
    if [[ ${2:-} == notests ]]; then
        sed -i 's/arch-meson /arch-meson -Dtests=disabled /' PKGBUILD
        echo 'check() { :; }' >> PKGBUILD
    fi
    makepkg -od --noconfirm >"$work/log" 2>&1 || { tail -15 "$work/log"; die "Couldn't get the source (log: $work/log)."; }
    src=$(find "$work/build" -maxdepth 8 -path '*/src/overview/overview.cpp' -printf '%h\n' | head -1); src=${src%/src/overview}
    [[ -f $src/meson.build ]] || die "The source looks different now; this script needs an update."

    # already in? Either our own change, or the issue was solved before this version was made
    for p in "$here"/*.patch; do
        patch -d "$src" -RNp1 --dry-run -i "$p" >/dev/null 2>&1 && useless "Umbriel $ver has the touch fix itself."
    done
    closed=$(curl -fsSm 10 "https://api.github.com/repos/$repo/issues/$issue" 2>/dev/null | python3 -I -c '
import json, sys, datetime
d = json.load(sys.stdin)
if d.get("state_reason") == "completed": print(int(datetime.datetime.fromisoformat(d["closed_at"].replace("Z", "+00:00")).timestamp()))' 2>/dev/null)
    [[ -n $closed ]] && (( closed < $(git -C "$src" log -1 --format=%ct 2>/dev/null || echo 0) )) \
        && useless "Umbriel's developers solved the touch issue before $ver."

    for p in "$here"/*.patch; do
        patch -d "$src" -Np1 --dry-run -i "$p" >/dev/null 2>&1 && { fit=$p; break; }
    done
    [[ -n $fit ]] || useless "The touch fix doesn't fit Umbriel $ver any more (its code changed)."
    patch -d "$src" -Np1 -i "$fit" >>"$work/log" || die "Applying ${fit##*/} failed."

    say "Building with ${fit##*/} (minutes on a fast PC, much longer on a small tablet)"
    local limit=()                          # Ninja has no setting for the number of jobs, but it counts the CPUs it may use
    [[ -n ${CMAKE_BUILD_PARALLEL_LEVEL:-} ]] && (( CMAKE_BUILD_PARALLEL_LEVEL < $(nproc) )) && limit=(taskset -c "0-$((CMAKE_BUILD_PARALLEL_LEVEL - 1))")
    sudo true || die "Needs sudo for the build tools."
    "${limit[@]}" makepkg -efsr --noconfirm >>"$work/log" 2>&1 || { tail -25 "$work/log"; die "Building failed (log: $work/log). The installed Umbriel is unchanged."; }
    package=$(find "$out" -maxdepth 1 -name "umbriel-${ver#*:}.1-*.pkg.tar.*" ! -name '*.sig' | head -1)
    [[ -n $package ]] || die "No package came out (log: $work/log)."
    cd / && rm -rf "$work"
}

install_it() {
    local out; out=$(mktemp -d /var/tmp/umbriel-touch.XXXX); trap "rm -rf '$out'" EXIT
    build "$out" notests
    sudo pacman -U --noconfirm "$package" || die "Installing failed."
    rm -f "$skipped"
    say "Done: Umbriel $(installed). It is used from your next login."
}

case ${1:-status} in
    status)
        i=$(installed); o=$(official)
        [[ -n $i ]] || { echo "Umbriel isn't installed."; exit; }
        if fixed "$i"; then echo "Umbriel $i: has the touch fix."; else echo "Umbriel $i: official version, without our touch fix."; fi
        [[ $(vercmp "${o:-0}" "$i") -gt 0 ]] && echo "$o is available; updating replaces this one."
        exit 0 ;;
    build) build "${2:?usage: umbriel-touch.sh build DIR}"; echo "$package" ;;
    install) install_it ;;
    offer)
        i=$(installed)
        [[ -n $i && $i == "$(official)" && $i != "$(cat "$skipped" 2>/dev/null)" ]] || exit 0
        echo; echo "Umbriel $i is the official version: its overview can't be scrolled by finger."
        read -rp "Rebuild it with the touch fix (minutes on a fast PC, much longer on a small tablet)? [Y/n] " a
        if [[ ${a,,} == n* ]]; then
            mkdir -p "${skipped%/*}"; echo "$i" > "$skipped"; echo "Not asking again for this version."; exit 0
        fi
        ( install_it ); rc=$?
        [[ $rc == 3 ]] && { mkdir -p "${skipped%/*}"; echo "$i" > "$skipped"; }
        exit 0 ;;
    *) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
