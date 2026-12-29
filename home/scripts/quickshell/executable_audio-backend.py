#!/usr/bin/env python3
import sys
import json
import subprocess
import threading
import time
import traceback
import signal
import atexit

def log_error(msg):
    sys.stderr.write(f"[Audio Backend Error]: {msg}\n")
    sys.stderr.flush()

# emit_state() is called from the stdin command loop AND from both listener
# threads (listen_pactl, listen_mpris) concurrently. print() does its write
# and its trailing newline as two separate syscalls, so without a lock two
# threads can interleave mid-line and hand the frontend a garbled/concatenated
# JSON line, which the QML side silently drops - looking like "nothing updates".
_stdout_lock = threading.Lock()

# `pactl subscribe` and `playerctl -F` are long-running child processes that
# outlive this script unless explicitly killed - subprocess.Popen never kills
# children automatically when the parent dies. Quickshell restarts this whole
# script on every panel open/close (Process { running: popup.isOpen }), and a
# plain SIGTERM to a Python process does NOT run try/finally or atexit unless
# a handler is installed - so every close was orphaning that run's pactl and
# playerctl instances permanently. That's the leak: two open/close cycles in,
# you've got two of each, forever, and eventually enough zombie subscribers
# pile up to bog the system down and starve this script's own subprocess calls.
_child_procs = []
_child_procs_lock = threading.Lock()

def _register_child(proc):
    with _child_procs_lock:
        _child_procs.append(proc)

def _cleanup_children():
    with _child_procs_lock:
        for proc in _child_procs:
            try:
                if proc.poll() is None:
                    proc.terminate()
            except Exception:
                pass
        for proc in _child_procs:
            try:
                proc.wait(timeout=2)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass

atexit.register(_cleanup_children)

def _handle_signal(signum, frame):
    _cleanup_children()
    sys.exit(0)

signal.signal(signal.SIGTERM, _handle_signal)
signal.signal(signal.SIGINT, _handle_signal)

# Player currently being displayed/controlled, updated on every get_mpris() call.
# Used to route play/pause/next/previous/seek commands to the player actually
# shown in the UI instead of whatever playerctl's own "default" happens to be.
_last_target_player = None

MPRIS_FORMAT = "\x1f".join([
    "{{playerName}}", "{{status}}", "{{title}}", "{{artist}}",
    "{{album}}", "{{mpris:artUrl}}", "{{position}}", "{{mpris:length}}"
])

def get_mpris():
    global _last_target_player

    # Single atomic call across all players instead of N+1 separate subprocess
    # calls (playerctl -l, then a status call per player, then metadata/position/
    # length calls per player). The old approach was racy: if a per-player status
    # check happened to fail or land mid-transition, the priority loop would
    # silently skip a genuinely-Playing player and fall back to a Paused one
    # (this is what caused Feishin to "take over" from Navidrome).
    try:
        raw = subprocess.check_output(
            ["playerctl", "-a", "metadata", "--format", MPRIS_FORMAT],
            text=True, stderr=subprocess.DEVNULL
        )
        lines = [l for l in raw.splitlines() if l.strip()]
    except Exception:
        lines = []

    entries = []
    for line in lines:
        parts = line.split("\x1f")
        if len(parts) < 8:
            continue
        name, status, title, artist, album, art, pos, length = parts[:8]
        # {{position}} / {{mpris:length}} format tokens are microseconds
        # (unlike the bare `playerctl position` subcommand, which is seconds)
        try:
            position = float(pos) / 1000000.0 if pos else 0.0
        except ValueError:
            position = 0.0
        try:
            length_s = float(length) / 1000000.0 if length else 0.0
        except ValueError:
            length_s = 0.0
        # Navidrome's web player (Firefox) doesn't fill in the Media Session, so the browser
        # only passes the page title "Song - Artist - Navidrome" (no artist/art/length)
        if not artist and title.endswith(" - Navidrome") and title.count(" - ") >= 2:
            title, artist = title[:-len(" - Navidrome")].rsplit(" - ", 1)
        entries.append({
            "player": name,
            "status": status,
            "title": title,
            "artist": artist,
            "album": album,
            "art": art,
            "position": position,
            "length": length_s
        })

    # Priority 1: a "Playing" player - the one already shown if it is one of them
    target = None
    playing = [e for e in entries if e["status"] == "Playing"]
    if playing:
        target = next((e for e in playing if e["player"] == _last_target_player), playing[0])

    # Priority 2: nothing playing -> stay on the player already shown. KDE Connect reports
    # "Paused" for ~0.2 s on every track skip; picking "the first paused player" then flashed
    # another player's track (Feishin) for a moment.
    if not target:
        target = next((e for e in entries if e["player"] == _last_target_player), None)

    # Priority 3: fall back to a "Paused" player
    if not target:
        for e in entries:
            if e["status"] == "Paused":
                target = e
                break

    # Priority 3: fall back to the first player in the list
    if not target and entries:
        target = entries[0]

    _last_target_player = target["player"] if target else None

    if not target:
        return {
            "title": "No Media Playing", "artist": "Unknown Artist", "album": "",
            "art": "", "status": "Stopped", "position": 0.0, "length": 0.0
        }

    return {
        "title": target["title"] or "No Media Playing",
        "artist": target["artist"] or "Unknown Artist",
        "album": target["album"] or "",
        "art": target["art"],
        "status": target["status"] or "Stopped",
        "position": target["position"],
        "length": target["length"]
    }


