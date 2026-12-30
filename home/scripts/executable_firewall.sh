#!/usr/bin/env bash
# The firewall (firewalld), in short commands. Rules: /etc/firewalld, copied from the dotfiles' system/etc/firewalld.
#   firewall.sh status      which networks count as home, and what can be reached there
#   firewall.sh home        trust the network you're on now: SSH, Syncthing, KDE Connect, LocalSend, Sunshine, Steam, printers
#   firewall.sh away        stop trusting it: nothing can connect to this PC (what every new network starts as)
#   firewall.sh ssh everywhere    allow SSH on every network (the installer does this if you chose SSH logins)
#   firewall.sh ssh home          allow SSH only at home and over Tailscale (safer, above all for a laptop)
#   firewall.sh setup       install the firewall on this PC, or update its rules. Turns itself off again after
#                           3 minutes unless you confirm, so a mistake can't lock you out over SSH
#   firewall.sh off         turn it off, also after a reboot (setup turns it on again)
# Tailscale always counts as home. Ports that Docker containers publish are opened by Docker itself.
# Open something else at home, e.g.:  sudo firewall-cmd --permanent --zone=home --add-port=8080/tcp && sudo firewall-cmd --reload
set -uo pipefail
undo=firewall-undo
ssh_open=/etc/firewalld-ssh-everywhere     # only a note for "status", which can't read the rules without sudo

say() { printf '\e[1;34m==>\e[0m %s\n' "$*"; }
die() { printf '\e[1;31m==>\e[0m %s\n' "$*" >&2; exit 1; }
running() { systemctl is-active -q firewalld; }

# the connection you're on: Wi-Fi or cable, the one the internet goes through first
current() {
    local dev
    for dev in $(ip -o route show default | awk '{m=0; for(i=1;i<NF;i++){if($i=="dev")d=$(i+1); if($i=="metric")m=$(i+1)} print m, d}' | sort -n | cut -d' ' -f2) \
               $(nmcli -t -f DEVICE,TYPE,STATE device | sed -nE 's/^([^:]*):(wifi|ethernet):connected$/\1/p'); do
        [[ $(nmcli -g GENERAL.TYPE device show "$dev" 2>/dev/null) =~ ^(wifi|ethernet)$ ]] || continue
        nmcli -g GENERAL.CON-UUID device show "$dev" && return
    done
    return 1
}
name() { nmcli -g connection.id connection show "$1"; }
set_zone() {   # UUID ZONE; over SSH NetworkManager wants sudo
    nmcli connection modify "$1" connection.zone "$2" 2>/dev/null || sudo nmcli connection modify "$1" connection.zone "$2"
}

status() {
    if running; then say "The firewall is on"; else say "The firewall is OFF"; fi
    systemctl is-active -q $undo.timer && say "Not confirmed yet: it turns itself off within 3 minutes"
    local uuid zone shown=no
    while IFS= read -r uuid; do
        zone=$(nmcli -g connection.zone connection show "$uuid")
        [[ $zone == home || $zone == trusted ]] && { echo "  home: $(name "$uuid")"; shown=yes; }
    done < <(nmcli -t -f UUID,TYPE connection show | sed -nE 's/^([^:]*):802-(3|11).*/\1/p')
    [[ $shown == yes ]] || echo "  no network is marked as home"
    [[ -e $ssh_open ]] && echo "  SSH is allowed on every network (only at home: firewall.sh ssh home)"
    if uuid=$(current); then
        zone=$(nmcli -g connection.zone connection show "$uuid")
        running || { echo "  you're on: $(name "$uuid")"; return; }
        echo "  you're on: $(name "$uuid") ($([[ $zone == home || $zone == trusted ]] && echo "home" || echo "not home: $([[ -e $ssh_open ]] && echo "only SSH can connect" || echo "nothing can connect to this PC")"))"
    fi
}

ssh_where() {   # everywhere | home
    local act note
    case $1 in
        everywhere) act=add; note="touch" ;;
        home) act=remove; note="rm -f" ;;
        *) die "firewall.sh ssh everywhere | ssh home" ;;
    esac
    running || die "The firewall is off (firewall.sh setup)."
    [[ $act == remove ]] && over_ssh && ! at_home && die "You're connected over SSH and this network isn't home: that would lock you out. First: firewall.sh home"
    sudo firewall-cmd -q --permanent --zone=public --$act-service=ssh && sudo firewall-cmd -q --reload && sudo $note $ssh_open || die "That didn't work."
    status
}
over_ssh() {   # from the network itself; over Tailscale nothing here can lock you out
    [[ -n ${SSH_CONNECTION:-} ]] && ! ip -o addr show tailscale0 2>/dev/null | grep -qF " $(cut -d' ' -f3 <<<"$SSH_CONNECTION")/"
}
at_home() { local u; u=$(current) && [[ $(nmcli -g connection.zone connection show "$u") == home ]]; }

