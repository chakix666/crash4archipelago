"""Run with: python -I tests/test_world.py   (no Archipelago needed, uses ap_stubs.py)"""
import importlib
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ap_stubs  # noqa: E402

ap_stubs.install()
data = importlib.import_module("worlds.crash4.data")
world_mod = importlib.import_module("worlds.crash4")
opt_mod = importlib.import_module("worlds.crash4.options")
loc_mod = importlib.import_module("worlds.crash4.locations")
item_mod = importlib.import_module("worlds.crash4.items")


def check(cond, msg):
    if not cond:
        print("FAIL:", msg)
        sys.exit(1)
    print("ok  :", msg)


# ------------------------------------------------------------- pure data
check(len(data.LEVELS) == 43, "43 levels")
check([l.index for l in data.LEVELS if l.is_boss] == [7, 16, 26, 35, 43], "boss indices 7,16,26,35,43")
check(len(data.TAPE_LEVELS) == 21, "21 tapes")
check(all(n in data.LEVEL_BY_NAME for n in data.TAPE_LEVELS.values()), "every tape level exists")
check(not any(data.LEVEL_BY_NAME[n].is_boss for n in data.TAPE_LEVELS.values()), "no tape in a boss level")
check(len(data.DIMENSIONS) == 10, "10 dimensions")
check(len(data.LEVEL_BY_NAME) == 43, "level names unique")

# ---------------------------------------------------------------- ids
loc_ids = list(loc_mod.LOCATION_NAME_TO_ID.values())
check(len(loc_ids) == len(set(loc_ids)), "location ids unique")
item_ids = list(item_mod.ITEM_NAME_TO_ID.values())
check(len(item_ids) == len(set(item_ids)), "item ids unique")
check(not set(loc_ids) & set(item_ids), "item and location ids don't overlap")
check(len(loc_mod.ALL_LOCATIONS) == 43 + 38 * 6 + 38 * 7 + 21 + 28 * 5, "total location count 698 (all tiers + N. Sane exist)")


# -------------------------------------------------------------- generation
def build(**overrides):
    mw = ap_stubs.MultiWorld()
    w = world_mod.Crash4World(mw, 1)
    for k, v in overrides.items():
        getattr(w.options, k).value = v
    w.create_regions()
    w.set_rules()
    w.create_items()
    return mw, w


for label, ov in {
    "defaults": {},
    "everything": {"include_nverted": 1},
    "clears only": {"include_gems": 0, "include_tapes": 0},
    "no passes, no masks": {"shuffle_dimensions": 0, "shuffle_masks": 0},
    "100% traps": {"trap_percentage": 100},
}.items():
    mw, w = build(**ov)
    real_locs = [l for l in mw.get_locations(1) if l.address is not None]
    check(len(mw.itempool) == len(real_locs), f"[{label}] items ({len(mw.itempool)}) == locations ({len(real_locs)})")
    check(len({l.name for l in real_locs}) == len(real_locs), f"[{label}] location names unique")

    full = ap_stubs.CollectionState(mw, mw.itempool)
    check(len(full.reachable_locations(1)) == len(mw.get_locations(1)), f"[{label}] everything reachable with all items")
    check(full.has_victory(1), f"[{label}] victory reachable with all items")

# --------------------------------------------------- gating behaviour
mw, w = build(include_nverted=1)
empty = ap_stubs.CollectionState(mw, [])
reach = {l.parent_region.name for l in empty.reachable_locations(1)}
check(reach == {"Rude Awakening", "N. Sanity Peak"}, "with no items only N. Sanity Island is reachable")
check(not empty.has_victory(1), "no victory with no items")

haz = [i for i in mw.itempool if i.name == "The Hazardous Wastes Pass"]
check(len(haz) == 1, "one Hazardous Wastes pass in the pool")
s = ap_stubs.CollectionState(mw, haz)
names = {l.name for l in s.reachable_locations(1)}
check("Stage Dive - Clear" in names, "pass opens the dimension through to its boss")
check("Rude Awakening (N. Verted) - Clear" not in names, "N. Verted still closed with only the Hazardous Wastes pass")
tf = [i for i in mw.itempool if i.name == "Tranquility Falls Pass"]
s2 = ap_stubs.CollectionState(mw, tf)
check("Rude Awakening (N. Verted) - Clear" in {l.name for l in s2.reachable_locations(1)},
      "N. Verted opens once Trouble Brewing (N. Brio) is reachable")
