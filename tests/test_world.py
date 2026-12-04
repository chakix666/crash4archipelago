"""Run with: python -I tests/test_world.py   (no Archipelago needed, uses ap_stubs.py)"""
import importlib
import importlib.util
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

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
check(len(loc_mod.ALL_LOCATIONS) == 43 + 38 * 6 + 38 * 7 + 21 + 38 * 5, "total location count 748 (all tiers + N. Sane exist, on all 38 normal levels)")
check(set(data.RELIC_GOAL_TIMES) == {l.name for l in data.LEVELS if data.has_relic(l)}, "relic goal times for every level with relics")
# the debug panel reads its dimension / mask / character names from generated_data.lua (code review L6)
_spec = importlib.util.spec_from_file_location("debug_panel", os.path.join(ROOT, "mod", "Crash4AP", "debug_panel.py"))
debug_panel = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(debug_panel)
check(debug_panel.DIM_NAMES == data.DIMENSIONS and debug_panel.MASKS == data.MASKS
      and debug_panel.CHARACTERS == data.CHARACTERS, "the debug panel's names come from data.py (via generated_data.lua)")


# -------------------------------------------------------------- generation
import random  # noqa: E402

from harness import assumed_fill, build  # noqa: E402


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
check(len([n for n in names if n in item_mod.ITEM_GROUPS["Relics"]]) == 38 * 2, "relic items = Sapphire + Gold on 38 levels")
mw, w = build(include_wumpa_gems=0)
check(not any("Fruit Gem" in i.name for i in mw.itempool), "no Wumpa gem items when Wumpa gems are off")

# --------------------------------------------------- relic option
for val, per_level in {0: 0, 1: 1, 2: 2, 3: 3, 4: 4}.items():
    mw, w = build(relic_checks=val)
    n = sum(1 for l in mw.get_locations(1) if l.address is not None and l.name.endswith(" Relic") and "N. Sane" not in l.name)
    check(n == 38 * per_level, f"relic_checks={val}: {n} relic locations")
for val, n_exp in {0: 0, 1: 38}.items():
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
check(slot.get("nverted_item") is True and slot.get("triple_spin_item") is True,
      "slot data tells the mod that N. Verted Pass and Triple Spin are items (Branch 1)")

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

# --------------------------------------------------- lock scaling
from collections import Counter  # noqa: E402


def lock_walk(w):
    """(position, kind, amount, what the levels before it hold) for every lock, in the likely play order."""
    have = Counter()
    for node in data.START_NODES:
        have.update(w._level_lock_supply(world_mod.KEY_TO_LEVEL[w.node_to_level[node]]))
    out = []
    for pos, node in enumerate(w._walk_order()):
        key = w.node_to_level[node]
        out += [(pos, k, n, have[k]) for k, n in w.locks.get(key, {}).items()]
        have.update(w._level_lock_supply(world_mod.KEY_TO_LEVEL[key]))
    return out


for strict in (1, 2, 3):
    rows = [r for s in range(15) for r in lock_walk(build(seed=s, lock_strictness=strict)[1])]
    check(all(n <= have for _, _, n, have in rows),
          f"progressive locks (strictness {strict}) never ask for more than the levels before them hold")
    early = [n for pos, _, n, _ in rows if pos < 10]
    late = [n for pos, _, n, _ in rows if pos >= 26]
    check(sum(early) / len(early) < sum(late) / len(late) / 2,
          f"progressive locks (strictness {strict}) grow: early avg {sum(early) / len(early):.1f}, "
          f"late avg {sum(late) / len(late):.1f}")
check(all(not set(w.early_open_levels) & set(w.locks) for w in (build(seed=s)[1] for s in range(10))),
      "the levels the early plan relies on stay unlocked")
kinds = Counter(k for s in range(15) for lk in build(seed=s, lock_weight_tapes=0)[1].locks.values() for k in lk)
check(kinds["tapes"] == 0 and kinds["gems"] > kinds["relics"] > 0, f"lock weight 0 turns a kind off ({dict(kinds)})")
kinds = Counter(k for s in range(15) for lk in build(seed=s, lock_scaling=0, lock_weight_relics=0)[1].locks.values()
                for k in lk)
check(kinds["relics"] == 0 and kinds["gems"] > 0, f"classic locks follow the weights too ({dict(kinds)})")
check(all(assumed_fill(build(seed=s, lock_scaling=0)[0], s) for s in range(5)), "classic locks still generate")

# -------------------------------------------------- N. Sane relic locks (owner 2026-11-29, code review round 7)
kinds = Counter(k for s in range(10) for lk in build(seed=s, include_nsane=1, lock_weight_gems=0, lock_weight_relics=0,
                                                       lock_weight_tapes=0, lock_weight_nsane=10)[1].locks.values()
                for k in lk)
