#!/usr/bin/env python3
"""Write a readable package list: what the installer/ISO puts on a machine, or what a machine has.

    install/packages-doc.py                 -> PACKAGES.md (from install/packages/*.txt + install.sh)
    install/packages-doc.py --check         -> exit 1 if PACKAGES.md is out of date
(export-public.sh runs the first form on every export, so PACKAGES.md and the ISOs stay current.)
    install/packages-doc.py --host [NAME]   -> docs/packages-NAME.md: packages explicitly installed
                                               on this machine, or on NAME over ssh (Arch: official
                                               vs AUR/foreign; Debian: apt manual packages)

Descriptions come from pacman's sync database (official) and the AUR web API (AUR). A package in
an official list that pacman doesn't know, or an AUR one the AUR doesn't, is reported: it was
renamed, dropped, or is in the wrong list.
"""
import json
import re
import socket
import subprocess
import sys
import urllib.parse
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PKG = REPO / "install" / "packages"
problems = []


def pkgs_from(path):
    """Like install.sh's pkgs_from/group_pkgs: [(group_id, group_desc, pkg)], header group = base."""
    out, gid, gdesc = [], None, None
    for line in path.read_text().splitlines():
        m = re.match(r"##\s*([\w-]+):\s*(.*)", line)
        if m:
            gid, gdesc = m.groups()
            continue
        line = line.strip()
        if line and not line.startswith("#"):
            out.append((gid, gdesc, line))
    return out


def sync_info(names):
    """pacman -Si for many packages at once -> {name: (repo, desc)}."""
    if not names:
        return {}
    r = subprocess.run(["pacman", "-Si", *names], capture_output=True, text=True)
    info, cur = {}, {}
    for line in r.stdout.splitlines() + [""]:
        if not line.strip():
            if "Name" in cur:
                info.setdefault(cur["Name"], (cur.get("Repository", "?"), cur.get("Description", "")))
            cur = {}
            continue
        k, _, v = line.partition(":")
        if v and not k.startswith(" "):
            cur[k.strip()] = v.strip()
    return info


def aur_info(names):
    """AUR RPC v5 info -> {name: desc}. Only package names are sent."""
    info = {}
    for i in range(0, len(names), 100):
        q = urllib.parse.urlencode([("arg[]", n) for n in names[i:i + 100]])
        try:
            with urllib.request.urlopen(f"https://aur.archlinux.org/rpc/v5/info?{q}", timeout=20) as r:
                for p in json.load(r)["results"]:
                    info[p["Name"]] = p.get("Description") or ""
        except OSError as err:
            if "--check" in sys.argv:  # offline export: don't block it
                print(f"packages-doc: AUR unreachable ({err}), PACKAGES.md not checked", file=sys.stderr)
                sys.exit(0)
            sys.exit(f"packages-doc: AUR unreachable: {err}")
    return info


def table(rows, cols):
    out = ["| " + " | ".join(cols) + " |", "|" + "---|" * len(cols)]
    out += ["| " + " | ".join(str(c).replace("|", "\\|") for c in r) + " |" for r in rows]
    return "\n".join(out)


def hardware_pkgs():
    """Packages install.sh adds per CPU / GPU / VM (ucode=(..), gpu+=(..), vm_pkgs=(..) lines)."""
    labels = [("GenuineIntel", "Intel CPU"), ("AuthenticAMD", "AMD CPU"), ("1002", "AMD GPU"),
              ("8086", "Intel GPU"), ("nvidia", "NVIDIA GPU (Turing / GTX 16 and newer)"),
              ("1af4", "VM graphics"), ("kvm", "QEMU/KVM guest"), ("oracle", "VirtualBox guest"),
              ("vmware", "VMware guest"), ("gpu=(", "every machine")]
    rows = []
    for line in (REPO / "install" / "install.sh").read_text().splitlines():
        m = re.search(r"\b(ucode|gpu|vm_pkgs)\+?=\(([^)]+)\)", line)
        if not m:
            continue
        label = next((l for k, l in labels if k in line), "conditional")
        rows += [(label, p) for p in m.group(2).split()]
    return rows


