#!/usr/bin/env python3
"""The programs using the most memory, for the bar's RAM hover text: "NAME<tab>MiB" lines, biggest first.

ram-top.py [HOW_MANY]    (default 5)
All processes of a program count together (a browser is dozens). Memory shared between processes is split
between them (PSS); where that isn't readable (other users' processes) it is their own memory (RSS - shared).
"""
import os, re, sys

GENERIC = re.compile(r"^(python[\d.]*|node|electron\d*|bash|zsh|sh|perl|ruby|java|wine.*|[\d.]+)$")
PAGE = os.sysconf("SC_PAGE_SIZE") // 1024


def read(path):
    with open(path, "rb") as f:
        return f.read().decode(errors="replace")


procs = {}
for pid in filter(str.isdigit, os.listdir("/proc")):
    d = f"/proc/{pid}/"
    try:
        _, rss, shared, *_ = map(int, read(d + "statm").split())
        if not rss:
            continue                                   # kernel thread
        try:
            kb = int(re.search(r"^Pss:\s+(\d+)", read(d + "smaps_rollup"), re.M)[1])
        except (OSError, TypeError):
            kb = (rss - shared) * PAGE
        try:
            exe = os.readlink(d + "exe").removesuffix(" (deleted)")
        except OSError:
            exe = ""
        ppid = re.search(r"^PPid:\s+(\d+)", read(d + "status"), re.M)[1]
        procs[pid] = (kb, exe, read(d + "comm").strip(), ppid, read(d + "cmdline").split("\0"))
    except (OSError, ValueError, TypeError):
        continue                                       # ended meanwhile


def name(pid):
    kb, exe, comm, ppid, argv = procs[pid]
    base = os.path.basename(exe)
    if base and not GENERIC.match(base):
        return base
    # python, electron ...: the topmost process of the same program says what it runs
    while exe and ppid in procs and procs[ppid][1] == exe:
        pid = ppid
        _, exe, comm, ppid, argv = procs[pid]
    script = next((a for a in argv[1:] if a and not a.startswith("-")), "") if exe and GENERIC.match(base) else ""
    if script.endswith("app.asar"):
        script = os.path.dirname(script)
    if script.startswith("/") and os.path.basename(script):
        return os.path.basename(script)
    return comm


total = {}
for pid in procs:
    n = name(pid)
    total[n] = total.get(n, 0) + procs[pid][0]
for n, kb in sorted(total.items(), key=lambda x: -x[1])[: int(sys.argv[1]) if len(sys.argv) > 1 else 5]:
    print(f"{n}\t{round(kb / 1024)}")