check(kinds["nsane"] > 0 and set(kinds) == {"nsane"}, f"N. Sane relics can be a lock kind ({dict(kinds)})")
check(all(assumed_fill(build(seed=s, include_nsane=1, lock_weight_nsane=10)[0], s) for s in range(5)),
      "seeds with N. Sane relic locks can be beaten")
kinds = Counter(k for s in range(10) for lk in build(seed=s, include_nsane=0, lock_weight_nsane=10)[1].locks.values()
                for k in lk)
check(kinds["nsane"] == 0, "N. Sane Relic Checks off: no N. Sane relic locks (there are none to count)")

# -------------------------------------------------- progression only when counted (code review M6)
def collectible_classes(w, mw, group):
    return {bool(i.advancement) for i in mw.itempool if i.name in item_mod.COLLECTIBLES
            and item_mod.COLLECTIBLES[i.name].group == group}
mw, w = build(lock_strictness=0, final_boss_requirement=0, include_nsane=1)
check(not any(i.advancement for i in mw.itempool if i.name in item_mod.COLLECTIBLES),
      "no locks and a passes-only final boss: no gem / relic / tape / N. Sane item is progression")
mw, w = build(include_nsane=1, lock_weight_nsane=0)
check(collectible_classes(w, mw, "nsane") == {False}, "N. Sane relics nothing counts: filler")
mw, w = build(seed=3, lock_strictness=3)
used = {k for lk in w.locks.values() for k in lk}
check(all(collectible_classes(w, mw, g) == ({True} if k in used else {False})
          for g, k in world_mod.GROUP_TO_KIND.items() if collectible_classes(w, mw, g)),
      f"each kind is progression exactly when a lock counts it (counted: {sorted(used)})")
mw, w = build(lock_strictness=0, final_boss_requirement=1)
check(collectible_classes(w, mw, "gem") == {True} and collectible_classes(w, mw, "relic") == {True}
      and collectible_classes(w, mw, "tape") == {False}, "a gems-and-relics final boss: gems and relics progression, tapes not")
check(assumed_fill(mw, 1), "...and that seed can still be beaten")

# -------------------------------------------------- running counts (code review M5)
class _State:
    def __init__(self):
        self.prog_items = {1: Counter()}
mw, w = build(lock_strictness=3)
st = _State()
gem_items = [i for i in mw.itempool if i.name in item_mod.COLLECTIBLES and item_mod.COLLECTIBLES[i.name].group == "gem"]
for i in gem_items[:3]:
    w.collect(st, i)
check(st.prog_items[1][world_mod.COUNTER["gems"]] == 3, "collect keeps a running count of gems")
w.remove(st, gem_items[0])
check(st.prog_items[1][world_mod.COUNTER["gems"]] == 2, "remove takes one off again")
w.remove(st, gem_items[1]); w.remove(st, gem_items[2])
check(world_mod.COUNTER["gems"] not in st.prog_items[1], "...and the count goes away at 0 (like Archipelago's own)")
filler = next(i for i in mw.itempool if not i.advancement)
w.collect(st, filler)
check(not st.prog_items[1], "a filler item changes no count")

# --------------------------------------------------- N. Verted opens with the item N. Verted Pass (owner 2026-11-30)
mw, w = build(seed=3, include_nverted=1, lock_strictness=0)
names = [i.name for i in mw.itempool]
check(names.count(item_mod.NVERTED_PASS) == 1, "N. Verted checks on: one N. Verted Pass in the item pool")
probe = next(lv for lv in data.LEVELS if not lv.is_boss
             and data.dimension_number(w.level_to_node[data.GAME_KEYS[lv.name]]) == 1)
without = [i for i in mw.itempool if i.advancement and i.name != item_mod.NVERTED_PASS]
reach = {l.name for l in ap_stubs.CollectionState(mw, without).reachable_locations(1)}
check(f"{probe.name} - Clear" in reach and f"{probe.name} (N. Verted) - Clear" not in reach,
      f"without N. Verted Pass: {probe.name} is in logic, its N. Verted clear is not")
reach = {l.name for l in ap_stubs.CollectionState(mw, without + [i for i in mw.itempool
                                                                  if i.name == item_mod.NVERTED_PASS]).reachable_locations(1)}
check(f"{probe.name} (N. Verted) - Clear" in reach, "with it, the N. Verted checks are in logic")
check(not any(l.name == "N. Verted Unlocked" for l in mw.get_locations(1)), "the old 'N. Verted Unlocked' event is gone")
check(all(assumed_fill(build(seed=s, include_nverted=1)[0], s) for s in range(5)), "seeds with N. Verted Pass can be beaten")
mw, w = build(seed=3, include_nverted=0)
check(item_mod.NVERTED_PASS not in [i.name for i in mw.itempool], "N. Verted checks off: no N. Verted Pass")

