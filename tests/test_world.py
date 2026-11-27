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
def build(seed=1234, **overrides):
    mw = ap_stubs.MultiWorld()
    w = world_mod.Crash4World(mw, 1)
    w.random = random.Random(seed)
    for k, v in overrides.items():
        getattr(w.options, k).value = v
    w.generate_early()
    w.create_regions()
    w.set_rules()
    w.create_items()
    return mw, w


def assumed_fill(mw, seed):
    """A small version of Archipelago's placement: put every progression item where it can be reached
    assuming you hold all the items not placed yet. If this works, the seed is beatable."""
    rnd = random.Random(seed)
    prog = [i for i in mw.itempool if i.advancement]
    rest = [i for i in mw.itempool if not i.advancement]
    rnd.shuffle(prog)
    precol = mw.precollected_items.get(1, [])
    empty = [l for l in mw.get_locations(1) if l.address is not None]
    # Archipelago's "early items": placed first, in places reachable from the start
    for name, n in mw.early_items.get(1, {}).items():
        for _ in range(n):
            item = next(i for i in prog if i.name == name)
            prog.remove(item)
            sphere1 = set(map(id, ap_stubs.CollectionState(mw, precol).reachable_locations(1)))
            spot = rnd.choice([l for l in empty if id(l) in sphere1 and l.item_rule(item)])
            spot.item = item
            empty.remove(spot)
    def sw_owned(st):
        return [it for (name, player), n in st.owned.items() for it in [ap_stubs.Item(name, None, None, player)] * n]

    def sweep(base):
        # like Archipelago: also pick up items already placed in reachable places
        owned, got = list(base), set()
        while True:
            st = ap_stubs.CollectionState(mw, owned)
            new = [l for l in st.reachable_locations(1) if l.item is not None and l.address is not None and id(l) not in got]
            if not new:
                return st
            for l in new:
                got.add(id(l)); owned.append(l.item)

    placements = []   # locations filled in this loop, in order (for swaps)
    swapped = {}      # item name -> times swapped back into the pool (Archipelago limits this too)
    while prog:
        item = prog.pop()
        state = sweep(prog + precol)
        reach = set(map(id, state.reachable_locations(1)))
        spots = [l for l in empty if id(l) in reach and l.item_rule(item)]
        if not spots:
            # Archipelago's swap (Fill.fill_restrictive): take back an already placed item whose spot this item could
            # use, put this item there, and place the taken-back item again later. First "safe" (the taken-back item is
            # not assumed owned), then "unsafe" (it is).
            spot = None
            for unsafe in (False, True):
                for i, loc in enumerate(placements):
                    old = loc.item
                    if swapped.get(old.name, 0) > 1 or not loc.item_rule(item):
                        continue
                    loc.item = None
                    sw = sweep(([old] if unsafe else []) + prog + precol)
                    if loc in sw.reachable_locations(1):
                        before = len(sw.reachable_locations(1))
                        after = len(ap_stubs.CollectionState(mw, list(sw_owned(sw)) + [item]).reachable_locations(1))
                        if after >= before:
                            spot = placements.pop(i)
                            swapped[old.name] = swapped.get(old.name, 0) + 1
                            prog.append(old)
                            break
                    loc.item = old
                if spot is not None:
                    break
            if spot is None:
                return False
            spot.item = item
            placements.append(spot)
            continue
        spot = rnd.choice(spots)
        spot.item = item
        empty.remove(spot)
        placements.append(spot)
    for l in empty:
        item = next(i for i in reversed(rest) if l.item_rule(i))
        rest.remove(item)
        l.item = item
    # play it: collect items at reachable locations until nothing new
    owned = list(precol)
    got = set()
    while True:
        state = ap_stubs.CollectionState(mw, owned)
        new = [l for l in state.reachable_locations(1) if l.address is not None and id(l) not in got]
        if not new:
            break
        for l in new:
            got.add(id(l)); owned.append(l.item)
    return ap_stubs.CollectionState(mw, owned).has_victory(1)


import random  # noqa: E402

for label, ov in {
    "defaults": {},
    "everything": {"include_nverted": 1, "include_nsane": 1, "relic_checks": 4},
    "clears only": {"include_gems": 0, "include_tapes": 0, "relic_checks": 0},
    "no passes, no masks": {"shuffle_dimensions": 0, "shuffle_masks": 0},
    "100% traps": {"trap_percentage": 100},
    "hard locks": {"lock_strictness": 3},
    "final boss: gems and relics": {"final_boss_requirement": 1},
    "final boss: both": {"final_boss_requirement": 2, "lock_strictness": 3},
}.items():
    mw, w = build(**ov)
    real_locs = [l for l in mw.get_locations(1) if l.address is not None]
    check(len(mw.itempool) == len(real_locs), f"[{label}] items ({len(mw.itempool)}) == locations ({len(real_locs)})")
    check(len({l.name for l in real_locs}) == len(real_locs), f"[{label}] location names unique")
    full = ap_stubs.CollectionState(mw, mw.itempool)
    check(len(full.reachable_locations(1)) == len(mw.get_locations(1)), f"[{label}] everything reachable with all items")
    check(full.has_victory(1), f"[{label}] victory reachable with all items")
    ok = all(assumed_fill(build(seed=s, **ov)[0], s) for s in range(2))
    check(ok, f"[{label}] 2 random seeds can be filled and beaten")

