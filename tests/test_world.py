"""Run with: python -I tests/test_world.py   (no Archipelago needed, uses ap_stubs.py)

Tests the Branch 2 design (docs/branches/archipelago-updates.md): progressive dimension passes in a random order,
locks by dimension in waves, Progressive Final Boss Keys, early N. Brio's Potion / Triple Spin."""

import importlib
import importlib.util
import io
import os
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ap_stubs  # noqa: E402

ap_stubs.install()
data = importlib.import_module("worlds.crash4.data")
world_mod = importlib.import_module("worlds.crash4")
opt_mod = importlib.import_module("worlds.crash4.options")
loc_mod = importlib.import_module("worlds.crash4.locations")
item_mod = importlib.import_module("worlds.crash4.items")
KEY_TO_LEVEL = world_mod.KEY_TO_LEVEL


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)


# ------------------------------------------------------------- pure data
check(len(data.LEVELS) == 43, "43 levels")
check([l.index for l in data.LEVELS if l.is_boss] == [7, 16, 26, 35, 43], "boss indices 7,16,26,35,43")
check(len(data.TAPE_LEVELS) == 21, "21 tapes")
check(all(n in data.LEVEL_BY_NAME for n in data.TAPE_LEVELS.values()), "every tape level exists")
check(not any(data.LEVEL_BY_NAME[n].is_boss for n in data.TAPE_LEVELS.values()), "no tape in a boss level")
check(len(data.DIMENSIONS) == 10, "10 dimensions")
check(len(data.LEVEL_BY_NAME) == 43, "level names unique")

# ---------------------------------------------------------------- ids and names
loc_ids = list(loc_mod.LOCATION_NAME_TO_ID.values())
check(len(loc_ids) == len(set(loc_ids)), "location ids unique")
item_ids = list(item_mod.ITEM_NAME_TO_ID.values())
check(len(item_ids) == len(set(item_ids)), "item ids unique")
check(not set(loc_ids) & set(item_ids), "item and location ids don't overlap")
check(len(loc_mod.ALL_LOCATIONS) == 43 + 38 * 6 + 38 * 7 + 21 + 38 * 5, "total location count 748")
check(
    set(data.RELIC_GOAL_TIMES) == {l.name for l in data.LEVELS if data.has_relic(l)},
    "relic goal times for every level with relics",
)
check(data.ITEM_ID_FINAL_BOSS_PASS not in item_ids, "the retired Final Boss Pass id is not used")
names = set(item_mod.ITEM_NAME_TO_ID)
for n in (
    "Gem (Rude Awakening - Hidden)",
    "Gem (Rude Awakening - 40% Fruit)",
    "N. Verted Gem (Rude Awakening - Hidden)",
    "Sapphire Relic (Rude Awakening)",
    "Flashback Tape (Crash Compactor)",
    "N. Sane Relic (Rude Awakening)",
    "Progressive Dimension Pass",
    "Progressive Final Boss Key",
    "N. Brio's Potion",
    "Triple Spin",
    "Akano",
    "Tawna",
):
    check(n in names, f"item name: {n}")
check(
    "Final Boss Pass" not in names and "N. Verted Pass" not in names and "Akano Mask" not in names,
    "old names gone (Final Boss Pass, N. Verted Pass, Akano Mask)",
)
check(
    item_mod.ITEM_NAME_TO_ID["Gem (Rude Awakening - Hidden)"] == data.collectible_item_id(data.LEVELS[0], 6),
    "a token keeps its id (only the name changed)",
)
g = item_mod.ITEM_GROUPS
check(g["Tokens"] == g["All Gems"] | g["Relics"] | g["N. Sane Relics"] | g["Flashback Tapes"], "group Tokens")
check(g["All Gems"] == g["Gems"] | g["N. Verted Gems"] and not g["Gems"] & g["N. Verted Gems"], "gem groups")
check(
    g["Relics"] == g["Sapphire Relics"] | g["Gold Relics"] | g["Platinum Relics"] | g["Developer Relics"],
    "relic tier groups",
)
check(
    g["Progression"] == {"Triple Spin", "N. Brio's Potion", "Progressive Dimension Pass", "Progressive Final Boss Key"},
    "group Progression",
)
check("Unlocks" not in g, "the old group Unlocks is now Progression")
# the debug panel reads its dimension / mask / character names from generated_data.lua
_spec = importlib.util.spec_from_file_location("debug_panel", os.path.join(ROOT, "mod", "Crash4AP", "debug_panel.py"))
debug_panel = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(debug_panel)
check(
    debug_panel.DIM_NAMES == data.DIMENSIONS
    and debug_panel.MASKS == data.MASKS
    and debug_panel.CHARACTERS == data.CHARACTERS,
    "the debug panel's names come from data.py (via generated_data.lua)",
)

