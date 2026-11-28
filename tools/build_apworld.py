"""Build crash4.apworld from worlds/crash4 (the apworld is just a zip of that folder).

Run from the repo root:
    python tools/build_apworld.py
The file is written to dist/crash4.apworld. Double-click it to install it into Archipelago.
"""
import os
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "worlds")
OUT_DIR = os.path.join(ROOT, "dist")
OUT = os.path.join(OUT_DIR, "crash4.apworld")

os.makedirs(OUT_DIR, exist_ok=True)
with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
    for root, dirs, files in os.walk(os.path.join(SRC, "crash4")):
        dirs[:] = [d for d in dirs if d != "__pycache__"]
        for f in files:
            if f.endswith(".pyc"):
                continue
            full = os.path.join(root, f)
            z.write(full, os.path.relpath(full, SRC))
print("wrote", OUT)
