"""The release package (tools/package_release.py): what a player downloads, and nothing else."""
import hashlib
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
    check(sorted(os.listdir(out)) == sorted(["crash4.apworld", f"Crash4AP_game_files_v{ver}.zip", "Crash4_Player.yaml",
                                             "RELEASE_NOTES.md"]),
          f"the release folder: the apworld, the game files zip (v{ver}), the example YAML, the notes; nothing else")

    with zipfile.ZipFile(paths["apworld"]) as z:
        manifest = json.loads(z.read("crash4/archipelago.json"))
        apworld_license = z.read("crash4/LICENSE").decode()
    check(manifest["world_version"] == ver and manifest["authors"] == ["Chaki"],
          "the apworld's manifest has the release version and the author")

    with zipfile.ZipFile(paths["game"]) as z:
        names = z.namelist()
        version_txt = z.read("Mods/Crash4AP/VERSION.txt").decode()
        mod_license = z.read("Mods/Crash4AP/LICENSE.txt").decode()
        ue4ss_license = z.read("UE4SS-LICENSE.txt").decode()
        zipped = {n: z.read(n) for n in names}
    scripts = sorted(f for f in os.listdir(os.path.join(ROOT, "mod", "Crash4AP", "scripts")) if f.endswith(".lua"))
    check(sorted(n[len("Mods/Crash4AP/scripts/"):] for n in names if n.startswith("Mods/Crash4AP/scripts/")) == scripts
          and "Mods/Crash4AP/enabled.txt" in names,
          "the game files zip: every Lua script and enabled.txt, in Mods/Crash4AP")
    check(not any(n.endswith(".py") or "__pycache__" in n or n.endswith(".pyc") for n in names),
          "...and no developer files (debug_panel.py, __pycache__)")
    check("Mods/mods.txt" not in names, "...and no mods.txt (a player's own UE4SS mod list is left alone)")
    check(version_txt.startswith(f"Crash4AP {ver} ("), "...with VERSION.txt naming the release")
    check(mod_license.startswith("MIT License") and apworld_license == mod_license and "Chaki" in mod_license,
          "the MIT license goes with the mod and the apworld")
    check(ue4ss_license.startswith("MIT License") and "Narknon" in ue4ss_license, "UE4SS's own license goes with UE4SS")

    # UE4SS v3.0.1 and the Crash 4 settings, byte for byte as tested in the game (vendor/ue4ss/README.md)
    ue4ss = {
        "dwmapi.dll": "ce596412befa68c30b7f88f65beb77d9bdad55e9b96a276a5a9cf690c63f24bb",
        "UE4SS.dll": "8ac18fbffc1ef96b0662d4a2d537b3f224c26d65caaba7989a9404c566102b26",
        "UE4SS-settings.ini": "d0d754911dd19aee49dfbd83c6161aa3aba61c48f4d32f163d00464cba11549b",
        "VTableLayout.ini": "4d6b7d686a8e290c876913d4b42de2a8687f9f08afac7034256870d83c444d10",
        "UE4SS-LICENSE.txt": "ddc030e25d0ea87aca4ae84c0ed3f868d69273c00c0c12ea1e26f1c6130f5d2e",
    }
    for name, sha in ue4ss.items():
        check(name in zipped and hashlib.sha256(zipped[name]).hexdigest() == sha,
              f"{name} sits next to the game's exe, unchanged")
    settings = zipped.get("UE4SS-settings.ini", b"").decode()
    check("HookInitGameState = 0" in settings, "...the settings have HookInitGameState = 0 (the menu crash)")
    check("GuiConsoleEnabled = 0" in settings and "bUseUObjectArrayCache = true" in settings,
          "...the debug window off (4x slower restarts when hidden) and the object cache on (crashes without it)")
    check(sorted(n for n in names if not n.startswith("Mods/")) == sorted(ue4ss),
          "...and nothing else outside Mods/")

    yaml_text = open(paths["yaml"], encoding="utf-8").read()
    notes = open(paths["notes"], encoding="utf-8").read()
    check("game: Crash Bandicoot 4" in yaml_text and "test seed" not in yaml_text,
          "the example YAML is for players (no test wording)")
    check(notes.splitlines()[0].endswith(ver) and f"Crash4AP_game_files_v{ver}.zip" in notes,
          "the release notes start with the version and name the game files zip")

    # building twice gives the same files (fixed dates and order)
    first = {k: open(p, "rb").read() for k, p in paths.items()}
    again = package_release.package(out)
    check(all(open(again[k], "rb").read() == first[k] for k in first), "building twice gives the same bytes")

done()
