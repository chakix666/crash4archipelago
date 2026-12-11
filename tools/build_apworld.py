"""Build crash4.apworld from worlds/crash4 (the apworld is just a zip of that folder).

Run from the repo root:
    python tools/build_apworld.py
The file is written to dist/crash4.apworld. Double-click it to install it into Archipelago.

The apworld also gets crash4/build_info.py with the commit and build time, so the client can say which build it is
(a stale apworld in custom_worlds is then easy to spot: found 2026-11-29).

The manifest (crash4/archipelago.json) is written the way Archipelago's own build does it (setup.py, 0.6.8): the
folder's archipelago.json (game, world_version, minimum_ap_version, authors) plus "version" and
"compatible_version" 7. Without "compatible_version" Archipelago 0.6.7 / 0.6.8 said "Invalid or missing manifest
file ... This apworld will stop working with Archipelago 0.7.0" (Branch 2, 2026-12-04).
"""
import datetime
import json
import os
import subprocess
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "worlds")
OUT_DIR = os.path.join(ROOT, "dist")
OUT = os.path.join(OUT_DIR, "crash4.apworld")

def main() -> int:
    os.makedirs(OUT_DIR, exist_ok=True)
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(os.path.join(SRC, "crash4")):
            dirs[:] = [d for d in dirs if d != "__pycache__"]
            for f in files:
                if f.endswith(".pyc") or f == "archipelago.json":
                    continue
                full = os.path.join(root, f)
                z.write(full, os.path.relpath(full, SRC))
        try:
            commit = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True,
                                    text=True, check=True).stdout.strip()
            dirty = subprocess.run(["git", "status", "--porcelain", "worlds"], cwd=ROOT, capture_output=True,
                                   text=True).stdout.strip()
            commit += "+changes" if dirty else ""
        except Exception:
            commit = "unknown"
        stamp = datetime.datetime.now().strftime("%Y-%m-%d %H:%M")
        z.writestr("crash4/build_info.py", f'BUILD = "{commit}, built {stamp}"\n')
        with open(os.path.join(SRC, "crash4", "archipelago.json"), encoding="utf-8") as mf:
            manifest = json.load(mf)
        manifest.update({"version": 7, "compatible_version": 7})  # the apworld container format (worlds/Files.py)
        z.writestr("crash4/archipelago.json", json.dumps(manifest, indent=2))
        print("manifest:", manifest)
        print("build:", commit, stamp)
    print("wrote", OUT)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
