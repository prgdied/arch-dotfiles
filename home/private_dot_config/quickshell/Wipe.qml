import QtQuick
import QtQuick.Shapes

// Diagonal wipe matching niri's window-open / window-close custom shaders (niri config.kdl,
// animations): opening reveals from the bottom-right corner toward the top-left, closing erases
// from the top-left toward the bottom-right. Timing: niri's "ease-out-expo" curve, then the
// shaders' own cubic ease-in-out on top. Used by Keyboard.qml and TouchSheet.qml.
//
// Usage: Wipe { id: wipe; w: item.width; h: item.height }, then on the item
//   layer.enabled: wipe.active
//   layer.effect: MultiEffect { maskEnabled: true; maskSource: wipe.mask; maskThresholdMin: 0.5; maskSpreadAtMin: 0.02 }
// and call wipe.open() / wipe.close() / wipe.snap(shown).
Item {
    id: wipe
    property real w: 1
    property real h: 1
    property int duration: 1400            // niri: duration-ms 1400
    property bool opening: false           // starts closed
    property real t: 1                      // animation time 0..1 (eased by OutExpo)
    readonly property bool running: anim.running
    // keep the window up while closing, but only until it's visually gone (the ease-out-expo tail
    // is ~1 s of nothing; the window would still catch taps there)
    property bool closing: false
    readonly property bool shown: opening || (closing && cubic(t) < 0.995)
    // the shaders' ease_curve: cubic ease-in-out of the (already curved) progress
    function cubic(x) { return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2 }
    // c: the wipe line x/w + y/h = c; the visible part is everything below-right of it.
    // open: c 2 -> 0 (grows from the bottom-right), close: c 0 -> 2 (eaten from the top-left)
    readonly property real c: opening ? 2 - 2 * cubic(t) : 2 * cubic(t)
    readonly property bool active: running || !opening    // effect only on while it matters
    property alias mask: maskItem

    // t is reset *before* the direction flips: flipping first left a moment where the old t=1 meant
    // "already gone", the window unmapped and came straight back (a flicker on close)
    function open()  { anim.stop(); t = 0; closing = false; opening = true;  anim.start() }
    function close() { anim.stop(); t = 0; closing = true;  opening = false; anim.start() }
    function snap(on) { anim.stop(); closing = false; opening = on; t = 1 }

    NumberAnimation { id: anim; target: wipe; property: "t"; to: 1; duration: wipe.duration; easing.type: Easing.OutExpo
                      onFinished: wipe.closing = false }

    Item {
        id: maskItem
        width: wipe.w; height: wipe.h
        visible: false
        layer.enabled: true
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "white"
                strokeWidth: -1
                startX: wipe.c * wipe.w; startY: 0
                PathLine { x: 3 * wipe.w; y: 0 }
                PathLine { x: 3 * wipe.w; y: 3 * wipe.h }
                PathLine { x: 0; y: 3 * wipe.h }
                PathLine { x: 0; y: wipe.c * wipe.h }
                PathLine { x: wipe.c * wipe.w; y: 0 }
            }
        }
    }
}
