import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root
    implicitWidth:  titleRow.implicitWidth + 8
    implicitHeight: 26

    property int maxChars: 30

    // The focused app's own icon (not the icon theme's version), picked at the right size: the
    // 16 px file when the app ships one (drawn for that size), else 32 px, the scalable SVG or the
    // next bigger one, decoded at 16 px (sourceSize) so it's scaled smoothly. Was: `find` over all
    // of /usr/share/icons on every focus change, first hit of any size (Firefox: 192 px, jagged).
    // The desktop entry gives the icon name when it isn't the app id (org.foo.Bar, steam_app_N).
    readonly property int iconPx: 16
    property string _iconPath: ""
    property var _cache: ({})   // app id -> path ("" = none)

    Process {
        id: iconLookup
        property string _appId: ""
        property string _name: ""
        command: ["sh", "-c", `
            n=$1 p=$2
            case $n in /*) [ -f "$n" ] && echo "$n"; exit ;; esac
            for b in "$HOME/.local/share/icons/hicolor" /usr/share/icons/hicolor; do
                for f in "$b/\${p}x\${p}/apps/$n.png" "$b/$((p * 2))x$((p * 2))/apps/$n.png" "$b/scalable/apps/$n.svg" \
                         "$b/$((p * 3 / 2))x$((p * 3 / 2))/apps/$n.png"; do
                    [ -f "$f" ] && { echo "$f"; exit; }
                done
            done
            for s in 24 48 64 96 128 256 512; do
                for b in "$HOME/.local/share/icons/hicolor" /usr/share/icons/hicolor; do
                    [ -f "$b/\${s}x\${s}/apps/$n.png" ] && { echo "$b/\${s}x\${s}/apps/$n.png"; exit; }
                done
            done
            for f in /usr/share/pixmaps/$n.svg /usr/share/pixmaps/$n.png; do [ -f "$f" ] && { echo "$f"; exit; }; done
            # last resort: any theme's file of that name, biggest first
            find /usr/share/icons "$HOME/.local/share/icons" -name "$n.png" -o -name "$n.svg" 2>/dev/null | sort -t/ -k5 -V -r | head -1`,
            "icon", _name, "" + root.iconPx]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = text.trim()
                const c = root._cache; c[iconLookup._appId] = path; root._cache = c
                if (niriIpc.focusedAppId === iconLookup._appId) root._iconPath = path
            }
        }
    }

    onVisibleChanged: if (visible) _lookupIcon()
    Connections {
        target: niriIpc
        function onFocusedAppIdChanged() { root._lookupIcon() }
    }

    function _lookupIcon() {
        const id = niriIpc.focusedAppId
        if (!id) { _iconPath = ""; return }
        if (_cache[id] !== undefined) { _iconPath = _cache[id]; return }
        const entry = DesktopEntries.heuristicLookup(id)
        iconLookup._appId = id
        iconLookup._name = entry && entry.icon ? entry.icon : id
        iconLookup.running = false
        iconLookup.running = true
    }

    Row {
        id: titleRow
        anchors.verticalCenter: parent.verticalCenter
        leftPadding: 4
        spacing: 6

        // App icon — only show if we found one
        Image {
            visible: root._iconPath !== ""
            source:  root._iconPath !== "" ? ("file://" + root._iconPath) : ""
            width:   root.iconPx
            height:  root.iconPx
            sourceSize: Qt.size(root.iconPx, root.iconPx)   // decode at the drawn size: smooth downscale
            anchors.verticalCenter: parent.verticalCenter
            smooth: true
            mipmap: true
            asynchronous: true
            fillMode: Image.PreserveAspectFit
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: {
                var t = niriIpc.focusedWindowTitle
                if (!t) return ""
                return t.length > maxChars ? t.substring(0, maxChars - 1) + "\u2026" : t
            }
            font.family:    theme.fontMain
            font.pointSize: 11
            font.bold:      true
            color:          theme.color5
        }
    }
}
