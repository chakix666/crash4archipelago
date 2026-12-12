"""The release package (tools/package_release.py, Branch 4): what a player downloads, and nothing else."""
import json
import os
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import package_release  # noqa: E402
from checks import check, done  # noqa: E402  (records failures, lists them at the end)

ver = package_release.version()
with tempfile.TemporaryDirectory() as tmp:
    out = os.path.join(tmp, "release")
    paths = package_release.package(out)
    check(sorted(os.listdir(out)) == sorted(["crash4.apworld", f"Crash4AP_mod_v{ver}.zip", "Crash4_Player.yaml",
                                             "RELEASE_NOTES.md"]),
          f"the release folder holds the apworld, the mod zip (v{ver}), the example YAML and the notes, nothing else")

    with zipfile.ZipFile(paths["apworld"]) as z:
        manifest = json.loads(z.read("crash4/archipelago.json"))
        apworld_license = z.read("crash4/LICENSE").decode()
    check(manifest["world_version"] == ver and manifest["authors"] == ["Chaki"],
          "the apworld's manifest has the release version and the author")

    with zipfile.ZipFile(paths["mod"]) as z:
        names = z.namelist()
        version_txt = z.read("Crash4AP/VERSION.txt").decode()
        mod_license = z.read("Crash4AP/LICENSE.txt").decode()
    scripts = sorted(f for f in os.listdir(os.path.join(ROOT, "mod", "Crash4AP", "scripts")) if f.endswith(".lua"))
    check(sorted(n[len("Crash4AP/scripts/"):] for n in names if n.startswith("Crash4AP/scripts/")) == scripts
          and "Crash4AP/enabled.txt" in names, "the mod zip: every Lua script and enabled.txt, in a Crash4AP folder")
    check(not any(n.endswith(".py") or "__pycache__" in n or n.endswith(".pyc") for n in names),
          "...and no developer files (debug_panel.py, __pycache__)")
    check(version_txt.startswith(f"Crash4AP {ver} ("), "...with VERSION.txt naming the release")
    check(mod_license.startswith("MIT License") and apworld_license == mod_license and "Chaki" in mod_license,
          "the MIT license goes with the mod zip and the apworld")

    yaml_text = open(paths["yaml"], encoding="utf-8").read()
    notes = open(paths["notes"], encoding="utf-8").read()
    check("game: Crash Bandicoot 4" in yaml_text and "test seed" not in yaml_text,
          "the example YAML is for players (no test wording)")
    check(notes.splitlines()[0].endswith(ver) and f"Crash4AP_mod_v{ver}.zip" in notes,
          "the release notes start with the version and name the mod zip")

    # building twice gives the same files (fixed dates and order)
    first = {k: open(p, "rb").read() for k, p in paths.items()}
    again = package_release.package(out)
    check(all(open(again[k], "rb").read() == first[k] for k in first), "building twice gives the same bytes")

done()
