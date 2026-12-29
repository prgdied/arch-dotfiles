pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Is a VPN on? Shared by every bar's VPN icon (Vpn.qml).
// Not tied to one app: asks the kernel which device internet traffic leaves by. A tunnel (tun, wireguard,
// ppp) = VPN: Tailscale exit node, PIA, WireGuard, OpenVPN... Plain Tailscale without an exit node doesn't
// count. VPNs that only carry some traffic (work networks) are found through NetworkManager.
Singleton {
    id: root

    property bool   active: false
    property string name:   ""      // "Tailscale exit node", "PIA", ...
    property string detail: ""      // exit node / region / device
    property string kind:   ""      // how to switch it off: tailscale, pia, nm ("" = don't know)
    property string uuid:   ""      // NetworkManager connection, for kind nm

    // Event-driven: `ip monitor` prints when a route, rule or link changes; slow poll as a safety net.
    function refresh() { if (check.running) again = true; else check.running = true }
    property bool again: false
    Process {
        id: monitor
        running: true
        command: ["ip", "monitor", "route", "rule", "link"]
        stdout: SplitParser { onRead: function(line) { if (!settle.running) settle.start() } }
        onRunningChanged: if (!running) monitorRestart.restart()
    }
    Timer { id: monitorRestart; interval: 10000; onTriggered: monitor.running = true }
    Timer { id: settle; interval: 600; onTriggered: root.refresh() }    // a burst of events -> one check
    Timer { interval: 60000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }

    Process {
        id: check
        command: ["bash", "-c", `
            nm=$(nmcli -t -f UUID,TYPE,NAME con show --active 2>/dev/null | grep -m1 -E '^[^:]+:(vpn|wireguard):')
            dev=$(ip -o route get 1.1.1.1 2>/dev/null | sed -nE 's/.* dev ([^ ]+).*/\\1/p')
            if [[ $dev == tailscale* ]]; then
                echo "Tailscale exit node"
                timeout 3 tailscale status --json 2>/dev/null | python3 -I -c 'import json, sys
print(next((p.get("HostName", "") for p in (json.load(sys.stdin).get("Peer") or {}).values() if p.get("ExitNode")), ""))'
                echo tailscale
            elif [[ -n $dev ]] && ip -d -o link show "$dev" | grep -qE ' (tun|wireguard|ppp) '; then
                if [[ $dev == wgpia* ]] || { [[ $dev == tun* ]] && systemctl is-active -q piavpn; }; then
                    echo PIA; timeout 3 piactl get region 2>/dev/null || echo "$dev"; echo pia
                else
                    n=\${nm#*:*:}; echo "\${n:-VPN}"; echo "$dev"; [[ -n $nm ]] && printf 'nm\\n%s\\n' "\${nm%%:*}"
                fi
            elif [[ -n $nm ]]; then
                printf '%s\\nsome traffic only\\nnm\\n%s\\n' "\${nm#*:*:}" "\${nm%%:*}"
            fi`]
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.split("\n").map(s => s.trim())
                root.name = l[0] || ""; root.detail = l[1] || ""
                root.kind = l[2] || ""; root.uuid = l[3] || ""
                root.active = root.name !== ""
            }
        }
        onRunningChanged: if (!running && root.again) { root.again = false; running = true }
    }
}