# --------------------------------------------------- shuffle
mw, w = build()
nb = [data.GAME_KEYS[l.name] for l in data.LEVELS if not l.is_boss]
check(sorted(w.node_to_level[k] for k in nb) == sorted(nb), "shuffle: every non-boss level on exactly one non-boss node")
check(all(w.node_to_level[data.GAME_KEYS[l.name]] == data.GAME_KEYS[l.name] for l in data.LEVELS if l.is_boss),
      "shuffle: bosses stay on their own nodes")
moved = sum(1 for k in nb if w.node_to_level[k] != k)
check(moved > 30, f"shuffle: most levels moved ({moved} of 38)")
b_on_start = sum(1 for s in range(200) if any(build(seed=s)[1].node_to_level[n].endswith("B") for n in data.START_NODES))
check(b_on_start < 40, f"shuffle: B levels on a starting node are rare ({b_on_start} of 200 seeds)")

# --------------------------------------------------- gating behaviour
mw, w = build()
empty = ap_stubs.CollectionState(mw, [])
reach = {l.parent_region.name for l in empty.reachable_locations(1)}
start_levels = {w_lv for w_lv in (world_mod.KEY_TO_LEVEL[w.node_to_level[n]].name for n in data.START_NODES)}
check(reach == start_levels, f"with no items only the two levels on N. Sanity Island are playable ({sorted(reach)})")
check(not any(w.node_to_level[n] in w.locks for n in data.START_NODES), "starting nodes have no lock")
check(not empty.has_victory(1), "no victory with no items")
fb = [i for i in mw.itempool if i.name == "Final Boss Pass"]
check(len(fb) == 1, "Final Boss Pass in the pool (default requirement)")
allp = [i for i in mw.itempool if i.name.endswith(" Pass")]
s_ = ap_stubs.CollectionState(mw, [i for i in mw.itempool if i.name != "Final Boss Pass"])
check(not s_.has_victory(1), "everything except the Final Boss Pass: no victory")
mw, w = build(final_boss_requirement=1)
check(not any(i.name == "Final Boss Pass" for i in mw.itempool), "no Final Boss Pass when the requirement is gems/relics")
gems = [i for i in mw.itempool if i.name in item_mod.ITEM_GROUPS["Gems"]]
few = ap_stubs.CollectionState(mw, [i for i in mw.itempool if i.name not in item_mod.ITEM_GROUPS["Gems"]] + gems[:w.final_gems - 1])
check(not few.has_victory(1), f"final boss needs {w.final_gems} gems: one short is not enough")

# --------------------------------------------------- collectible items
mw, w = build()
names = [i.name for i in mw.itempool]
check("Hidden Gem (Rude Awakening)" in names, "gem items are per level ('Hidden Gem (Rude Awakening)')")
gem_locs = [l for l in mw.get_locations(1) if l.address and any(l.name.endswith(" - " + o) for o in data.GEM_OBJECTIVES)]
check(len([n for n in names if n in item_mod.ITEM_GROUPS["Gems"]]) == len(gem_locs), "one gem item per gem location")
check(len([n for n in names if n in item_mod.ITEM_GROUPS["Flashback Tapes"]]) == 21, "21 tape items")
check(len([n for n in names if n in item_mod.ITEM_GROUPS["Relics"]]) == 28 * 2, "relic items = Sapphire + Gold on 28 levels")
mw, w = build(include_wumpa_gems=0)
check(not any("Fruit Gem" in i.name for i in mw.itempool), "no Wumpa gem items when Wumpa gems are off")

# --------------------------------------------------- relic option
for val, per_level in {0: 0, 1: 1, 2: 2, 3: 3, 4: 4}.items():
    mw, w = build(relic_checks=val)
    n = sum(1 for l in mw.get_locations(1) if l.address is not None and l.name.endswith(" Relic") and "N. Sane" not in l.name)
    check(n == 28 * per_level, f"relic_checks={val}: {n} relic locations")