def _volume_and_db(entry):
    vol_pct = 0
    db_val = "0.00 dB"
    if entry.get("volume"):
        first_ch = list(entry["volume"].values())[0]
        vol_pct = int(first_ch.get("value_percent", "0%").replace("%", ""))
        db_val = first_ch.get("db", "0.00 dB")
    return vol_pct, db_val


def get_pactl():
    try:
        raw = subprocess.check_output(["pactl", "-f", "json", "list"], text=True, stderr=subprocess.DEVNULL)
        data = json.loads(raw)
    except Exception as e:
        log_error(f"pactl failed to retrieve or parse: {e}")
        return {}

    try:
        default_sink = subprocess.check_output(["pactl", "get-default-sink"], text=True, stderr=subprocess.DEVNULL).strip()
    except Exception:
        default_sink = ""
    try:
        default_source = subprocess.check_output(["pactl", "get-default-source"], text=True, stderr=subprocess.DEVNULL).strip()
    except Exception:
        default_source = ""

    sinks = []
    for s in data.get("sinks", []):
        vol_pct, db_val = _volume_and_db(s)
        ports = [{"name": p.get("name"), "description": p.get("description")} for p in s.get("ports", [])]
        sinks.append({
            "id": s.get("index"),
            "name": s.get("name"),
            "description": s.get("description") or s.get("name"),
            "volume": vol_pct,
            "db": db_val,
            "mute": s.get("mute", False),
            "active_port": s.get("active_port"),
            "ports": ports,
            "is_default": s.get("name") == default_sink
        })

    sources = []
    for s in data.get("sources", []):
        vol_pct, db_val = _volume_and_db(s)
        ports = [{"name": p.get("name"), "description": p.get("description")} for p in s.get("ports", [])]
        sources.append({
            "id": s.get("index"),
            "name": s.get("name"),
            "description": s.get("description") or s.get("name"),
            "volume": vol_pct,
            "db": db_val,
            "mute": s.get("mute", False),
            "active_port": s.get("active_port"),
            "ports": ports,
            "is_default": s.get("name") == default_source,
            "is_monitor": ".monitor" in s.get("name", "")
        })

    playback = []
    for si in data.get("sink_inputs", []):
        vol_pct, db_val = _volume_and_db(si)
        props = si.get("properties", {})
        name = props.get("application.name") or props.get("media.name") or f"Stream {si.get('index')}"
        playback.append({
            "id": si.get("index"),
            "name": name,
            "volume": vol_pct,
            "db": db_val,
            "mute": si.get("mute", False)
        })

    recording = []
    for so in data.get("source_outputs", []):
        vol_pct, db_val = _volume_and_db(so)
        props = so.get("properties", {})
        name = props.get("application.name") or props.get("media.name") or f"Stream {so.get('index')}"
        recording.append({
            "id": so.get("index"),
            "name": name,
            "volume": vol_pct,
            "db": db_val,
            "mute": so.get("mute", False)
        })

    cards = []
    for c in data.get("cards", []):
        profiles = [{"name": name, "description": val.get("description") or name} for name, val in c.get("profiles", {}).items()]
        props = c.get("properties", {})
        cards.append({
            "id": c.get("index"),
            "name": c.get("name"),
            "description": props.get("device.description") or c.get("name"),
            "active_profile": c.get("active_profile"),
            "profiles": profiles
        })

    return {
        "sinks": sinks,
        "sources": [s for s in sources if not s["is_monitor"]],
        "playback": playback,
        "recording": recording,
        "cards": cards
    }


