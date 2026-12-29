import QtQuick

Item {
    property string chars: " "
    // >= 0: drop the spaces around the glyphs and pad each side by this many px instead (tighter bar)
    property int sidePad: -1
    implicitWidth:  spacerText.implicitWidth
    implicitHeight: 26

    Text {
        id: spacerText
        anchors.centerIn: parent
        text:           sidePad >= 0 ? chars.trim() : chars
        leftPadding:    Math.max(0, sidePad)
        rightPadding:   Math.max(0, sidePad)
        font.family:    theme.fontMono
        font.pointSize: theme.fontSize   || 11
        font.weight:    Font.Medium
        color:          theme.foreground
        verticalAlignment: Text.AlignVCenter
    }
}
