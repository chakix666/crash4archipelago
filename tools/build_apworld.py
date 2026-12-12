"""Build crash4.apworld from worlds/crash4 (the apworld is just a zip of that folder).

Run from the repo root:
    python tools/build_apworld.py
The file is written to dist/crash4.apworld. Double-click it to install it into Archipelago.

The apworld also gets crash4/build_info.py with the commit and its date, so the client can say which build it is
(a stale apworld in custom_worlds is then easy to spot). Building the same commit twice gives the
same bytes (sorted files, fixed zip dates).

The manifest (crash4/archipelago.json) is written the way Archipelago's own build does it (setup.py, 0.6.8): the
folder's archipelago.json (game, world_version, minimum_ap_version, authors) plus "version" and
"compatible_version" 7. Without "compatible_version" Archipelago 0.6.7 / 0.6.8 said "Invalid or missing manifest
file ... This apworld will stop working with Archipelago 0.7.0".
"""
import json
import os
import subprocess
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "worlds")
OUT_DIR = os.path.join(ROOT, "dist")
OUT = os.path.join(OUT_DIR, "crash4.apworld")
# Every file in the zip gets this date, so building the same commit twice gives the same bytes (code review
# B 4.2). The build's real date is in build_info.py (the commit's date).
FIXED_DATE = (2020, 1, 1, 0, 0, 0)


def git(*args: str) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()


def build_name() -> str:
    """'<commit>, built <the commit's date>', plus '+changes' when worlds/ has uncommitted changes. From git, not the
    clock, so the same commit always gives the same apworld."""
    try:
        commit = git("rev-parse", "--short", "HEAD")
        when = git("log", "-1", "--format=%cd", "--date=format:%Y-%m-%d %H:%M")
        if git("status", "--porcelain", "worlds"):
            commit += "+changes"
        return f"{commit}, built {when}"
    except Exception:
        return "unknown"


def add(z: zipfile.ZipFile, name: str, data: bytes) -> None:
    info = zipfile.ZipInfo(name, date_time=FIXED_DATE)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = 0o644 << 16  # the same file permissions on every computer
    z.writestr(info, data)


def main(out: str = OUT) -> int:
    """Build the apworld into `out` (tools/package_release.py builds it into the release folder)."""
    os.makedirs(os.path.dirname(out), exist_ok=True)
    files = []
    for root, dirs, names in os.walk(os.path.join(SRC, "crash4")):
        dirs[:] = [d for d in dirs if d != "__pycache__"]
        for f in names:
            if f.endswith(".pyc") or f == "archipelago.json":
                continue
            full = os.path.join(root, f)
            files.append((os.path.relpath(full, SRC).replace(os.sep, "/"), full))
    build = build_name()
    with open(os.path.join(SRC, "crash4", "archipelago.json"), encoding="utf-8") as mf:
        manifest = json.load(mf)
    manifest.update({"version": 7, "compatible_version": 7})  # the apworld container format (worlds/Files.py)
    with zipfile.ZipFile(out, "w") as z:
        for name, full in sorted(files):  # always the same order
            with open(full, "rb") as fh:
                add(z, name, fh.read())
        add(z, "crash4/build_info.py", f'BUILD = "{build}"\n'.encode())
        with open(os.path.join(ROOT, "LICENSE"), "rb") as fh:  # (MIT: the license goes with every copy)
            add(z, "crash4/LICENSE", fh.read())
        add(z, "crash4/archipelago.json", json.dumps(manifest, indent=2).encode())
    print("manifest:", manifest)
    print("build:", build)
    print("wrote", out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
