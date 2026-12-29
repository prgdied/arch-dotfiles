import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// While the skwd wallpaper picker is open it covers the whole screen, bar included (it's a full-screen
// Overlay layer, the bar sits on Bottom), and skwd ignores touch, so on a touch screen there was no way
// out. This puts an invisible button the size of the bar's Arch icon over the picker, on touch-mode
// screens (the real icon shows through): tap or double-tap = close the picker. scripts/quickshell/wallpaper-picker.sh calls `skwd opened` once the picker's
// layer is up (mapping later puts this above it) and `skwd closed` when the picker exits.
Scope {
    id: root
    required property var screens          // touch-mode screens (TouchSheet.touchScreens)
    property bool open: false

    IpcHandler {
        target: "skwd"
        function opened(): void { root.open = false; root.open = true }   // re-map: on top of the picker
        function closed(): void { root.open = false }
    }

    Process { id: closeProc; command: ["skwd-helm", "ui", "hide"] }

    Variants {
        model: root.screens
        PanelWindow {
            required property var modelData
            screen: modelData
            visible: root.open
            anchors { bottom: true; left: true }
            implicitWidth: icon.implicitWidth + 12
            implicitHeight: theme.barHeightFor(modelData)
            WlrLayershell.layer:         WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace:     "quickshell-skwd-close"
            color: "transparent"
            Text {
                id: icon
                // same spot, size and glyph as the bar's Arch icon (shell.qml archIcon), scaled with the bar
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 8 * theme.barScaleFor(parent.modelData)
                text: ""
                font.family: theme.fontMono
                font.pixelSize: Math.round(19 * theme.barScaleFor(parent.modelData))
                color: theme.foreground
                // invisible: the bar's own icon shows through the picker, so it looks like tapping that
                opacity: 0
            }
            TapHandler {
                id: tap
                onTapped: { root.open = false; closeProc.running = false; closeProc.running = true }
            }
        }
    }
}