# --------------------------------------------------- Triple Spin, extras and traps (Branch 1, owner 2026-11-30)
check([i.name for i in mw.itempool].count(item_mod.TRIPLE_SPIN) == 1, "one Triple Spin in every seed")
mw, w = build(seed=4, relic_checks=4)
ts = [i for i in mw.itempool if i.name == item_mod.TRIPLE_SPIN]
check(len(ts) == 1 and not ts[0].advancement, "the Triple Spin is a useful item, no logic rule yet (Branch 2)")
check(item_mod.ITEM_GROUPS["Unlocks"] == {item_mod.TRIPLE_SPIN, item_mod.NVERTED_PASS}, "item group 'Unlocks' (for !hint)")
# the unlock items are key items: never in the starting levels unless the early plan put them there
for relics in (4, 2):
    mw, w = build(seed=6, include_nverted=1, relic_checks=relics)
    start_names = {next(lv.name for lv in data.LEVELS if data.GAME_KEYS[lv.name] == w.node_to_level[n])
                   for n in data.START_NODES}
    start_locs = [l for l in mw.get_locations(1) if l.address is not None and any(l.name.startswith(n + " ") for n in start_names)]
    nv = next(i for i in mw.itempool if i.name == item_mod.NVERTED_PASS)
    early = set(getattr(w, "early_plan", []))
    check(start_locs and (item_mod.NVERTED_PASS in early or not any(l.item_rule(nv) for l in start_locs)),
          f"relic_checks {relics}: the N. Verted Pass is kept off the starting levels")
# Branch 2 step 3: the early plan does not count N. Verted checks as playable before the N. Verted Pass
# (before the fix, hard locks + N. Verted checks over 20 seeds: 40 dimensions opened early; after: 51, the same as
#  with N. Verted checks off, as they cannot be played before the pass)
same = all(len(build(seed=sd, include_nverted=0, lock_strictness=3)[1].early_dims)
           == len(build(seed=sd, include_nverted=1, lock_strictness=3)[1].early_dims) for sd in range(12))
check(same, "hard locks: N. Verted checks no longer change the early plan (they need the N. Verted Pass first)")
check(all(assumed_fill(build(seed=s, include_nverted=1, lock_strictness=3)[0], s) for s in range(4)),
      "N. Verted checks + hard locks: seeds can still be beaten")
# final boss: 'gems and relics' with nothing to count falls back to the passes (code review 2026-11-30)
mw, w = build(seed=3, include_gems=0, relic_checks=0, final_boss_requirement=1)
check(w.final_needs_passes and item_mod.FINAL_BOSS_PASS in [i.name for i in mw.itempool],
      "final boss 'gems and relics' with no gems or relics in the seed: needs the passes instead")
from collections import Counter as _C  # noqa: E402
mw, w = build(seed=5, trap_percentage=50)
fill = _C(i.name for i in mw.itempool if i.name in item_mod.FILLER_ITEMS or i.name in item_mod.TRAP_ITEMS)
check("Nitro Trap" not in fill, f"the dropped Nitro Trap is never in a seed ({dict(fill)})")
drawn = _C(w.get_filler_item_name() for _ in range(2000))
check(set(drawn) == set(item_mod.FILLER_ITEMS) | set(item_mod.ACTIVE_TRAPS) and drawn["Wumpa Bundle"] > drawn["Invincibility"],
      f"2000 draws: every extra and active trap appears, following the default weights ({dict(drawn)})")
mw, w = build(seed=5, trap_percentage=100, trap_weights={"Grow Trap": 1})
fill = _C(i.name for i in mw.itempool if i.name in item_mod.TRAP_ITEMS)
check(set(fill) == {"Grow Trap"}, "trap weights decide which trap (only Grow here)")
mw, w = build(seed=5, trap_percentage=0, extra_weights={})
fill = _C(i.name for i in mw.itempool if i.name in item_mod.FILLER_ITEMS or i.name in item_mod.TRAP_ITEMS)
check(set(fill) == {"Wumpa Bundle"}, "every extra weight 0: plain Wumpa Bundles (the seed still generates)")
check("Nitro Trap" in item_mod.ITEM_NAME_TO_ID and item_mod.ITEM_NAME_TO_ID["Nitro Trap"] == data.ITEM_ID_TRAP + 1,
      "the Nitro Trap keeps its id (old seeds still read)")


# --------------------------------------------------- generated_data.lua is up to date with data.py
import subprocess  # noqa: E402
import tempfile  # noqa: E402

with tempfile.TemporaryDirectory() as tmp:
    out = os.path.join(tmp, "generated_data.lua")
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gen_lua_data.py")], check=True,
                   env={**os.environ, "C4_LUA_OUT": out}, stdout=subprocess.DEVNULL)
    committed = open(os.path.join(ROOT, "mod", "Crash4AP", "scripts", "generated_data.lua"), encoding="utf-8").read()
    check(open(out, encoding="utf-8").read() == committed,
          "mod/.../generated_data.lua matches data.py (if not: run python tools/gen_lua_data.py)")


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
