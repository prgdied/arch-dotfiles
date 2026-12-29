#!/usr/bin/env bash
# Wallpaper animation: one 0.9 s wipe drawn by awww, on every machine.
# skwd's config.json is a create_ file (skwd rewrites it itself), so `chezmoi apply` never changes one that
# already exists: a machine set up earlier kept its old settings. The laptop had transitionStep 2 (awww's
# value for fades; a wipe wants the default 90), which smears the wipe into a slow fade (2026-12-25).
# Replaces the whole paper.awww block, so leftovers like that go away. Same values as in
# private_dot_config/skwd-wall-v2/create_private_config.json.tmpl: change both. Runs when this file changes.
f="$HOME/.config/skwd-wall-v2/config.json"
[ -f "$f" ] || exit 0
command -v python3 >/dev/null || exit 0
python3 -I - "$f" <<'PY'
import json, os, shutil, sys
f = sys.argv[1]
want = {"transitionDurationMs": 900, "transitionFps": 60, "transitionType": "wipe"}
try:
    c = json.load(open(f))
except ValueError as e:
    sys.exit(print(f"skwd wipe: {f} is not valid JSON, left alone ({e})"))
if (c.get("transition") or {}).get("durationMs") == 0:   # animation turned off on purpose (Surface)
    sys.exit()
paper = c.setdefault("paper", {})
if paper.get("awww") == want:
    sys.exit()
shutil.copy2(f, f + ".bak-wipe")
paper["awww"] = want
tmp = f + ".tmp"
with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as o:
    json.dump(c, o, indent=2, ensure_ascii=False)
os.replace(tmp, f)
print("skwd: wallpaper animation set to one 0.9 s wipe")
PY
exit 0
