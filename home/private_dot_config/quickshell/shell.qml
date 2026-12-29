import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications

ShellRoot {
    id: root
    // put caffeine back on if it was on before quickshell (re)started or the PC rebooted
    // (was in PowerMenu, i.e. once per screen and only while the menu existed)
    Component.onCompleted: Quickshell.execDetached([Quickshell.env("HOME") + "/scripts/quickshell/caffeine.sh", "restore"])

    Theme   { id: theme }
    NiriIpc { id: niriIpc }

    // Plain-data notification store (see NotifStore.qml)
    NotifStore { id: notifState }

    // Session lock: `quickshell ipc call lock lock`
    Lock { id: lockScreen }
    // No reloads while locked. A reload under the lock either UNLOCKED the session (Lock.qml's state
    // starts over as unlocked and the handed-over lock follows it; 12-17 a chezmoi apply dropped the
    // login lock) or, with the state carried over, made a second lock that niri rejects by
    // disconnecting quickshell, leaving the screen locked with no password box. So: no file-watch
    // reloads while locked (chezmoi apply / editing a .qml just takes effect at the next change or
    // `qs ipc call shell reload` after unlocking), and the IPC reload below refuses.
    Binding { target: Quickshell; property: "watchFiles"; value: !lockScreen.locked }
    // Idle: dim / lock / screens off, lock before sleep (replaces hypridle; Idle.qml)
    Idle { id: idle; lock: lockScreen }

    // Touch mode action sheet (scripts/touch-mode.sh): `qs ipc call touch sheet`
    TouchSheet { id: touchSheet }
    // touch-mode screens: an Arch icon over the open wallpaper picker, tap = close (SkwdHotspot.qml)
    SkwdHotspot { screens: touchSheet.touchScreens }

    // On-screen keyboard: `qs ipc call osk toggle` (also the action sheet's Keyboard button)
    Keyboard { id: osk }
    // Touch mode: a text field in a bar panel (Wi-Fi password, notification reply) brings the keyboard up,
    // and it closes again with the field if the field opened it. The keyboard is re-mapped on top
    // (raise): panels are full-screen layers that close on a tap outside them, so a panel mapped after
    // the keyboard sat over it and every key "tapped outside" and closed the panel.
    property bool oskByPanel: false
    Connections {
        target: PanelKeyboard
        function onTypingChanged() {
            if (PanelKeyboard.typing && theme.touchOutputs.length > 0) {
                // a panel field: always small, so it fits beside the panel, even if the keyboard was already
                // open at another size (size key: Small <-> Full, this time only; OSK_SIZE is untouched)
                if (!osk.shown) root.oskByPanel = true
                osk.forPanel = true
                osk.sizeOverride = "small"
                osk.raise()
            } else if (!PanelKeyboard.typing) {
                osk.forPanel = false
                if (root.oskByPanel) { root.oskByPanel = false; osk.shown = false }
                else osk.sizeOverride = ""          // it was open before: back to the size it had
            }
        }
    }
    // a panel opening while the keyboard is up: put the keyboard back above it once it's mapped
    Timer { id: oskOverPanel; interval: 120; onTriggered: if (osk.shown) osk.raise() }

    // Controllers: hold Select = action sheet, hold Start = mouse mode (Controller.qml, padd.py)
    Controller { id: pad }
    // controller recording flash (scripts/controller-record.py)
    RecFlash {}

    // `qs ipc call shell reload`: reload the config by hand. The file watcher can lose track of
    // files that chezmoi replaces on apply, and then edits never load.
    IpcHandler {
        target: "shell"
        function reload(): string {
            if (lockScreen.locked) return "refused: screen is locked (a reload would drop the lock)"
            Quickshell.reload(false); return "reloading"
        }
    }

    NotificationServer {
        id: notifServer
        keepOnReload: false
        actionsSupported: true
        imageSupported:   true
        // Lets apps (e.g. KDE Connect texts) attach a real inline reply
        inlineReplySupported: true
        onNotification: function(notif) {
            notif.tracked = true
            notifState.add(notif)
        }
    }

    // ── Bar + notification center + toasts (one set per screen) ──────────────
    Variants {
        model: Quickshell.screens

        Item {
            id: wrapper
            required property var modelData
            property var  thisScreen:      wrapper.modelData
            // Only one panel open at a time: "", "notif", "power", "network",
            // "calendar" or "media". The booleans below are what panels bind to.
            property string openPanel: ""
            readonly property bool notifCenterOpen: openPanel === "notif"
            readonly property bool powerMenuOpen:   openPanel === "power"
            readonly property bool networkMenuOpen: openPanel === "network"
            readonly property bool calendarOpen:    openPanel === "calendar"
            readonly property bool mediaCenterOpen: openPanel === "media"
            property bool dnd: false

            function toggle(name) {
                openPanel = (openPanel === name) ? "" : name
            }
            readonly property string panelKey: "panel:" + (thisScreen ? thisScreen.name : "")
            onOpenPanelChanged: {
                OpenPanels.set(panelKey, thisScreen ? thisScreen.name : "", openPanel !== "")
                if (openPanel !== "" && osk.shown) oskOverPanel.restart()
            }
            Connections {
                target: OpenPanels
                function onCloseAll(keep) { if (keep !== wrapper.panelKey) wrapper.openPanel = "" }
            }
            Component.onDestruction: OpenPanels.set(panelKey, "", false)     // monitor unplugged with a panel open
            function close(name)  {
                if (openPanel === name) openPanel = ""
            }

            // Popup menus are only built while open, and kept 30 s after closing (instant reopen,
            // and the close animation finishes); then they're unloaded to free their memory.
            // Built closed and opened one frame later so their open animation runs as before.
            Timer { id: lingerNotif;    interval: 30000 }
            Timer { id: lingerPower;    interval: 30000 }
            Timer { id: lingerNetwork;  interval: 30000 }
            Timer { id: lingerCalendar; interval: 30000 }
            Timer { id: lingerMedia;    interval: 30000 }
            onNotifCenterOpenChanged: if (!notifCenterOpen) lingerNotif.restart()
            onPowerMenuOpenChanged:   if (!powerMenuOpen)   lingerPower.restart()
            onNetworkMenuOpenChanged: if (!networkMenuOpen) lingerNetwork.restart()
            onCalendarOpenChanged:    if (!calendarOpen)    lingerCalendar.restart()
            onMediaCenterOpenChanged: if (!mediaCenterOpen) lingerMedia.restart()

            // `quickshell ipc call panels toggle <notif|power|network|calendar|media>`
            // (usable from niri binds); handled by the first screen's bar
            IpcHandler {
                target: "panels"
                enabled: wrapper.thisScreen === Quickshell.screens[0]
                function toggle(name: string): void { wrapper.toggle(name) }
                function close(): void { wrapper.openPanel = "" }
            }
            // the same for one screen: `qs ipc call panels:DP-1 toggle calendar`
            IpcHandler {
                target: "panels:" + wrapper.thisScreen.name
                function toggle(name: string): void { wrapper.toggle(name) }
                function close(): void { wrapper.openPanel = "" }
            }

            // One transparent catcher on EVERY screen while a panel or menu is open on any of them: it
            // sits above normal windows but under the panels (Top vs Overlay layer) and stops at the bar,
            // so any click outside the open panel closes it (on press), bar icons keep working,
            // Esc closes, and Left/Right switch calendar months.
            PanelWindow {
                id: catcher
                screen: wrapper.thisScreen
                visible: OpenPanels.any
                anchors { top: true; bottom: true; left: true; right: true }
                WlrLayershell.margins.bottom: theme.barHeightFor(wrapper.thisScreen)
                WlrLayershell.layer:         WlrLayer.Top
                WlrLayershell.exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace:     "quickshell-catcher"
                // keyboard for Esc / arrows (only the screen with the panel), except while a panel text field is in use
                WlrLayershell.keyboardFocus: !PanelKeyboard.typing && OpenPanels.onScreen(wrapper.thisScreen ? wrapper.thisScreen.name : "")
                                             ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
                color: "transparent"
                Item {
                    anchors.fill: parent
                    focus: true
                    Keys.onPressed: function(e) {
                        if (e.key === Qt.Key_Escape) { OpenPanels.closeAll(""); e.accepted = true }
                        else if (wrapper.openPanel === "calendar" && e.key === Qt.Key_Left)  { if (calendarLoader.item) calendarLoader.item.prevMonth(); e.accepted = true }
                        else if (wrapper.openPanel === "calendar" && e.key === Qt.Key_Right) { if (calendarLoader.item) calendarLoader.item.nextMonth(); e.accepted = true }
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.AllButtons
                        onPressed: OpenPanels.closeAll("")
                    }
                }
            }

            PanelWindow {
                id: bar
                screen: wrapper.thisScreen
                anchors.bottom: true
                anchors.left:   true
                anchors.right:  true
                implicitHeight: theme.barHeightFor(wrapper.thisScreen)
                WlrLayershell.layer:         WlrLayer.Bottom
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                WlrLayershell.namespace:     "quickshell"
                color: "transparent"
                Rectangle {
                    anchors.fill: parent; color: theme.background
                    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: OpenPanels.closeAll("") }   // empty part of the bar
                }

                QtObject {
                    id: tooltipBridge
                    property bool _vis:   false
                    property var  _lines: []
                    property int  _cx:    0
                    function show(item, visible, lines) {
                        if (visible && lines && lines.length > 0) {
                            var filtered = lines.filter(function(l) {
                                return l && l.toString().trim() !== ""
                            })
                            if (filtered.length === 0) { _vis = false; return }
                            var pt = item.mapToItem(bar.contentItem, item.width / 2, 0)
                            _cx = pt.x; _lines = filtered; _vis = true
                        } else { _vis = false }
                    }
                }

                // its own Overlay window, not a popup of the bar: the bar is on the Bottom layer and
                // Umbriel keeps a popup on its parent's layer, so it opened under the windows
                PanelWindow {
                    id: tooltipWindow
                    screen:        wrapper.thisScreen
                    visible:       tooltipBridge._vis
                                   && tooltipBridge._lines.length > 0
                                   && wrapper.openPanel === ""
                    color:         "transparent"
                    anchors { bottom: true; left: true }
                    WlrLayershell.margins.left:   Math.max(0, Math.min(tooltipBridge._cx - tipRect.implicitWidth / 2, bar.width - tipRect.implicitWidth))
                    WlrLayershell.margins.bottom: theme.barHeightFor(wrapper.thisScreen) + 2
                    WlrLayershell.layer:          WlrLayer.Overlay
                    WlrLayershell.keyboardFocus:  WlrKeyboardFocus.None
                    WlrLayershell.exclusionMode:  ExclusionMode.Ignore
                    WlrLayershell.namespace:      "quickshell-tooltip"
                    mask: Region {}               // clicks go through
                    implicitWidth: tipRect.implicitWidth
                    implicitHeight: tipRect.implicitHeight

                    Rectangle {
                        id: tipRect
                        anchors.fill: parent
                        color: theme.background
                        border.color: theme.caution
                        border.width: 1
                        radius: 5
                        implicitWidth: tipCol.implicitWidth + 20
                        implicitHeight: tipCol.implicitHeight + 14

                        Column {
                            id: tipCol
                            anchors.centerIn: parent
                            spacing: 2
                            Repeater {
                                model: tooltipBridge._lines
                                Text {
                                    text: modelData ? modelData.toString() : ""
                                    font.family: theme.fontMain
                                    font.pointSize: 9
                                    font.weight: Font.Medium
                                    color: theme.foreground
                                    wrapMode: Text.NoWrap
                                }
                            }
                        }
                    }
                }

                // Bar contents drawn at 26 px and scaled as one block (bigger in touch mode)
                Item {
                    id: barContent
                    readonly property real s: theme.barScaleFor(wrapper.thisScreen)
                    width: bar.width / s
                    height: 26
                    scale: s
                    transformOrigin: Item.TopLeft

                // ── Left ──────────────────────────────────────────────────────
                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0

                    Item {
                        id: archArea
                        property bool _trayHovered: false
                        property bool _trayPinned: false
                        width: archIcon.implicitWidth
                        height: 26
                        Text {
                            id: archIcon
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            leftPadding: 8
                            rightPadding: 0
                            text: "\uF303"
                            font.family: theme.fontMono
                            font.pixelSize: 19
                            color: theme.foreground
                            verticalAlignment: Text.AlignVCenter
                        }
                        Timer {
                            id: trayHideTimer
                            interval: 200
                            repeat: false
                            // still over the Arch icon or the tray strip (exit/enter can arrive out of order): keep it open
                            onTriggered: {
                                if (trayItems.menuVisible || trayItems.hovered || archMouse.containsMouse) return
                                archArea._trayHovered = false
                            }
                        }
                        MouseArea {
                            id: archMouse
                            // hit area bigger than the icon (to the bar's top and bottom edges, a bit to the
                            // right): a stylus tap slides a few px and the 27 px icon lost it
                            // (TapHandler WithinBounds cancels a tap that leaves the area)
                            anchors.fill: parent
                            anchors.topMargin: -10; anchors.bottomMargin: -10; anchors.rightMargin: -6
                            hoverEnabled: true
                            // touch mode: no hover reveal (a finger press counts as hover, so every tap flashed
                            // the tray open); hold to pin it instead
                            onEntered: {
                                if (wrapper.thisScreen && theme.isTouch(wrapper.thisScreen.name)) return
                                trayHideTimer.stop(); archArea._trayHovered = true
                            }
                            onExited: trayHideTimer.restart()
                            // hold: pin / unpin the tray (no click follows, so rofi doesn't open).
                            // Mouse + stylus: pressAndHold / onClicked like every other bar button (the
                            // stylus arrives as Qt-synthesized mouse). Finger: MouseArea never fires
                            // pressAndHold for touch, so a TapHandler does the long press and the taps.
                            // The stylus used to go through the TapHandler too, which was much harder to
                            // hit (waits for a double tap; pen pressure dropouts counted as a 2nd tap)
                            function togglePin() {
                                archArea._trayPinned = !archArea._trayPinned
                                if (!archArea._trayPinned) { trayItems.closeMenu(); archArea._trayHovered = false }
                            }
                            pressAndHoldInterval: 450
                            onPressAndHold: function(mouse) { if (mouse.button === Qt.LeftButton) togglePin() }
                            TapHandler {
                                acceptedDevices: PointerDevice.TouchScreen
                                onPressedChanged: if (pressed) archMouse.lastTouch = Date.now()
                                longPressThreshold: 0.45
                                gesturePolicy: TapHandler.WithinBounds
                                onLongPressed: parent.togglePin()
                                // this handler keeps the touch, so the MouseArea's onClicked never sees it.
                                // tap = rofi, double-tap = wallpaper picker (touch has no right-click): a
                                // single tap waits 250 ms to see whether a second one follows
                                onTapped: (pt, button) => {
                                    if (tapCount >= 2) {
                                        archTapTimer.stop()
                                        wrapper.openPanel = ""
                                        Quickshell.execDetached(["sh", "-c", "pkill -x rofi; exec \"$HOME/scripts/quickshell/wallpaper-picker.sh\""])
                                    } else archTapTimer.restart()
                                }
                            }
                            Timer { id: archTapTimer; interval: 250; onTriggered: archMouse.leftAction() }
                            property real lastTouch: 0
                            // left: toggle rofi | right: toggle wallpaper picker | middle: fastfetch terminal
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            cursorShape: Qt.PointingHandCursor
                            function leftAction() {
                                wrapper.openPanel = ""
                                // touch mode on this screen: rofi with the on-screen keyboard
                                if (wrapper.thisScreen && theme.isTouch(wrapper.thisScreen.name)) touchSheet.launcher()
                                else Quickshell.execDetached(["sh", "-c", "exec \"$HOME/scripts/quickshell/rofi-launcher.sh\""])
                            }
                            onClicked: function(mouse) {
                                // a finger tap is the TapHandler's; a stylus tap (also synthesized) is ours
                                if (mouse.source !== Qt.MouseEventNotSynthesized && Date.now() - archMouse.lastTouch < 1500) return
                                wrapper.openPanel = ""
                                if (mouse.button === Qt.RightButton)
                                    // open / close (and on touch screens the Arch icon over it)
                                    Quickshell.execDetached(["sh", "-c", "exec \"$HOME/scripts/quickshell/wallpaper-picker.sh\""])
                                else if (mouse.button === Qt.MiddleButton)
                                    Quickshell.execDetached(["bash", Quickshell.env("HOME") + "/scripts/quickshell/arch-icon.sh"])
                                else if (mouse.source !== Qt.MouseEventNotSynthesized)
                                    leftAction()      // stylus: like a finger
                                else
                                    Quickshell.execDetached(["sh", "-c", "exec \"$HOME/scripts/quickshell/rofi-launcher.sh\""])
                            }
                        }
                    }

                    Tray {
                        id: trayItems
                        height: 26
                        barWindow: bar
                        // hover the Arch icon (mouse), or hold it to pin the tray open / closed (touch: hover
                        // only lasts while the finger is down, too short to long-press an item for its menu)
                        trayVisible: archArea._trayHovered || archArea._trayPinned
                        onTrayEntered: { trayHideTimer.stop(); archArea._trayHovered = true }
                        onTrayExited: trayHideTimer.restart()
                        onMenuDismissed: trayHideTimer.restart()
                    }

                    BarSpacer { chars: " // "; sidePad: rightRow.portrait ? 6 : -1 }
                    Workspaces { targetOutput: wrapper.thisScreen ? wrapper.thisScreen.name : "" }
                    BarSpacer { chars: " // "; sidePad: rightRow.portrait ? 6 : -1 }
                    WindowTitle { visible: !rightRow.portrait }
                }

                Cava {
                    id: cavaW
                    anchors.centerIn: parent
                    onToggleMediaCenter: wrapper.toggle("media")
                }

                // ── Right ─────────────────────────────────────────────────────
                Row {
                    id: rightRow
                    anchors.right: parent.right
                    anchors.rightMargin: 4   // the time not flush with the screen edge (matches the Arch icon's margin)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0
                    // On the touch-mode screen the bar is drawn bigger, so the hardware stats and
                    // weather only show if they fit beside the media center (hardware first).
                    // Widths of the always-shown items are summed by id (no binding loop).
                    readonly property bool big: theme.barScaleFor(wrapper.thisScreen) !== 1
                    readonly property real room: barContent.width / 2 - cavaW.width / 2 - 16
                    readonly property real base: (recW.visible ? recW.implicitWidth : 0) + vpnW.implicitWidth + sp1.implicitWidth
                        + netW.implicitWidth + batW.implicitWidth + sp2.implicitWidth + (kbdBtn.visible ? kbdBtn.implicitWidth : 0) + bellW.implicitWidth + clockBox.width
                    readonly property string mode: big ? theme.touchBarWidgets : "show"
                    // portrait screen (a phone streaming in portrait): trimmed bar, no window title, right side
                    // = \\ keyboard button + bell \\ time (plus the recorder while recording)
                    readonly property bool portrait: !!wrapper.thisScreen && wrapper.thisScreen.height > wrapper.thisScreen.width
                    readonly property bool showHw: mode === "show" || (mode === "auto" && base + hwW.implicitWidth <= room)
                    readonly property bool showWeather: mode === "show"
                        || (mode === "auto" && base + (showHw ? hwW.implicitWidth : 0) + weatherW.implicitWidth <= room)
                    Recorder { id: recW; barWindow: bar }
                    Vpn { id: vpnW; barWindow: bar }
                    BarSpacer { id: sp1; chars: " \\\\ "; sidePad: rightRow.portrait ? 6 : -1 }
                    HardwareStats { id: hwW; visible: rightRow.showHw && !rightRow.portrait }
                    Network {
                        id: netW
                        visible: !rightRow.portrait
                        onToggleMenu: wrapper.toggle("network")
                    }
                    Battery {
                        id: batW
                        visible: !rightRow.portrait
                        onOpenPowerMenu: wrapper.toggle("power")
                    }
                    BarSpacer { id: sp2; chars: " \\\\ "; visible: !rightRow.portrait }
                    // keyboard button: portrait (thumbs can't do the 3-finger tap while holding a phone) and any touch-mode bar
                    Item {
                        id: kbdBtn
                        visible: rightRow.portrait || (!!wrapper.thisScreen && theme.isTouch(wrapper.thisScreen.name))
                        implicitWidth: kbdText.implicitWidth + 6
                        implicitHeight: 26
                        Text {
                            id: kbdText
                            anchors.centerIn: parent
                            text: "\uDB80\uDF0C"   // nf-md-keyboard
                            font.family: theme.fontMono
                            font.pixelSize: 15
                            color: osk.shown ? theme.caution : theme.color1
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { osk.byPad = false; osk.shown = !osk.shown }
                        }
                    }
                    NotifBell {
                        id: bellW
                        pad: rightRow.portrait ? 2 : 4
                        centerOpen: wrapper.notifCenterOpen
                        notifCount: notifState.list.length
                        dnd:        wrapper.dnd
                        onToggleCenter: wrapper.toggle("notif")
                        onToggleDnd:    wrapper.dnd = !wrapper.dnd
                    }
                    Weather { id: weatherW; visible: rightRow.showWeather && !rightRow.portrait }
                    // portrait: \\ keyboard + bell \\ time
                    BarSpacer { chars: " \\\\ "; visible: rightRow.portrait; sidePad: 6 }

                    // Clickable clock wrapper
                    Item {
                        id: clockBox
                        width: clockWidget.implicitWidth
                        height: 26

                        Clock {
                            id: clockWidget
                            showDate: !rightRow.portrait
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: wrapper.toggle("calendar")
                        }
                    }
                }
                }  // barContent
            }

            // Panels (lazy: see the linger timers above)
            LazyLoader {
                active: wrapper.notifCenterOpen || lingerNotif.running
                NotificationCenter {
                    property bool ready: false
                    Component.onCompleted: Qt.callLater(() => ready = true)
                    targetScreen:  wrapper.thisScreen
                    isOpen:        wrapper.notifCenterOpen && ready
                    notifList:     notifState.list
                    dnd:           wrapper.dnd
                    onRequestClose: wrapper.close("notif")
                    onDndToggled:   wrapper.dnd = !wrapper.dnd
                    onClearAll:     notifState.clearAll()
                    onDismissId:    function(id) { notifState.dismiss(id) }
                }
            }

            LazyLoader {
                active: wrapper.powerMenuOpen || lingerPower.running
                PowerMenu {
                    property bool ready: false
                    Component.onCompleted: Qt.callLater(() => ready = true)
                    targetScreen:   wrapper.thisScreen
                    isOpen:         wrapper.powerMenuOpen && ready
                    onRequestClose: wrapper.close("power")
                }
            }

            LazyLoader {
                active: wrapper.networkMenuOpen || lingerNetwork.running
                NetworkMenu {
                    property bool ready: false
                    Component.onCompleted: Qt.callLater(() => ready = true)
                    targetScreen:   wrapper.thisScreen
                    isOpen:         wrapper.networkMenuOpen && ready
                    onRequestClose: wrapper.close("network")
                }
            }

            LazyLoader {
                id: calendarLoader
                active: wrapper.calendarOpen || lingerCalendar.running
                CalendarMenu {
                    property bool ready: false
                    Component.onCompleted: Qt.callLater(() => ready = true)
                    targetScreen:   wrapper.thisScreen
                    isOpen:         wrapper.calendarOpen && ready
                    onRequestClose: wrapper.close("calendar")
                }
            }

            LazyLoader {
                active: wrapper.mediaCenterOpen || lingerMedia.running
                MediaCenter {
                    property bool ready: false
                    Component.onCompleted: Qt.callLater(() => ready = true)
                    targetScreen:   wrapper.thisScreen
                    barWindow:      bar
                    isOpen:         wrapper.mediaCenterOpen && ready
                    onRequestClose: wrapper.close("media")
                }
            }

            NotifToast {
                targetScreen: wrapper.thisScreen
                server:       notifServer
                dnd:          wrapper.dnd
                centerOpen:   wrapper.notifCenterOpen
            }

            // On-Screen Display Popups (Volume & Brightness)
            Osd {
                targetScreen: wrapper.thisScreen
            }
        }
    }
}