# ---------------------------------------------------------------- options, groups, presets
fields = set(opt_mod.Crash4Options.__dataclass_fields__)
for gone in (
    "shuffle_dimensions",
    "final_boss_requirement",
    "final_boss_gems",
    "final_boss_relics",
    "lock_strictness",
    "lock_scaling",
    "lock_weight_gems",
):
    check(gone not in fields, f"option removed: {gone}")
check(
    opt_mod.ShuffleMasks.visibility == opt_mod.Visibility.none
    and opt_mod.ShuffleMasks.default == 0
    and opt_mod.ShuffleCharacters.visibility == opt_mod.Visibility.none,
    "masks / characters hidden and off",
)
check(
    opt_mod.DifficultyCurve.default == 3
    and not hasattr(opt_mod.DifficultyCurve, "option_gentle")
    and opt_mod.DifficultyCurve.option_easy == 2,
    "difficulty curve: off / easy / balanced (default)",
)
grouped = [o for grp in opt_mod.OPTION_GROUPS for o in grp.options]
check(len(grouped) == len(set(grouped)), "option groups: no option twice")
visible = {
    f
    for f, t in opt_mod.Crash4Options.__dataclass_fields__.items()
    if getattr(t.type, "visibility", 1) and f != "death_link"
}
check(
    {t for t in grouped} == {opt_mod.Crash4Options.__dataclass_fields__[f].type for f in visible},
    "option groups: every shown option is in a group (Death Link in Archipelago's own)",
)
for preset, values in opt_mod.OPTION_PRESETS.items():
    for k, v in values.items():
        t = opt_mod.Crash4Options.__dataclass_fields__[k].type
        ok = (isinstance(v, str) and hasattr(t, f"option_{v}")) or isinstance(v, (bool, int))
        check(ok, f"preset {preset}: {k} = {v} is a valid value")
check(
    opt_mod.OPTION_PRESETS["Extreme"]["include_nverted"] is True
    and [opt_mod.OPTION_PRESETS[p]["trap_percentage"] for p in ("Easy", "Normal", "Hard", "Extreme")]
    == [5, 10, 15, 20],
    "presets as decided (traps 5 / 10 / 15 / 20%)",
)
lg = world_mod.Crash4World.location_name_groups
check(lg["Bosses"] == {f"{l.name} - Clear" for l in data.LEVELS if l.is_boss}, "location group Bosses")
check(
    len(lg["Rude Awakening"]) == len([n for n, d in loc_mod.ALL_LOCATIONS.items() if d.level == "Rude Awakening"]),
    "location group per level",
)
check(
    len(lg["Hidden Gems"]) == 76
    and len(lg["Gold Relics"]) == 38
    and len(lg["Clears"]) == 43
    and len(lg["N. Verted Gems"]) == 228,
    "location groups per kind of check",
)

# -------------------------------------------------------------- generation
import random  # noqa: E402

from harness import assumed_fill, build  # noqa: E402

for label, ov in {
    "defaults": {},
    "everything": {"include_nverted": 1, "include_nsane": 1, "relic_checks": 4},
    "clears only, no locks": {"include_gems": 0, "include_tapes": 0, "relic_checks": 0, "level_locks": 0},
    "open dimensions": {"dimension_passes": 0},
    "no locks": {"level_locks": 0},
    "tapes off": {"include_tapes": 0},
    "100% traps": {"trap_percentage": 100},
    "keys 20 of 20": {"final_boss_keys": 20, "final_boss_keys_needed": 20},
    "tapes only": {"include_gems": 0, "relic_checks": 0},
}.items():
    mw, w = build(**ov)
    real_locs = [l for l in mw.get_locations(1) if l.address is not None]
    check(len(mw.itempool) == len(real_locs), f"[{label}] items ({len(mw.itempool)}) == locations ({len(real_locs)})")
    check(len({l.name for l in real_locs}) == len(real_locs), f"[{label}] location names unique")
    full = ap_stubs.CollectionState(mw, mw.itempool)
    check(
        len(full.reachable_locations(1)) == len(mw.get_locations(1)), f"[{label}] everything reachable with all items"
    )
    check(full.has_victory(1), f"[{label}] victory reachable with all items")
    ok = all(assumed_fill(build(seed=s, **ov)[0], s) for s in range(2))
    check(ok, f"[{label}] 2 random seeds can be filled and beaten")
