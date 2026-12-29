import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: popup
    required property var targetScreen
    property var barWindow // kept so shell.qml's existing `barWindow: bar` binding still works; unused now
    required property bool isOpen
    signal requestClose()

    screen: targetScreen

    anchors.left: true
    anchors.right: true
    anchors.bottom: true
    implicitHeight: panelHeight

    WlrLayershell.layer:          WlrLayer.Overlay
    WlrLayershell.keyboardFocus:  WlrKeyboardFocus.None
    WlrLayershell.namespace:      "quickshell-media-center"
    WlrLayershell.exclusionMode:  ExclusionMode.Ignore
    WlrLayershell.margins.bottom: theme.barHeightFor(popup.targetScreen) // matches the bar's implicitHeight - same trick PowerMenu uses to sit flush

    color:   "transparent"
    visible: popup.isOpen || closingTimer.running

    // ── Layout constants ──────────────────────────────────────────────────────
    // Portrait (phone stream): full screen width, taller, now-playing card stacked vertically
    readonly property bool portrait: !!targetScreen && targetScreen.height > targetScreen.width
    readonly property int panelWidth:  portrait ? Math.round(targetScreen.width) - 12 : 800
    readonly property int panelHeight: portrait ? Math.min(760, Math.round(targetScreen.height * 0.68)) : 520

    // ── Slide animation (matches PowerMenu) ──────────────────────────────────
    property real slideY: panelHeight
    Timer { id: closingTimer; interval: 230; repeat: false }

    onIsOpenChanged: {
        if (isOpen) {
            slideY = panelHeight
            openAnim.start()
        } else {
            closingTimer.restart()
            closeAnim.start()
        }
    }

    NumberAnimation {
        id: openAnim; target: popup; property: "slideY"
        from: panelHeight; to: 0; duration: 220; easing.type: Easing.OutCubic
    }
    NumberAnimation {
        id: closeAnim; target: popup; property: "slideY"
        from: 0; to: panelHeight; duration: 200; easing.type: Easing.InCubic
    }

    // ── Click outside to close ────────────────────────────────────────────────
    MouseArea {
        anchors.fill: parent
        enabled: popup.isOpen
        onClicked: (mouse) => { if (!PanelKeyboard.inOsk(popup.targetScreen, mapToItem(null, mouse.x, mouse.y).x, mapToItem(null, mouse.x, mouse.y).y)) popup.requestClose() }
    }

    // Pywal-derived surface tints instead of hardcoded Catppuccin hex, so internal
    // panels/rows/tracks follow whatever theme.background/theme.foreground pywal
    // currently has, instead of staying a fixed dark-blue no matter what.
    readonly property color surface1: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.06)
    readonly property color surface2: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.12)

    property var mprisData: ({ "title": "No Media Playing", "artist": "Unknown Artist", "album": "", "art": "", "status": "Stopped", "position": 0.0, "length": 0.0 })
    property var audioData: ({ "sinks": [], "sources": [], "playback": [], "recording": [], "cards": [] })
    property int activeTab: 0
    property real localPos: 0.0
    property string lastTrackTitle: ""
    property string lastArtUrl: ""

    Timer {
        interval: 1000
        running: mprisData.status === "Playing" && isOpen && !mprisSlider.isDragging
        repeat: true
        onTriggered: {
            if (localPos < mprisData.length) localPos += 1.0
        }
    }

    // Disc spin follows "Playing", but a stop only counts after 0.8 s: KDE Connect reports
    // "Paused" for ~0.2 s on every track skip, which froze the disc between songs
    property bool spinOn: false
    Timer { id: spinOffDelay; interval: 800; onTriggered: popup.spinOn = false }

    onMprisDataChanged: {
        if (mprisData.status === "Playing") { spinOffDelay.stop(); spinOn = true }
        else if (spinOn && !spinOffDelay.running) spinOffDelay.start()
        if (mprisSlider.isDragging) return
        if (mprisData.title !== lastTrackTitle) {
            // Track (or active player) changed - snap immediately
            localPos = mprisData.position
            lastTrackTitle = mprisData.title
        } else if (Math.abs(mprisData.position - localPos) > 2.0) {
            // Only resync on a real desync (external seek, pause drift), not on
            // every minor backend snapshot - resyncing on every update was what
            // made the slider visibly jitter back and forth while playing.
            localPos = mprisData.position
        }
        if (mprisData.art !== lastArtUrl) {
            lastArtUrl = mprisData.art
            art.artFailed = false
        }
    }

    Process {
        id: backend
        command: ["python3", "-u", Quickshell.env("HOME") + "/scripts/quickshell/audio-backend.py"]
        running: popup.isOpen
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                try {
                    var data = JSON.parse(line)
                    if (data.mpris) popup.mprisData = data.mpris
                    if (data.audio) popup.audioData = data.audio
                } catch(e) {}
            }
        }
        function sendCommand(cmd) {
            write(JSON.stringify(cmd) + "\n")
        }
    }

    // The lists are keyed models: when the backend sends fresh state, rows with the same id are
    // updated in place. With plain arrays as Repeater models every update destroyed and rebuilt
    // all rows, so a slider being dragged was deleted under the mouse (and rows were rebuilt on
    // every player update too).
    ScriptModel { id: playbackModel;  objectProp: "id";   values: popup.audioData.playback  || [] }
    ScriptModel { id: recordingModel; objectProp: "id";   values: popup.audioData.recording || [] }
    ScriptModel { id: sinksModel;     objectProp: "id";   values: popup.audioData.sinks     || [] }
    ScriptModel { id: sourcesModel;   objectProp: "id";   values: popup.audioData.sources   || [] }
    ScriptModel { id: cardsModel;     objectProp: "name"; values: popup.audioData.cards     || [] }

    function formatTime(secs) {
        if (isNaN(secs) || secs < 0) return "0:00"
        var m = Math.floor(secs / 60)
        var s = Math.floor(secs % 60)
        return m + ":" + (s < 10 ? "0" + s : s)
    }

    component AudioSlider: Item {
        id: sld
        property real value: 0.0
        property real maxVal: 1.0
        property bool isDragging: false
        // Local value driven directly by the mouse while dragging, so the handle
        // tracks the cursor immediately instead of waiting on a backend round-trip
        // (pactl/playerctl call -> emitted state -> value binding update) each frame.
        property real dragValue: 0.0
        // After release, keep showing the dragged value until the backend reports it (or 1 s),
        // instead of snapping back to the old value for a moment.
        property bool settling: false
        readonly property real displayValue: (isDragging || settling) ? dragValue : value
        onValueChanged: if (settling && Math.abs(value - dragValue) <= Math.max(1, maxVal * 0.01)) settling = false
        Timer { id: settleTimer; interval: 1000; onTriggered: sld.settling = false }
        // Last value actually sent to the backend. Only emit moved() again once
        // the rounded value changes, instead of on every single mouse-move pixel -
        // otherwise a drag floods the backend with a subprocess call + full state
        // rescan per pixel, and the resulting command backlog is what was still
        // making dragging feel laggy/buggy.
        property real lastEmitted: -1
        signal moved(real val)
        implicitHeight: 24
        implicitWidth: parent.width

        Rectangle {
            id: sldTrack
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 6
            radius: 2
            color: popup.surface2

            Rectangle {
                height: parent.height
                radius: 2
                width: parent.width * Math.min(sld.displayValue / sld.maxVal, 1.0)
                color: theme.color4
            }

            Rectangle {
                x: (sldTrack.width * Math.min(sld.displayValue / sld.maxVal, 1.0)) - (width / 2)
                anchors.verticalCenter: parent.verticalCenter
                width: 14
                height: 14
                radius: 2
                color: theme.foreground
                border.color: theme.color1
                border.width: 1
            }
        }

        MouseArea {
            anchors.fill: parent
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            onPressed: function(mouse) { sld.isDragging = true; sld.settling = false; handlePosition(mouse) }
            onPositionChanged: function(mouse) { if (sld.isDragging) handlePosition(mouse) }
            onReleased: {
                if (Math.round(sld.dragValue) !== Math.round(sld.lastEmitted)) sld.moved(sld.dragValue)
                sld.lastEmitted = -1
                sld.settling = true; settleTimer.restart()
                sld.isDragging = false
            }
            function handlePosition(mouse) {
                var pct = Math.max(0, Math.min(mouse.x, width)) / width
                var val = pct * sld.maxVal
                sld.dragValue = val
                if (Math.round(val) !== Math.round(sld.lastEmitted)) {
                    sld.lastEmitted = val
                    sld.moved(val)
                }
            }
        }
    }

    component DeviceRow: Rectangle {
        width: parent.width
        height: devCol.implicitHeight + 16
        color: popup.surface1
        border.color: theme.color1      // same outline on every row; the check button marks the default
        border.width: 1
        radius: 2

        property string devType: ""

        Column {
            id: devCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 8

            Item {
                width: parent.width
                height: 24

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Text { text: devType === "sink" ? "\uf028" : "\uf130"; font.family: theme.fontMono; font.pixelSize: 14; color: theme.color1 }
                    Text { text: modelData.description; font.family: theme.fontMain; font.pixelSize: 11; color: theme.foreground; elide: Text.ElideRight; width: Math.min(380, devCol.width - 100) }
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Rectangle {
                        width: 30; height: 30; radius: 2
                        color: modelData.is_default ? theme.color15 : popup.surface2
                        Text { anchors.centerIn: parent; text: "\uf00c"; font.family: theme.fontMono; font.pixelSize: 14; color: modelData.is_default ? theme.background : theme.foreground }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.sendCommand({action: "default", type: devType, name: modelData.name}) }
                    }
                    // Unmuted state is now the one that "pops" (color5) - muted is
                    // the quiet/de-emphasized state, which reads more naturally.
                    Rectangle {
                        width: 30; height: 30; radius: 2
                        color: modelData.mute ? popup.surface2 : theme.color5
                        Text { anchors.centerIn: parent; text: "\uf028"; font.family: theme.fontMono; font.pixelSize: 14; color: modelData.mute ? theme.color1 : theme.background }
                        // Drawn manually rather than relying on a specific mute/slash
                        // glyph existing in whatever Nerd Font variant is installed -
                        // a missing glyph renders as an empty box (tofu).
                        Rectangle {
                            visible: modelData.mute
                            anchors.centerIn: parent
                            width: 20; height: 2; radius: 1
                            rotation: 45
                            color: theme.color1
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.sendCommand({action: "mute", type: devType, id: modelData.id, value: "toggle"}) }
                    }
                }
            }

            AudioSlider {
                value: modelData.volume
                maxVal: 150
                onMoved: function(val) {
                    backend.sendCommand({action: "volume", type: devType, id: modelData.id, value: Math.round(val) + "%"})
                }
            }

            Item {
                width: parent.width
                height: 16
                Text { text: "0%"; font.family: theme.fontMain; font.pixelSize: 11; color: theme.foreground; opacity: 0.55; anchors.left: parent.left }
                Text { text: modelData.volume + "% (" + modelData.db + ")"; font.family: theme.fontMain; font.pixelSize: 11; color: theme.foreground; opacity: 0.55; anchors.horizontalCenter: parent.horizontalCenter }
                Text { text: "150%"; font.family: theme.fontMain; font.pixelSize: 11; color: theme.foreground; opacity: 0.55; anchors.right: parent.right }
            }
        }
    }

    component StreamRow: Rectangle {
        width: parent.width
        height: streamCol.implicitHeight + 16
        color: popup.surface1
        border.color: theme.color1
        border.width: 1
        radius: 2
        property string streamType: ""

        Column {
            id: streamCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 8

            Item {
                width: parent.width
                height: 24

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Text { text: streamType === "sink-input" ? "\uf001" : "\uf130"; font.family: theme.fontMono; font.pixelSize: 14; color: theme.color1 }
                    Text { text: modelData.name; font.family: theme.fontMain; font.pixelSize: 11; color: theme.foreground; elide: Text.ElideRight; width: Math.min(420, streamCol.width - 64) }
                }

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Rectangle {
                        width: 30; height: 30; radius: 2
                        color: modelData.mute ? popup.surface2 : theme.color5
                        Text { anchors.centerIn: parent; text: "\uf028"; font.family: theme.fontMono; font.pixelSize: 14; color: modelData.mute ? theme.color1 : theme.background }
                        Rectangle {
                            visible: modelData.mute
                            anchors.centerIn: parent
                            width: 20; height: 2; radius: 1
                            rotation: 45
                            color: theme.color1
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: backend.sendCommand({action: "mute", type: streamType, id: modelData.id, value: "toggle"}) }
                    }
                }
            }

            AudioSlider {
                value: modelData.volume
                maxVal: 150
                onMoved: function(val) {
                    backend.sendCommand({action: "volume", type: streamType, id: modelData.id, value: Math.round(val) + "%"})
                }
            }

            Item {
                width: parent.width
                height: 16
                Text { text: "0%"; font.family: theme.fontMain; font.pixelSize: 11; color: theme.foreground; opacity: 0.55; anchors.left: parent.left }
                Text { text: modelData.volume + "% (" + modelData.db + ")"; font.family: theme.fontMain; font.pixelSize: 11; color: theme.foreground; opacity: 0.55; anchors.horizontalCenter: parent.horizontalCenter }
                Text { text: "150%"; font.family: theme.fontMain; font.pixelSize: 11; color: theme.foreground; opacity: 0.55; anchors.right: parent.right }
            }
        }
    }

    Rectangle {
        id: panelSurface
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        width: popup.panelWidth
        height: popup.panelHeight
        transform: Translate { y: popup.slideY }
        color: theme.background
        border.color: theme.color1
        border.width: 1
        radius: 5
        clip: true

        // Eats clicks so they don't fall through to the close-catcher MouseArea behind it
        MouseArea { anchors.fill: parent }

        Column {
            id: mainCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12

            Row {
                width: parent.width
                spacing: 6

                Repeater {
                    model: ["Playback", "Recording", "Outputs", "Inputs", "Cards"]
                    Rectangle {
                        width: (parent.width - 24) / 5
                        height: 36
                        radius: 2
                        color: activeTab === index ? theme.color4 : popup.surface1
                        border.color: activeTab === index ? "transparent" : theme.color1
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            font.family: theme.fontMain
                            font.pixelSize: popup.portrait ? 12 : 15
                            font.weight: activeTab === index ? Font.Bold : Font.Normal
                            color: activeTab === index ? theme.background : theme.foreground
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: activeTab = index
                        }
                    }
                }
            }

            Flickable {
                width: parent.width
                height: mainCol.height - 48 - (mprisContainer.visible ? mprisContainer.height + 12 : 0)
                contentHeight: listCol.implicitHeight
                clip: true

                Column {
                    id: listCol
                    width: parent.width
                    spacing: 8

                    Repeater {
                        model: activeTab === 0 ? playbackModel : []
                        StreamRow { streamType: "sink-input" }
                    }

                    Repeater {
                        model: activeTab === 1 ? recordingModel : []
                        StreamRow { streamType: "source-output" }
                    }

                    Repeater {
                        model: activeTab === 2 ? sinksModel : []
                        DeviceRow { devType: "sink" }
                    }

                    Repeater {
                        model: activeTab === 3 ? sourcesModel : []
                        DeviceRow { devType: "source" }
                    }

                    Repeater {
                        model: activeTab === 4 ? cardsModel : []
                        Rectangle {
                            id: cardRow
                            width: parent.width
                            height: cardCol.implicitHeight + 16
                            color: popup.surface1
                            border.color: theme.color1
                            border.width: 1
                            radius: 2
                            property var card: modelData

                            Column {
                                id: cardCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 10
                                spacing: 8

                                Text {
                                    text: cardRow.card.description
                                    font.family: theme.fontMain
                                    font.pixelSize: 11
                                    color: theme.foreground
                                    elide: Text.ElideRight
                                    width: parent.width
                                }

                                Flow {
                                    width: parent.width
                                    spacing: 6

                                    Repeater {
                                        model: cardRow.card.profiles
                                        Rectangle {
                                            id: profileChip
                                            readonly property bool active: cardRow.card.active_profile === modelData.name
                                            width: chipText.implicitWidth + 16
                                            height: 26
                                            radius: 2
                                            color: active ? theme.color4 : popup.surface2

                                            Text {
                                                id: chipText
                                                anchors.centerIn: parent
                                                text: modelData.description
                                                font.family: theme.fontMain
                                                font.pixelSize: 9
                                                color: profileChip.active ? theme.background : theme.foreground
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: backend.sendCommand({action: "profile", card: cardRow.card.name, profile: modelData.name})
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        visible: (activeTab === 0 && popup.audioData.playback.length === 0) || (activeTab === 1 && popup.audioData.recording.length === 0)
                        text: activeTab === 0 ? "No applications currently playing audio" : "No applications currently recording audio"
                        font.family: theme.fontMain
                        font.pixelSize: 12
                        color: theme.foreground
                        opacity: 0.5
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 100
                    }
                }
            }

            Rectangle {
                id: mprisContainer
                width: parent.width
                height: popup.portrait ? 300 : 150
                color: popup.surface1
                radius: 2
                border.color: theme.color1
                border.width: 1
                visible: popup.mprisData.status !== "Stopped" && popup.mprisData.title !== "No Media" && popup.mprisData.title !== "No Media Playing"

                Item {
                    id: art
                    width: popup.portrait ? 120 : 130
                    height: width
                    // landscape: left, vertically centered | portrait: top center, text stacked below
                    anchors.left: popup.portrait ? undefined : parent.left
                    anchors.leftMargin: 10
                    anchors.verticalCenter: popup.portrait ? undefined : parent.verticalCenter
                    anchors.horizontalCenter: popup.portrait ? parent.horizontalCenter : undefined
                    anchors.top: popup.portrait ? parent.top : undefined
                    anchors.topMargin: 14

                    // Set to true if the real art URL fails to load, forcing the
                    // vinyl.png fallback even though metadata claimed art existed.
                    property bool artFailed: false

                    readonly property bool usingFallback: !popup.mprisData.art || popup.mprisData.art.length === 0 || artFailed

                    Rectangle {
                        id: vinylDisc
                        anchors.fill: parent
                        radius: width / 2
                        color: popup.surface2

                        Image {
                            id: artImg
                            anchors.fill: parent
                            // Place vinyl.png next to the backend script:
                            // ~/scripts/quickshell/assets/vinyl.png
                            source: art.usingFallback ? "file://" + Quickshell.env("HOME") + "/scripts/quickshell/assets/vinyl.png" : popup.mprisData.art
                            fillMode: Image.PreserveAspectCrop
                            visible: false
                            onStatusChanged: {
                                if (status === Image.Error && !art.usingFallback) {
                                    art.artFailed = true
                                }
                            }
                        }

                        // Rectangle.clip only clips children to the bounding box, not to
                        // the rounded radius - so a plain `clip: true` here still let the
                        // square Image paint right over the rounded corners. Mask it
                        // properly instead.
                        MultiEffect {
                            anchors.fill: artImg
                            source: artImg
                            maskEnabled: true
                            maskSource: vinylMask
                            // Soft ~1px edge instead of a hard on/off cut (the jaggies)
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                            visible: artImg.status === Image.Ready
                        }

                        Rectangle {
                            id: vinylMask
                            anchors.fill: parent
                            color: "transparent"
                            opacity: 0
                            // The white circle is inset 1px *inside* the full-size mask
                            // texture (MultiEffect stretches the mask to the effect size,
                            // so shrinking the mask item itself wouldn't work). This makes
                            // the art's soft edge finish under the rim instead of bleeding.
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 1
                                radius: width / 2
                                color: "white"
                                antialiasing: true
                            }
                            layer.enabled: true
                            layer.smooth: true
                            // Render the mask at 2x so its curved edge has sub-pixel detail
                            layer.textureSize: Qt.size(width * 2, height * 2)
                        }

                        Text { anchors.centerIn: parent; text: "\uf001"; font.family: theme.fontMono; font.pixelSize: 24; color: theme.color1; visible: artImg.status !== Image.Ready && !art.usingFallback }

                        // Spindle hole, like a vinyl record's center - vinyl.png already
                        // has its own printed hole/label, so this only draws on top of
                        // real album art, not the fallback image.
                        Rectangle {
                            visible: !art.usingFallback
                            anchors.centerIn: parent
                            // Centered anchors snap to whole pixels by default; with an odd
                            // hole size (13px in a 130px disc) that left the hole 0.5px off
                            // the rotation center on both axes -> a ~0.7px orbit while spinning.
                            // Even size + no snapping keeps it dead-center.
                            anchors.alignWhenCentered: false
                            width: Math.round(parent.width * 0.05) * 2
                            height: width
                            radius: width / 2
                            color: theme.background
                            border.color: theme.color1
                            border.width: 1
                        }
                    }

                    // Thin stationary rim over the disc edge (outside vinylDisc so it
                    // doesn't rotate): hides any remaining stair-stepping on the cutout.
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "transparent"
                        border.color: theme.color1
                        border.width: 1
                        antialiasing: true
                    }

                    RotationAnimation {
                        target: vinylDisc
                        property: "rotation"
                        from: 0
                        to: 360
                        duration: 1800 // 33 1/3 RPM - standard LP turntable speed
                        loops: Animation.Infinite
                        // keep the animation alive and pause it, so the disc stays where it stopped
                        // (toggling `running` restarted it from 0 degrees); also paused while closed
                        running: true
                        paused: !popup.spinOn || !popup.isOpen
                    }
                }

                // Hidden probe measuring the natural (un-elided) width of the title,
                // used to figure out how much extra room - if any - titleCol needs
                // beyond its default centered width.
                Text {
                    id: titleMeasure
                    visible: false
                    font.family: theme.fontMain
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    text: popup.mprisData.title
                }

                readonly property real mprisFixedLeftMargin: popup.portrait ? 16 : art.width + 26
                readonly property real mprisEdgeGutter: popup.portrait ? 16 : 20

                // Title: the only piece allowed to change width. Left margin stays
                // fixed so a short title is centered exactly like before; right
                // margin shrinks - growing into the empty space on the right - only
                // when the title text actually needs more room than the default
                // centered box provides.
                Column {
                    id: titleCol
                    readonly property real neededWidth: titleMeasure.implicitWidth
                    readonly property real availableAtMirror: mprisContainer.width - (mprisContainer.mprisFixedLeftMargin * 2)
                    readonly property real overflow: Math.max(0, neededWidth - availableAtMirror)
                    readonly property real dynamicRightMargin: Math.max(mprisContainer.mprisEdgeGutter, mprisContainer.mprisFixedLeftMargin - overflow)

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: mprisContainer.mprisFixedLeftMargin
                    anchors.rightMargin: dynamicRightMargin
                    Behavior on anchors.rightMargin { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    anchors.verticalCenter: popup.portrait ? undefined : parent.verticalCenter
                    anchors.verticalCenterOffset: -30
                    anchors.top: popup.portrait ? art.bottom : undefined
                    anchors.topMargin: 10

                    Text {
                        text: popup.mprisData.title
                        font.family: theme.fontMain
                        font.pixelSize: 24
                        font.weight: Font.Bold
                        color: theme.foreground
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        width: parent.width
                    }
                }

                // Artist/album: always centered on the panel's true center (fixed,
                // mirrored margins on both sides) - never follows the title's box,
                // so a short artist name doesn't drift off-center just because the
                // title above it needed extra room.
                Text {
                    id: artistText
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: mprisContainer.mprisFixedLeftMargin
                    anchors.rightMargin: mprisContainer.mprisFixedLeftMargin
                    anchors.verticalCenter: popup.portrait ? undefined : parent.verticalCenter
                    anchors.verticalCenterOffset: -8
                    anchors.top: popup.portrait ? titleCol.bottom : undefined
                    anchors.topMargin: 2
                    text: popup.mprisData.artist + (popup.mprisData.album ? "  |  " + popup.mprisData.album : "")
                    font.family: theme.fontMain
                    font.pixelSize: 18
                    color: theme.foreground
                    opacity: 0.6
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                // Progress bar: fixed position, independent of the title's width.
                // Always extends out to the right edge (fixed edge gutter) rather
                // than mirroring the art's width like the title does, per request.
                Column {
                    id: progressCol
                    // hidden when the player reports no length (Navidrome in Firefox): a bar stuck
                    // at 0:00 that seeks nowhere is worse than none
                    visible: popup.mprisData.length > 0
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: mprisContainer.mprisFixedLeftMargin
                    anchors.rightMargin: mprisContainer.mprisEdgeGutter
                    anchors.verticalCenter: popup.portrait ? undefined : parent.verticalCenter
                    anchors.verticalCenterOffset: 15
                    anchors.top: popup.portrait ? artistText.bottom : undefined
                    anchors.topMargin: 12
                    spacing: 1

                    AudioSlider {
                        id: mprisSlider
                        value: popup.localPos
                        maxVal: popup.mprisData.length
                        onMoved: function(val) {
                            backend.sendCommand({action: "mpris", cmd: "position", value: val})
                        }
                    }
                    Item {
                        width: parent.width
                        height: 1
                        Text { text: popup.formatTime(popup.localPos); font.family: theme.fontMain; font.pixelSize: 14; color: theme.foreground; anchors.left: parent.left }
                        Text { text: popup.formatTime(popup.mprisData.length); font.family: theme.fontMain; font.pixelSize: 14; color: theme.foreground; anchors.right: parent.right }
                    }
                }

                // Transport buttons: locked to the true center of mprisContainer,
                // completely independent of title/progress width so they never
                // drift under the cursor when the track name changes length.
                // Click areas are 56x48 (landscape 56x36: stays clear of the progress bar) around each 30 px icon (the Items are smaller so the
                // layout stays as it was; the old area was the Item: 32x10 in landscape)
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: popup.portrait ? undefined : parent.verticalCenter
                    anchors.verticalCenterOffset: 45
                    anchors.top: popup.portrait ? progressCol.bottom : undefined
                    anchors.topMargin: 20
                    spacing: popup.portrait ? 32 : 28
                    Item {
                        width: popup.portrait ? 48 : 32; height: popup.portrait ? 44 : 10   // portrait: finger/stylus-sized
                        Text { anchors.centerIn: parent; text: "\uf048"; font.family: theme.fontMono; font.pixelSize: 30; color: theme.color1 }
                        MouseArea { anchors.centerIn: parent; width: 56; height: popup.portrait ? 48 : 36; cursorShape: Qt.PointingHandCursor; onClicked: backend.sendCommand({action: "mpris", cmd: "previous"}) }
                    }
                    Item {
                        width: popup.portrait ? 48 : 32; height: popup.portrait ? 44 : 10   // portrait: finger/stylus-sized
                        Text { anchors.centerIn: parent; text: popup.mprisData.status === "Playing" ? "\uf04c" : "\uf04b"; font.family: theme.fontMono; font.pixelSize: 30; color: theme.color1 }
                        MouseArea { anchors.centerIn: parent; width: 56; height: popup.portrait ? 48 : 36; cursorShape: Qt.PointingHandCursor; onClicked: backend.sendCommand({action: "mpris", cmd: "play-pause"}) }
                    }
                    Item {
                        width: popup.portrait ? 48 : 32; height: popup.portrait ? 44 : 10   // portrait: finger/stylus-sized
                        Text { anchors.centerIn: parent; text: "\uf051"; font.family: theme.fontMono; font.pixelSize: 30; color: theme.color1 }
                        MouseArea { anchors.centerIn: parent; width: 56; height: popup.portrait ? 48 : 36; cursorShape: Qt.PointingHandCursor; onClicked: backend.sendCommand({action: "mpris", cmd: "next"}) }
                    }
                }
            }
        }
    }
}
