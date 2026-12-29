pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// One shared source for CPU / RAM / temperature / GPU stats (was polled once
// per bar, i.e. 3x on three monitors, by spawning top/free/cat every 4s).
// CPU, RAM, CPU temp and AMD GPU stats are read straight from /proc and /sys;
// only NVIDIA needs a (single, long-running) nvidia-smi process.
Singleton {
    id: root

    property int    cpuPct:     0
    property int    ramPct:     0
    property int    ramUsedMb:  0
    property int    ramTotalMb: 0
    property int    tempC:      0
    property bool   tempAvailable: _tempPath !== ""

    // GPU: "amd" | "nvidia" | "" (none found → widget hidden)
    property string gpuKind:     ""
    readonly property bool gpuAvailable: gpuKind !== ""
    property int    gpuPct:      0
    property int    gpuMemUsedMb:  0
    property int    gpuMemTotalMb: 0
    property int    gpuTempC:    0
    property int    gpuHotspotC: 0      // AMD junction temp, 0 if unknown
    property int    gpuMemTempC: 0      // AMD VRAM temp, 0 if unknown
    property string gpuFan:      ""     // "1200 RPM" / "35%" / ""
    property real   gpuPowerW:   -1
    readonly property string gpuTipText: {
        if (!gpuAvailable) return ""
        var l = ["GPU: " + gpuPct + "%"]
        if (gpuMemTotalMb > 0)
            l.push("VRAM: " + gpuMemUsedMb + " / " + gpuMemTotalMb + " MiB ("
                   + Math.round(100 * gpuMemUsedMb / gpuMemTotalMb) + "%)")
        var t = "Temp: " + gpuTempC + "°C"
        if (gpuHotspotC > 0) t += "  (hotspot " + gpuHotspotC + "°C"
                                 + (gpuMemTempC > 0 ? ", mem " + gpuMemTempC + "°C" : "") + ")"
        l.push(t)
        if (gpuPowerW >= 0)        l.push("Power: " + Math.round(gpuPowerW) + " W")
        if (gpuFan !== "")         l.push("Fan: " + gpuFan)
        return l.join("\n")
    }

    property var    _prevCpu:  null     // [total, idle] from the last sample
    property var    _prevCores: ({})    // the same per thread: { "0": [total, idle], ... }
    property var    corePcts:  []       // busy % per thread (cpu0, cpu1, ...), for the CPU hover text
    property string _coreInfo: ""       // "6 cores, 12 threads"
    readonly property var cpuTipLines: {
        var l = ["CPU: " + cpuPct + "%"]
        if (_coreInfo !== "") l.push(_coreInfo)
        // four threads per line, numbers padded so the columns line up (Monocraft is monospaced)
        var pad = String(corePcts.length - 1).length
        for (var i = 0; i < corePcts.length; i += 4)
            l.push(corePcts.slice(i, i + 4).map(function(p, k) {
                return "C" + String(i + k).padEnd(pad) + String(p).padStart(4) + "%"
            }).join("  "))
        return l
    }
    // the programs using the most memory: only looked up while the RAM hover text is open (refreshRamTop)
    property var ramTop: []             // [["firefox", 1824], ...] in MiB
    readonly property var ramTipLines: {
        var l = [ramUsedMb + " / " + ramTotalMb + " MiB", ramPct + "% used"]
        var w = ramTop.reduce(function(m, p) { return Math.max(m, p[0].length) }, 0)
        ramTop.forEach(function(p) { l.push(p[0].padEnd(w) + String(p[1]).padStart(7) + " MiB") })
        return l
    }
    function refreshRamTop() { if (!ramTopProc.running) ramTopProc.running = true }
    Process {
        id: ramTopProc
        command: [Quickshell.env("HOME") + "/scripts/quickshell/ram-top.py", "3"]
        stdout: StdioCollector {
            onStreamFinished: root.ramTop = text.trim().split("\n").filter(function(s) { return s !== "" }).map(function(s) {
                var p = s.split("\t"), n = p[0]
                return [n.length > 18 ? n.slice(0, 17) + "\u2026" : n, parseInt(p[1]) || 0]
            })
        }
    }

    property string _tempPath: ""
    property string _gpuDev:   ""       // /sys/class/drm/cardN/device (AMD)
    property string _gpuHwmon: ""       // its hwmon dir (AMD)

    // CPU temp: find the package sensor by name (hwmonN numbering changes
    // between boots and machines). VMs often have neither hwmon CPU sensors
    // nor thermal zones → print nothing and the temp widget hides itself.
    Process {
        running: true
        command: ["bash", "-c",
            "for h in /sys/class/hwmon/hwmon*; do case \"$(cat $h/name 2>/dev/null)\" in " +
            "k10temp|coretemp|zenpower|cpu_thermal) echo $h/temp1_input; exit;; esac; done; " +
            "for z in /sys/class/thermal/thermal_zone*; do case \"$(cat $z/type 2>/dev/null)\" in " +
            "x86_pkg_temp|acpitz|cpu*) echo $z/temp; exit;; esac; done; " +
            "for z in /sys/class/thermal/thermal_zone*/temp; do [ -r \"$z\" ] && echo $z && exit; done"]
        stdout: StdioCollector { onStreamFinished: root._tempPath = text.trim() }
    }

    // GPU: NVIDIA proprietary driver → nvidia-smi; otherwise the amdgpu card
    // with the most VRAM (skips the iGPU). Intel/others: no usable busy %, hide.
    Process {
        running: true
        command: ["bash", "-c",
            "if [ -e /proc/driver/nvidia/version ] && command -v nvidia-smi >/dev/null; then echo nvidia; exit; fi; " +
            "best=; max=0; for d in /sys/class/drm/card[0-9]*/device; do " +
            "[ -r $d/gpu_busy_percent ] || continue; v=$(cat $d/mem_info_vram_total 2>/dev/null || echo 0); " +
            "[ \"$v\" -gt \"$max\" ] && max=$v && best=$d; done; " +
            "[ -n \"$best\" ] && echo \"amd $(readlink -f $best) $(echo $best/hwmon/hwmon* | cut -d' ' -f1)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = text.trim().split(" ")
                if (p[0] === "amd" && p.length >= 2) {
                    root._gpuDev   = p[1]
                    root._gpuHwmon = (p[2] && p[2].indexOf("*") < 0) ? p[2] : ""
                    root.gpuKind   = "amd"
                } else if (p[0] === "nvidia") {
                    root.gpuKind   = "nvidia"
                }
            }
        }
    }

    FileView {
        path: "/proc/cpuinfo"; printErrors: false
        onLoaded: {
            var cores = {}, threads = 0, pkg = "0"
            text().split("\n").forEach(function(l) {
                var kv = l.split(":")
                if (/^processor/.test(l))        threads++
                else if (/^physical id/.test(l)) pkg = kv[1].trim()
                else if (/^core id/.test(l))     cores[pkg + "/" + kv[1].trim()] = true
            })
            var n = Object.keys(cores).length
            if (n > 0) root._coreInfo = n + (n === 1 ? " core, " : " cores, ") + threads + (threads === 1 ? " thread" : " threads")
        }
    }
    FileView { id: statFile; path: "/proc/stat";    blockLoading: true }
    FileView { id: memFile;  path: "/proc/meminfo"; blockLoading: true }
    FileView { id: tempFile; path: root._tempPath;  blockLoading: true }

    // AMD sysfs files (paths empty until detection finishes)
    function _dev(f) { return root._gpuDev   !== "" ? root._gpuDev   + "/" + f : "" }
    function _hw(f)  { return root._gpuHwmon !== "" ? root._gpuHwmon + "/" + f : "" }
    FileView { id: gBusy;   path: root._dev("gpu_busy_percent");           blockLoading: true; printErrors: false }
    FileView { id: gVUsed;  path: root._dev("mem_info_vram_used");         blockLoading: true; printErrors: false }
    FileView { id: gVTotal; path: root._dev("mem_info_vram_total");        blockLoading: true; printErrors: false }
    FileView { id: gT1;     path: root._hw("temp1_input");                 blockLoading: true; printErrors: false }
    FileView { id: gT2;     path: root._hw("temp2_input");                 blockLoading: true; printErrors: false }
    FileView { id: gT3;     path: root._hw("temp3_input");                 blockLoading: true; printErrors: false }
    FileView { id: gFan;    path: root._hw("fan1_input");                  blockLoading: true; printErrors: false }
    FileView { id: gPAvg;   path: root._hw("power1_average");              blockLoading: true; printErrors: false }
    FileView { id: gPIn;    path: root._hw("power1_input");                blockLoading: true; printErrors: false }

    function _num(fv) {
        if (fv.path === "") return NaN
        fv.reload()
        return parseInt(fv.text())
    }

    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root._sample()
    }

    function _sample() {
        // CPU: busy share of jiffies since the previous sample
        statFile.reload()
        var f = statFile.text().split("\n")[0].trim().split(/\s+/).slice(1).map(Number)
        if (f.length >= 4) {
            var idle  = f[3] + (f[4] || 0)
            var total = f.reduce(function(a, b) { return a + b }, 0)
            if (_prevCpu) {
                var dt = total - _prevCpu[0], di = idle - _prevCpu[1]
                if (dt > 0) cpuPct = Math.round(100 * (dt - di) / dt)
            }
            _prevCpu = [total, idle]
        }

        // the same for each thread (cpu0, cpu1, ... lines)
        var pcts = [], prev = {}
        statFile.text().split("\n").forEach(function(line) {
            var m = /^cpu(\d+)\s+(.*)$/.exec(line)
            if (!m) return
            var c  = m[2].trim().split(/\s+/).map(Number)
            var id = c[3] + (c[4] || 0), tot = c.reduce(function(a, b) { return a + b }, 0)
            var o  = root._prevCores[m[1]]
            prev[m[1]] = [tot, id]
            pcts.push(o && tot > o[0] ? Math.max(0, Math.min(100, Math.round(100 * (1 - (id - o[1]) / (tot - o[0]))))) : 0)
        })
        _prevCores = prev
        corePcts = pcts

        // RAM: used = total - available (same idea as `free`'s used column)
        memFile.reload()
        var mt = /MemTotal:\s+(\d+)/.exec(memFile.text())
        var ma = /MemAvailable:\s+(\d+)/.exec(memFile.text())
        if (mt && ma) {
            ramTotalMb = Math.round(mt[1] / 1024)
            ramUsedMb  = Math.round((mt[1] - ma[1]) / 1024)
            ramPct     = Math.round(100 * (mt[1] - ma[1]) / mt[1])
        }

        if (_tempPath !== "") {
            tempFile.reload()
            var t = parseInt(tempFile.text())
            if (!isNaN(t)) tempC = Math.round(t / 1000)
        }

        if (gpuKind === "amd") _sampleAmd()
    }

    function _sampleAmd() {
        var v
        v = _num(gBusy);   if (!isNaN(v)) gpuPct        = v
        v = _num(gVUsed);  if (!isNaN(v)) gpuMemUsedMb  = Math.round(v / 1048576)
        v = _num(gVTotal); if (!isNaN(v)) gpuMemTotalMb = Math.round(v / 1048576)
        v = _num(gT1);     if (!isNaN(v)) gpuTempC      = Math.round(v / 1000)   // edge
        v = _num(gT2);     gpuHotspotC = isNaN(v) ? 0 : Math.round(v / 1000)     // junction
        v = _num(gT3);     gpuMemTempC = isNaN(v) ? 0 : Math.round(v / 1000)     // mem
        v = _num(gFan);    gpuFan      = isNaN(v) ? "" : v + " RPM"
        v = _num(gPAvg);   if (isNaN(v)) v = _num(gPIn)
        gpuPowerW = isNaN(v) ? -1 : v / 1e6
    }

    // NVIDIA: one nvidia-smi streaming a CSV line every 2 s.
    Process {
        id: nvProc
        running: root.gpuKind === "nvidia"
        command: ["nvidia-smi",
            "--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu,fan.speed,power.draw",
            "--format=csv,noheader,nounits", "-lms", "2000"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function(l) {
                var p = l.split(",").map(function(s) { return s.trim() })
                if (p.length < 6) return
                root.gpuPct        = parseInt(p[0]) || 0
                root.gpuMemUsedMb  = parseInt(p[1]) || 0
                root.gpuMemTotalMb = parseInt(p[2]) || 0
                root.gpuTempC      = parseInt(p[3]) || 0
                root.gpuFan        = isNaN(parseInt(p[4])) ? "" : parseInt(p[4]) + "%"
                root.gpuPowerW     = isNaN(parseFloat(p[5])) ? -1 : parseFloat(p[5])
            }
        }
        onRunningChanged: if (!running && root.gpuKind === "nvidia") nvRestart.restart()
    }
    Timer { id: nvRestart; interval: 5000; onTriggered: nvProc.running = true }
}
