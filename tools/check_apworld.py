"""Check that a built crash4.apworld has a manifest Archipelago accepts (Branch 2, 2026-12-04).

    python tools/check_apworld.py <archipelago folder> dist/crash4.apworld

Reads the apworld the way Archipelago's loader does (worlds/Files.py APWorldContainer.read). That is what failed
with "Invalid or missing manifest file ... This apworld will stop working with Archipelago 0.7.0". Prints the game
and versions, exits 1 on a problem.
"""
import os
import sys

ap, apworld = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
sys.path.insert(0, ap)
os.chdir(ap)
from worlds.Files import APWorldContainer  # noqa: E402

c = APWorldContainer(apworld)
try:
    c.read()
except Exception as e:  # InvalidDataError and friends
    print("FAIL: the manifest is not accepted:", e)
    sys.exit(1)
print("ok  : manifest accepted:", c.game, "world", c.world_version, "minimum Archipelago", c.minimum_ap_version)
if c.game != "Crash Bandicoot 4" or not c.world_version or not c.minimum_ap_version:
    print("FAIL: game / world_version / minimum_ap_version missing")
    sys.exit(1)