for val, n_exp in {0: 0, 1: 28}.items():
    mw, w = build(include_nsane=val)
    n = sum(1 for l in mw.get_locations(1) if l.name.endswith("N. Sane Relic"))
    check(n == n_exp, f"include_nsane={val}: {n} N. Sane relic locations")

# --------------------------------------------------- character items
mw, w = build()
owned = [i.name for i in mw.itempool] + [i.name for i in mw.precollected_items.get(1, [])]
check(all(c in owned for c in data.CHARACTERS), "Tawna, Dingodile and Cortex are in the pool (or given at start)")
tawna = [i for i in mw.itempool if i.name == "Tawna"] + mw.precollected_items.get(1, [])
check(tawna and tawna[0].advancement, "a required character becomes progression")
pre = [i.name for i in mw.precollected_items.get(1, [])]
if "Tawna" not in pre:
    s_ = ap_stubs.CollectionState(mw, [i for i in mw.itempool if i.name != "Tawna"])
    reach = {l.name for l in s_.reachable_locations(1)}
    check("Truck Stopped - Clear" not in reach, "character-gated level needs the character")
    check("Rush Hour - Clear" not in reach, "Rush Hour needs Tawna as well as Dingodile")

# --------------------------------------------------- mask / character data
for name in list(data.LEVEL_MASK_REQUIREMENTS) + list(data.LEVEL_CHARACTER_REQUIREMENTS):
    check(name in data.LEVEL_BY_NAME, f"requirement table names a real level: {name}")
for name, ms in data.LEVEL_MASK_REQUIREMENTS.items():
    check(all(m in data.MASKS for m in ms), f"{name}: mask names are valid")
slot = w.fill_slot_data()
check(slot["requirements"]["6-1B"] == {"masks": ["Kupuna-Wa"], "characters": ["Cortex"]},
      "slot data carries the masks and character of Ship Happens")
check("1-1" not in slot["requirements"], "Rude Awakening needs nothing")

# --------------------------------------------------- difficulty curve
def avg_diff(nodes, w):
    names = [KEY_TO_LEVEL[w.node_to_level[n]].name for n in nodes]
    return sum(data.level_difficulty(n) for n in names) / len(names)
from worlds.crash4 import KEY_TO_LEVEL
early_nodes = ["1-1", "1-2", "2-1", "2-2", "2-3", "3-1", "3-2", "3-3"]
avg_by_curve = {}
for curve in (0, 3, 1, 2):  # off, balanced, gentle, strict
    tot = 0.0
    for seed in range(8):
        mw, w = build(difficulty_curve=curve, seed=seed)
        tot += avg_diff(early_nodes, w)
    print(f"  difficulty_curve={curve}: average difficulty of the first 8 nodes = {tot / 8:.2f}")
    avg_by_curve[curve] = tot / 8
check(avg_by_curve[0] > avg_by_curve[3] > avg_by_curve[1] > avg_by_curve[2],
      "off > balanced > gentle > strict: each curve puts easier levels on the early nodes")

# --------------------------------------------------- Universal Tracker: rebuild from slot data
for ov in ({}, {"include_gems": 0, "relic_checks": 4, "include_nverted": 1, "lock_strictness": 3,
            "difficulty_curve": 0, "final_boss_requirement": 2}):
    mw, w = build(seed=77, **ov)
    slot = w.fill_slot_data()
    check(world_mod.Crash4World.interpret_slot_data(slot) is slot, "UT: interpret_slot_data returns the slot data")
    mw2 = ap_stubs.MultiWorld()
    mw2.re_gen_passthrough = {"Crash Bandicoot 4": slot}
    w2 = world_mod.Crash4World(mw2, 1)
    w2.random = random.Random(999)          # a different random seed must not matter
    w2.generate_early(); w2.create_regions(); w2.set_rules(); w2.create_items()
    check(w2.node_to_level == w.node_to_level, f"UT {ov}: same level shuffle")
    check(w2.locks == w.locks, f"UT {ov}: same locks")
    check(w2.fill_slot_data() == slot, f"UT {ov}: rebuilt world gives identical slot data")
    check(sorted(l.name for l in mw2.get_locations(1)) == sorted(l.name for l in mw.get_locations(1)),
          f"UT {ov}: same locations")
    # same logic: with the same items, the same checks are reachable
    items = [i for i in mw.itempool if i.advancement][: len([i for i in mw.itempool if i.advancement]) // 2]
    r1 = {l.name for l in ap_stubs.CollectionState(mw, items).reachable_locations(1)}
    items2 = [w2.create_item(i.name) for i in items] + list(mw.precollected_items.get(1, []))
    r2 = {l.name for l in ap_stubs.CollectionState(mw2, items2).reachable_locations(1)}
    check(r1 == r2, f"UT {ov}: same checks in logic with the same items ({len(r1)} vs {len(r2)})")

print("\nall good")