setup() {
    local src uuid answer
    src=$(dirname "$(chezmoi source-path)")/system/etc/firewalld
    [[ -f $src/zones/home.xml ]] || die "The rules are missing: $src (chezmoi update?)"
    sudo true || exit 1
    pacman -Q firewalld >/dev/null 2>&1 || sudo pacman -S --needed firewalld || die "Couldn't install firewalld (rofi \"Update\" first, then try again)."

    if uuid=$(current) && [[ $(nmcli -g connection.zone connection show "$uuid") != home ]]; then
        read -rp "Is \"$(name "$uuid")\" your home network, with only devices you trust on it? [y/N] " answer
        [[ $answer == [yY]* ]] && set_zone "$uuid" home
    fi
    say "Installing the rules"
    local z s p own=()          # what was opened by hand on this PC stays open
    for z in home public; do
        sudo test -f /etc/firewalld/zones/$z.xml || continue
        for s in $(sudo firewall-offline-cmd --zone=$z --list-services); do grep -q "service name=\"$s\"" "$src/zones/$z.xml" || own+=("$z --add-service=$s"); done
        for p in $(sudo firewall-offline-cmd --zone=$z --list-ports); do own+=("$z --add-port=$p"); done
    done
    pacman -Qq alvr-bin alvr 2>/dev/null | grep -q . && [[ " ${own[*]} " != *=alvr* ]] && own+=("home --add-service=alvr")
    sudo install -d -m750 /etc/firewalld /etc/firewalld/{zones,services}
    sudo install -m644 "$src"/zones/*.xml /etc/firewalld/zones/ && sudo install -m644 "$src"/services/*.xml /etc/firewalld/services/ || exit 1
    # strict (the default) can drop Tailscale's own IPv6 packets while an exit node is in use
    sudo sed -i 's/^IPv6_rpfilter=.*/IPv6_rpfilter=loose/' /etc/firewalld/firewalld.conf
    for s in "${own[@]}"; do sudo firewall-offline-cmd -q --zone=${s% *} ${s#* } && echo "  kept: ${s#* } (${s% *})"; done
    sudo firewall-offline-cmd --check-config >/dev/null || die "firewalld doesn't accept the rules; nothing was turned on."

    if running && systemctl is-enabled -q firewalld; then
        sudo firewall-cmd --reload >/dev/null && say "Rules updated."; status; return
    fi
    sudo systemctl stop $undo.timer 2>/dev/null
    sudo systemd-run -q --collect --unit=$undo --on-active=3min systemctl stop firewalld || die "Couldn't prepare the automatic undo; nothing was turned on."
    sudo systemctl start firewalld || die "The firewall didn't start: systemctl status firewalld"
    # Docker only adds its own zone when it starts with the firewall already on
    if systemctl is-active -q docker; then
        if [[ -z $(sudo docker ps -q) ]]; then sudo systemctl restart docker
        else say "Containers are running: restart Docker (or the PC) when it suits you, their network may not work until then"; fi
    fi
    status
    say "Check that things still work: a NEW SSH connection to this PC, internet, Tailscale."
    read -t 170 -rp "Keep the firewall? Type yes (anything else, or 3 minutes of nothing: off again): " answer
    echo
    if [[ $answer == [yY]* ]]; then
        sudo systemctl enable -q firewalld && sudo systemctl stop $undo.timer && running && say "Done: the firewall is on, also after a reboot." \
            || die "Something went wrong: firewall.sh status"
    else
        sudo systemctl stop firewalld; sudo systemctl stop $undo.timer; say "The firewall is off again. Nothing else was changed back (the rules stay in /etc/firewalld)."
    fi
}

case ${1:-status} in
    status) status ;;
    home|away)
        uuid=$(current) || die "Not connected to Wi-Fi or a cable."
        zone=''; [[ $1 == home ]] && zone=home
        [[ $1 == away && ! -e $ssh_open ]] && running && over_ssh && die "You're connected over SSH: that would lock you out."
        set_zone "$uuid" "$zone" || die "Couldn't change \"$(name "$uuid")\"."
        status ;;
    ssh) ssh_where "${2:-}" ;;
    setup) setup ;;
    off) sudo systemctl disable --now firewalld && say "The firewall is off." ;;
    *) sed -n '2,/^set /{/^#/s/^# \{0,1\}//p}' "$0" ;;
esac