try:
    build(include_gems=0, include_tapes=0, relic_checks=0)
    check(False, "locks with no tokens in the seed: a clear error")
except ap_stubs.OptionError as e:
    check("turn Level Locks off" in str(e), "locks with no tokens in the seed: a clear error that says what to change")

# --------------------------------------------------- shuffle and map
mw, w = build()
nb = [data.GAME_KEYS[l.name] for l in data.LEVELS if not l.is_boss]
check(
    sorted(w.node_to_level[k] for k in nb) == sorted(nb), "shuffle: every non-boss level on exactly one non-boss node"
)
check(
    all(w.node_to_level[data.GAME_KEYS[l.name]] == data.GAME_KEYS[l.name] for l in data.LEVELS if l.is_boss),
    "shuffle: bosses stay on their own nodes",
)
check(sum(1 for k in nb if w.node_to_level[k] != k) > 30, "shuffle: most levels moved")
check(sorted(w.dim_order) == list(range(2, 11)), "dimension order: the nine dimensions after N. Sanity Island")
orders = {tuple(build(seed=s)[1].dim_order) for s in range(8)}
check(len(orders) > 6, f"dimension order differs from seed to seed ({len(orders)} of 8)")
passes = [i for i in mw.itempool if i.name == "Progressive Dimension Pass"]
check(len(passes) == 9 and all(p.advancement for p in passes), "9 Progressive Dimension Passes, progression")
tokens = [i for i in mw.itempool if i.name in item_mod.COLLECTIBLES]
for k in range(10):
    st = ap_stubs.CollectionState(mw, tokens + passes[:k])
    open_dims = {
        data.dimension_number(w.level_to_node[data.GAME_KEYS[l.parent_region.name]])
        for l in st.reachable_locations(1)
        if l.parent_region.name != data.FINAL_LEVEL
    }
    check(
        open_dims == {1} | set(w.dim_order[:k]),
        f"{k} passes (+ every token) open N. Sanity Island + the first {k} " f"dimensions of the seed's order",
    )
empty = ap_stubs.CollectionState(mw, [])
reach = {l.parent_region.name for l in empty.reachable_locations(1)}
start_levels = {KEY_TO_LEVEL[w.node_to_level[n]].name for n in data.START_NODES}
check(reach == start_levels, f"with no items only the two levels on N. Sanity Island are playable ({sorted(reach)})")
mw2, w2 = build(dimension_passes=0)
check(not any(i.name == "Progressive Dimension Pass" for i in mw2.itempool), "open dimensions: no passes")
st = ap_stubs.CollectionState(mw2, [i for i in mw2.itempool if i.name in item_mod.COLLECTIBLES])
check(
    len({l.parent_region.name for l in st.reachable_locations(1)}) == 42,
    "open dimensions: every level but the final boss in logic with the tokens",
)


# --------------------------------------------------- difficulty curve
def avg_first(w, n=8):
    return (
        sum(
            data.level_difficulty(KEY_TO_LEVEL[w.node_to_level[k]].name)
            for k in [x for x in w.map_order if not KEY_TO_LEVEL[x].is_boss][:n]
        )
        / n
    )


avg = {c: sum(avg_first(build(seed=s, difficulty_curve=c)[1]) for s in range(8)) / 8 for c in (0, 3, 2)}
print(f"  average rating of the first 8 levels to open: off {avg[0]:.2f}, balanced {avg[3]:.2f}, easy {avg[2]:.2f}")
check(avg[0] > avg[3] > avg[2], "off > balanced > easy: the curve puts easier levels where the map opens first")