# Updates are requested (request_emit) and sent by one emitter thread:
# - bursts of events (a volume drag makes one pactl "change" event per step) are merged
#   into a single rescan ~40 ms later instead of one full rescan per event,
# - only the part that changed is rescanned: pactl events rescan audio, player events mpris,
# - a section is only sent when it differs from what was sent last, so the UI doesn't get a
#   fresh copy of identical data (the device lists used to be rebuilt on every player update).
_emit_cond = threading.Condition()
_emit_want = {"audio": False, "mpris": False}
_last_sent = {"audio": None, "mpris": None}

def request_emit(audio=False, mpris=False):
    with _emit_cond:
        _emit_want["audio"] |= audio
        _emit_want["mpris"] |= mpris
        _emit_cond.notify()

def _emitter():
    while True:
        with _emit_cond:
            while not (_emit_want["audio"] or _emit_want["mpris"]):
                _emit_cond.wait()
        time.sleep(0.04)                      # let a burst of events settle
        with _emit_cond:
            want = dict(_emit_want)
            _emit_want["audio"] = _emit_want["mpris"] = False
        emit_state(audio=want["audio"], mpris=want["mpris"])

def emit_state(audio=True, mpris=True):
    try:
        state = {}
        if mpris:
            m = get_mpris()
            j = json.dumps(m, sort_keys=True)
            if j != _last_sent["mpris"]:
                _last_sent["mpris"] = j
                state["mpris"] = m
        if audio:
            a = get_pactl()
            j = json.dumps(a, sort_keys=True)
            if j != _last_sent["audio"]:
                _last_sent["audio"] = j
                state["audio"] = a
        if state:
            line = json.dumps(state)
            with _stdout_lock:
                print(line, flush=True)
    except Exception as e:
        log_error(f"Failed to emit state: {e}")


# Volume commands: a drag sends many; running each pactl call in order made the volume keep
# "catching up" after the mouse stopped. Keep only the newest value per device and apply it
# from a worker thread.
_vol_cond = threading.Condition()
_vol_pending = {}

def queue_volume(kind, ident, value):
    with _vol_cond:
        _vol_pending[(kind, ident)] = value
        _vol_cond.notify()

def _volume_worker():
    while True:
        with _vol_cond:
            while not _vol_pending:
                _vol_cond.wait()
            batch = dict(_vol_pending)
            _vol_pending.clear()
        for (kind, ident), value in batch.items():
            subprocess.run(["pactl", f"set-{kind}-volume", ident, value])


def listen_pactl():
    try:
        proc = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE, text=True, stderr=subprocess.DEVNULL)
        _register_child(proc)
        while True:
            line = proc.stdout.readline()
            if not line:
                break
            request_emit(audio=True)
    except Exception as e:
        log_error(f"pactl subscribe thread died: {e}")


