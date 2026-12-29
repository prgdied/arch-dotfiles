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
    anchors.top:    true
    anchors.bottom: true

    WlrLayershell.layer:          WlrLayer.Overlay
    WlrLayershell.keyboardFocus:  PanelKeyboard.typing && root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace:      "quickshell-network-menu"
    WlrLayershell.exclusionMode:  ExclusionMode.Ignore
    // while typing a password with the on-screen keyboard up on this screen, sit above the keyboard
    // (it floats over the bottom of the screen and covered the password box on small screens)
    readonly property bool _overOsk: PanelKeyboard.typing && root.targetScreen && !PanelKeyboard.oskBeside
                                     && PanelKeyboard.oskScreen === root.targetScreen.name
    // ...but first ask the keyboard to sit beside the panel (PanelKeyboard.avoidRight); then nothing moves
    Binding {
        target: PanelKeyboard; property: "avoidScreen"
        when: root.isOpen && PanelKeyboard.typing && !!root.targetScreen
        value: root.targetScreen ? root.targetScreen.name : ""
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: PanelKeyboard; property: "avoidRight"
        when: root.isOpen && PanelKeyboard.typing
        value: root.panelWidth + 8
        restoreMode: Binding.RestoreBindingOrValue
    }
    WlrLayershell.margins.bottom: _overOsk ? Math.max(theme.barHeightFor(root.targetScreen), root.targetScreen.height - PanelKeyboard.oskTop)
                                           : theme.barHeightFor(root.targetScreen)

    color:   "transparent"
    visible: root.isOpen || closingTimer.running


    // ── Layout & State ────────────────────────────────────────────────────────
  
    readonly property int panelWidth:  340
    readonly property int panelHeight: 400

    property real slideY: panelHeight
    property bool isBluetooth: false
    property var  networkList: []
    property var  bluetoothList: []

    // Hardware State Trackers
    property bool wifiEnabled: true
    property bool btEnabled: true
    property bool isEthernetActive: false // New: Tracks Ethernet status
    
    property bool isChangingWifi: false
    property bool isChangingBt: false
   
    
    property string expandedNetworkId: ""
    property string connectingId: ""      // SSID or BT MAC currently connecting

    // nmcli -t output escapes ':' and '\' inside values; split on unescaped ':'
    function splitTerse(line) {
        var out = [], cur = ""
        for (var i = 0; i < line.length; i++) {
            var ch = line[i]
            if (ch === "\\" && i + 1 < line.length) { cur += line[++i]; continue }
            if (ch === ":") { out.push(cur); cur = ""; continue }
            cur += ch
        }
        out.push(cur)
        return out
    }

    function btIcon(icon) {
        if (/headset|headphone|audio/.test(icon)) return "\uF025"   // headphones
        if (/mouse/.test(icon))                   return "\uDB80\uDF7D"
        if (/keyboard/.test(icon))                return "\uF11C"
        if (/gaming|joystick/.test(icon))         return "\uF11B"
        if (/phone/.test(icon))                   return "\uF10B"
        return "\uF294"
    }

    // Click on a Wi-Fi row: saved -> bring the saved profile up, open -> just
    // connect, otherwise ask for the password.
    function activateWifi(item) {
        if (item.active || item.ssid === "Ethernet") return
        if (item.saved)              wifiConnectProc.connectSaved(item.ssid)
        else if (item.security === "" || item.security === "--") wifiConnectProc.connectWifi(item.ssid, "")
        else root.expandedNetworkId = (root.expandedNetworkId === item.ssid) ? "" : item.ssid
    }

    Timer { id: closingTimer; interval: 230; repeat: false }
    Timer { id: wifiToggleTimer; interval: 2000; onTriggered: root.isChangingWifi = false }
    Timer { id: btToggleTimer; interval: 2000; onTriggered: root.isChangingBt = false }

    Timer {
        id: autoRefreshTimer
        interval: 4000
        running: root.isOpen && root.expandedNetworkId === ""
        repeat: true
        // Start a refresh only if the previous one finished (killing an
        // unfinished scan every 4s meant the list never got applied)
        onTriggered: {
            if (!sysStatusProc.running) sysStatusProc.running = true
            if (root.isBluetooth) { if (!btScanProc.running) btScanProc.running = true }
            else if (!wifiScanProc.running) wifiScanProc.running = true
        }
    }

    onIsOpenChanged: {
        // closing collapses the network being joined (and its password field): reopening started with
        // the field already open, so the keyboard popped up by itself and raced the close animation
        if (!isOpen) { root.expandedNetworkId = ""; PanelKeyboard.typing = false }
        if (isOpen) {
            slideY = panelHeight
            openAnim.start()
            sysStatusProc.running = false
            sysStatusProc.running = true 
            if (isBluetooth) btScanProc.running = true
            else { wifiScanProc.running = true; wifiRescanProc.running = true }
        } else {
            closingTimer.restart()
            closeAnim.start()
            wifiScanProc.running = false
            btScanProc.running = false
            btDiscoveryProc.running = false
            contextMenu.visible = false
        }
    }

    onIsBluetoothChanged: {
        contextMenu.visible = false
        btDiscoveryProc.running = false
        if (isBluetooth) {
            wifiScanProc.running = false
            btScanProc.running = true
        } else {
            btScanProc.running = false
            wifiScanProc.running = true
        }
    }

    NumberAnimation { id: openAnim; target: root; property: "slideY"; from: panelHeight; to: 0; duration: 220; easing.type: Easing.OutCubic }
    NumberAnimation { id: closeAnim; target: root; property: "slideY"; from: 0; to: panelHeight; duration: 200; easing.type: Easing.InCubic }

    MouseArea { anchors.fill: parent; onClicked: (mouse) => { if (!PanelKeyboard.inOsk(root.targetScreen, mapToItem(null, mouse.x, mouse.y).x, mapToItem(null, mouse.x, mouse.y).y)) root.requestClose() } }

    Rectangle {
        id: panel
        anchors { right: parent.right; bottom: parent.bottom }
        width: root.panelWidth
        height: root.panelHeight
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

        // ── Header ────────────────────────────────────────────────────────────
        Rectangle {
            id: menuHeader
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: 50
            color: "transparent"
            
            Rectangle {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                height: 1
                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
            }

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 18
                // Header text logic: Ethernet takes priority, then Bluetooth/Wifi
                text: root.isBluetooth ? "Bluetooth" : (root.isEthernetActive ? "Ethernet" : "Wi-Fi")
                font.family: theme.fontMain
                font.pointSize: 10
                font.weight: Font.Medium
                color: theme.foreground
            }

            // Bluetooth Scan / Discovery Action Button
            Rectangle {
                id: btSearchButton
                anchors.right: masterToggle.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 76; height: 24; radius: 2
                visible: root.isBluetooth && root.btEnabled
                color: btDiscoveryProc.running 
                       ? Qt.rgba(theme.caution.r, theme.caution.g, theme.caution.b, 0.2)
                       : Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
                border.color: btDiscoveryProc.running ? theme.caution : "transparent"
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: btDiscoveryProc.running ? "Scanning..." : "Scan"
                    font.family: theme.fontMain
                    font.pointSize: 7.5
                    color: btDiscoveryProc.running ? theme.caution : theme.foreground
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { if (!btDiscoveryProc.running) btDiscoveryProc.running = true }
                }
            }

            // Master Hardware Power Toggle
            Toggle {
                id: masterToggle
                anchors.right: modeSwitchButton.left
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                checked: root.isBluetooth ? root.btEnabled : root.wifiEnabled
                onToggled: {
                    if (root.isBluetooth) {
                        root.isChangingBt = true
                        btToggleTimer.restart()
                        root.btEnabled = !root.btEnabled
                        btPowerProc.togglePower(root.btEnabled)
                    } else {
                        root.isChangingWifi = true
                        wifiToggleTimer.restart()
                        root.wifiEnabled = !root.wifiEnabled
                        wifiPowerProc.togglePower(root.wifiEnabled)
                    }
                }
            }

            // Wi-Fi / BT Mode Toggle Button
            Rectangle {
                id: modeSwitchButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 18
                width: 36; height: 36; radius: 18
                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.08)
                
                Text {
                    anchors.centerIn: parent
                    text: root.isBluetooth ? "\uF294" : "\uF1EB"
                    font.family: theme.fontMono
                    font.pixelSize: 16
                    color: theme.foreground
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.isBluetooth = !root.isBluetooth
                }
            }
        }

        // ── List Area ─────────────────────────────────────────────────────────
        ListView {
            id: itemListView
            anchors { top: menuHeader.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
            clip: true
            model: root.isBluetooth ? root.bluetoothList : root.networkList
            // Dim the list while the radio is off (devices can't connect then)
            opacity: (root.isBluetooth ? root.btEnabled : (root.wifiEnabled || root.isEthernetActive)) ? 1.0 : 0.4
            Behavior on opacity { NumberAnimation { duration: 160 } }

            delegate: Rectangle {
                width: itemListView.width
                height: isExpanded ? 80 : 44
                color: _hovered ? Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.05) : "transparent"
                Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                property bool _hovered: false
                readonly property bool isExpanded: !root.isBluetooth && modelData.ssid !== "Ethernet" && root.expandedNetworkId === modelData.ssid
                
                Rectangle {
                    anchors { left: parent.left; top: parent.top }
                    height: 44; width: 3
                    color: theme.caution
                    visible: modelData.active
                }

                Text {
                    id: iconText
                    anchors { left: parent.left; top: parent.top; leftMargin: 18; topMargin: 13 }
                    // Ethernet icon if Ethernet, else Wi-Fi or BT icon
                    text: root.isBluetooth ? root.btIcon(modelData.icon || "") : (modelData.ssid === "Ethernet" ? "\uDB80\uDE00" : "\uF1EB")
                    font.family: theme.fontMono
                    font.pixelSize: 16
                    color: modelData.active ? theme.caution : theme.foreground
                }

                Text {
                    anchors { left: iconText.right; top: parent.top; leftMargin: 12; topMargin: 15; right: connectionDot.left; rightMargin: 6 }
                    text: root.isBluetooth ? modelData.name : modelData.ssid
                    font.family: theme.fontMain
                    font.pointSize: 8
                    color: modelData.active ? theme.caution : theme.foreground
                    elide: Text.ElideRight
                }

                Rectangle {
                    id: connectionDot
                    width: 6; height: 6; radius: 3
                    color: theme.caution
                    visible: modelData.active
                    anchors {
                        right: modelData.ssid === "Ethernet" ? parent.right : strengthText.left
                        rightMargin: modelData.ssid === "Ethernet" ? 20 : 10
                        verticalCenter: iconText.verticalCenter
                    }
                }

                Text {
                    id: strengthText
                    anchors { right: parent.right; top: parent.top; rightMargin: 18; topMargin: 15 }
                    // Hide strength for Ethernet
                    text: {
                        var id = root.isBluetooth ? modelData.mac : modelData.ssid
                        if (root.connectingId !== "" && root.connectingId === id) return "Connecting\u2026"
                        if (root.isBluetooth)
                            return (modelData.battery !== "" ? "\uF240 " + modelData.battery + "%" : "")
                                   + (!modelData.active && modelData.paired ? (modelData.battery !== "" ? "  " : "") + "paired" : "")
                        if (modelData.ssid === "Ethernet") return ""
                        return (modelData.saved && !modelData.active ? "saved  " : "")
                               + (modelData.security !== "" && modelData.security !== "--" && !modelData.saved ? "\uF023 " : "")
                               + modelData.strength + "%"
                    }
                    font.family: theme.fontMain
                    font.pointSize: 8
                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.5)
                }
              
                // Password Expansion Area
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 10 }
                    height: 28; radius: 2
                    visible: parent.isExpanded
                    color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.1)
                    
                    // On Wayland the field can't get focus before this window has the keyboard, and the window only
                    // takes it while PanelKeyboard.typing is set: so set that first, then retry focusing (as
                    // the notification reply does). Cleared when the field hides or the menu closes, not on a
                    // brief focus loss (that closed the on-screen keyboard mid-typing).
                    onVisibleChanged: {
                        if (visible) { PanelKeyboard.typing = true; passFocus.tries = 0; passFocus.start() }
                        else { passFocus.stop(); passInput.text = ""; passInput.showPassword = false; PanelKeyboard.typing = false }
                    }
                    Timer {
                        id: passFocus
                        property int tries: 0
                        interval: 30; repeat: true
                        onTriggered: { passInput.forceActiveFocus(); if (passInput.activeFocus || ++tries > 30) stop() }
                    }

                    TextInput {
                        id: passInput
                        onActiveFocusChanged: if (activeFocus) PanelKeyboard.typing = true
                        anchors { fill: parent; leftMargin: 10; rightMargin: 65 }
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: theme.fontMain
                        font.pointSize: 8
                        color: theme.foreground
                        echoMode: showPassword ? TextInput.Normal : TextInput.Password
                        clip: true
                        property bool showPassword: false
                        onAccepted: {
                            wifiConnectProc.connectWifi(modelData.ssid, passInput.text)
                            root.expandedNetworkId = ""
                        }
                    }

                    Row {
                        anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 6 }
                        spacing: 6
                        Rectangle {
                            width: 24; height: 24; color: "transparent"; anchors.verticalCenter: parent.verticalCenter
                            Text {
                                anchors.centerIn: parent
                                text: passInput.showPassword ? "\uF06E" : "\uF070"
                                font.family: theme.fontMono
                                font.pixelSize: 14
                                color: Qt.rgba(theme.foreground.r, theme.foreground.g, theme.foreground.b, 0.6)
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: passInput.showPassword = !passInput.showPassword }
                        }
                        Rectangle {
                            width: 24; height: 24; color: "transparent"; anchors.verticalCenter: parent.verticalCenter
                            Text {
                                anchors.centerIn: parent
                                text: "\uF061"
                                font.family: theme.fontMono
                                font.pixelSize: 14
                                color: theme.color1
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    wifiConnectProc.connectWifi(modelData.ssid, passInput.text)
                                    root.expandedNetworkId = ""
                                }
                            }
                        }
                    }
                }

                MouseArea {
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 44
                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onEntered: parent._hovered = true
                    onExited:  parent._hovered = false
                    onClicked: (mouse) => {
                        if (mouse.button === Qt.RightButton) {
                            if (modelData.ssid !== "Ethernet") contextMenu.openMenu(mouse.x, mapToItem(panel, 0, mouse.y).y, modelData)
                        } else {
                            contextMenu.visible = false
                            // Only allow expansion if not Ethernet
                            if (!root.isBluetooth) root.activateWifi(modelData)
                            else if (!modelData.active) btConnectProc.connectDev(modelData.mac, modelData.paired)
                        }
                    }
                }
            }
        }

        // Custom Dismiss Layer for Context Menu
        MouseArea {
            anchors.fill: parent
            visible: contextMenu.visible
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: contextMenu.visible = false
            z: 99
        }

        // ── Right-Click Context Menu Overlay ──────────────────────────────────
        Rectangle {
            id: contextMenu
            visible: false
            width: 140
            height: menuColumn.implicitHeight + 10
            color: theme.background
            border.color: Qt.rgba(theme.color1.r, theme.color1.g, theme.color1.b, 0.4)
            border.width: 1
            radius: 5
            z: 100
            property var currentItemData: null

            function openMenu(mx, my, data) {
                currentItemData = data
                var targetX = panel.width - width - 10
                x = targetX
                var targetY = my
                if (targetY + height > panel.height) targetY = panel.height - height - 10
                y = targetY
                visible = true
            }

            Column {
                id: menuColumn
                anchors.fill: parent
                anchors.margins: 5
                spacing: 2
                Repeater {
                    model: root.isBluetooth ?
                        [
                            { text: (contextMenu.currentItemData && contextMenu.currentItemData.active) ? "Disconnect" : "Connect", action: "toggle_connect" },
                            { text: "Pair Device", action: "pair" },
                            { text: "Trust Device", action: "trust" },
                            { text: "Remove/Delete", action: "remove" }
                        ] :
                        [
                            { text: "Connect", action: "connect", visible: contextMenu.currentItemData ? !contextMenu.currentItemData.active : true },
                            { text: "Disconnect", action: "disconnect", visible: contextMenu.currentItemData ? contextMenu.currentItemData.active : false },
                            { text: "Forget Network", action: "forget" }
                        ]

                    delegate: Rectangle {
                        width: parent.width
                        height: visible ? 24 : 0
                        visible: modelData.visible !== undefined ? modelData.visible : true
                        color: menuHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                        radius: 2
                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.text
                            font.family: theme.fontMain
                            font.pointSize: 8
                            color: theme.foreground
                        }
                        HoverHandler { id: menuHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                contextMenu.visible = false
                                var data = contextMenu.currentItemData
                                if (!data) return
                                if (root.isBluetooth) {
                                    if (modelData.action === "toggle_connect") {
                                        if (data.active) btActionProc.runCmd(["bluetoothctl", "disconnect", data.mac])
                                        else btActionProc.runCmd(["bluetoothctl", "connect", data.mac])
                                    } else if (modelData.action === "pair") {
                                        btActionProc.runCmd(["bluetoothctl", "pair", data.mac])
                                    } else if (modelData.action === "trust") {
                                        btActionProc.runCmd(["bluetoothctl", "trust", data.mac])
                                    } else if (modelData.action === "remove") {
                                        btActionProc.runCmd(["bluetoothctl", "remove", data.mac])
                                    }
                                } else {
                                    if (modelData.action === "connect") {
                                        root.activateWifi(data)
                                    } else if (modelData.action === "disconnect") {
                                        wifiDisconnectProc.disconnectWifi(data.ssid)
                                    } else if (modelData.action === "forget") {
                                        wifiForgetProc.forgetWifi(data.ssid)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Processes ─────────────────────────────────────────────────────────────

    Process {
        id: sysStatusProc
        command: ["bash", "-c", "nmcli radio wifi; bluetoothctl show | grep -q 'Powered: yes' && echo 'bt_on' || echo 'bt_off'"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                var v = line.trim()
                if (v === "enabled" && !root.isChangingWifi) root.wifiEnabled = true
                if (v === "disabled" && !root.isChangingWifi) root.wifiEnabled = false
                if (v === "bt_on" && !root.isChangingBt) root.btEnabled = true
                if (v === "bt_off" && !root.isChangingBt) root.btEnabled = false
            }
        }
    }

    Process {
        id: wifiPowerProc
        function togglePower(on) {
            command = ["nmcli", "radio", "wifi", on ? "on" : "off"]
            running = true
        }
        onRunningChanged: if (!running) wifiScanProc.running = true
    }

    Process {
        id: btPowerProc
        function togglePower(on) {
            command = ["bash", "-c", on ? "rfkill unblock bluetooth; bluetoothctl power on" : "bluetoothctl power off; rfkill block bluetooth"]
            running = true
        }
        onRunningChanged: if (!running) { sysStatusProc.running = false; sysStatusProc.running = true; btScanProc.running = true; }
    }

    // Wi-Fi scan: visible networks + saved profiles (+ an "Ethernet" row when wired)
    Process {
        id: wifiScanProc
        command: ["bash", "-c",
            "nmcli -t -f ACTIVE,SSID,SIGNAL,SECURITY dev wifi list --rescan no 2>/dev/null; " +
            "echo '@@SAVED'; nmcli -t -f NAME,TYPE connection show 2>/dev/null | grep ':802-11-wireless$'; " +
            "echo '@@END'; if nmcli -t -f TYPE,STATE dev | grep -q '^ethernet:connected'; then echo 'ETH'; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.isBluetooth) return
                var lines = text.split("\n"), nets = [], saved = {}, mode = "scan", eth = false
                for (var i = 0; i < lines.length; i++) {
                    var l = lines[i]
                    if (l === "@@SAVED") { mode = "saved"; continue }
                    if (l === "@@END")   { mode = "end";   continue }
                    if (l === "") continue
                    if (mode === "end") { if (l === "ETH") eth = true; continue }
                    var f = root.splitTerse(l)
                    if (mode === "saved") { saved[f.slice(0, f.length - 1).join(":")] = true; continue }
                    if (f.length >= 4 && f[1] !== "")
                        nets.push({ active: f[0] === "yes", ssid: f[1], strength: parseInt(f[2]) || 0, security: f[3] })
                }
                // one row per SSID (keep the active / strongest entry)
                var best = {}
                for (var j = 0; j < nets.length; j++) {
                    var n = nets[j], cur = best[n.ssid]
                    if (!cur || n.active || (!cur.active && n.strength > cur.strength)) best[n.ssid] = n
                }
                var list = Object.keys(best).map(function(k) { var n = best[k]; n.saved = !!saved[n.ssid]; return n })
                list.sort(function(a, b) {
                    if (a.active !== b.active) return a.active ? -1 : 1
                    if (a.saved !== b.saved)   return a.saved  ? -1 : 1
                    return b.strength - a.strength
                })
                if (eth) list.unshift({ active: true, ssid: "Ethernet", strength: 100, security: "--", saved: true })
                root.isEthernetActive = eth
                root.networkList = list
            }
        }
    }

    // Fresh scan in the background; the cached list above stays instant
    Process { id: wifiRescanProc; command: ["nmcli", "dev", "wifi", "rescan"] }

    Process {
        id: wifiConnectProc
        property string activeSsid: ""
        property string _pass: ""
        stdinEnabled: true
        // Saved profile: just bring it up
        function connectSaved(ssid) {
            activeSsid = ssid; _pass = ""; root.connectingId = ssid
            command = ["nmcli", "connection", "up", "id", ssid]
            running = true
        }
        // New network: nmcli --ask reads the password from stdin, so it never
        // appears in the process list
        function connectWifi(ssid, pass) {
            activeSsid = ssid; _pass = pass; root.connectingId = ssid
            command = pass === "" ? ["nmcli", "dev", "wifi", "connect", ssid]
                                  : ["nmcli", "--ask", "dev", "wifi", "connect", ssid]
            running = true
        }
        onStarted: { if (_pass !== "") { write(_pass + "\n"); _pass = "" } }
        stderr: SplitParser {
            splitMarker: "\n"
            onRead: function(line) {
                if (line.trim() !== "") {
                    wifiNotificationProc.sendNotification("Wi-Fi Connection Failed", "Could not connect to " + wifiConnectProc.activeSsid + ".\n" + line.trim())
                }
            }
        }
        onRunningChanged: if (!running) { root.connectingId = ""; wifiScanProc.running = true }
    }

    Process {
        id: wifiNotificationProc
        function sendNotification(title, message) {
            command = ["notify-send", "-a", "Network Menu", "-i", "network-wireless-error", title, message]
            running = true
        }
    }

    Process {
        id: wifiDisconnectProc
        function disconnectWifi(ssid) {
            command = ["nmcli", "connection", "down", "id", ssid]
            running = true
        }
        onRunningChanged: if (!running) wifiScanProc.running = true
    }

    Process {
        id: wifiForgetProc
        function forgetWifi(ssid) {
            command = ["nmcli", "connection", "delete", ssid]
            running = true
        }
        onRunningChanged: if (!running) wifiScanProc.running = true
    }

    Process {
        id: btScanProc
        command: ["bash", "-c",
            "bluetoothctl devices | while read -r _ mac name; do i=$(bluetoothctl info \"$mac\"); " +
            "c=0; p=0; echo \"$i\" | grep -q 'Connected: yes' && c=1; echo \"$i\" | grep -q 'Paired: yes' && p=1; " +
            "ic=$(echo \"$i\" | awk -F': ' '/^\\s*Icon:/{print $2}'); " +
            "b=$(echo \"$i\" | sed -n 's/.*Battery Percentage:.*(\\([0-9]*\\)).*/\\1/p' | head -1); " +
            "echo \"$c|$p|$mac|$ic|$b|$name\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.isBluetooth) return
                var out = []
                var lines = text.split("\n")
                for (var i = 0; i < lines.length; i++) {
                    var f = lines[i].split("|")
                    if (f.length < 6) continue
                    var d = { active: f[0] === "1", paired: f[1] === "1", mac: f[2], icon: f[3],
                              battery: f[4], name: f.slice(5).join("|") }
                    // discovered devices with no name just show their MAC; skip those
                    var nameless = d.name.replace(/[-:]/g, "").toUpperCase() === d.mac.replace(/:/g, "").toUpperCase()
                    if (nameless && !d.paired) continue
                    out.push(d)
                }
                out.sort(function(a, b) {
                    if (a.active !== b.active) return a.active ? -1 : 1
                    if (a.paired !== b.paired) return a.paired ? -1 : 1
                    return a.name.localeCompare(b.name)
                })
                root.bluetoothList = out
            }
        }
    }

    Process {
        id: btDiscoveryProc
        command: ["bluetoothctl", "--timeout", "20", "scan", "on"]   // stops by itself
        onRunningChanged: {
            if (running) {
                btScanProc.running = false
                btScanProc.running = true
            }
        }
    }

    Process {
        id: btConnectProc
        // New devices get paired + trusted first, known ones just connect
        function connectDev(mac, paired) {
            root.connectingId = mac
            command = paired ? ["bluetoothctl", "connect", mac]
                             : ["bash", "-c", "bluetoothctl pair \"$1\" && bluetoothctl trust \"$1\" && bluetoothctl connect \"$1\"", "_", mac]
            running = true
        }
        onRunningChanged: if (!running) { root.connectingId = ""; btDiscoveryProc.running = false; btScanProc.running = true; }
    }

    Process {
        id: btActionProc
        function runCmd(args) { command = args; running = true }
        onRunningChanged: if (!running) btScanProc.running = true
    }
}
