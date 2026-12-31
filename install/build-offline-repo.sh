#!/usr/bin/env bash
# Build a local pacman repo containing every package install.sh can need:
# official packages (full dependency closure, all GPU/CPU/VM variants) plus
# pre-built AUR packages. install.sh uses it automatically when it finds
# $OFFLINE_REPO/offline.db, so installs need no network and no compiling.
#
#   install/build-offline-repo.sh REPO_DIR        (needs: docker, repo-add, curl)
#
# Re-running updates the repo: existing package files are reused, AUR packages
# are rebuilt only when missing (FORCE_AUR=1 rebuilds them all).
set -Eeuo pipefail

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PKG="$SRC/packages"
REPO=$(realpath -m "${1:?usage: build-offline-repo.sh REPO_DIR}")
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$REPO"

info() { printf '\e[1;34m==>\e[0m %s\n' "$*"; }
pk()   { grep -h -v -e '^\s*#' -e '^\s*$' "$@"; }

# Hardware variants install.sh may add (see "hardware detection" there).
HW=(amd-ucode intel-ucode linux-firmware-marvell fprintd mesa lib32-mesa vulkan-radeon lib32-vulkan-radeon
    vulkan-intel lib32-vulkan-intel intel-media-driver
    nvidia-open-dkms nvidia-utils lib32-nvidia-utils libva-nvidia-driver vulkan-swrast lib32-vulkan-swrast
    qemu-guest-agent spice-vdagent virtualbox-guest-utils open-vm-tools)