def iso_doc():
    official = [("base", None, p) for _, _, p in pkgs_from(PKG / "base.txt")]
    official += [("desktop", None, p) for _, _, p in pkgs_from(PKG / "desktop.txt")]
    official += [("snapshots", None, p) for _, _, p in pkgs_from(PKG / "snapshots.txt")]
    for d in ("niri", "umbriel"):
        official += [(d, None, p) for _, _, p in pkgs_from(PKG / f"desktop-{d}.txt")]
    aur = [("desktop", None, p) for _, _, p in pkgs_from(PKG / "desktop-aur.txt")]
    apps = pkgs_from(PKG / "apps.txt")
    apps_aur = pkgs_from(PKG / "apps-aur.txt")
    hw = hardware_pkgs()

    names_off = sorted({p for *_, p in official + apps} | {p for _, p in hw})
    names_aur = sorted({p for *_, p in aur + apps_aur})
    si = sync_info(names_off)
    ai = aur_info(names_aur)
    for n in names_off:
        if n not in si:
            problems.append(f"official list: {n} is not in the pacman repos")
    for n in names_aur:
        if n not in ai:
            problems.append(f"AUR list: {n} is not on the AUR")
        elif n in sync_info([n]):
            problems.append(f"AUR list: {n} is in the official repos now (move it)")

    def off_row(p):
        repo, desc = si.get(p, ("?", ""))
        return (f"`{p}`", repo, desc)

    md = ["# Packages", "",
          "Everything the installer (and the ISO) puts on a machine, besides each package's own",
          "dependencies. Official packages come from the Arch repos; **AUR** packages are built from",
          "the Arch User Repository (community build scripts, not reviewed by Arch: the ISO ships",
          "them pre-built in its offline repo).", "",
          "Generated by `install/packages-doc.py` from `install/packages/*.txt`; don't edit by hand.", ""]
    n_base = len(official) + len(aur)
    md += [f"## Always installed ({n_base})", "",
           "### Base system (official)", "",
           table([off_row(p) for g, _, p in official if g == "base"], ["Package", "Repo", "Description"]), "",
           "### Desktop (official)", "",
           table([off_row(p) for g, _, p in official if g == "desktop"], ["Package", "Repo", "Description"]), "",
           "### Snapshots (official; `SNAPSHOTS=yes`, the default)", "",
           table([off_row(p) for g, _, p in official if g == "snapshots"], ["Package", "Repo", "Description"]), "",
           "### niri session (official; `DESKTOPS=both` or `niri`)", "",
           table([off_row(p) for g, _, p in official if g == "niri"], ["Package", "Repo", "Description"]), "",
           "### Umbriel session (official; `DESKTOPS=both` or `umbriel`)", "",
           table([off_row(p) for g, _, p in official if g == "umbriel"], ["Package", "Repo", "Description"]), "",
           "### Desktop (AUR)", "",
           table([(f"`{p}`", "AUR", ai.get(p, "")) for *_, p in aur], ["Package", "Repo", "Description"]), "",
           "## Hardware-dependent", "",
           "Picked automatically from the CPU, GPU and virtual machine the installer finds.", "",
           table([(label, f"`{p}`", si.get(p, ("?", ""))[1]) for label, p in hw], ["When", "Package", "Description"]), ""]
    groups = {}
    for gid, gdesc, p in apps:
        groups.setdefault(gid, [gdesc, []])[1].append((p, False))
    for gid, gdesc, p in apps_aur:
        groups.setdefault(gid, [gdesc, []])[1].append((p, True))
    md += ["## Optional app groups", "",
           "The installer asks about each group (or `APPS=` in the answers file: `all`, `none`, or ids).", ""]
    for gid, (gdesc, ps) in groups.items():
        rows = [(f"`{p}`", "AUR" if is_aur else si.get(p, ("?", ""))[0],
                 ai.get(p, "") if is_aur else si.get(p, ("?", ""))[1]) for p, is_aur in ps]
        md += [f"### {gdesc} — `{gid}`", "", table(rows, ["Package", "Repo", "Description"]), ""]
    n_all = len(names_off) + len(names_aur)
    md.insert(8, f"{len(names_off)} official + {len(names_aur)} AUR packages listed in total ({n_all}).")
    return "\n".join(md)


def run_on(host, cmd):
    if host == socket.gethostname():
        return subprocess.run(["sh", "-c", cmd], capture_output=True, text=True).stdout
    return subprocess.run(["ssh", "-o", "BatchMode=yes", host, cmd], capture_output=True, text=True).stdout


def host_doc(host):
    if run_on(host, "command -v pacman").strip():
        # -Qi of explicitly installed: Name/Description/Repository-less; foreign = -Qqm
        foreign = set(run_on(host, "pacman -Qqm").split())
        rows_o, rows_f, cur = [], [], {}
        for line in run_on(host, "pacman -Qie").splitlines() + [""]:
            if not line.strip():
                if "Name" in cur:
                    (rows_f if cur["Name"] in foreign else rows_o).append(cur["Name"])
                    descs[cur["Name"]] = cur.get("Description", "")
                cur = {}
                continue
            k, _, v = line.partition(":")
            if v and not k.startswith(" "):
                cur[k.strip()] = v.strip()
        si = sync_info(rows_o)
        md = [f"# Packages on {host}", "",
              "Explicitly installed (not pulled in as dependencies). Generated by",
              f"`install/packages-doc.py --host {host}`.", "",
              f"## Official ({len(rows_o)})", "",
              table([(f"`{p}`", si.get(p, ("?",))[0], descs[p]) for p in rows_o], ["Package", "Repo", "Description"]), "",
              f"## AUR / built locally ({len(rows_f)})", "",
              table([(f"`{p}`", descs[p]) for p in rows_f], ["Package", "Description"]), ""]
    else:
        names = run_on(host, "apt-mark showmanual").split()
        out = run_on(host, "dpkg-query -W -f='${Package}\\t${Section}\\t${binary:Summary}\\n' " + " ".join(names))
        rows = [l.split("\t") for l in out.splitlines() if l.count("\t") == 2]
        md = [f"# Packages on {host}", "",
              f"Manually installed apt packages ({len(rows)}). Generated by `install/packages-doc.py --host {host}`.", "",
              table([(f"`{p}`", s, d) for p, s, d in rows], ["Package", "Section", "Description"]), ""]
    return "\n".join(md)


descs = {}
args = sys.argv[1:]
if args[:1] == ["--host"]:
    host = args[1] if len(args) > 1 else socket.gethostname()
    out = REPO / "docs" / f"packages-{host}.md"
    out.write_text(host_doc(host))
    print(f"wrote {out.relative_to(REPO)}")
else:
    doc = iso_doc()
    out = REPO / "PACKAGES.md"
    if args[:1] == ["--check"]:
        if not out.exists() or out.read_text() != doc:
            print("PACKAGES.md is out of date: run install/packages-doc.py", file=sys.stderr)
            sys.exit(1)
    else:
        out.write_text(doc)
        print(f"wrote {out.relative_to(REPO)}")
for p in problems:
    print("warning:", p, file=sys.stderr)
