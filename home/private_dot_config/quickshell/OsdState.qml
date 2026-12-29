pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Single OSD state for every screen.
// - Volume / mute changes come straight from PipeWire, so any source (keyboard
//   binds, Wooting, pavucontrol, phone, ...) shows the popup with no IPC needed.
// - Brightness (and anything else) can still be pushed over IPC:
//     quickshell ipc call osd update brightness 40
// There is exactly one IpcHandler now (it used to be one per screen, and only
// the first registered one ever received calls).
Singleton {
    id: root

    property string icon:  ""
    property string label: "Volume"
    property int    value: 0         // -1 = no bar: shows "sub" instead (e.g. mouse mode)
    property string sub:   ""
    property int    seq:   0          // bumped on every change; screens listen to this

    readonly property var sink:   Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource

    // Don't pop up for the initial values PipeWire reports at startup
    property bool _ready: false
    Timer { interval: 2000; running: true; onTriggered: root._ready = true }

    PwObjectTracker { objects: [root.sink, root.source] }

    Connections {
        target: root.sink ? root.sink.audio : null
        function onVolumesChanged() { root._sinkChanged() }
        function onMutedChanged()   { root._sinkChanged() }
    }
    Connections {
        target: root.source ? root.source.audio : null
        function onMutedChanged() { root._micChanged() }
    }

    function _volIcon(v) { return v === 0 ? "" : (v < 50 ? "" : "") }

    function _sinkChanged() {
        if (!_ready || !sink || !sink.audio) return
        var v = Math.round(sink.audio.volume * 100)
        if (sink.audio.muted) show("Audio Muted", "", 0)
        else                  show("Volume", _volIcon(v), v)
    }

    function _micChanged() {
        if (!_ready || !source || !source.audio) return
        var v = Math.round(source.audio.volume * 100)
        if (source.audio.muted) show("Mic Muted", "", 0)
        else                    show("Mic", "", v)
    }

    function show(lbl, ic, val, subText) {
        label = lbl; icon = ic; value = val < 0 ? -1 : val; sub = subText || ""
        seq++
    }

    IpcHandler {
        target: "osd"

        function update(type: string, value: int): void {
            var v = Math.min(Math.max(0, value), 100)
            if (type === "brightness") root.show("Brightness", "", v)
            else                       root.show("Volume", root._volIcon(v), v)
        }

        // What the OSD watches as "the mic" (debug): qs ipc call osd micInfo
        function micInfo(): string {
            var n = Pipewire.nodes.values.filter(function(x) { return x.name === "easyeffects_source" })
            return "defaultAudioSource=" + (Pipewire.defaultAudioSource ? Pipewire.defaultAudioSource.name : "null")
                 + " configured=" + (Pipewire.defaultConfiguredAudioSource ? Pipewire.defaultConfiguredAudioSource.name : "null")
                 + " eeNode=" + n.length + (n.length ? " (isSink=" + n[0].isSink + " isStream=" + n[0].isStream + " audio=" + (n[0].audio ? "yes" : "no") + ")" : "")
        }

        // Kept for existing binds; PipeWire already reports these changes
        function updateMute(type: string, isMuted: bool, vol: int): void {
            if (type === "mic") root.show(isMuted ? "Mic Muted" : "Mic", isMuted ? "" : "", isMuted ? 0 : vol)
            else                root.show(isMuted ? "Audio Muted" : "Volume", isMuted ? "" : root._volIcon(vol), isMuted ? 0 : vol)
        }
    }
}