s0 = ap_stubs.CollectionState(mw, [])
check("Rude Awakening (N. Verted) - Clear" not in {l.name for l in s0.reachable_locations(1)},
      "N. Verted locked before Trouble Brewing is reachable")

# mask logic: temporarily require a mask on one level, check it gates progress
data.LEVEL_MASK_REQUIREMENTS["A Real Grind"] = ["Lani-Loli"]
mw, w = build()
haz = [i for i in mw.itempool if i.name == "The Hazardous Wastes Pass"]
s = ap_stubs.CollectionState(mw, haz)
names = {l.name for l in s.reachable_locations(1)}
check("A Real Grind - Clear" not in names, "mask-gated level's own checks need the mask")
check("Crash Compactor - Clear" not in names, "the next level is blocked behind the mask level")
mask = [i for i in mw.itempool if i.name == "Lani-Loli Mask"]
check(mask and mask[0].advancement, "a required mask becomes progression")
s = ap_stubs.CollectionState(mw, haz + mask)
check("Crash Compactor - Clear" in {l.name for l in s.reachable_locations(1)}, "mask unblocks the chain")
del data.LEVEL_MASK_REQUIREMENTS["A Real Grind"]

print("\nall good")

# --------------------------------------------------- relic option
for val, per_level in {0: 0, 1: 1, 2: 2, 3: 3, 4: 4}.items():
    mw, w = build(relic_checks=val)
    n = sum(1 for l in mw.get_locations(1) if l.address is not None and l.name.endswith(" Relic"))
    check(n == 28 * per_level, f"relic_checks={val}: {n} relic locations")
for val, n_exp in {0: 0, 1: 28}.items():
    mw, w = build(include_nsane=val)
    n = sum(1 for l in mw.get_locations(1) if l.name.endswith("N. Sane Relic"))
    check(n == n_exp, f"include_nsane={val}: {n} N. Sane relic locations")
mw, w = build()
check(sum(1 for l in mw.get_locations(1) if l.name.endswith(" Gold Relic")) == 28, "default includes Sapphire and Gold")
check(not any(l.name.endswith(" Platinum Relic") for l in mw.get_locations(1)), "default has no Platinum")

# --------------------------------------------------- Wumpa gem option
mw, w = build()
n_on = sum(1 for l in mw.get_locations(1) if "% Fruit" in l.name)
mw, w = build(include_wumpa_gems=0)
n_off = sum(1 for l in mw.get_locations(1) if "% Fruit" in l.name)
check(n_on == 38 * 3 and n_off == 0, f"Wumpa gems: {n_on} with the option on, {n_off} off")
check(any(l.name.endswith(" - Hidden Gem") for l in mw.get_locations(1)), "other gems stay when Wumpa gems are off")
mw, w = build(include_wumpa_gems=0, include_nverted=1)
check(not any("% Fruit" in l.name for l in mw.get_locations(1)), "N. Verted Wumpa gems also follow the option")

# --------------------------------------------------- character items
mw, w = build()
names = [i.name for i in mw.itempool]
check(all(c in names for c in data.CHARACTERS), "Tawna, Dingodile and Cortex are in the pool")
mw, w = build(shuffle_characters=0)
check(not any(i.name in data.CHARACTERS for i in mw.itempool), "no character items when the option is off")
data.LEVEL_CHARACTER_REQUIREMENTS["Hit the Road"] = "Tawna"
mw, w = build()
haz = [i for i in mw.itempool if i.name == "The Hazardous Wastes Pass"]
s = ap_stubs.CollectionState(mw, haz)
check("Hit the Road - Clear" not in {l.name for l in s.reachable_locations(1)}, "character-gated level needs the character")
tawna = [i for i in mw.itempool if i.name == "Tawna"]
check(tawna and tawna[0].advancement, "a required character becomes progression")
s = ap_stubs.CollectionState(mw, haz + tawna)
check("Hit the Road - Clear" in {l.name for l in s.reachable_locations(1)}, "character unblocks the level")
del data.LEVEL_CHARACTER_REQUIREMENTS["Hit the Road"]
print("\nall good (2)")
