import QtQuick
import Quickshell

Item {
    id: root
    implicitWidth:  statsRow.implicitWidth
    implicitHeight: 26

    // Data comes from the shared SysStats singleton (one poller for all bars)
    readonly property int    cpuPct:     SysStats.cpuPct
    readonly property int    ramPct:     SysStats.ramPct
    readonly property int    tempC:      SysStats.tempC
    readonly property int    gpuPct:     SysStats.gpuPct
    readonly property int    ramUsedMb:  SysStats.ramUsedMb
    readonly property int    ramTotalMb: SysStats.ramTotalMb
    readonly property string gpuTipText: SysStats.gpuTipText
    readonly property bool   tempAvailable: SysStats.tempAvailable
    readonly property bool   gpuAvailable:  SysStats.gpuAvailable

    property bool cpuCrit:  cpuPct  >= 90
    property bool ramCrit:  ramPct  >= 90
    property bool tempCrit: tempC   >= 90

    property bool _blinkState: false
    Timer {
        interval: 67; running: root.cpuCrit || root.ramCrit || root.tempCrit; repeat: true
        onTriggered: root._blinkState = !root._blinkState
    }
    function _c(isCrit) { return (isCrit && root._blinkState) ? theme.caution : theme.color4 }

    Row {
        id: statsRow
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        // Temp (hidden when no CPU sensor, e.g. in VMs)
        Item {
            visible: root.tempAvailable
            implicitWidth: tempRow.implicitWidth; implicitHeight: 26
            Row { id: tempRow; spacing: 4; leftPadding: 4; rightPadding: 4; anchors.verticalCenter: parent.verticalCenter
                Text { text: "\uF2C8"; font.family: theme.fontMono; font.pixelSize: 15; color: root._c(root.tempCrit); anchors.verticalCenter: parent.verticalCenter }
                Text { text: root.tempC + "\u00B0"; font.family: theme.fontMain; font.pointSize: 11; font.bold: true; color: root._c(root.tempCrit); anchors.verticalCenter: parent.verticalCenter }
            }
            LiveTip { lines: [root.tempC + "\u00B0C  \u2014  " + Math.round(root.tempC*9/5+32) + "\u00B0F"] }
        }

        // CPU
        Item {
            implicitWidth: cpuRow.implicitWidth; implicitHeight: 26
            Row { id: cpuRow; spacing: 4; leftPadding: 4; rightPadding: 4; anchors.verticalCenter: parent.verticalCenter
                Text { text: "\uF4BC"; font.family: theme.fontMono; font.pixelSize: 15; color: root._c(root.cpuCrit); anchors.verticalCenter: parent.verticalCenter }
                Text { text: root.cpuPct + "%"; font.family: theme.fontMain; font.pointSize: 11; font.bold: true; color: root._c(root.cpuCrit); anchors.verticalCenter: parent.verticalCenter }
            }
            LiveTip { lines: SysStats.cpuTipLines }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["foot","bash","-ic","btop"]) }
        }

        // RAM
        Item {
            implicitWidth: ramRow.implicitWidth; implicitHeight: 26
            Row { id: ramRow; spacing: 4; leftPadding: 4; rightPadding: 4; anchors.verticalCenter: parent.verticalCenter
                Text { text: "\uEFC5"; font.family: theme.fontMono; font.pixelSize: 15; color: root._c(root.ramCrit); anchors.verticalCenter: parent.verticalCenter }
                Text { text: root.ramPct + "%"; font.family: theme.fontMain; font.pointSize: 11; font.bold: true; color: root._c(root.ramCrit); anchors.verticalCenter: parent.verticalCenter }
            }
            LiveTip { id: ramTip; lines: SysStats.ramTipLines }
            Timer { interval: 3000; repeat: true; triggeredOnStart: true; running: ramTip.hovered; onTriggered: SysStats.refreshRamTop() }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["foot","bash","-ic","btop"]) }
        }

        // GPU (hidden when no supported GPU is found)
        Item {
            visible: root.gpuAvailable
            implicitWidth: gpuRow.implicitWidth; implicitHeight: 26
            Row { id: gpuRow; spacing: 4; leftPadding: 4; rightPadding: 4; anchors.verticalCenter: parent.verticalCenter
                Text { text: "\udb82\udcae"; font.family: theme.fontMono; font.pixelSize: 22; color: theme.color4; anchors.verticalCenter: parent.verticalCenter }
                Text { text: root.gpuPct + "%"; font.family: theme.fontMain; font.pointSize: 11; font.bold: true; color: theme.color4; anchors.verticalCenter: parent.verticalCenter }
            }
            LiveTip { lines: root.gpuTipText.split("\n").filter(function(l){ return l.trim() !== "" }) }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["steam"]) }
        }
    }
}