# --------------------------------------------------- locks
for ov in ({}, {"include_nverted": 1}, {"relic_checks": 1}, {"include_tapes": 0}, {"include_nsane": 1}):
    seen = Counter()
    for s in range(6):
        mw, w = build(seed=s, **ov)
        locked = set(w.locks)
        expect = (
            {data.GAME_KEYS[l.name] for l in data.LEVELS}
            - {w.node_to_level[n] for n in data.START_NODES}
            - {world_mod.FINAL_KEY}
        )
        check(
            locked == expect,
            f"{ov or 'defaults'} seed {s}: every level locked but the 2 starting ones and the final boss",
        )
        check(
            all(len(l) == 1 and min(l.values()) >= 2 for l in w.locks.values()),
            f"{ov or 'defaults'} seed {s}: one kind, at least 2",
        )
        pool = w._token_pool()
        check(
            all(n <= pool[k] for l in w.locks.values() for k, n in l.items()),
            f"{ov or 'defaults'} seed {s}: never more than the seed holds",
        )
        # sizes never shrink along the map order (per kind)
        last = {}
        grow = True
        for node in w.map_order:
            for k, n in w.locks.get(w.node_to_level[node], {}).items():
                grow &= n >= last.get(k, 0)
                last[k] = n
        check(grow, f"{ov or 'defaults'} seed {s}: lock sizes grow along the map order")
        seen.update(k for l in w.locks.values() for k in l)
    kinds = set(seen)
    if ov.get("include_nverted"):
        check({"nvgems", "anygems"} <= kinds, f"N. Verted on: N. Verted gem and any-gem locks ({dict(seen)})")
    else:
        check(
            not {"nvgems", "anygems"} & kinds,
            f"{ov or 'defaults'}: no N. Verted / any-gem locks without N. Verted ({dict(seen)})",
        )
    if ov.get("relic_checks") == 1:
        check("relics" not in kinds and "gold" not in kinds, f"Sapphire only: no any-relic / Gold locks ({dict(seen)})")
    if ov.get("include_tapes") == 0:
        check("tapes" not in kinds, f"tapes off: no tape locks ({dict(seen)})")
    if ov.get("include_nsane"):
        check("nsane" in kinds, f"N. Sane on: N. Sane Relic locks ({dict(seen)})")
# tapes only: the first levels have too few checks for a lock of 2 tapes,
# so they get none (a third of the seeds failed)
for s in range(6):
    mw, w = build(seed=s, include_gems=0, relic_checks=0)
    check(all(list(lock) == ["tapes"] and lock["tapes"] >= 2 for lock in w.locks.values()) and len(w.locks) > 20,
          f"tapes only seed {s}: {len(w.locks)} locks, all of 2 tapes or more")
    first = next(n for n in w.map_order if data.dimension_number(n) == w.dim_order[0])
    check(w.node_to_level[first] not in w.locks, f"tapes only seed {s}: the first new level has no lock")
# waves: in a dimension of 5 levels, the first level's lock is sized before the other waves
mw, w = build(seed=2)
d5 = next(d for d in w.dim_order if len([n for n in w.map_order if data.dimension_number(n) == d]) == 5)
check(
    world_mod.wave_sizes(5) == [1, 2, 2]
    and world_mod.wave_sizes(6) == [1, 2, 3]
    and world_mod.wave_sizes(4) == [1, 1, 2],
    "waves by dimension size (1>1>2, 1>2>2, 1>2>3)",
)

# --------------------------------------------------- goal: keys
mw, w = build()
keys = [i for i in mw.itempool if i.name == "Progressive Final Boss Key"]
check(len(keys) == 8 and w.keys_needed == 4, "8 keys in the seed, 4 needed (defaults)")
others = [i for i in mw.itempool if i.name != "Progressive Final Boss Key"]
check(not ap_stubs.CollectionState(mw, others + keys[:3]).has_victory(1), "3 keys: no victory")
check(ap_stubs.CollectionState(mw, others + keys[:4]).has_victory(1), "4 keys (and the rest): victory")
check(
    ap_stubs.CollectionState(mw, keys[:4]).has_victory(1), "the final boss opens with the keys alone (no pass needed)"
)
mw, w = build(final_boss_keys=5, final_boss_keys_needed=9)
check(w.keys_needed == 5, "keys needed above keys in the seed: lowered to the keys in the seed")

