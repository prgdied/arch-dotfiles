import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root

    required property var  targetScreen
    required property bool isOpen
    signal requestClose

    screen: targetScreen

    anchors.left:   true
    anchors.right:  true
    anchors.top:    true
    anchors.bottom: true

    WlrLayershell.layer:          WlrLayer.Overlay
    WlrLayershell.keyboardFocus:  WlrKeyboardFocus.None   // keys come via the catcher in shell.qml
    WlrLayershell.namespace:      "quickshell-calendar-menu"
    WlrLayershell.exclusionMode:  ExclusionMode.Ignore
    WlrLayershell.margins.bottom: theme.barHeightFor(root.targetScreen) // Completely flush above your 26px bar
    WlrLayershell.margins.right:  0  // Snaps perfectly flush to the right screen edge

    color:   "transparent"
    visible: root.isOpen || closingTimer.running

    // (uses the shell's theme: a local Theme here missed touch mode's bigger bar and overlapped it)

    // ── Tightened up layout geometry to remove the bottom blank space ────────
    readonly property int panelWidth:  280
    // fits the content exactly (header + weekdays + 4-6 weeks) plus the 12 px margins
    readonly property int panelHeight: Math.ceil(calCol.implicitHeight) + 2 * calCol.anchors.margins

    // ── Slide animation ───────────────────────────────────────────────────────
    property real slideY: panelHeight
    Timer { id: closingTimer; interval: 230; repeat: false }
    // catch midnight while the calendar is open
    Timer { interval: 60000; repeat: true; running: root.isOpen; onTriggered: calState.today = new Date() }

    onIsOpenChanged: {
        if (isOpen) {
            // quickshell runs for days: refresh "today" and jump back to the current month
            calState.today = new Date()
            calState.displayedDate = new Date()
            slideY = panelHeight
            openAnim.start()
        } else {
            closingTimer.restart()
            closeAnim.start()
        }
    }

    NumberAnimation {
        id: openAnim; target: root; property: "slideY"
        from: panelHeight; to: 0; duration: 200
        easing.type: Easing.OutQuad
    }

    NumberAnimation {
        id: closeAnim; target: root; property: "slideY"
        from: 0; to: panelHeight; duration: 200
        easing.type: Easing.InQuad
    }

    MouseArea {
        anchors.fill: parent
        onClicked: (mouse) => { if (!PanelKeyboard.inOsk(root.targetScreen, mapToItem(null, mouse.x, mouse.y).x, mapToItem(null, mouse.x, mouse.y).y)) root.requestClose() }
    }

    readonly property string shownMonth: calState.months[calState.month] + " " + calState.year
    function prevMonth() { calState.prevMonth() }
    function nextMonth() { calState.nextMonth() }

    QtObject {
        id: calState
        property date displayedDate: new Date()
        property date today: new Date()

        readonly property int year: displayedDate.getFullYear()
        readonly property int month: displayedDate.getMonth()
        // weeks the month spans (4-6): only those rows are shown, no row of next month's days
        readonly property int weeks: Math.ceil((new Date(year, month, 1).getDay() + new Date(year, month + 1, 0).getDate()) / 7)

        readonly property var months: [
            "January", "February", "March", "April", "May", "June",
            "July", "August", "September", "October", "November", "December"
        ]

        function nextMonth() {
            displayedDate = new Date(year, month + 1, 1);
        }

        function prevMonth() {
            displayedDate = new Date(year, month - 1, 1);
        }

        function getGridDays() {
            let firstDay = new Date(year, month, 1);
            let startOffset = firstDay.getDay();
            let days = [];

            let prevMonthLast = new Date(year, month, 0).getDate();
            let thisMonthLast = new Date(year, month + 1, 0).getDate();

            for (let i = startOffset - 1; i >= 0; i--) {
                days.push({ day: prevMonthLast - i, isCurrentMonth: false });
            }

            for (let i = 1; i <= thisMonthLast; i++) {
                days.push({ day: i, isCurrentMonth: true });
            }

            let nextDaysCount = weeks * 7 - days.length;   // just finish the last week
            for (let i = 1; i <= nextDaysCount; i++) {
                days.push({ day: i, isCurrentMonth: false });
            }
            return days;
        }
    }

    // Visual Menu Content Panel
    Rectangle {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: -1
        anchors.bottomMargin: -1

        width: root.panelWidth
        height: root.panelHeight
        color: theme.background
        // docked bottom-right: only the top-left corner shows, so only it is rounded (5 px like
        // every other surface). Border on all sides, the right/bottom ones pushed 1 px off-screen.
        topLeftRadius: 5
        border.width: 1
        border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.20)

        transform: Translate { y: root.slideY }

        MouseArea { 
            anchors.fill: parent 
            onClicked: (mouse) => mouse.accepted = true
        }

        Column {
            id: calCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 6 // Compact vertical space between segments

            // ── Header Line ───────────────────────────────────────────────────
            Item {
                width: parent.width
                height: 24

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "<"
                    font.family: theme.fontMain
                    font.pointSize: 10
                    font.weight: Font.Bold
                    color: theme.color4

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: calState.prevMonth()
                    }
                }

                Text {
                    anchors.centerIn: parent
                    text: calState.months[calState.month] + " " + calState.year
                    font.family: theme.fontMain
                    font.pointSize: 10
                    font.weight: Font.Bold
                    color: theme.foreground
                }

                Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: ">"
                    font.family: theme.fontMain
                    font.pointSize: 10
                    font.weight: Font.Bold
                    color: theme.color4

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: calState.nextMonth()
                    }
                }
            }

            // ── Weekday Labels (S M T W T F S) ──────────────────────────────
            Row {
                width: parent.width
                Repeater {
                    model: ["S", "M", "T", "W", "T", "F", "S"]
                    Text {
                        width: parent.width / 7
                        text: modelData
                        font.family: theme.fontMain
                        font.pointSize: 9
                        color: theme.caution
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }

            // ── Days Grid ───────────────────────────────────────────────────
            Grid {
                id: grid
                width: parent.width
                columns: 7
                rowSpacing: 5
                
                readonly property real cellWidth: width / 7

                Repeater {
                    model: calState.getGridDays()

                    Rectangle {
                        id: cellRect
                        width: grid.cellWidth
                        height: 24
                        radius: 2
                        
                        color: {
                            if (modelData.isCurrentMonth && 
                                modelData.day === calState.today.getDate() && 
                                calState.month === calState.today.getMonth() && 
                                calState.year === calState.today.getFullYear()) {
                                return theme.color1;
                            }
                            return Qt.rgba(1, 1, 1, 0.06);
                        }

                        Text {
                            width: parent.width
                            height: parent.height
                            text: String(modelData.day)
                            font.family: theme.fontMain
                            font.pointSize: 9
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            color: {
                                if (modelData.isCurrentMonth &&
                                    modelData.day === calState.today.getDate() && 
                                    calState.month === calState.today.getMonth() && 
                                    calState.year === calState.today.getFullYear()) {
                                    return theme.background;
                                }
                                return modelData.isCurrentMonth ? theme.foreground : "#585b70";
                            }
                        }
                    }
                }
            }
        }
    }
}
