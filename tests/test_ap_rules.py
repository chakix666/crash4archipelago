"""Run with: python -I tests/test_ap_rules.py   (no Archipelago needed, uses ap_stubs.py)

Archipelago's own checks on a world (its test/general folder), copied here so we catch their failures BEFORE a real
Archipelago run does. Each check names the Archipelago test it copies. Background: in Branch 2 (2026-12-10) the real
"Item State Collect No Change" test caught that spare tokens changed the logic, which our stand-in tests had missed,
because the stand-in counted every item. ap_stubs.py now counts like Archipelago (only progression items).

When Archipelago adds or changes a general test that matters for us, copy it here too. To run the real ones as well:
python -I tests/test_real_ap.py <archipelago folder>."""
import os
import sys
from collections import Counter
from dataclasses import fields

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ap_stubs  # noqa: E402
from harness import build, world_mod  # noqa: E402

opt_mod = sys.modules["worlds.crash4.options"]
World = world_mod.Crash4World
OPTION_SETS = {
    "defaults": {},
    "everything": {"include_nverted": 1, "include_nsane": 1, "relic_checks": 4},
    "no locks": {"level_locks": 0},
    "Sapphire only, tapes off": {"relic_checks": 1, "include_tapes": 0},
    "clears only": {"include_gems": 0, "include_tapes": 0, "relic_checks": 0, "level_locks": 0},
    "masks and characters (hidden options)": {"shuffle_masks": 1, "shuffle_characters": 1},
}


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)


# ---------------------------------------------- test_items.py: test_create_item (for every option set: classes change)
for label, ov in OPTION_SETS.items():
    mw, w = build(**ov)
    empty = ap_stubs.CollectionState(mw)
    base = {p: dict(c) for p, c in empty.prog_items.items() if c}
    bad = []
    for name in World.item_name_to_id:
        item = w.create_item(name)
        if item.name != name:
            bad.append(f"{name}: created as {item.name}")
            continue
        st = ap_stubs.CollectionState(mw)
        if item.advancement:
            st.collect(item)
            st.remove(item)
            if {p: dict(c) for p, c in st.prog_items.items() if c} != base:
                bad.append(f"{name}: collect then remove does not give the empty state back")
        else:
            st.collect(item)
            if {p: dict(c) for p, c in st.prog_items.items() if c} != base:
                bad.append(f"{name}: not progression, but collecting it changed the state")
    check(not bad, f"[{label}] Item State Collect: every item can be created; progression items collect and remove "
                   f"cleanly, other items change nothing ({len(World.item_name_to_id)} items) {bad[:3]}")

# ---------------------------------------------- test_items.py: groups
items = World.item_name_to_id
check(all(i in items for g in World.item_name_groups.values() for i in g),
      "test_item_name_group_has_valid_item: every item group only holds real items")
check(not set(World.item_name_groups) & set(items), "test_item_name_group_conflict: no item group is also an item name")
check(all(World.item_name_groups.values()), "test_item_name_groups_not_empty")
locs = World.location_name_to_id
check(all(l in locs for g in World.location_name_groups.values() for l in g)
      and not set(World.location_name_groups) & set(locs),
      "test_location_group: every location group holds real locations and is not a location name")
check(all(World.location_name_groups.values()), "test_location_name_groups_not_empty")

# ---------------------------------------------- test_names.py
check(not any(n.isnumeric() for n in items), "test_item_names_format: no item name is a number")
check(not any(n.isnumeric() for n in locs), "test_location_name_format: no location name is a number")

# ---------------------------------------------- test_ids.py (basic parts)
check(len(set(items.values())) == len(items) and len(set(locs.values())) == len(locs), "ids unique")
check(all(isinstance(i, int) and 0 < i < 2 ** 53 for i in list(items.values()) + list(locs.values())),
      "ids are whole numbers in Archipelago's range")

# ---------------------------------------------- per seed: item count, datapackage, duplicates
for label, ov in OPTION_SETS.items():
    mw, w = build(**ov)
    real = [l for l in mw.get_locations(1) if l.address is not None]
    check(len(mw.itempool) == len([l for l in real if l.item is None]),
          f"[{label}] test_item_count_equal_locations: {len(mw.itempool)} items, "
          f"{len([l for l in real if l.item is None])} empty locations")
    check(all(i.name in items for i in mw.itempool), f"[{label}] test_items_in_datapackage")
    check(all(locs.get(l.name) == l.address for l in real), f"[{label}] test_locations_in_datapackage (name and id)")
    names = Counter(l.name for l in mw.get_locations(1))
    check(names.most_common(1)[0][1] == 1, f"[{label}] test_create_duplicate_locations: no name twice")
    check(all(i.player == 1 for i in mw.itempool), f"[{label}] every item belongs to the player")
    # test_fill / accessibility: with every item the whole world is reachable and the game beatable
    full = ap_stubs.CollectionState(mw, mw.itempool)
    check(len(full.reachable_locations(1)) == len(mw.get_locations(1)) and full.has_victory(1),
          f"[{label}] with every item: all locations reachable and the goal met (accessibility: full)")

# ---------------------------------------------- test_options.py
opts = {f.name: f.type for f in fields(opt_mod.Crash4Options)}
check(all((t.__doc__ or "").strip() for t in opts.values()), "test_options_have_doc_string")
check(not hasattr(World, "options") or not isinstance(getattr(World, "options", None), opt_mod.Crash4Options),
      "test_options_are_not_set_by_world")
bad = []
for name, t in opts.items():
    if issubclass(t, ap_stubs.Choice):
        values = {getattr(t, a) for a in dir(t) if a.startswith("option_")}
        if t.default not in values:
            bad.append(name)
    elif issubclass(t, ap_stubs.Range):
        if not t.range_start <= t.default <= t.range_end:
            bad.append(name)
    elif issubclass(t, ap_stubs.Toggle):
        if t.default not in (0, 1):
            bad.append(name)
check(not bad, f"test_option_defaults: every default is a valid value {bad}")
shown = [t for t in opts.values() if getattr(t, "visibility", 1)]
check(len(shown) == len(set(shown)), "test_duplicate_options: no option class used twice")

done()