# --------------------------------------------------- tokens: classification and running counts
mw, w = build(seed=3)
toks = [i for i in mw.itempool if i.name in item_mod.COLLECTIBLES]
counted = w._counted_kinds()
want = {i.name: bool(set(world_mod.token_kinds(i.name)) & counted) for i in toks}
check(
    all(i.advancement == want[i.name] for i in toks),
    f"every token of a kind some lock counts is progression, the rest useful (kinds counted: {sorted(counted)})",
)
check(
    all(i.classification == ap_stubs.ItemClassification.progression for i in toks if i.advancement),
    "progression tokens take part in progression balancing (no skip-balancing; multiworld check, A7)",
)
mw, w = build(level_locks=0)
check(
    not any(i.advancement for i in mw.itempool if i.name in item_mod.COLLECTIBLES), "no locks: no token is progression"
)


class _State:
    def __init__(self):
        self.prog_items = {1: Counter()}


mw, w = build(seed=3)
st = _State()
gem = next(i for i in mw.itempool if i.name.startswith("Gem ("))
gold = next(i for i in mw.itempool if i.name.startswith("Gold Relic ("))
for it in (gem, gem, gold):
    w.collect(st, it)
c = st.prog_items[1]
check(c[world_mod.COUNTER["gems"]] == 2 and c[world_mod.COUNTER["anygems"]] == 2, "a gem counts as gems and any gem")
check(
    c[world_mod.COUNTER["gold"]] == 1 and c[world_mod.COUNTER["relics"]] == 1, "a Gold relic counts as gold and relics"
)
for it in (gold, gem, gem):
    w.remove(st, it)
check(not st.prog_items[1], "remove takes the counts off again (gone at 0)")
filler = next(i for i in mw.itempool if i.name in item_mod.FILLER_ITEMS)
w.collect(st, filler)
check(not st.prog_items[1], "a filler item changes no count")
mw2, w2 = build(seed=3, level_locks=0)
w2.collect(st, next(i for i in mw2.itempool if i.name.startswith("Gem (")))
check(not st.prog_items[1], "a useful (not progression) token changes no count: Archipelago's rule")

# --------------------------------------------------- N. Brio's Potion and Triple Spin
mw, w = build(seed=3, include_nverted=1)
check([i.name for i in mw.itempool].count("N. Brio's Potion") == 1, "N. Verted on: one N. Brio's Potion")
check(mw.early_items[1].get("N. Brio's Potion") == 1, "N. Brio's Potion is an early item (starting levels)")
nv = next(l for l in mw.get_locations(1) if "(N. Verted)" in l.name)
without = [i for i in mw.itempool if i.name != "N. Brio's Potion"]
check(
    nv not in ap_stubs.CollectionState(mw, without).reachable_locations(1)
    and nv in ap_stubs.CollectionState(mw, mw.itempool).reachable_locations(1),
    "N. Verted checks need N. Brio's Potion",
)
check(all(assumed_fill(build(seed=s, include_nverted=1)[0], s) for s in range(3)), "N. Verted seeds can be beaten")
mw, w = build(seed=4, relic_checks=4)
ts = [i for i in mw.itempool if i.name == "Triple Spin"]
check(
    len(ts) == 1 and ts[0].advancement and mw.early_items[1].get("Triple Spin") == 1,
    "Platinum / Developer on: Triple Spin is progression and an early item",
)
dev = next(l for l in mw.get_locations(1) if l.name.endswith("Developer Relic"))
plat = next(l for l in mw.get_locations(1) if l.name.endswith("Platinum Relic"))
gold_l = next(l for l in mw.get_locations(1) if l.name.endswith("Gold Relic"))
no_ts = ap_stubs.CollectionState(mw, [i for i in mw.itempool if i.name != "Triple Spin"]).reachable_locations(1)
check(
    dev not in no_ts and plat not in no_ts and gold_l in no_ts,
    "Platinum / Developer checks need Triple Spin in logic, Gold not",
)
check(
    all(assumed_fill(build(seed=s, relic_checks=4)[0], s) for s in range(3)), "Platinum / Developer seeds can be beaten"
)
mw, w = build(seed=4, relic_checks=2)
ts = [i for i in mw.itempool if i.name == "Triple Spin"]
check(
    len(ts) == 1 and not ts[0].advancement and "Triple Spin" not in mw.early_items[1],
    "Platinum / Developer off: Triple Spin is an extra (not progression, not early)",
)

