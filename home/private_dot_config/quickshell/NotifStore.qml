import QtQuick
import Quickshell
import Quickshell.Io

// Single source of truth for the notification center + toasts.
//
// - Stores plain-JS snapshots, so the UI never reads a Notification object
//   after quickshell destroys it.
// - Mirrored phone chats (KDE Connect: title "Messages", body "Sender: text")
//   are kept as ONE entry per conversation. KDE Connect closes and re-posts
//   notifications whenever Android updates them (e.g. right after you reply,
//   it re-sends every open conversation), so new notifications for a known
//   conversation are merged into it instead of becoming new cards/toasts.
// - Your own replies show in the thread as "You: ..." and their echo from the
//   phone doesn't toast.
// - `posted(snap)` fires only for genuinely new content; toasts listen to it.
QtObject {
    id: store

    // Diagnostics, off unless ~/.config/quickshell/notif-debug exists (any content): then
    // `debug` logs the notification flow to `qs log` as [notif] (no message text), also kept in
    // ~/.cache/quickshell/notif-debug.log (last 3000 lines, survives reboots), and `shapeLog`
    // keeps notif-shapes.json (below). Reload quickshell after adding/removing the flag.
    property bool debug: false
    property FileView _debugFlag: FileView {
        path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/quickshell/notif-debug"
        blockLoading: true
        printErrors: false
        onLoaded: { store.debug = true; store.shapeLog = true }
    }

    // Newest first:
    // { id, key, convoName, appName, appIcon, summary, body, imageUrl, urgency,
    //   resident, actions: [{identifier, text}], desktopEntry, hasInlineReply,
    //   inlineReplyPlaceholder, history: [{body, time}], time }
    property var list: []

    signal posted(var snap)

    property var _live:      ({})   // id -> Notification, only while it exists
    property var _dirty:     ({})   // ids updated in place since last flush
    property var _closing:   ({})   // id -> ms when the app closed it (grace period)
    property var _dismissed: ({})   // key + "\n" + body -> ms the user dismissed it
    property var _sent:      []     // [{key, name, text, time}] replies awaiting their echo
    property real _lastReplyMs: 0       // KDE Connect re-posts every open conversation right after a reply
    property int  _replyingId: -1       // id whose inline reply is being sent right now

    // Dismissals survive quickshell reloads / reboots
    property FileView _dismissFile: FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/quickshell/notif-dismissed.json"
        blockLoading: true
        printErrors: false
        onLoaded: { try { store._dismissed = JSON.parse(text()) || ({}) } catch (e) {} }
    }
    function _saveDismissed() { _dismissFile.setText(JSON.stringify(_dismissed)) }

    readonly property int _graceMs: 6000      // wait for KDE Connect to re-post
    readonly property int _echoMs:  600000    // how long a sent reply can echo back (the phone re-sends it with later messages)
    readonly property int _memoMs:  86400000  // remember dismissals for a day

    property Timer _sweeper: Timer {
        interval: 1000; repeat: true; running: false
        onTriggered: store._sweep()
    }

    function _log(s) {
        if (!debug) return
        console.info("[notif] " + s)
        _dbgLines.push(new Date().toISOString() + " " + s)
        if (_dbgLines.length > 3000) _dbgLines = _dbgLines.slice(-3000)
        _dbgWrite.restart()
    }
    // Persistent copy of the debug lines (qs log lives in /run and is gone after a reboot)
    property var _dbgLines: []
    property FileView _dbgFile: FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/quickshell/notif-debug.log"
        blockLoading: true
        printErrors: false
        onLoaded: { var t = text(); if (t) store._dbgLines = t.replace(/\n$/, "").split("\n").concat(store._dbgLines) }
    }
    property Timer _dbgWrite: Timer {
        interval: 2000
        onTriggered: store._dbgFile.setText(store._dbgLines.join("\n") + "\n")
    }
    function _logAlways(s) { console.info("[notif] " + s) }   // no message text; reply outcomes

    // ── Shape log (to build per-app profiles) ───────────────────────────────
    // Records how each app structures its notifications WITHOUT their content:
    // words become "w", numbers "9", URLs "url"; only punctuation/layout remain.
    // Stored in ~/.cache/quickshell/notif-shapes.json (last 2000). On with the notif-debug flag (above).
    property bool shapeLog: false
    property var _shapes: []
    property FileView _shapeFile: FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/quickshell/notif-shapes.json"
        blockLoading: true
        printErrors: false
        onLoaded: { try { store._shapes = JSON.parse(text()) || [] } catch (e) {} }
    }
    function _textShape(t) {
        return (t || "")
            .replace(/https?:\/\/\S+/g, "url")
            .replace(/[0-9]+/g, "9")
            .replace(/[^\s:;,.!?()\[\]{}#@\/\\"'“”‘’<>|*_~+=&%$^9-]+/g, "w")
            .replace(/w(?:[ ]w){3,}/g, function(m) { return "w×" + ((m.length + 1) / 2) })
            .replace(/\n/g, "⏎")
    }
    // Group-chat diagnostics: the sender the parser found, whether the text has a speaker of its own
    // ("Group: Ann: hi"), and how many lines / "~ Name:" runs it holds. Shapes only, no words.
    function _parseShape(body) {
        var p = _parse(body)
        if (!p) return null
        var inner = _parse(_norm(p.text))
        return {
            sender: _textShape(p.sender),
            speaker: inner ? _textShape(inner.sender) : "",
            lines: String(body || "").split("\n").length,
            tildeRuns: (String(p.text).match(/(^|\s)~\s?[^:~]{1,30}:/g) || []).length
        }
    }
    function _recordShape(n, snap) {
        if (!shapeLog) return
        var kc = snap.appName === "KDE Connect"
        var acts = snap.actions.map(function(a) { return a.identifier + "=" + a.text })
        var hints = []
        try { hints = Object.keys(n.hints || {}) } catch (e) {}
        _shapes.push({
            t: new Date().toISOString(),
            app: snap.appName,
            phoneApp: kc ? snap.summary : "",              // KDE Connect: summary is the Android app name
            summary: kc ? "" : _textShape(snap.summary),
            body: _textShape(snap.body),
            actions: acts,
            inlineReply: snap.hasInlineReply,
            image: snap.imageUrl !== "",
            desktopEntry: snap.desktopEntry,
            urgency: snap.urgency,
            resident: snap.resident,
            hints: hints,
            grouped: snap.key.split(":").slice(0, 2).join(":"),  // e.g. "convo:Discord" (sender dropped)
            parsed: _parseShape(snap.body)                       // how the convo parser split it
        })
        if (_shapes.length > 2000) _shapes = _shapes.slice(-2000)
        _shapeFile.setText(JSON.stringify(_shapes, null, 1))
    }

    // ── Quiet apps ───────────────────────────────────────────────────────────
    // Apps listed in notif-quiet.json (next to this file) never toast; they only
    // show up in the notification center. Matches the desktop app name or, for
    // phone notifications via KDE Connect, the Android app name. Edits apply live.
    property var _quiet: []
    property FileView _quietFile: FileView {
        path: Quickshell.shellDir + "/notif-quiet.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { store._quiet = (JSON.parse(text()) || []).map(function(a) { return String(a).toLowerCase() }) }
            catch (e) { console.warn("notif-quiet.json: parse error:", e) }
        }
    }
    // ── Copy + 2FA codes ─────────────────────────────────────────────────────
    // The panels never hold the keyboard (Ctrl+C can't reach them), so copying goes through wl-copy.
    signal copied(string what)
    // Codes are copied with --sensitive, so cliphist keeps them out of the clipboard history.
    function copy(text, what, sensitive) {
        if (!text) return
        Quickshell.execDetached(sensitive ? ["wl-copy", "--sensitive", "--", String(text)]
                                          : ["wl-copy", "--", String(text)])
        copied(what || "Text")
    }
    // One-time code in a notification ("Your verification code is 123 456", "G-123456", "PIN: 4821",
    // "ASB Two-Factor: 167366"), or "" if none. A number shortly after a code/login word wins
    // over one elsewhere in the text (phone numbers, order numbers).
    function authCode(summary, body) {
        var t = ((summary || "") + "\n" + (body || "")).replace(/ /g, " ")
        // Only text that talks about a code / login, so order numbers, prices and dates are skipped
        var kw = /(code|otp|\b2fa\b|mfa|\b2sv\b|two[- ]?factor|two[- ]?step|2[- ]?step|passcode|pass code|password|\bpin\b|verif|one[- ]?time|security|log ?in|sign[- ]?in|authenticat|authoriz|token)/ig
        var hits = [], k
        while ((k = kw.exec(t)) !== null) hits.push(k.index + k[0].length)
        if (hits.length === 0) return ""
        // Candidates: 6 digits (also "123 456" / "123-456", "G-123456") best, then any 4-8 digit run.
        // Not part of a longer number or a phone number ("800 555 1234", "530-1351"),
        // a time (12:30), a price (12.50 / $1234) or a word.
        var pats = [/(^|[^\w$.:,-])(?:G-)?(\d{3}[ -]?\d{3})(?![\w.:,-]?\d)(?![ .-]\d)(?!\w)/g,
                    /(^|[^\w$.:,-])(?:G-)?(\d{4,8})(?![\w.:,-]?\d)(?![ .-]\d)(?!\w)/g]
        var best = null
        for (var i = 0; i < pats.length; i++) {
            var m
            while ((m = pats[i].exec(t)) !== null) {
                var at = m.index + m[1].length
                if (/\d[ .)-]\s?$/.test(t.slice(Math.max(0, at - 3), at))) continue   // tail of a phone number
                // after a keyword, within 60 characters ("Code: 123456", "is your One Time Password: 537196")
                var near = hits.some(function(h) { return h <= at && at - h <= 60 })
                var score = (near ? 0 : 2) + i
                if (!best || score < best.score) best = { score: score, code: m[2].replace(/[ -]/g, "") }
            }
        }
        if (best) return best.code
        // letters + digits right after "code"/"PIN" (Steam Guard "7F3KD")
        var a = t.match(/(?:[Cc]ode|CODE|PIN|[Pp]asscode)(?: is)?[:\s]+([A-Z0-9]{4,8})(?![\w-])/)
        return (a && /\d/.test(a[1])) ? a[1] : ""
    }

    // First web link in a notification ("https://…", "www.…", or an <a href> in markup), or "" if
    // none. Trailing punctuation from the sentence (".", ")", ",") is not part of the link.
    function linkUrl(summary, body) {
        var raw = (summary || "") + "\n" + (body || "")
        var href = raw.match(/<a\s[^>]*href\s*=\s*["']([^"']+)["']/i)
        if (href && /^(https?:\/\/|www\.)/i.test(href[1])) return _norm(href[1])
        var t = _norm(raw)
        var m = t.match(/\b(?:https?:\/\/|www\.)[^\s<>"'`]+/i)
        if (!m) return ""
        var u = m[0]
        // drop trailing sentence punctuation; keep a ")" that closes a "(" inside the link
        while (/[.,;:!?'"\]}>)]$/.test(u)) {
            if (u.endsWith(")") && (u.split("(").length > u.split(")").length - 1)) break
            u = u.slice(0, -1)
        }
        return u.length > 8 ? u : ""
    }

    function isQuiet(snap) {
        if (!snap || _quiet.length === 0) return false
        var names = [snap.appName]
        if (snap.key && snap.key.indexOf("convo:") === 0) names.push(snap.key.split(":")[1])
        if (snap.appName === "KDE Connect") names.push(snap.summary)
        return names.some(function(n) { return n && _quiet.indexOf(String(n).toLowerCase()) !== -1 })
    }

    // ── Parsing ──────────────────────────────────────────────────────────────
    // Two bodies that LOOK the same must count as the same message. KDE Connect re-sends
    // Android notifications as they update, and the text can come back with entities
    // (&#8217; vs ’), markup or different spacing; compared raw, a re-send of the first
    // message looked new: it toasted again and piled up in the thread.
    function _norm(t) {
        return String(t || "")
            .replace(/<[^>]*>/g, "")
            .replace(/&#(\d+);/g, function(m, d) { return String.fromCodePoint(parseInt(d, 10)) })
            .replace(/&#x([0-9a-f]+);/gi, function(m, h) { return String.fromCodePoint(parseInt(h, 16)) })
            .replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&")
            .replace(/[\u200b-\u200d\ufeff]/g, "")
            .replace(/\s+/g, " ")
            .trim()
    }
    function _same(a, b) { return _norm(a) === _norm(b) }
    function _inHistory(entry, body) { return entry.history.some(function(h) { return store._same(h.body, body) }) }

    // KDE Connect sends a conversation's unread messages glued into ONE growing line
    // ("Group: Ann: first... Ann: first... second"), re-sent on every new message. When the new
    // text starts with the previous one, only the added part is the new message (otherwise the
    // toast showed the first message again and the thread repeated it). In group chats the
    // added part keeps the name of whoever was speaking. Returns the new body, or "" if not grown.
    function _grown(prevRaw, newRaw) {
        var p = _norm(prevRaw), n = _norm(newRaw)
        if (p === "" || n.length <= p.length || n.indexOf(p) !== 0) return ""
        var added = n.slice(p.length).replace(/^[\s,;·~]+/, "").trim()
        if (added === "") return ""
        var outer = _parse(n)
        if (!outer) return added
        if (!_parse(added)) {                       // no speaker of its own: borrow the last one
            var inner = _parse(_norm(outer.text))
            if (inner && /^[^\s:][^:]{0,30}$/.test(inner.sender) && inner.sender.split(" ").length <= 4)
                added = inner.sender + ": " + added
        }
        return outer.sender + ": " + added
    }

    function _parse(body) {
        var m = /^([^\n:]{1,40}): ([\s\S]*)$/.exec(body || "")
        if (!m) return null
        // WhatsApp groups put an unread count in the name ("Family (83 messages)"); it changes
        // with every message, so drop it or each message would start a new conversation card.
        var sender = m[1].replace(/\s*\(\d+\s+(?:new\s+)?messages?\)\s*$/i, "").trim()
        return { sender: sender || m[1].trim(), text: m[2] }
    }

    // Text to display for a body inside a conversation: drop "Sender: ",
    // but keep "You: " so your own messages are recognizable in the thread.
    function convoText(body) {
        var p = _parse(body)
        if (!p) return body || ""
        return p.sender === "You" ? ("You: " + p.text) : p.text
    }

    // {sender, text, source} for a mirrored conversation entry, else null
    function convo(item) {
        if (!item || item.appName !== "KDE Connect") return null
        var name = item.convoName
        if (!name) { var p = _parse(item.body); if (!p) return null; name = p.sender }
        return { sender: name, text: convoText(item.body), source: item.summary || "Phone" }
    }

    // Android conversation notifications (Discord, WhatsApp, group chats, ...) arrive via
    // KDE Connect as the whole visible thread, one "Sender: text" per line, re-sent on every
    // new message. Split them so each message is stored once: earlier lines -> history.
    function _lines(body) {
        return (body || "").split("\n").map(function(l) { return l.trim() }).filter(function(l) { return l !== "" })
    }
    // Only a real thread is split: EVERY line must look like "Sender: text". Emails
    // (Gmail/Tuta: "Sender: subject" + snippet lines), store/news pushes and one person's
    // multi-line message have continuation lines without a sender, so they stay one body.
    function _splitThread(snap) {
        var lines = _lines(snap.body)
        if (lines.length < 2) return
        if (!lines.every(function(l) { return store._parse(l) !== null })) {
            _log("no split (not a thread) key=" + snap.key + " lines=" + lines.length)
            return
        }
        snap.history = lines.slice(0, -1).map(function(l) { return { body: l, time: snap.time } })
        snap.body = lines[lines.length - 1]
    }
    // add thread lines that the merged entry doesn't have yet (keeps order, no repeats)
    function _addThread(entry, thread) {
        for (var i = 0; i < thread.length; i++) {
            var b = thread[i].body
            if (!_same(b, entry.body) && !_inHistory(entry, b))
                entry.history = entry.history.concat([thread[i]]).slice(-20)
        }
    }

    function groupKey(item) {
        if (item.key) return item.key
        var c = convo(item)
        return c ? ("convo:" + c.source + ":" + c.sender) : ("app:" + (item.appName || "Unknown"))
    }

    // ── Snapshots ────────────────────────────────────────────────────────────
    function _imageFor(n) {
        var img = n.image || ""
        if (img !== "") return img
        // Screenshot tools pass the file as the app icon; show it as the image
        var icon = n.appIcon || ""
        if (icon.toLowerCase().indexOf("screenshot") !== -1) {
            if (icon.indexOf("file://") === 0) return icon
            if (icon.indexOf("/") === 0)       return "file://" + icon
        }
        return ""
    }

    function _snapshot(n) {
        var acts = []
        try {
            for (var i = 0; i < n.actions.length; i++)
                acts.push({ identifier: n.actions[i].identifier, text: n.actions[i].text })
        } catch (e) {}
        return {
            id:                     n.id,
            key:                    "",
            convoName:              "",
            appName:                n.appName || "",
            appIcon:                n.appIcon || "",
            summary:                (n.summary || "").trim(),
            body:                   (n.body || "").trim(),
            rawBody:                (n.body || "").trim(),   // as received (body may become just the new part)
            imageUrl:               _imageFor(n),
            urgency:                n.urgency,
            resident:               !!n.resident,
            actions:                acts,
            desktopEntry:           n.desktopEntry || "",
            hasInlineReply:         !!n.hasInlineReply,
            inlineReplyPlaceholder: n.inlineReplyPlaceholder || "",
            history:                [],
            time:                   new Date()
        }
    }

    // Work out the conversation key; turn an echo of our own reply into "You: ..."
    function _classify(snap) {
        var now = Date.now()
        if (snap.appName === "KDE Connect") {
            for (var i = 0; i < _sent.length; i++) {
                var s = _sent[i]
                if (now - s.time < _echoMs && s.text.length >= 3 && snap.body.indexOf(s.text) !== -1) {
                    snap.key = s.key; snap.convoName = s.name
                    snap.body = "You: " + s.text
                    return true                                   // echo
                }
            }
            var p = _parse(snap.body)
            if (p && /unknown/i.test(p.sender))
                _log("unknown-sender: textLen=" + p.text.length + " recentReplyLens="
                     + JSON.stringify(_sent.map(function(x) { return x.text.length })))
            if (p) {
                snap.convoName = p.sender
                snap.key = "convo:" + (snap.summary || "Phone") + ":" + p.sender
                return false
            }
        }
        snap.key = "app:" + (snap.appName || "Unknown")
        return false
    }

    function _find(pred) {
        for (var i = 0; i < list.length; i++) if (pred(list[i])) return list[i]
        return null
    }

    // Replace one entry in place (keeps its position)
    function _replace(oldId, entry) {
        list = list.map(function(x) { return x.id === oldId ? entry : x })
    }

    // ── Incoming ─────────────────────────────────────────────────────────────
    function add(n) {
        var snap = _snapshot(n)
        if (snap.summary === "" && snap.body === "") return
        var echo = _classify(snap)
        _recordShape(n, snap)
        if (snap.key.indexOf("convo:") === 0) _splitThread(snap)
        var id = n.id
        _log("new id=" + id + " key=" + snap.key + " echo=" + echo)

        // Something you already dismissed here, re-posted by the phone: ignore it
        var sig = snap.key + "\n" + snap.body
        // (phone only: "Connect your charger." is both the 15% and the 10% battery warning)
        if (snap.appName === "KDE Connect" && _dismissed[sig] && Date.now() - _dismissed[sig] < _memoMs) {
            _log("ignored previously dismissed id=" + id)
            try { n.tracked = false } catch (e) {}
            return
        }

        _track(n, id)

        var existing = snap.key.indexOf("convo:") === 0
                       ? _find(function(x) { return x.key === snap.key }) : null
        if (!existing) {
            list = [snap].concat(list.filter(function(x) { return x.id !== id }))
            var burst = Date.now() - _lastReplyMs < 10000
            if (burst) _log("quiet (post-reply re-post burst) id=" + id)
            if (!echo && !burst) posted(snap)
            return
        }

        // Merge into the existing conversation
        var grownAdd = _grown(existing.rawBody || existing.body, snap.rawBody)
        if (grownAdd !== "") { _log("grown id=" + id + " key=" + snap.key); snap.body = grownAdd }
        var known = _same(existing.body, snap.body) || _inHistory(existing, snap.body)
        var merged = snap
        merged.replied = !!existing.replied
        var thread = snap.history                   // earlier lines of a multi-line thread update
        merged.history = existing.history.slice()
        if (known) {
            merged.body = existing.body             // a re-post of something older
            merged.time = existing.time
        } else if (existing.body !== "") {
            merged.history = merged.history.concat([{ body: existing.body, time: existing.time }]).slice(-20)
        }
        _addThread(merged, thread)
        if (existing.id !== id) {                   // the old notification is superseded
            delete _live[existing.id]
            delete _closing[existing.id]
        }
        if (known) {
            _replace(existing.id, merged)
        } else {
            list = [merged].concat(list.filter(function(x) { return x.key !== snap.key }))
            if (!echo) posted(merged)
        }
    }

    function _track(n, id) {
        _live[id] = n
        var mark = function() { store._dirty[id] = true; Qt.callLater(store._flush) }
        n.summaryChanged.connect(mark)
        n.bodyChanged.connect(mark)
        n.imageChanged.connect(mark)
        n.appIconChanged.connect(mark)
        n.actionsChanged.connect(mark)
        n.urgencyChanged.connect(mark)
        n.closed.connect(function(reason) {
            if (store._live[id] !== n) return       // already superseded or dismissed
            delete store._live[id]
            store._log("closed id=" + id + " reason=" + reason)
            var e = store._find(function(x) { return x.id === id })
            if (!e) return
            // A conversation you replied to stays until you dismiss it (the phone marks it read and
            // drops the notification right after a reply). Nothing to reply through anymore, so the
            // reply box and buttons hide; the next message from them brings them back (merge).
            if ((e.replied || store._replyingId === id) && e.key.indexOf("convo:") === 0) {
                var k = {}
                for (var f in e) k[f] = e[f]
                k.hasInlineReply = false; k.actions = []
                store._replace(id, k)
                store._log("kept replied conversation id=" + id + " key=" + e.key)
                return
            }
            // 3 = closed by the app. For conversations, KDE Connect usually
            // re-posts within a moment; keep the card until then.
            if (reason === 3 && e.key.indexOf("convo:") === 0) {
                store._closing[id] = Date.now()
                store._sweeper.running = true
            } else {
                store.remove(id)
            }
        })
    }

    // In-place edits (the app updated an existing notification)
    function _flush() {
        var ids = Object.keys(_dirty)
        _dirty = ({})
        for (var i = 0; i < ids.length; i++) {
            var id = parseInt(ids[i])
            var n = _live[id]
            var prev = _find(function(x) { return x.id === id })
            if (!n || !prev) continue
            var s = _snapshot(n)
            var echo = _classify(s)
            var thread = []
            if (prev.key.indexOf("convo:") === 0) {
                s.key = prev.key; s.convoName = prev.convoName
                _splitThread(s); thread = s.history; s.history = []
            }
            s.replied = !!prev.replied
            // an echo of your own reply stays "You: ..." (the phone re-sends the thread with it, often
            // under "Unknown sender"; the grown part used to replace it and add your text a second time)
            var echoBody = echo ? s.body : ""
            var grown = _grown(prev.rawBody || prev.body, s.rawBody)
            if (echo && grown !== "") {
                var gp = _parse(grown)
                if (_norm(gp ? gp.text : grown) === _norm(echoBody.slice(5))) grown = ""   // just your reply again
                else { echo = false; _log("echo-quote id=" + id + " sender=" + _textShape(gp ? gp.sender : "?")) }   // e.g. a reaction quoting it
            }
            if (grown !== "") s.body = grown
            var same = grown === "" && _same(s.rawBody, prev.rawBody || prev.body) || _same(s.body, prev.body)
            var known = !same && _inHistory(prev, s.body)
            _log("update id=" + id + " key=" + prev.key + " -> " + (same ? "same" : known ? "known" : grown !== "" ? "NEW (grown)" : "NEW")
                 + (echo ? " echo" : "")
                 + " prev=" + _textShape(prev.body).slice(0, 60) + " now=" + _textShape(s.body).slice(0, 60)
                 + (thread.length ? " threadLines=" + (thread.length + 1) : ""))
            if (same) { s.body = prev.body; s.history = prev.history; _addThread(s, thread); s.time = prev.time; _replace(id, s); continue }
            s.history = known ? prev.history
                              : prev.history.concat([{ body: prev.body, time: prev.time }]).slice(-20)
            _addThread(s, thread)
            if (known) { s.body = prev.body; s.time = prev.time; _replace(id, s); continue }
            list = [s].concat(list.filter(function(x) { return x.id !== id }))
            if (!echo) posted(s)
        }
    }

    function _sweep() {
        var now = Date.now(), gone = []
        for (var k in _closing) if (now - _closing[k] > _graceMs) gone.push(parseInt(k))
        for (var i = 0; i < gone.length; i++) delete _closing[gone[i]]
        if (gone.length) list = list.filter(function(x) { return gone.indexOf(x.id) === -1 })
        var pruned = false
        for (var d in _dismissed) if (now - _dismissed[d] > _memoMs) { delete _dismissed[d]; pruned = true }
        if (pruned) _saveDismissed()
        _sent = _sent.filter(function(s) { return now - s.time < _echoMs })
        if (Object.keys(_closing).length === 0) _sweeper.running = false
    }

    // ── User actions ─────────────────────────────────────────────────────────
    function _remember(e) {
        var now = Date.now()
        _dismissed[e.key + "\n" + e.body] = now
        for (var i = 0; i < e.history.length; i++) _dismissed[e.key + "\n" + e.history[i].body] = now
        _saveDismissed()
    }

    function remove(id) {
        list = list.filter(function(x) { return x.id !== id })
    }

    function dismiss(id) {
        dismissMany([id])
    }

    function dismissMany(ids) {
        for (var i = 0; i < ids.length; i++) {
            var e = _find(function(x) { return x.id === ids[i] })
            if (e) _remember(e)
            var n = _live[ids[i]]
            delete _live[ids[i]]
            delete _closing[ids[i]]
            if (n) { try { n.dismiss() } catch (err) {} }
        }
        list = list.filter(function(x) { return ids.indexOf(x.id) === -1 })
    }

    function clearAll() {
        dismissMany(list.map(function(x) { return x.id }))
    }

    function invokeAction(id, identifier) {
        var n = _live[id]
        if (!n) { remove(id); return }
        var resident = !!n.resident
        try {
            for (var i = 0; i < n.actions.length; i++) {
                if (n.actions[i].identifier === identifier) { n.actions[i].invoke(); break }
            }
        } catch (e) {}
        if (!resident) dismiss(id)
    }

    // Returns true when the reply was handed to the app (KDE Connect then sends it to the phone).
    function reply(id, text) {
        var n = _live[id]
        var e = _find(function(x) { return x.id === id })
        if (!n || !e || text === "") {
            _logAlways("reply FAILED id=" + id + " key=" + (e ? e.key : "?") + " reason="
                 + (!n ? "notification gone (closed on phone/by app)" : !e ? "no entry" : "empty"))
            return false
        }
        // Sending a reply makes quickshell close the notification right away (reason 2), before
        // this returns; the close handler must already know it's a reply so it keeps the card.
        _replyingId = id
        try { n.sendInlineReply(text) } catch (err) {
            _replyingId = -1
            _logAlways("reply FAILED id=" + id + " key=" + e.key + " error=" + err)
            return false
        }
        _replyingId = -1
        _logAlways("reply sent id=" + id + " key=" + e.key + " len=" + text.length)
        _sent.push({ key: e.key, name: e.convoName, text: text, time: Date.now() })
        _lastReplyMs = Date.now()
        _sweeper.running = true
        // Show it in the thread right away; the phone's echo then merges as "known"
        var u = {}
        for (var k in e) u[k] = e[k]
        u.history = e.history.concat([{ body: e.body, time: e.time }]).slice(-20)
        u.body = "You: " + text
        u.replied = true
        if (!_live[id]) { u.hasInlineReply = false; u.actions = [] }   // closed by the send: nothing to reply through
        u.time = new Date()
        _replace(id, u)
        return true
    }
}
