"""Shared helpers for the tests and tools: build a Crash 4 world on the Archipelago stubs, and a small version of
Archipelago's fill to check a seed can be beaten."""
import importlib
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ap_stubs  # noqa: E402

ap_stubs.install()
world_mod = importlib.import_module("worlds.crash4")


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
    def sweep(base):
        """Like Archipelago's sweep_for_advancements: also pick up the PROGRESSION items already placed in reachable
        places (other items never change the logic). Returns the state and the items it holds."""
        owned, got = list(base), set()
        while True:
            st = ap_stubs.CollectionState(mw, owned)
            new = [l for l in st.reachable_locations(1) if l.item is not None and l.address is not None
                   and l.item.advancement and id(l) not in got]
            if not new:
                return st, owned
            for l in new:
                got.add(id(l)); owned.append(l.item)

    placements = []   # locations filled in this loop, in order (for swaps)
    swapped = {}      # item name -> times swapped back into the pool (Archipelago limits this too)
    while prog:
        item = prog.pop()
        state, _ = sweep(prog + precol)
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
                    sw, sw_items = sweep(([old] if unsafe else []) + prog + precol)
                    if loc in sw.reachable_locations(1):
                        before = len(sw.reachable_locations(1))
                        after = len(ap_stubs.CollectionState(mw, sw_items + [item]).reachable_locations(1))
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