# --------------------------------------------------- spoiler log
mw, w = build(seed=5)
buf = io.StringIO()
w.write_spoiler(buf)
text = buf.getvalue()
check(
    "Dimension order" in text
    and "Map (node: level, lock)" in text
    and "Early items" in text
    and all(d in text for d in data.DIMENSIONS)
    and "4 Progressive Final Boss Keys" in text,
    "spoiler log: pass order, map with locks, early items, goal",
)

# --------------------------------------------------- extras and traps
mw, w = build(seed=5, trap_percentage=50)
fill = Counter(i.name for i in mw.itempool if i.name in item_mod.FILLER_ITEMS or i.name in item_mod.TRAP_ITEMS)
check("Nitro Trap" not in fill, f"the dropped Nitro Trap is never in a seed ({dict(fill)})")
drawn = Counter(w.get_filler_item_name() for _ in range(2000))
check(
    set(drawn) == set(item_mod.FILLER_ITEMS) | set(item_mod.ACTIVE_TRAPS)
    and drawn["Wumpa Bundle"] > drawn["Invincibility"],
    f"2000 draws: every extra and active trap appears, following the default weights ({dict(drawn)})",
)
mw, w = build(seed=5, trap_percentage=100, trap_weights={"Grow Trap": 1})
fill = Counter(i.name for i in mw.itempool if i.name in item_mod.TRAP_ITEMS)
check(set(fill) == {"Grow Trap"}, "trap weights decide which trap (only Grow here)")
mw, w = build(seed=5, trap_percentage=0, extra_weights={})
fill = Counter(i.name for i in mw.itempool if i.name in item_mod.FILLER_ITEMS or i.name in item_mod.TRAP_ITEMS)
check(set(fill) == {"Wumpa Bundle"}, "every extra weight 0: plain Wumpa Bundles (the seed still generates)")
check(
    "Nitro Trap" not in item_mod.ITEM_NAME_TO_ID and data.ITEM_ID_TRAP + 1 not in item_mod.ITEM_NAME_TO_ID.values(),
    "the dropped Nitro Trap is gone from the item list and its id is not reused",
)
retired = {data.ITEM_ID_FINAL_BOSS_PASS} | {data.ITEM_ID_DIMENSION_PASS + i for i in range(len(data.DIMENSIONS))}
check(
    not retired & set(item_mod.ITEM_NAME_TO_ID.values())
    and [n for n in item_mod.ITEM_NAME_TO_ID if n.endswith(" Pass")] == ["Progressive Dimension Pass"],
    "the retired passes (nine named ones, Final Boss Pass) are gone and their ids are not reused",
)

# --------------------------------------------------- check kinds are named once
import re  # noqa: E402

lua = open(os.path.join(ROOT, "mod", "Crash4AP", "scripts", "generated_data.lua"), encoding="utf-8").read()
kind_line = re.search(r"^D\.kind = \{(.*)\}$", lua, re.M).group(1)
lua_kinds = {k: int(v) for k, v in re.findall(r"(\w+) = (\d+)", kind_line)}
check(lua_kinds == {"clear": data.KIND_CLEAR, "nv_clear": data.KIND_NV_CLEAR, "tape": data.KIND_TAPE,
                    "nsane": data.KIND_NSANE, "relic_base": data.RELIC_KIND_BASE}
      and f"D.nv_gem_offset = {data.NV_GEM_OFFSET} " in lua,
      f"the mod's D.kind / nv_gem_offset are data.py's KIND_ constants ({lua_kinds})")
bad = [n for n, d in loc_mod.ALL_LOCATIONS.items()
       if d.code != data.location_id(data.LEVEL_BY_NAME[d.level], d.num)
       or n != f"{d.level}{' (N. Verted)' if d.nverted else ''} - {d.check}"]
