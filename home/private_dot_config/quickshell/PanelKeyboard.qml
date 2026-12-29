pragma Singleton
import QtQuick
import Quickshell

// "A text field in a panel is in use." Panels only take the keyboard while this is
// true (Wi-Fi password, notification reply); otherwise the shared catcher in shell.qml
// keeps it for Esc / arrow keys. A panel that holds keyboard focus makes niri spend the
// next outside click on moving focus, so it needed two clicks to close.
Singleton {
    property bool typing: false
    // where the on-screen keyboard is (Keyboard.qml keeps these current): panels don't treat a tap on
    // it as "outside", even if a panel's full-screen layer ended up above it
    property string oskScreen: ""     // screen name while shown, else ""
    property real   oskTop: 1e9       // its edges, in screen coordinates
    property real   oskLeft: 0
    property real   oskRight: 1e9
    function inOsk(scr, x, y) {
        return !!scr && oskScreen !== "" && scr.name === oskScreen && y >= oskTop && x >= oskLeft && x <= oskRight
    }
    // A right-side panel whose text field is in use (Wi-Fi password, notification reply): the keyboard
    // centres itself in the space left of it instead of covering it. oskBeside = it fitted there
    // (Keyboard.qml); if not (e.g. Full size), the network panel moves up above the keyboard instead.
    property string avoidScreen: ""
    property real   avoidRight: 0
    property bool   oskBeside: false
}
