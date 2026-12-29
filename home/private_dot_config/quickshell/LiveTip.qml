import QtQuick

// Hover text that keeps up with its values while the mouse stays on the item (a plain HoverHandler fills
// it in once, on arrival). Put it inside the bar item:  LiveTip { lines: ["CPU: " + cpuPct + "%"] }
HoverHandler {
    id: tip
    property var lines: []
    onHoveredChanged: tooltipBridge.show(tip.parent, hovered, lines)
    onLinesChanged:   if (hovered) tooltipBridge.show(tip.parent, true, lines)
}