check(not bad, f"every location's kind number, N. Verted flag and check name match its id and name {bad[:3]}")
tokens_ok = all(
    item_mod.COLLECTIBLES[item_mod.collectible_item_name(data.LEVEL_BY_NAME[d.level], d.num)].kind == d.num
    for d in loc_mod.ALL_LOCATIONS.values() if d.kind not in ("clear", "nv_clear"))
check(tokens_ok,
      "every token item has the kind number of its location")

# --------------------------------------------------- generated_data.lua is up to date with data.py
import subprocess  # noqa: E402
import tempfile  # noqa: E402

with tempfile.TemporaryDirectory() as tmp:
    out = os.path.join(tmp, "generated_data.lua")
    subprocess.run(
        [sys.executable, os.path.join(ROOT, "tools", "gen_lua_data.py")],
        check=True,
        env={**os.environ, "C4_LUA_OUT": out},
        stdout=subprocess.DEVNULL,
    )
    committed = open(os.path.join(ROOT, "mod", "Crash4AP", "scripts", "generated_data.lua"), encoding="utf-8").read()
    check(
        open(out, encoding="utf-8").read() == committed,
        "mod/.../generated_data.lua matches data.py (if not: run python tools/gen_lua_data.py)",
    )

# --------------------------------------------------- Universal Tracker: rebuild from slot data
for ov in (
    {},
    {
        "include_gems": 0,
        "relic_checks": 4,
        "include_nverted": 1,
        "difficulty_curve": 0,
        "dimension_passes": 0,
        "final_boss_keys": 12,
        "final_boss_keys_needed": 7,
    },
    # the extras and traps are rebuilt too
    {
        "trap_percentage": 60,
        "extra_weights": {"Extra Life": 0, "Wumpa Bundle": 0, "Aku Aku": 100, "Invincibility": 0, "Shrink": 0},
        "trap_weights": {"Wumpa Drain Trap": 0, "Lose Aku Aku Trap": 0, "Nitro Countdown Trap": 100,
                         "Lose a Life Trap": 0, "Low Gravity Trap": 0, "Grow Trap": 0},
    },
):
    mw, w = build(seed=77, **ov)
    slot = w.fill_slot_data()
    check(world_mod.Crash4World.interpret_slot_data(slot) is slot, "UT: interpret_slot_data returns the slot data")
    mw2 = ap_stubs.MultiWorld()
    mw2.re_gen_passthrough = {"Crash Bandicoot 4": slot}
    w2 = world_mod.Crash4World(mw2, 1)
    w2.random = random.Random(999)  # a different random seed must not matter
    w2.generate_early()
    w2.create_regions()
    w2.set_rules()
    w2.create_items()
    check(w2.node_to_level == w.node_to_level and w2.dim_order == w.dim_order, f"UT {ov}: same shuffle and pass order")
    check(w2.locks == w.locks, f"UT {ov}: same locks")
    check(w2.fill_slot_data() == slot, f"UT {ov}: rebuilt world gives identical slot data")
    check(all(getattr(w2.options, n).value == getattr(w.options, n).value for n in w.FILLER_OPTIONS)
          and w2.map_order == w.map_order,
          f"UT {ov}: same trap share, extra and trap weights, and map order (the spoiler log uses it)")
    if ov.get("trap_percentage") == 60:
        names = set(ov["extra_weights"]) | set(ov["trap_weights"])
        filler = {i.name for i in mw2.itempool if i.name in names}
        check(filler == {"Aku Aku", "Nitro Countdown Trap"},
              f"UT {ov}: the rebuilt pool's extras and traps follow the seed's weights ({sorted(filler)})")
    check(
        sorted(l.name for l in mw2.get_locations(1)) == sorted(l.name for l in mw.get_locations(1)),
        f"UT {ov}: same locations",
    )

    def reach(world_mw, its):
        return {l.name for l in ap_stubs.CollectionState(world_mw, its).reachable_locations(1)}

    pre = list(mw.precollected_items.get(1, []))
    prog = [i for i in mw.itempool if i.advancement]
    prog = prog[: len(prog) // 2]
    r1, r2 = reach(mw, prog), reach(mw2, [w2.create_item(i.name) for i in prog] + pre)
    check(r1 == r2, f"UT {ov}: same checks in logic with the same items ({len(r1)} vs {len(r2)})")

done()
