#!/usr/bin/env bash
# Weather for the bar (WeatherService.qml): prints wttrbar's JSON.
# Location: ~/.config/quickshell/weather-location if set (ZIP, city or "lat,lon"), else wttr.in goes by the
# public address. Behind a VPN that address is the VPN's, so the last location seen without a VPN is used
# (saved here on every run without one; Astroterm uses it too).
pinned=${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/weather-location
saved=${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/last-location
bar=(wttrbar --nerd --ampm --fahrenheit)

vpn() {   # does internet traffic leave through a tunnel? (same test as VpnState.qml)
    local dev; dev=$(ip -o route get 1.1.1.1 2>/dev/null | sed -nE 's/.* dev ([^ ]+).*/\1/p')
    [[ -n $dev ]] && { [[ $dev == tailscale* ]] || ip -d -o link show "$dev" | grep -qE ' (tun|wireguard|ppp) '; }
}

loc=$(grep -v '^[[:space:]]*#' "$pinned" 2>/dev/null | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep -m1 .)
if [[ -z $loc ]]; then
    if vpn; then
        loc=$(head -n1 "$saved" 2>/dev/null)
    else
        here=$(curl -sf -m 8 https://ipinfo.io/loc 2>/dev/null)
        # still no VPN after the lookup: one switched on in between would save its location
        if [[ $here =~ ^-?[0-9.]+,-?[0-9.]+$ ]] && ! vpn; then
            mkdir -p "${saved%/*}" && printf '%s\n' "$here" > "$saved"
        fi
    fi
fi
[[ -n $loc ]] && bar+=(--location "$loc")
exec "${bar[@]}"
