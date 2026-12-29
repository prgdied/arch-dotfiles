import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: root

    required property var  targetScreen
    required property bool isOpen
    signal requestClose

    screen: targetScreen

    anchors.left:   true
    anchors.right:  true
    anchors.bottom: true
    implicitHeight: panelHeight

    WlrLayershell.layer:          WlrLayer.Overlay
    WlrLayershell.keyboardFocus:  WlrKeyboardFocus.None
    WlrLayershell.namespace:      "quickshell-power-menu"
    WlrLayershell.exclusionMode:  ExclusionMode.Ignore
    WlrLayershell.margins.bottom: theme.barHeightFor(root.targetScreen) 

    color:   "transparent"
    visible: root.isOpen || closingTimer.running

    // ── Layout constants ──────────────────────────────────────────────────────
    readonly property int panelWidth:  300
    readonly property int panelHeight: 200 + (hasBacklight ? 44 : 0)

    // ── Slide animation ───────────────────────────────────────────────────────
    property real slideY: panelHeight
    Timer { id: closingTimer; interval: 230; repeat: false }

    // the menu is built the first time it opens (already open by then), so onIsOpenChanged doesn't run:
    // load the battery, profile and caffeine state here too
    Component.onCompleted: if (isOpen) {
        profileGet.running = true; caffeineCheck.running = true; batteryProc.running = true; brGet.running = true
    }
    onIsOpenChanged: {
        if (isOpen) {
            slideY = panelHeight
            openAnim.start()
            profileGet.running    = false; profileGet.running    = true
            caffeineCheck.running = false; caffeineCheck.running = true
            batteryProc.running   = false; batteryProc.running   = true
            brGet.running         = false; brGet.running         = true
        } else {
            closingTimer.restart()
            closeAnim.start()
        }
    }

    NumberAnimation {
        id: openAnim; target: root; property: "slideY"
        from: panelHeight; to: 0; duration: 220; easing.type: Easing.OutCubic
    }
    NumberAnimation {
        id: closeAnim; target: root; property: "slideY"
        from: 0; to: panelHeight; duration: 200; easing.type: Easing.InCubic
    }

    // ── Click outside to close ────────────────────────────────────────────────
    MouseArea {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: parent.width - root.panelWidth - 1
        enabled: root.isOpen
        onClicked: (mouse) => { if (!PanelKeyboard.inOsk(root.targetScreen, mapToItem(null, mouse.x, mouse.y).x, mapToItem(null, mouse.x, mouse.y).y)) root.requestClose() }
    }

    // ── Panel ─────────────────────────────────────────────────────────────────
    Rectangle {
        id: panel
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: root.panelWidth + 1
        transform: Translate { y: root.slideY }
        color: theme.background
        clip: true

        // docked bottom-right: only the top-left corner shows, so only it is rounded (5 px like
        // every other surface). Border on all sides, the right/bottom ones pushed 1 px off-screen.
        topLeftRadius: 5
        border.width: 1
        border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.20)
        anchors.rightMargin: -1
        anchors.bottomMargin: -1

        MouseArea { anchors.fill: parent }

        // ── Header ────────────────────────────────────────────────────────────
        Rectangle {
            id: pmHeader
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: 50; color: "transparent"
            
            Rectangle {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                height: 1
                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
            }
            
            Text {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 18; text: "Power"
                font.family: theme.fontMain; font.pointSize: 10
                font.weight: Font.Medium; color: theme.foreground
            }

            // Battery Indicator (Hides automatically on desktops without batteries)
            Row {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 18
                spacing: 6
                visible: root.hasBattery

                Text {
                    text: root.isCharging ? "\uF0E7" : "" 
                    font.family: theme.fontMono; font.pixelSize: 14
                    color: "#a6e3a1"   // charging green (theme has no color3; this was always the fallback)
                    visible: root.isCharging
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    // "50% · 1.6 hours left" / "80% · 40 minutes to full"
                    text: root.batteryPercent + (root.batteryTime === "" ? ""
                          : " \u00b7 " + root.batteryTime + (root.isCharging ? " to full" : " left"))
                    font.family: theme.fontMain; font.pointSize: 9
                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.6)
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        // ── Profile Section ───────────────────────────────────────────────────
        Rectangle {
            id: profileSection
            anchors { top: pmHeader.bottom; left: parent.left; right: parent.right }
            height: 44; color: "transparent"

            Rectangle {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                height: 1
                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
            }

            Text {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 18; text: "Profile"
                font.family: theme.fontMain; font.pointSize: 9
                color: theme.foreground
            }

            // Compact Profile Cycle Button
            Rectangle {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 18; width: 110; height: 26; radius: 2
                color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.15)
                border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.4)
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: {
                        var p = root._profiles.find(x => x.value === root.currentProfile)
                        return p ? p.label : "Unknown"
                    }
                    font.family: theme.fontMain; font.pointSize: 9
                    color: theme.color1
                }

                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        var idx = root._profiles.findIndex(p => p.value === root.currentProfile)
                        var nextIdx = (idx + 1) % root._profiles.length
                        var nextVal = root._profiles[nextIdx].value
                        root.currentProfile = nextVal
                        profileSet.set(nextVal)
                    }
                }
            }
        }

        // ── Caffeine Toggle ───────────────────────────────────────────────────
        Rectangle {
            id: caffeineSection
            anchors { top: profileSection.bottom; left: parent.left; right: parent.right }
            height: 44; color: "transparent"

            Rectangle {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                height: 1
                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
            }

            Text {
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 18; text: "Caffeine"
                font.family: theme.fontMain; font.pointSize: 9
                color: theme.foreground
            }

            Toggle {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 18
                checked: root.caffeineActive
                onToggled: {
                    caffeineToggle.toggle(root.caffeineActive)
                    root.caffeineActive = !root.caffeineActive
                }
            }
        }

        // ── Brightness (built-in screens: laptops, Surface; hidden on desktops) ──
        Rectangle {
            id: brightnessSection
            anchors { top: caffeineSection.bottom; left: parent.left; right: parent.right }
            height: root.hasBacklight ? 44 : 0; visible: root.hasBacklight
            color: "transparent"

            Rectangle {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                height: 1
                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
            }
            Text {
                id: brLabel
                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 18; text: "Brightness"
                font.family: theme.fontMain; font.pointSize: 9
                color: theme.foreground
            }
            // drag or tap anywhere on it; 5% is the floor so the screen never goes fully black
            Item {
                id: brSlider
                anchors { left: brLabel.right; leftMargin: 16; right: parent.right; rightMargin: 18
                          verticalCenter: parent.verticalCenter }
                height: 28
                Rectangle {
                    id: brTrack
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width; height: 6; radius: 2
                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.15)
                    Rectangle {
                        width: parent.width * root.brightness / 100; height: parent.height; radius: 2
                        color: theme.color1
                    }
                }
                Rectangle {
                    width: 16; height: 16; radius: 8
                    anchors.verticalCenter: parent.verticalCenter
                    x: brTrack.width * root.brightness / 100 - width / 2
                    color: theme.foreground
                }
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8          // a bit more to grab with a finger
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    function setAt(mx) {
                        root.brightness = Math.round(Math.max(5, Math.min(100, (mx - 8) / brTrack.width * 100)))
                        brApply.restart()
                    }
                    onPressed: (mouse) => setAt(mouse.x)
                    onPositionChanged: (mouse) => { if (pressed) setAt(mouse.x) }
                }
            }
            // apply at most every 60 ms while dragging
            Timer {
                id: brApply; interval: 60
                onTriggered: { brSet.command = ["brightnessctl", "--class=backlight", "-q", "set", root.brightness + "%"]
                               brSet.running = false; brSet.running = true }
            }
        }

        // ── Quick Power Actions ───────────────────────────────────────────────
        Row {
            anchors { top: brightnessSection.bottom; left: parent.left; right: parent.right }
            anchors.margins: 12
            height: 38
            spacing: 12

            Repeater {
                model: [
                    { icon: "\uF023", action: "lock",                  colorOverride: null }, // Lock (direct: works without hypridle)
                    { icon: "\uF186", action: "systemctl suspend",     colorOverride: null }, // Suspend
                    { icon: "\uF08B", action: "niri msg action quit --skip-confirmation", colorOverride: null }, // Log out (login screen: pick Niri / Umbriel)
                    { icon: "\uF01E", action: "systemctl reboot",      colorOverride: null }, // Reboot
                    { icon: "\uF011", action: "systemctl poweroff",    colorOverride: null } // Shutdown
                ]
                
                delegate: Rectangle {
                    required property var modelData
                    property bool _hovered: false
                    
                    width: (parent.width - (12 * 4)) / 5
                    height: parent.height
                    radius: 2
                    
                    color: _hovered 
                           ? Qt.rgba((modelData.colorOverride || theme.foreground).r, (modelData.colorOverride || theme.foreground).g, (modelData.colorOverride || theme.foreground).b, 0.15)
                           : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05)
                           
                    border.color: _hovered
                           ? Qt.rgba((modelData.colorOverride || theme.foreground).r, (modelData.colorOverride || theme.foreground).g, (modelData.colorOverride || theme.foreground).b, 0.4)
                           : "transparent"
                    border.width: 1

                    Behavior on color { ColorAnimation { duration: 120 } }
                    Behavior on border.color { ColorAnimation { duration: 120 } }

                    Text {
                        anchors.centerIn: parent
                        text: modelData.icon
                        font.family: theme.fontMono
                        font.pixelSize: 16
                        color: modelData.colorOverride || theme.foreground
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: parent._hovered = true
                        onExited: parent._hovered = false
                        onClicked: {
                            if (modelData.action === "lock") lockScreen.lock()     // Lock.qml in shell.qml
                            else {
                                powerActionProc.command = ["bash", "-c", modelData.action]
                                powerActionProc.running = true
                            }
                            root.requestClose()
                        }
                    }
                }
            }
        }
    }

    // ── State ─────────────────────────────────────────────────────────────────
    readonly property var _profiles: [
        { label: "Performance", value: "performance" },
        { label: "Balanced",    value: "balanced"    },
        { label: "Power Saver", value: "power-saver" }
    ]

    property string currentProfile: ""
    property bool   caffeineActive: false
    property string batteryPercent: ""
    property bool   isCharging: false
    property bool   hasBacklight: false
    property int    brightness: 100      // percent
    property string batteryTime: ""     // "1.6 hours" (to empty, or to full while charging)
    property bool   hasBattery: false

    // ── Processes ─────────────────────────────────────────────────────────────
    
    // Quick Action Execution
    Process {
        id: powerActionProc
        running: false
    }

    // Backlight: brightnessctl -m prints "device,class,current,percent%,max"; nothing on desktops
    Process {
        id: brGet
        command: ["sh", "-c", "brightnessctl --class=backlight -m info 2>/dev/null | head -1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split(",")
                root.hasBacklight = f.length >= 4 && f[3].endsWith("%")
                if (root.hasBacklight) root.brightness = parseInt(f[3])
            }
        }
    }
    Process { id: brSet }

    // Battery: first BAT* (laptops: BAT0, Surface: BAT1), "desktop" when there's none.
    // One line: percent|status|upower's "time to empty/full" (e.g. "1.6 hours", may be empty)
    Process {
        id: batteryProc
        command: ["bash", "-c",
            "b=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1); [ -z \"$b\" ] && { echo desktop; exit; }; " +
            "t=$(upower -i \"$(upower -e 2>/dev/null | grep -m1 BAT)\" 2>/dev/null | awk '/time to (empty|full)/{print $(NF-1)\" \"$NF; exit}'); " +
            "echo \"$(cat $b/capacity)|$(cat $b/status)|$t\""]
        running: false
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                var val = line.trim()
                if (val === "desktop") { root.hasBattery = false; return }
                var f = val.split("|")
                if (f.length < 2 || f[0] === "") return
                root.hasBattery = true
                root.batteryPercent = f[0] + "%"
                root.isCharging = (f[1] === "Charging")
                root.batteryTime = f[2] || ""
            }
        }
    }

    Timer {
        id: batteryRefreshTimer
        interval: 30000 // Refresh battery every 30 seconds while open
        running: root.isOpen && root.hasBattery
        repeat: true
        onTriggered: {
            batteryProc.running = false; batteryProc.running = true
        }
    }

    // Power Profiles
    Process {
        id: profileGet
        command: ["powerprofilesctl", "get"]
        running: false
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                var p = line.trim()
                if (p !== "") root.currentProfile = p
            }
        }
    }

    Timer {
        id: profileRefresh; interval: 400; repeat: false
        onTriggered: { profileGet.running = false; profileGet.running = true }
    }

    Process {
        id: profileSet
        function set(profile) {
            command = ["powerprofilesctl", "set", profile]
            running = false; running = true
        }
        onRunningChanged: if (!running) profileRefresh.restart()
    }

    // Caffeine
    Process {
        id: caffeineCheck
        command: ["bash", "-c", "pgrep -f 'systemd-inhibit.*Caffeine'"]
        running: false
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                var s = line.trim()
                root.caffeineActive = (s !== "")
            }
        }
    }

    Process {
        id: caffeineToggle
        function toggle(active) {
            // caffeine.sh remembers the choice and runs the inhibitor outside quickshell
            command = [Quickshell.env("HOME") + "/scripts/quickshell/caffeine.sh", active ? "off" : "on"]
            running = false; running = true
        }
        onRunningChanged: if (!running) caffeineRecheck.restart()
    }

    // (caffeine restore at startup: shell.qml)

    Timer {
        id: caffeineRecheck; interval: 300; repeat: false
        onTriggered: { caffeineCheck.running = false; caffeineCheck.running = true }
    }
}