def listen_mpris():
    try:
        # playerctl --follow only prints when the formatted text CHANGES, so the format must
        # hold everything the panel shows: the old constant "change" printed once at start and
        # never again (play/pause/track changes only appeared after reopening the panel).
        # -a: every player (KDE Connect phone, browsers, Feishin...), not just one.
        proc = subprocess.Popen(["playerctl", "-a", "-F", "metadata", "--format",
                                 "{{playerName}} {{status}} {{title}} {{artist}} {{album}} {{mpris:artUrl}} {{mpris:length}}"],
                                stdout=subprocess.PIPE, text=True, stderr=subprocess.DEVNULL)
        _register_child(proc)
        while True:
            line = proc.stdout.readline()
            if not line:
                break
            request_emit(mpris=True)
    except Exception as e:
        log_error(f"playerctl subscribe thread died: {e}")


def poll_mpris():
    # Seeks (on the phone, in the player) are not metadata changes, so the follow above never
    # reports them: re-read every 3 s while the panel is open (the backend only runs then).
    # emit_state() only sends when something changed; the panel resyncs on a >2 s drift.
    while True:
        time.sleep(3)
        request_emit(mpris=True)


def main():
    emit_state()
    threading.Thread(target=_emitter, daemon=True).start()
    threading.Thread(target=_volume_worker, daemon=True).start()
    threading.Thread(target=listen_pactl, daemon=True).start()
    threading.Thread(target=listen_mpris, daemon=True).start()
    threading.Thread(target=poll_mpris, daemon=True).start()

    # Explicit readline loop instead of `for line in sys.stdin:` - iterating
    # stdin directly can raise if the pipe gets closed out from under us (e.g.
    # Quickshell tearing the Process down), and that exception happens outside
    # any try/except here, which used to kill main() - and the whole process,
    # since listen_pactl/listen_mpris are daemon threads with nothing left to
    # keep them alive. That silent death is what "nothing displays" was.
    while True:
        try:
            line = sys.stdin.readline()
        except Exception as e:
            log_error(f"stdin read failed, exiting: {e}")
            break

        if not line:
            # EOF - stdin closed. Exit the loop cleanly rather than looping
            # forever on empty reads or letting iteration protocol raise.
            break

        line = line.strip()
        if not line:
            continue

        try:
            cmd = json.loads(line)
            action = cmd.get("action")
            # volume/mute/default/port/profile all trigger a pactl subscribe
            # "change" event on their own, which listen_pactl already reacts to
            # with its own emit_state(). Calling emit_state() again here doubles
            # the rescan work per command - noticeable during a volume drag.
            # mpris commands don't have that automatic echo (seeking in
            # particular isn't a "metadata" change playerctl's follow mode
            # picks up), so those still need the explicit call below.
            if action == "volume":
                queue_volume(cmd['type'], str(cmd['id']), str(cmd['value']))
            elif action == "mute":
                subprocess.run(["pactl", f"set-{cmd['type']}-mute", str(cmd['id']), str(cmd['value'])])
            elif action == "default":
                subprocess.run(["pactl", f"set-default-{cmd['type']}", cmd['name']])
            elif action == "port":
                subprocess.run(["pactl", f"set-{cmd['type']}-port", str(cmd['id']), cmd['port']])
            elif action == "profile":
                subprocess.run(["pactl", "set-card-profile", str(cmd['card']), cmd['profile']])
            elif action == "mpris":
                # Route to the player actually shown in the UI, not playerctl's
                # own idea of the "default" player.
                p_flag = ["-p", _last_target_player] if _last_target_player else []
                if cmd.get("cmd") == "position":
                    subprocess.run(["playerctl"] + p_flag + ["position", str(cmd.get("value"))])
                else:
                    subprocess.run(["playerctl"] + p_flag + [cmd.get("cmd")])
                request_emit(mpris=True)
        except Exception as e:
            log_error(f"Error handling cmd {line}: {e}")

if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        # Last-resort net so a truly unexpected exception at least gets logged
        # instead of vanishing into a silently-dead process.
        log_error(f"Fatal error, backend exiting: {e}")
    finally:
        _cleanup_children()