# ---------------------------------------------------------------- fresh sync databases
mirror=$(grep -m1 -E '^\s*Server\s*=' /etc/pacman.d/mirrorlist | sed -E 's/^\s*Server\s*=\s*//')
info "Mirror: $mirror"
mkdir -p "$WORK/db/sync" "$WORK/root"
cat > "$WORK/pacman.conf" <<EOF
[options]
Architecture = x86_64
SigLevel = Never
[core]
Server = $mirror
[extra]
Server = $mirror
[multilib]
Server = $mirror
EOF
for r in core extra multilib; do
    url=${mirror//\$repo/$r}; url=${url//\$arch/x86_64}
    curl -fsSL -o "$WORK/db/sync/$r.db" "$url/$r.db"
done

resolve() {  # print download URLs for the full closure of the given packages on an empty system
    pacman -Sp --noconfirm --config "$WORK/pacman.conf" --dbpath "$WORK/db" --root "$WORK/root" "$@" 2>&1 \
        | grep -E '^(https?|ftp|file)://' || true   # file:// = already in this machine's pacman cache
}
download() {  # fetch URLs (stdin) into $REPO: copy file:// from the local cache, curl the rest
    sort -u | while read -r u; do f=${u##*/}; [[ -f "$REPO/$f" ]] || echo "$u"; done > "$WORK/get"
    { grep '^file://' "$WORK/get" || true; } | sed 's|^file://||' | xargs -r cp -t "$REPO" --
    { grep -v '^file://' "$WORK/get" || true; } \
        | xargs -r -P 8 -I{} sh -c 'curl -fsSL --retry 3 -o "$1/$(basename "$2").part" "$2" && mv "$1/$(basename "$2").part" "$1/$(basename "$2")"' _ "$REPO" {}
}

# ---------------------------------------------------------------- official packages
info "Resolving official packages"
{
    resolve $(pk "$PKG/base.txt" "$PKG"/desktop{,-niri,-umbriel}.txt "$PKG/snapshots.txt" "$PKG/apps.txt")
    for h in "${HW[@]}"; do resolve "$h"; done   # one at a time: variants may conflict with each other
} > "$WORK/urls"
info "$(sort -u "$WORK/urls" | wc -l) packages, downloading new ones"
download < "$WORK/urls"

# ---------------------------------------------------------------- AUR packages (clean container)
mapfile -t AUR < <(pk "$PKG/desktop-aur.txt" "$PKG/apps-aur.txt" | sed 's/^yay$/yay-bin/')
todo=()
for p in "${AUR[@]}"; do
    if [[ "${FORCE_AUR:-0}" == 1 ]] || ! compgen -G "$REPO/$p-[0-9r]*.pkg.tar.zst" >/dev/null; then todo+=("$p"); fi
done
if (( ${#todo[@]} )); then
    # split packages live in one AUR repo (package base), e.g. skwd-wall-v2-bin -> skwd-suite-bin
    q=$(printf '&arg[]=%s' "${todo[@]}")
    bases=$(curl -fsSL "https://aur.archlinux.org/rpc/v5/info?${q#&}" | python3 -c '
import json,sys
r=json.load(sys.stdin)["results"]; seen=[]
for p in r:
    if p["PackageBase"] not in seen: seen.append(p["PackageBase"])
print(" ".join(seen))')
    info "Building AUR package bases in a clean Arch container: $bases"
    docker run --rm -v "$REPO":/repo -e BASES="$bases" -e HOST_ID="$(id -u):$(id -g)" archlinux:latest bash -c '
        set -e
        sed -i "/^#\[multilib\]/,/^#Include/ s/^#//" /etc/pacman.conf
        # lib32-glibc/lib32-gcc-libs: lsfg-vk builds its 32-bit layer with -m32 but does not list them
        pacman -Syu --noconfirm --needed base-devel git openssl-3 lib32-glibc lib32-gcc-libs >/dev/null
        useradd -m b; echo "b ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/b
        echo "OPTIONS=(strip docs !libtool !staticlibs emptydirs zipman purge !debug lto)" > /etc/makepkg.conf.d/zz-nodebug.conf
        # AUR packages built earlier (this run or before) are served from a local repo inside the
        # container, so AUR packages that depend on other AUR packages resolve with makepkg -s.
        mkdir -p /aurlocal; chown b: /aurlocal
        for f in /repo/*.pkg.tar.zst; do
            bsdtar -xOf "$f" .PKGINFO 2>/dev/null | grep -q "^packager = Unknown Packager" && ln -sf "$f" /aurlocal/
        done
        repo-add -q /aurlocal/aurlocal.db.tar.gz /aurlocal/*.pkg.tar.zst 2>/dev/null || repo-add -q /aurlocal/aurlocal.db.tar.gz
        printf "[aurlocal]\nSigLevel = Optional TrustAll\nServer = file:///aurlocal\n" >> /etc/pacman.conf
        pacman -Sy >/dev/null
        build() {  # $1 = package base: build only, then publish to /repo and the local repo
            su b -c "cd ~ && rm -rf $1 && git clone -q https://aur.archlinux.org/$1.git && cd $1 && \
                for k in \$(source PKGBUILD; echo \${validpgpkeys[@]}); do \
                    gpg -q --keyserver hkps://keyserver.ubuntu.com --recv-keys \$k || gpg -q --recv-keys \$k || true; done; \
                OPENSSL_INCLUDE_DIR=/usr/include/openssl-3 OPENSSL_LIB_DIR=/usr/lib/openssl-3 \
                makepkg -s --noconfirm --needed >/tmp/$1.log 2>&1" || return 1
            cp /home/b/$1/*.pkg.tar.zst /repo/
            for f in /home/b/$1/*.pkg.tar.zst; do ln -sf "/repo/${f##*/}" /aurlocal/; repo-add -q /aurlocal/aurlocal.db.tar.gz "/aurlocal/${f##*/}"; done
            pacman -Sy >/dev/null
        }
        left=($BASES)
        while ((${#left[@]})); do        # retry failures while progress is made (AUR deps on AUR pkgs)
            failed=()
            for b in "${left[@]}"; do echo "---- $b"; build "$b" || failed+=("$b"); done
            ((${#failed[@]} < ${#left[@]})) || break
            left=("${failed[@]}")
        done
        chown "$HOST_ID" /repo/*.pkg.tar.zst
        for b in "${failed[@]}"; do echo "==== $b failed:"; tail -15 /tmp/$b.log; done
        [ ${#failed[@]} -eq 0 ] || { echo "FAILED: ${failed[*]}"; exit 1; }
    '
fi

# ---------------------------------------------------------------- Umbriel with the touch fix
# Temporary (home/scripts/umbriel/touch-fix): Arch's current Umbriel + our patch, rebuilt only for a new version.
# Exit code 3 = Umbriel has the fix itself or the patch no longer fits: then the ISO gets the official package.
FIX="$SRC/../home/scripts/umbriel/touch-fix"
if [[ -d $FIX ]]; then
    u=$(sed -n 's|.*/\(umbriel-[0-9][^/]*\)$|\1|p' "$WORK/urls" | sort -u | tail -n1)    # no grep -m1: SIGPIPE + pipefail ended the script
    [[ -n $u ]] || { echo "FAILED: no umbriel in the resolved packages"; exit 1; }
    fixed="${u%-x86_64*}.1-x86_64.pkg.tar.zst"
    if [[ -f $REPO/$fixed || $(cat "$REPO/umbriel-touch.unfit" 2>/dev/null) == "$u $(cat "$FIX"/* | sha256sum)" ]]; then
        info "Umbriel touch fix up to date ($(ls "$REPO" | grep -xF "$fixed" || echo "official package"))"
    else
        info "Building $fixed"
        find "$REPO" -maxdepth 1 -name 'umbriel-[0-9]*-*.1-x86_64.pkg.tar.zst' -delete      # ours, for older versions
        rc=0; docker run --rm -v "$REPO":/repo -v "$(realpath "$FIX")":/fix:ro -e HOST_ID="$(id -u):$(id -g)" archlinux:latest bash -c '
            pacman -Syu --noconfirm --needed base-devel git python >/dev/null || exit 1
            useradd -m b; echo "b ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/b
            install -d -o b /out; cp -r /fix /tmp/fix
            su b -c "bash /tmp/fix/*umbriel-touch.sh build /out" || exit $?
            chown "$HOST_ID" /out/*.zst; cp -p /out/*.zst /repo/' || rc=$?
        if (( rc == 3 )); then echo "$u $(cat "$FIX"/* | sha256sum)" > "$REPO/umbriel-touch.unfit"
        elif (( rc )); then echo "FAILED: Umbriel touch fix (exit $rc)"; exit 1; fi
    fi
fi

# runtime dependencies of the AUR packages must be in the repo too
info "Resolving runtime dependencies of AUR packages"
for f in "$REPO"/*.pkg.tar.zst; do
    bsdtar -xOf "$f" .PKGINFO 2>/dev/null | grep -q '^packager = Unknown Packager' || continue   # locally built only
    bsdtar -xOf "$f" .PKGINFO | sed -n 's/^depend = //p' | sed -E 's/[<>=].*//'
done | sort -u > "$WORK/aurdeps"
aurnames=$(printf '%s\n' "${AUR[@]}")
grep -v -x -F -f <(echo "$aurnames"; echo yay) "$WORK/aurdeps" | while read -r d; do resolve "$d"; done | tee -a "$WORK/urls" | download

# ---------------------------------------------------------------- nvim plugins
# Plugins + compiled treesitter parsers for the dotfiles' nvim config, so nvim
# works on an offline install. Built in a clean container; rebuilt only when the
# plugin list or treesitter config changes (FORCE_NVIM=1 rebuilds anyway).
NVIM_CFG="$SRC/../home/private_dot_config/nvim"
if [[ -f "$NVIM_CFG/init.lua" ]]; then
    stamp=$(cat "$NVIM_CFG/init.lua" "$NVIM_CFG/lua/plugins/treesitter.lua" 2>/dev/null | sha256sum | cut -c1-16)
    if [[ "${FORCE_NVIM:-0}" == 1 || ! -f "$REPO/nvim-plugins.tar.zst" || "$(cat "$REPO/nvim-plugins.stamp" 2>/dev/null)" != "$stamp" ]]; then
        info "Building nvim plugin bundle"
        parsers=$(grep -o 'ensure_installed *= *{[^}]*}' "$NVIM_CFG/lua/plugins/treesitter.lua" | grep -o '"[a-z_]*"' | tr -d '"' | tr '\n' ' ')
        docker run --rm -v "$REPO":/repo -v "$(realpath "$NVIM_CFG")":/cfg:ro -e PARSERS="$parsers" -e HOST_ID="$(id -u):$(id -g)" archlinux:latest bash -c '
            set -e
            pacman -Syu --noconfirm --needed neovim git curl gcc tar zstd >/dev/null
            mkdir -p ~/.config && cp -r /cfg ~/.config/nvim
            nvim --headless "+qa" >/dev/null 2>&1 || true                 # downloads vim-plug
            nvim --headless "+PlugInstall --sync" "+qa!" >/dev/null 2>&1   # plugins
            nvim --headless "+TSInstallSync! $PARSERS" "+qa!" >/dev/null 2>&1 || true
            d=~/.local/share/nvim
            [ -f $d/site/autoload/plug.vim ] && [ -d $d/plugged/lualine.nvim ] || { echo "plugin install failed"; exit 1; }
            echo "$(ls $d/plugged | wc -l) plugins, $(ls $d/plugged/nvim-treesitter/parser 2>/dev/null | wc -l) parsers"
            tar -C $d --zstd -cf /repo/nvim-plugins.tar.zst.part site plugged
            mv /repo/nvim-plugins.tar.zst.part /repo/nvim-plugins.tar.zst
            chown "$HOST_ID" /repo/nvim-plugins.tar.zst
        '
        echo "$stamp" > "$REPO/nvim-plugins.stamp"
    else
        info "nvim plugin bundle up to date"
    fi
fi

# ---------------------------------------------------------------- Pokedaisy
# GB/GBA/DS emulator (GPL, not packaged): latest Linux build from pokedaisy.com,
# fetched again only when the site lists a newer version.
pd_path=$(curl -fsSL -m 20 https://pokedaisy.com/ | grep -o '/dl/v[0-9.]*/pokedaisy-linux-x86_64\.zip' | head -1 || true)
if [[ -z "$pd_path" ]]; then
    info "Pokedaisy: couldn't read pokedaisy.com, keeping $( [[ -f "$REPO/pokedaisy-linux-x86_64.zip" ]] && echo 'the existing zip' || echo 'none (installs download it instead)')"
elif [[ "$(cat "$REPO/pokedaisy.version" 2>/dev/null)" != "$pd_path" ]]; then
    info "Pokedaisy: downloading $pd_path"
    curl -fsSL -m 300 -o "$REPO/pokedaisy-linux-x86_64.zip.part" "https://pokedaisy.com$pd_path" \
        && mv "$REPO/pokedaisy-linux-x86_64.zip.part" "$REPO/pokedaisy-linux-x86_64.zip" \
        && echo "$pd_path" > "$REPO/pokedaisy.version"
else
    info "Pokedaisy up to date ($pd_path)"
fi

# ---------------------------------------------------------------- prune
# drop package files nothing needs any more (removed from the lists, or old
# versions); locally built AUR packages are kept
sed 's|.*/||' "$WORK/urls" | sort -u > "$WORK/keep"
if (( $(wc -l < "$WORK/keep") > 500 )); then   # guard: never prune after a failed/partial resolve
    n=0
    for f in "$REPO"/*.pkg.tar.zst; do
        b=${f##*/}
        grep -qxF "$b" "$WORK/keep" && continue
        bsdtar -xOf "$f" .PKGINFO 2>/dev/null | grep -q '^packager = Unknown Packager' && continue
        rm -f "$f" "$f.sig"; n=$((n + 1))
    done
    info "Pruned $n package files no longer needed"
fi

# ---------------------------------------------------------------- index
info "Fetching the free guides"
bash "$SRC/guides/get-guides.sh" "$REPO/guides" || info "some guides are missing, the ISO goes without them"
info "Indexing repo"
rm -f "$REPO"/offline.db* "$REPO"/offline.files*
# -p: a patched local build (Umbriel touch fix, 1.1.0-2.1) wins over the older official package
repo-add -q -n -p -R "$REPO/offline.db.tar.zst" "$REPO"/*.pkg.tar.zst
info "Done: $(ls "$REPO"/*.pkg.tar.zst | wc -l) packages, $(du -sh "$REPO" | cut -f1) in $REPO"
