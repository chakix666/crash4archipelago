"""Build everything a player downloads for a release, into one folder.

Run from the repo root:
    python tools/package_release.py
It writes dist/release/ with:
    crash4.apworld                   the Archipelago world (tools/build_apworld.py); double-click to install
    Crash4AP_mod_v<version>.zip      the UE4SS mod: unzip into the game's ...\\Lava\\Binaries\\Win64\\Mods\\ folder
    Crash4_Player.yaml               example player settings (examples/Crash4_Player.yaml)
    RELEASE_NOTES.md                 the text for the GitHub release page (docs/release_notes.md)
The version is the apworld's world_version (worlds/crash4/archipelago.json). The release notes must start with
that version, so a forgotten version bump stops the build. Zips get fixed dates and a fixed file order, so the
same commit always gives the same files (like the apworld).

Only what a player needs goes into the mod zip: enabled.txt, the Lua scripts and the license. Developer files
(debug_panel.py, __pycache__) stay out.
"""
import json
import os
import shutil
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import build_apworld  # noqa: E402  (tools/ is not a package)

OUT_DIR = os.path.join(ROOT, "dist", "release")
MOD_DIR = os.path.join(ROOT, "mod", "Crash4AP")
EXAMPLE_YAML = os.path.join(ROOT, "examples", "Crash4_Player.yaml")
RELEASE_NOTES = os.path.join(ROOT, "docs", "release_notes.md")


def version() -> str:
    with open(os.path.join(ROOT, "worlds", "crash4", "archipelago.json"), encoding="utf-8") as f:
        return json.load(f)["world_version"]


def mod_files() -> list:
    """(name in the zip, path on disk) for the player's mod: Crash4AP/enabled.txt and Crash4AP/scripts/*.lua."""
    files = [("Crash4AP/enabled.txt", os.path.join(MOD_DIR, "enabled.txt"))]
    scripts = os.path.join(MOD_DIR, "scripts")
    for name in sorted(os.listdir(scripts)):
        if name.endswith(".lua"):
            files.append(("Crash4AP/scripts/" + name, os.path.join(scripts, name)))
    return files


def build_mod_zip(out: str, ver: str) -> None:
    with zipfile.ZipFile(out, "w") as z:
        for name, path in mod_files():
            with open(path, "rb") as f:
                build_apworld.add(z, name, f.read())
        with open(os.path.join(ROOT, "LICENSE"), "rb") as f:  # (MIT: the license goes with every copy)
            build_apworld.add(z, "Crash4AP/LICENSE.txt", f.read())
        # which release this is, for bug reports (the mod has no version of its own)
        build_apworld.add(z, "Crash4AP/VERSION.txt",
                          f"Crash4AP {ver} ({build_apworld.build_name()})\n".encode())


def check_release_notes(ver: str) -> str:
    with open(RELEASE_NOTES, encoding="utf-8") as f:
        text = f.read()
    first = text.lstrip().splitlines()[0] if text.strip() else ""
    if ver not in first:
        raise SystemExit(f"docs/release_notes.md starts with {first!r}, not version {ver}: update it first")
    return text


def package(out_dir: str = OUT_DIR) -> dict:
    """Build the release folder; returns {what: path}."""
    ver = version()
    notes = check_release_notes(ver)
    if os.path.isdir(out_dir):
        shutil.rmtree(out_dir)  # (a clean folder: no files from an older version left in it)
    os.makedirs(out_dir)
    paths = {
        "apworld": os.path.join(out_dir, "crash4.apworld"),
        "mod": os.path.join(out_dir, f"Crash4AP_mod_v{ver}.zip"),
        "yaml": os.path.join(out_dir, "Crash4_Player.yaml"),
        "notes": os.path.join(out_dir, "RELEASE_NOTES.md"),
    }
    build_apworld.main(paths["apworld"])
    build_mod_zip(paths["mod"], ver)
    shutil.copyfile(EXAMPLE_YAML, paths["yaml"])
    with open(paths["notes"], "w", encoding="utf-8", newline="\n") as f:
        f.write(notes)
    return paths


if __name__ == "__main__":
    for what, path in package().items():
        print(f"{what:8} {path}")
