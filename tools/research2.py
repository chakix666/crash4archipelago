"""Research round 2: a fully random baseline and four cases (owner, 2026-12-05).

Run from the repo root:
    python -I tools/research2.py [seeds] [case ...]      (cases: baseline 1-variety 2-length 3-strategy 4-together)

The real generator is NOT changed. This file makes a research copy of the world (ResearchWorld) whose
generate_early is replaced:

BASELINE
  - Levels placed at random on the map, bosses too (the final boss stays on its node). No difficulty curve, no start
    rules. The two starting nodes (N. Sanity Island) hold the first two levels.
  - Every level open from the start: dimension passes, masks and characters are switched off (options), so nothing
    gates a level and none of those items are in the pool (filler instead).
  - No locks, no early plan; items placed fully at random (tests/harness.py's stand-in for Archipelago's fill).
  - Goal: 30 relic tokens (relic items received). Then the final boss.
CASE 1, variety     baseline + the balanced difficulty curve (levels sorted by difficulty + a random 0-20)
CASE 2, length      baseline, goal 10 Gold Relic tokens + 10 Sapphire Relic tokens
CASE 3, strategy    baseline + every level but the first two locked, in groups of 3 along the map order (the
                    leftover joins the last group). Each lock picks one kind, all equally likely: gems, Gold relics,
                    Sapphire relics, any relic, tapes. Size = 65% of the tokens of that kind the earlier levels (start +
                    earlier groups) are expected to hold, from their number of checks (items are random, so a seed can
                    come out tighter or looser). At least 2; if the kind can't reach 2 there, another kind is picked.
CASE 4, together    1 + 2 + 3

Players (tools/strategy.py, level panel on): thorough and chaser; rusher too in cases 3 and 4.
Measures: see the report (and docs/branches/archipelago-updates.md, research round 2).
"""
import math
import os
import random
import signal
import statistics
import sys
from collections import Counter
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dry_run as dr  # noqa: E402
import harness  # noqa: E402
import strategy as S  # noqa: E402
import variety as V  # noqa: E402
from dry_run import D, world_mod, assumed_fill, state_for, split  # noqa: E402

W = world_mod
LOCK_SHARE = 0.65
LOCK_MIN = 2
GROUP = 3
BALANCED_SPREAD = W.CURVE_SPREAD[3]
TOKENS = ("gems", "gold", "sapphire", "relics", "tapes")
W.COUNTER.setdefault("gold", "_crash4_count_gold")
W.COUNTER.setdefault("sapphire", "_crash4_count_sapphire")

CASES = {
    "baseline": {"curve": False, "locks": False, "goal": {"relics": 30}},
    "1-variety": {"curve": True, "locks": False, "goal": {"relics": 30}},
    "2-length": {"curve": False, "locks": False, "goal": {"gold": 10, "sapphire": 10}},
    "3-strategy": {"curve": False, "locks": True, "goal": {"relics": 30}},
    "4-together": {"curve": True, "locks": True, "goal": {"gold": 10, "sapphire": 10}},
    # owner, 2026-12-05: the balanced curve stays on from now on. Passes = dimension passes only (no masks or
    # characters), placed fully at random (no early plan), not part of the goal; locks sized along the map order.
    "5-locks-15-15": {"curve": True, "locks": True, "goal": {"gold": 15, "sapphire": 15}},
    "6-passes-30": {"curve": True, "locks": True, "passes": True, "goal": {"relics": 30}},
    "7-passes-15-15": {"curve": True, "locks": True, "passes": True, "goal": {"gold": 15, "sapphire": 15}},
    # owner, 2026-12-05: progressive passes. 9 copies of one item; the k-th opens the k-th dimension of an order
    # picked at random per seed (N. Sanity Island is always open). The curve and the lock groups follow that order.
    # The final boss opens when the token goal is met, whatever dimensions are open.
    "8-prog-30": {"curve": True, "locks": True, "progressive": True, "goal": {"relics": 30}},
    "9-prog-15-15": {"curve": True, "locks": True, "progressive": True, "goal": {"gold": 15, "sapphire": 15}},
}
# owner, 2026-12-05: six tests on a shared setup (progressive passes in a random order, balanced curve, bosses on
# their own nodes and locked like the levels around them, final boss opens at the goal). Each changes one thing:
#   T1 old locks (groups of 3), no label fix, 30 relics      T2 locks by dimension, no label fix, 30 relics
#   T3 (A) by dimension + label fix, 30 relics               T4 (B) + goal: 2 random kinds at about 85% each
#   T5 (C) + goal: gems, Gold, Sapphire, tapes at ~75%      T6 (D) + goal: the same 4 kinds, one heavy (~90%), 3 light
_SHARED = {"curve": True, "locks": True, "progressive": True, "bosses_fixed": True}
CASES.update({
    "T1-old": dict(_SHARED, lock_style="groups", label=False, goal={"relics": 30}),
    "T2-dims": dict(_SHARED, lock_style="dims", label=False, goal={"relics": 30}),
    "T3-A-label": dict(_SHARED, lock_style="dims", label=True, goal={"relics": 30}),
    "T4-B-two": dict(_SHARED, lock_style="dims", label=True, goal="two"),
    "T5-C-all": dict(_SHARED, lock_style="dims", label=True, goal="all4"),
    "T6-D-skewed": dict(_SHARED, lock_style="dims", label=True, goal="skewed"),
})
# owner, 2026-12-05: cascading locks inside each dimension. The dimension's levels (map order) are cut into waves;
# wave 1 is sized on everything before the dimension, each later wave also counts the waves before it in the same
# dimension. Leftover levels join the last wave.
WAVES = {"123": [1, 2, 3], "112": [1, 1, 2]}
WAVES_BY_SIZE = {3: [1, 1, 2], 4: [1, 1, 2], 5: [1, 2, 2], 6: [1, 2, 3]}   # small / medium / large
for _pat in ("123", "112", "size"):
    CASES[f"W-{_pat}-30"] = dict(_SHARED, lock_style="dims", waves=_pat, label=True, goal={"relics": 30})
    CASES[f"W-{_pat}-all"] = dict(_SHARED, lock_style="dims", waves=_pat, label=True, goal="all4")


# owner, 2026-12-05: final boss keys. "waves by size" stays from now on. The goal is N Final Boss Keys; the seed holds
# TOTAL of them, placed fully at random like any other item. Tokens then only matter for locks.
KEY = "Final Boss Key"
W.COUNTER.setdefault("keys", KEY)   # the goal / final boss rule counts the key items themselves
for _total, _need in ((4, 4), (6, 6), (8, 8), (8, 4), (8, 6)):
    CASES[f"K-{_need}of{_total}"] = dict(_SHARED, lock_style="dims", waves="size", label=True,
                                         keys=_total, goal={"keys": _need})


# owner, 2026-12-05: masks and characters back (a / b / c), goal 4 of 8 keys. The 2 starting levels together may need
# at most ONE mask or character (a starting level is swapped with the next fitting level in the map order otherwise);
# that item is given at the start. Mask / character items are otherwise placed fully at random.
for _name, _m, _c in (("G-chars", False, True), ("G-masks", True, False), ("G-both", True, True)):
    CASES[_name] = dict(_SHARED, lock_style="dims", waves="size", label=True, keys=8, goal={"keys": 4},
                        masks=_m, characters=_c)


# owner, 2026-12-05: fine tuning the lock share on the 4 of 8 keys setup.
for _share in (40, 50, 65, 80, 95):
    CASES[f"S-{_share}"] = dict(_SHARED, lock_style="dims", waves="size", label=True, keys=8, goal={"keys": 4},
                                share=_share / 100)


# owner, 2026-12-09: does the 4-of-8-keys design (65% locks) hold with other option settings, and in a multiworld?
_KEYS = dict(_SHARED, lock_style="dims", waves="size", label=True, keys=8, goal={"keys": 4})
CASES["O-nverted"] = dict(_KEYS, opts={"include_nverted": 1})
CASES["O-relics"] = dict(_KEYS, opts={"relic_checks": 4, "include_nsane": 1})     # all 4 tiers + N. Sane relics
CASES["O-notapes"] = dict(_KEYS, opts={"include_tapes": 0})
CASES["M-other"] = dict(_KEYS, other=True)
# The second game ("Other Game", player 2), a stand-in for a typical Archipelago game on default settings:
# 250 locations in 6 areas (area 1 open, area k needs 3 x (k-1) "Other Key"s; 20 keys in the pool, 230 filler).
# Its player does one check every OTHER_PACE minutes (a reachable one at random) and waits when nothing is open.
OTHER_AREAS, OTHER_PER_AREA, OTHER_KEYS, OTHER_PACE = 6, [40, 42, 42, 42, 42, 42], 20, 1.5
OTHER_KEY = "Other Key"


# owner, 2026-12-10: fixes for the failures (all are the end-of-placement squeeze: too many important items).
for _base in ("S-65", "O-nverted", "O-relics", "O-notapes"):
    for _cap in (35, 50):
        CASES[f"{_base}-cap{_cap}"] = dict(CASES[_base], cap=_cap / 100)
CASES["O-nverted-nvstart"] = dict(CASES["O-nverted"], nv_start=True)
CASES["O-nverted-nvearly"] = dict(CASES["O-nverted"], nv_early=True)
CASES["O-nverted-cap35-nvstart"] = dict(CASES["O-nverted"], cap=0.35, nv_start=True)


# owner, 2026-12-10 (Pre-A): the four difficulty curves on the final design (4 of 8 keys, early N. Verted Pass).
CASES["C-off"] = dict(_KEYS, curve=False)
CASES["C-gentle"] = dict(_KEYS, spread=W.CURVE_SPREAD[1])
CASES["C-strict"] = dict(_KEYS, spread=W.CURVE_SPREAD[2])
CASES["C-balanced"] = dict(_KEYS, spread=W.CURVE_SPREAD[3])


def wave_sizes(pattern, n):
    sizes = WAVES_BY_SIZE.get(n, [1, 2, 3]) if pattern == "size" else WAVES[pattern]
    out, left = [], n
    for k in sizes:
        if left <= 0:
            break
        out.append(min(k, left))
        left -= out[-1]
    if left > 0:
        out[-1] += left
    return out


# Goal amounts that should take about as long as 30 relics: a kind's share of all items decides how many checks it
# takes to find N of them (gems 62%, relics 21%, Gold / Sapphire 10% each, tapes 6%). Kinds are collected at the
# same time, so a goal with several kinds sets each a bit lower.
SOLO = {"gems": 90, "relics": 30, "gold": 15, "sapphire": 15, "tapes": 8}
TWO = {"gems": 77, "relics": 26, "gold": 13, "sapphire": 13, "tapes": 7}            # about 85%
ALL4 = {"gems": 68, "gold": 11, "sapphire": 11, "tapes": 6}                         # about 75%
HEAVY = {"gems": 81, "gold": 14, "sapphire": 14, "tapes": 7}                        # about 90%
LIGHT = {"gems": 32, "gold": 5, "sapphire": 5, "tapes": 3}                          # about 35%
LABEL_MARGIN = 1.10


def pick_goal(spec, rnd):
    """(goal dict, label for the report)."""
    if isinstance(spec, dict):
        return dict(spec), "+".join(spec)
    if spec == "two":
        pairs = [(a, b) for i, a in enumerate(TOKENS) for b in TOKENS[i + 1:]
                 if not ("relics" in (a, b) and ({"gold", "sapphire"} & {a, b}))]
        a, b = rnd.choice(pairs)
        return {a: TWO[a], b: TWO[b]}, f"{a}+{b}"
    if spec == "all4":
        return dict(ALL4), "all4"
    heavy = rnd.choice(list(HEAVY))
    return {k: (HEAVY[k] if k == heavy else LIGHT[k]) for k in HEAVY}, f"{heavy}-heavy"


PROG = "Progressive Dimension Pass"


def tiers(name):
    """The tier counters a relic item adds to."""
    if name.startswith("Gold Relic ("):
        return ["gold"]
    if name.startswith("Sapphire Relic ("):
        return ["sapphire"]
    return []


def token_kinds(item):
    """Every lock / goal kind this item counts for (a Gold relic counts as "gold" and as "relics")."""
    if item is None or item.player != 1 or item.name not in W.COLLECTIBLES:
        return []
    kind = W.GROUP_TO_KIND.get(W.COLLECTIBLES[item.name].group)
    return ([kind] if kind else []) + tiers(item.name)


class ResearchWorld(W.Crash4World):
    case = CASES["baseline"]

    def _keep_key_items_off_start(self):
        """Fully random items: passes may sit on the starting levels too (the real generator keeps key items off
        them unless its early plan put them there; there is no early plan here)."""
    switched = 0  # locks that had to pick another kind (the "at least 2" rule), this world

    def collect(self, state, item):
        """Every gem / relic / tape counts, whether it is marked progression or not (the label fix only tells the
        generator which copies it must place with care; the game and the tracker count them all)."""
        changed = super().collect(state, item)
        if item.name in W.COLLECTIBLES:
            counts = state.prog_items[self.player]
            kind = W.GROUP_TO_KIND.get(W.COLLECTIBLES[item.name].group)
            if not changed and kind:
                counts[W.COUNTER[kind]] += 1
            for t in tiers(item.name):
                counts[W.COUNTER[t]] += 1
            return True
        return changed

    def remove(self, state, item):
        changed = super().remove(state, item)
        if item.name in W.COLLECTIBLES:
            counts = state.prog_items[self.player]
            kind = W.GROUP_TO_KIND.get(W.COLLECTIBLES[item.name].group)
            names = ([W.COUNTER[kind]] if (kind and not changed) else []) + [W.COUNTER[t] for t in tiers(item.name)]
            for c in names:
                counts[c] -= 1
                if counts[c] < 1:
                    del counts[c]
            return True
        return changed

    def create_regions(self):
        super().create_regions()
        if not self.dim_rank:
            return
        player = self.player
        menu = next(r for r in self.multiworld.regions if r.name == "Menu")
        for ent in menu.exits:
            d = D.DIMENSIONS.index(ent.connected_region.name) + 1 if ent.connected_region.name in D.DIMENSIONS else 0
            if self.dim_rank.get(d):
                ent.access_rule = lambda state, n=self.dim_rank[d]: state.has(PROG, player, n)
        final = W.FINAL_LEVEL
        menu.connect(self.level_regions[final], "Menu -> final boss (goal met)",
                     self._level_rule(W.LEVEL_BY_NAME[final]))

    def create_items(self):
        super().create_items()
        if self.case.get("keys"):
            pool, n = self.multiworld.itempool, 0
            for i, item in enumerate(pool):
                if n == self.case["keys"]:
                    break
                if item.player == self.player and not item.advancement and item.name in W.FILLER_ITEMS:
                    pool[i] = W.Crash4Item(KEY, W.ItemClassification.progression, 4949001, self.player)
                    n += 1
        if self.case.get("label"):
            self._label_fix()
        if not self.dim_rank:
            return
        pool = self.multiworld.itempool
        swapped = 0
        for i, item in enumerate(pool):
            if swapped == len(self.dim_rank):
                break
            if item.player == self.player and not item.advancement and item.name in W.FILLER_ITEMS:
                pool[i] = W.Crash4Item(PROG, W.ItemClassification.progression, 4949000, self.player)
                swapped += 1

    def _label_fix(self):
        """Only as many copies of each kind stay progression as the biggest lock or the goal asks for, +10%; the rest
        become ordinary ("useful") items. Gold and Sapphire relics also count as "any relic"."""
        def biggest(k):
            return max([lock[k] for lock in self.locks.values() if k in lock] + [self.goal.get(k, 0)])

        keep = {k: math.ceil(biggest(k) * LABEL_MARGIN) for k in TOKENS}
        pool = [i for i in self.multiworld.itempool if i.player == self.player and i.name in W.COLLECTIBLES]
        self.random.shuffle(pool)
        by = {"gems": [i for i in pool if W.COLLECTIBLES[i.name].group == "gem"],
              "tapes": [i for i in pool if W.COLLECTIBLES[i.name].group == "tape"],
              "gold": [i for i in pool if i.name.startswith("Gold Relic (")],
              "sapphire": [i for i in pool if i.name.startswith("Sapphire Relic (")]}
        marked = set()
        for k in ("gems", "tapes", "gold", "sapphire"):
            marked |= {id(i) for i in by[k][:keep[k]]}
        relics = by["gold"] + by["sapphire"]
        rest = [i for i in relics if id(i) not in marked]
        have = sum(id(i) in marked for i in relics)
        while have < keep["relics"] and rest:
            marked.add(id(rest.pop()))
            have += 1
        for i in pool:
            if id(i) not in marked:
                i.classification = W.ItemClassification.useful
        self.progression_count = sum(i.advancement for i in self.multiworld.itempool if i.player == self.player)

    def generate_early(self):
        rnd = self.random
        case = self.case
        self.seed_collectibles = self._collectible_items_in_seed()
        story = [W.GAME_KEYS[lv.name] for lv in D.LEVELS if lv.name != W.FINAL_LEVEL]
        nodes = list(D.START_NODES) + [n for n in story if n not in D.START_NODES]   # the map order
        self.dim_rank = {}   # dimension number -> progressive passes it needs (0 = open)
        if case.get("progressive"):
            order = [d for d in range(1, len(D.DIMENSIONS) + 1) if D.DIMENSIONS[d - 1] != D.STARTING_DIMENSION]
            rnd.shuffle(order)
            self.dim_rank = {d: i for i, d in enumerate(order, start=1)}
            nodes = list(D.START_NODES) + sorted((n for n in story if n not in D.START_NODES),
                                                 key=lambda n: (self.dim_rank.get(D.dimension_number(n), 0),
                                                                story.index(n)))
        fixed = set()
        if case.get("bosses_fixed"):
            fixed = {W.GAME_KEYS[lv.name] for lv in D.LEVELS if lv.is_boss and lv.name != W.FINAL_LEVEL}
        levels = [k for k in story if k not in fixed]
        if case["curve"]:
            spread = case.get("spread", BALANCED_SPREAD)
            levels.sort(key=lambda k: W.level_difficulty(W.KEY_TO_LEVEL[k].name) + rnd.uniform(0, spread))
        else:
            rnd.shuffle(levels)
        self.node_to_level = dict(zip([n for n in nodes if n not in fixed], levels))
        for b in fixed:
            self.node_to_level[b] = b
        self.start_swaps = 0
        if case.get("masks") or case.get("characters"):
            self._start_needs_at_most_one(nodes, fixed)
        final = W.GAME_KEYS[W.FINAL_LEVEL]
        self.node_to_level[final] = final
        self.level_to_node = {v: k for k, v in self.node_to_level.items()}
        self.locks = {}
        self.early_dims, self.early_open_levels, self.early_plan = [], set(), []
        self.map_order = nodes
        self.goal, self.goal_label = pick_goal(case["goal"], rnd)
        if case["locks"]:
            if case.get("lock_style") == "dims":
                self._dim_locks(nodes, rnd.getrandbits(64))
            else:
                self._group_locks(nodes, rnd.getrandbits(64))
        self.final_needs_passes = False
        self.final_gems = 0
        self.final_relics = 0   # the final boss rule is the goal (see _level_rule)

    def _start_needs_at_most_one(self, nodes, fixed):
        """The 2 starting levels together need at most one mask / character; give it at the start."""
        def needs(node):
            return set(self._items_needed_for(W.KEY_TO_LEVEL[self.node_to_level[node]].name))

        a, b = D.START_NODES
        final = W.GAME_KEYS[W.FINAL_LEVEL]
        later = [n for n in nodes if n not in D.START_NODES and n not in fixed and n != final]
        for here, other in ((b, a), (a, b)):
            if len(needs(here) | needs(other)) <= 1:
                break
            for n in later:
                if len(needs(n) | needs(other)) <= 1:
                    self.node_to_level[here], self.node_to_level[n] = self.node_to_level[n], self.node_to_level[here]
                    self.start_swaps += 1
                    break
        for name in sorted(needs(a) | needs(b)):
            self.multiworld.push_precollected(self.create_item(name))

    def _level_rule(self, lv):
        rule = super()._level_rule(lv)
        if lv.name != W.FINAL_LEVEL:
            return rule
        goal, player = self.goal, self.player
        return lambda state: rule(state) and all(state.has(W.COUNTER[k], player, n) for k, n in goal.items())

    def _token_pool(self):
        names = list(self.seed_collectibles)
        return {"gems": sum(W.COLLECTIBLES[n].group == "gem" for n in names),
                "relics": sum(W.COLLECTIBLES[n].group == "relic" for n in names),
                "gold": sum(n.startswith("Gold Relic (") for n in names),
                "sapphire": sum(n.startswith("Sapphire Relic (") for n in names),
                "tapes": sum(W.COLLECTIBLES[n].group == "tape" for n in names)}

    def _lock_for(self, key, earlier, density, seed):
        """One lock: a random kind at 65% of what `earlier` checks are expected to hold, at least 2 (another kind
        if this one can't reach 2)."""
        expected = {k: earlier * density[k] for k in TOKENS}
        share = self.case.get("share", LOCK_SHARE)
        need = {k: math.ceil(share * expected[k]) for k in TOKENS}
        rnd = random.Random(f"{seed}-{key}")
        kind = rnd.choice(TOKENS)
        if need[kind] < LOCK_MIN:
            self.switched += 1
            ok = [k for k in TOKENS if need[k] >= LOCK_MIN]
            kind = rnd.choice(ok) if ok else max(TOKENS, key=lambda k: expected[k])
        need_n = max(LOCK_MIN, need[kind])
        cap = self.case.get("cap")
        if cap:   # owner, 2026-12-10 (failure fix): no lock asks for more than this share of all tokens of its kind
            need_n = max(LOCK_MIN, min(need_n, math.ceil(cap * self._pool_cache[kind])))
        self.locks[key] = {kind: need_n}

    @property
    def _pool_cache(self):
        if not hasattr(self, "_pool"):
            self._pool = self._token_pool()
        return self._pool

    def _dim_locks(self, nodes, seed):
        """Locks by dimension (owner, 2026-12-05): every level of a dimension is sized on the starting levels plus
        all dimensions before it in this seed's pass order. Bosses are locked like the rest; the final boss has
        the goal instead."""
        pool = self._token_pool()
        total = sum(len(self._level_locations(lv)) for lv in D.LEVELS)
        density = {k: pool[k] / total for k in TOKENS}

        def checks(node):
            return len(self._level_locations(W.KEY_TO_LEVEL[self.node_to_level[node]]))

        earlier = sum(checks(n) for n in D.START_NODES)
        final = W.GAME_KEYS[W.FINAL_LEVEL]
        self.lock_group = {}
        for d, rank in sorted(self.dim_rank.items(), key=lambda x: x[1]):
            here = [n for n in nodes if D.dimension_number(n) == d and n != final]
            pattern = self.case.get("waves")
            waves = [len(here)] if not pattern else wave_sizes(pattern, len(here))
            start = 0
            for size in waves:
                wave = here[start:start + size]
                for node in wave:
                    key = self.node_to_level[node]
                    self._lock_for(key, earlier, density, seed)
                    self.lock_group[key] = rank
                earlier += sum(checks(n) for n in wave)
                start += size

    def _group_locks(self, nodes, seed):
        pool = self._token_pool()
        total = sum(len(self._level_locations(lv)) for lv in D.LEVELS)
        density = {k: pool[k] / total for k in TOKENS}

        def checks(node):
            return len(self._level_locations(W.KEY_TO_LEVEL[self.node_to_level[node]]))

        earlier = sum(checks(n) for n in D.START_NODES)
        final = W.GAME_KEYS[W.FINAL_LEVEL]
        rest = [n for n in nodes[len(D.START_NODES):] if n != final]
        groups = [rest[i:i + GROUP] for i in range(0, len(rest), GROUP)]
        if len(groups) > 1 and len(groups[-1]) < GROUP:
            groups[-2] += groups.pop()
        self.lock_group = {}
        for gi, group in enumerate(groups, start=1):
            for node in group:
                key = self.node_to_level[node]
                self._lock_for(key, earlier, density, seed)
                self.lock_group[key] = gi
            earlier += sum(checks(n) for n in group)


class OtherWorld:
    """Player 2: just enough for the stand-in CollectionState (progression items count)."""

    def __init__(self, mw):
        self.multiworld, self.player = mw, 2
        mw.worlds[2] = self

    def collect(self, state, item):
        return item.advancement

    def remove(self, state, item):
        return item.advancement


def add_other_game(mw):
    OtherWorld(mw)
    menu = harness.ap_stubs.Region("Menu", 2, mw)
    mw.regions.append(menu)
    addr = 9_000_000
    for k in range(1, OTHER_AREAS + 1):
        area = harness.ap_stubs.Region(f"Other Area {k}", 2, mw)
        mw.regions.append(area)
        need = 3 * (k - 1)
        menu.connect(area, f"Other -> Area {k}", (lambda st, n=need: st.has(OTHER_KEY, 2, n)) if need else None)
        for j in range(OTHER_PER_AREA[k - 1]):
            addr += 1
            area.locations.append(harness.ap_stubs.Location(2, f"Other {k}-{j + 1}", addr, area))
    total = sum(OTHER_PER_AREA)
    mw.itempool += [harness.ap_stubs.Item(OTHER_KEY, W.ItemClassification.progression, None, 2)
                    for _ in range(OTHER_KEYS)]
    mw.itempool += [harness.ap_stubs.Item("Other Filler", W.ItemClassification.filler, None, 2)
                    for _ in range(total - OTHER_KEYS)]


def multi_fill(mw, seed):
    """tests/harness.py's stand-in fill for two players: progression items of both games, placed one by one where
    they can be reached (both games' locations), assuming every item not placed yet is held. No swaps and no
    progression balancing (the real generator has both)."""
    rnd = random.Random(seed)
    prog = [i for i in mw.itempool if i.advancement]
    rest = [i for i in mw.itempool if not i.advancement]
    rnd.shuffle(prog)
    rnd.shuffle(rest)
    precol = [i for items in mw.precollected_items.values() for i in items]
    empty = [l for p in (1, 2) for l in mw.get_locations(p) if l.address is not None]

    def sweep(base):
        owned, got = list(base), set()
        while True:
            st = harness.ap_stubs.CollectionState(mw, owned)
            new = [l for p in (1, 2) for l in st.reachable_locations(p)
                   if l.item is not None and l.address is not None and id(l) not in got]
            if not new:
                return st
            for l in new:
                got.add(id(l))
                owned.append(l.item)

    while prog:
        item = prog.pop()
        st = sweep(prog)
        reach = {id(l) for p in (1, 2) for l in st.reachable_locations(p)}
        spots = [l for l in empty if id(l) in reach and l.item_rule(item)]
        if not spots:
            return False
        spot = rnd.choice(spots)
        spot.item = item
        empty.remove(spot)
    for l in empty:
        l.item = rest.pop()
    return True


class OtherSim:
    """The other game's player, moving through time alongside the Crash 4 player."""

    def __init__(self, mw, rnd):
        self.mw, self.rnd = mw, rnd
        self.t = 0.0
        self.owned = []
        self.done = set()
        self.out = []          # (minute, item) found for the Crash 4 player, not delivered yet
        self.idle = 0.0
        self.locs = [l for l in mw.get_locations(2) if l.address is not None]
        self.finished = None

    def receive(self, item):
        if item.advancement:
            self.owned.append(item)

    def advance_to(self, t):
        while self.t < t:
            st = harness.ap_stubs.CollectionState(self.mw, self.owned)
            reach = [l for l in st.reachable_locations(2) if l.address is not None and id(l) not in self.done]
            if not reach:
                if len(self.done) == len(self.locs) and self.finished is None:
                    self.finished = self.t
                self.idle += t - self.t
                self.t = t
                return
            l = self.rnd.choice(reach)
            self.t += OTHER_PACE
            self.done.add(id(l))
            if l.item.player == 1:
                self.out.append((self.t, l.item))
            else:
                self.receive(l.item)

    def deliver(self, t):
        """Items for the Crash 4 player found up to minute t."""
        self.advance_to(t)
        now = [it for (when, it) in self.out if when <= t]
        self.out = [(when, it) for (when, it) in self.out if when > t]
        return now


def goal_reached(st, goal=None):
    """Research goals: {"relics": 30} or {"gold": 10, "sapphire": 10} (token counts)."""
    if goal is None:
        return any(l.name == "Beat the Game" for l in st.reachable_locations(1))
    return all(st.count(W.COUNTER[k], 1) >= n for k, n in goal.items())


dr.goal_reached = goal_reached


class Seed(S.Seed):
    def otherwise_open(self, name, st):
        rank = getattr(self.w, "dim_rank", {})
        node = self.w.level_to_node[self.key[name]]
        need = rank.get(D.dimension_number(node), 0)
        if name == W.FINAL_LEVEL:
            need = 0
        return (need == 0 or st.has(PROG, 1, need)) and super().otherwise_open(name, st)


def kind_of(item):
    if item is not None and item.name == PROG:
        return "pass"
    if item is not None and item.name == KEY:
        return "keys"
    if item is not None and item.player != 1:
        return "other"
    return S.item_kind(item)


class Player(S.Player):
    """tools/strategy.py's player, reading the research tokens (a Gold relic counts for "gold" and "relics")."""

    def panel(self, name, todo=None):
        todo = self.todo(name) if todo is None else todo
        out = Counter()
        for l in todo:
            out.update(token_kinds(l.item) or [kind_of(l.item)])
        return out

    other = None        # OtherSim in a multiworld test
    waited = 0.0

    def sync(self):
        if self.other is not None:
            for it in self.other.deliver(self.minutes):
                if it.advancement or it.name in W.COLLECTIBLES:
                    self.owned.append(it)
                self.from_other += 1

    def play(self):
        while True:
            mins = super().play()
            if mins is not None or self.other is None:
                return mins
            # nothing to do in Crash 4: wait for the other game to send something
            got = False
            while self.minutes < 60 * 60 and not got:
                before = len(self.owned)
                self.minutes += 5
                self.waited += 5
                self.sync()
                got = len(self.owned) > before
                if self.other.finished is not None and not self.other.out and not got:
                    return None
            if not got:
                return None

    def do_action(self, action):
        self.sync()
        got = super().do_action(action)
        if self.other is not None:
            for l in got:
                if l.item is not None and l.item.player != 1:
                    if l.item in self.owned:
                        self.owned.remove(l.item)
                    self.other.receive(l.item)
            self.sync()
        for l in got:   # every token counts in the game, marked progression or not
            if l.item is not None and not l.item.advancement and l.item.name in W.COLLECTIBLES:
                self.owned.append(l.item)
        if self.first_pass is None and any(kind_of(l.item) == "pass" for l in got):
            self.first_pass = self.minutes
        have = Counter(k for it in self.owned for k in (token_kinds(it) or [kind_of(it)]))
        progress = sum(min(have[k], n) for k, n in self.s.goal.items())
        total = sum(self.s.goal.values())
        if self.last5_from is None and progress >= total - 5:
            self.last5_from = self.minutes
        if self.last1_from is None and progress >= total - 1:
            self.last1_from = self.minutes
        return got

    def values(self, st, target=None):
        if target:
            self.chased.add(target[0])
        return self._values(st, target)

    see_locked = False   # the real game's panel shows only "Locked" and "Requires: ..." on a locked node

    def behind_value(self, name, base_v):
        """A locked level's worth as the player can judge it: its number of checks x what an average check still
        to do is worth (the player knows its item pool, not where the items are). With see_locked: its panel."""
        if self.see_locked:
            return super().behind_value(name, base_v)
        left = [l for l in self.s.locs if id(l) not in self.done]
        kinds = Counter()
        for l in left:
            kinds.update(token_kinds(l.item) or [kind_of(l.item)])
        per_check = sum(n * base_v.get(k, 0) for k, n in kinds.items()) / max(1, len(left))
        return per_check * len(self.todo(name))

    def goal_gaps(self, st):
        return {k: max(0, n - st.count(W.COUNTER[k], 1)) for k, n in self.s.goal.items()}

    def _values(self, st, target=None):
        gaps = self.goal_gaps(st)
        v = {k: 0.0 for k in TOKENS + ("filler", "pass", "gate", "nvpass", "other", "nsane", "keys")}
        v["pass"] = 4.0   # opens a dimension (passes are not part of the goal)
        v["nvpass"] = 2.0 if any("(N. Verted)" in l.name for l in self.s.locs if id(l) not in self.done) else 0.0
        # a mask / character some level with checks left still needs (as in tools/strategy.py)
        v["gate"] = 3.0 if any(not st.has(g, 1) for n in self.s.by_level if self.todo(n)
                               for g in self.s.gate_of[n]) else 0.5
        caps = {}
        for k, g in gaps.items():
            if g > 0:
                v[k] = 36.0 / self.s.goal[k] if k == "keys" else 1.2
            caps[k] = g
        if target:
            key, gap, worth = target
            per = worth / max(1, sum(gap.values()))
            for k, g in gap.items():
                v[k] += per
                caps[k] = max(caps.get(k, 0), g)
        return v, caps


def build(seed, case):
    mw = harness.ap_stubs.MultiWorld()
    ResearchWorld.case = case
    w = ResearchWorld(mw, 1)
    w.random = random.Random(seed)
    w.switched = 0
    opts = {"shuffle_dimensions": bool(case.get("passes")), "shuffle_masks": bool(case.get("masks")),
            "shuffle_characters": bool(case.get("characters")),
            "final_boss_requirement": 1, "final_boss_gems": 0,
            "final_boss_relics": 0, "difficulty_curve": 0, "lock_strictness": 0}
    opts.update(case.get("opts", {}))
    for k, val in opts.items():
        getattr(w.options, k).value = val
    w.generate_early()
    w.create_regions()
    w.set_rules()
    w.create_items()
    if case.get("nv_start"):   # failure fix test: the N. Verted Pass given at the start
        item = next(i for i in mw.itempool if i.name == W.NVERTED_PASS)
        mw.itempool.remove(item)
        mw.push_precollected(item)
        mw.itempool.append(w.create_item(next(iter(W.FILLER_ITEMS))))
    if case.get("nv_early"):   # failure fix test: the N. Verted Pass placed in the starting levels (an early item)
        mw.early_items.setdefault(1, {})[W.NVERTED_PASS] = 1
    if case.get("other"):
        add_other_game(mw)
    return mw, w


FILL_LIMIT = int(os.environ.get("FILL_LIMIT", 10))


def _give_up(*_):
    raise TimeoutError


def one(args):
    name, seed = args
    case = CASES[name]
    mw, w = build(seed, case)
    # A seed that fits places its items in about a second; one that doesn't can grind through swaps for minutes
    # (seen 15-120 s) before the stand-in fill gives up. Give up after FILL_LIMIT seconds and count it as failed.
    signal.signal(signal.SIGALRM, _give_up)
    signal.alarm(FILL_LIMIT)
    try:
        placed = multi_fill(mw, seed) if case.get("other") else assumed_fill(mw, seed)
    except TimeoutError:
        placed = False
    finally:
        signal.alarm(0)
    if not placed:
        return {"failed": True}
    s = Seed(mw, w, w.goal)
    out = {"goal_label": w.goal_label,
           "keys_in_other": sum(l.item is not None and l.item.name == KEY for l in mw.get_locations(2)),
           "progression": sum(i.advancement for i in mw.itempool if i.player == 1),
           "switched": w.switched, "locks": {k: dict(x) for k, x in w.locks.items()},
           "lock_group": dict(getattr(w, "lock_group", {}))}
    needed = set() if case.get("other") else dr.needed_checks(mw, s.model, s.gem_counts, w.goal)
    styles = ("thorough", "chaser") + (("rusher",) if case["locks"] else ())
    for style in styles:
        p = Player(s, style, random.Random(f"{seed}-{style}"))
        p.chased = set()
        p.first_pass = None
        p.last5_from = None
        p.last1_from = None
        p.from_other = 0
        if case.get("other"):
            p.other = OtherSim(mw, random.Random(f"{seed}-other-{style}"))
        mins = p.play()
        if mins is None:
            out[style] = None
            continue
        st = state_for(mw, p.owned)
        visited = {t[0] for t in p.trace}
        open_left = {split(l.name)[0] for l in st.reachable_locations(1)
                     if l.address is not None and id(l) not in p.done}
        all_levels = {lv.name for lv in D.LEVELS if lv.name != W.FINAL_LEVEL}
        levels = list(dict.fromkeys(t[0] for t in p.trace))
        out[style] = {
            "h": mins / 60, "checks": len(p.done), "wasted": None if case.get("other") else len(p.done - needed),
            "levels": levels,
            "first5_diff": statistics.mean(D.LEVEL_DIFFICULTY.get(l, 5) for l in levels[:5]) if levels else 0,
            "first5_max": max((D.LEVEL_DIFFICULTY.get(l, 5) for l in levels[:5]), default=0),
            "opened": Counter(k for key, lock in w.locks.items() for k, n in lock.items()
                              if st.count(W.COUNTER[k], 1) >= n),
            "chased": len(p.chased),
            "skipped": len((open_left & all_levels) - visited),
            "never_opened": len(all_levels - visited - open_left),
            "decisions": p.decisions, "choices": p.choices, "stuck": p.stuck,
            "first_pass": None if p.first_pass is None else p.first_pass / 60,
            "last5": None if p.last5_from is None else (mins - p.last5_from) / 60,
            "waited": p.waited / 60, "from_other": p.from_other,
            "other_idle": p.other.idle / 60 if p.other else None,
            "other_done": len(p.other.done) if p.other else None,
            "last1": None if p.last1_from is None else (mins - p.last1_from) / 60,
            "keys_at_start": sum(l.item is not None and l.item.name == KEY for n in D.START_NODES
                                 for l in s.by_level[W.KEY_TO_LEVEL[w.node_to_level[n]].name]),
            "passes_at_goal": sum(it.name == PROG for it in p.owned),
            "gates_at_goal": sum(S.item_kind(it) == "gate" for it in p.owned),
            "gates_total": sum(S.item_kind(i) == "gate" for i in mw.itempool) + len(mw.precollected_items.get(1, [])),
            "start_gift": len(mw.precollected_items.get(1, [])), "start_swaps": w.start_swaps,
            "start_passes": sum(kind_of(l.item) == "pass" for n in D.START_NODES
                                for l in s.by_level[W.KEY_TO_LEVEL[w.node_to_level[n]].name])}
    return out


def q(xs, f):
    xs = sorted(xs)
    return xs[int(f * (len(xs) - 1))] if xs else float("nan")


def report(name, rows, seeds):
    ok = [r for r in rows if not r.get("failed")]
    n = len(ok)
    case = CASES[name]
    style = "by dimension" if case.get("lock_style") == "dims" else "groups of 3"
    if case.get("waves"):
        style += f", waves {case['waves']}"
    lock_text = f"{style} at {round(case.get('share', LOCK_SHARE) * 100)}%" if case["locks"] else "none"
    print(f"\n== {name}: goal {case['goal']}; curve {'balanced' if case['curve'] else 'none'}; "
          f"locks {lock_text}"
          f"{'; label fix' if case.get('label') else ''}; passes "
          f"{'progressive' if case.get('progressive') else 'on' if case.get('passes') else 'off'}")
    print(f"  generation failed in {seeds - n} of {seeds} seeds")
    styles = [s for s in ("thorough", "chaser", "rusher") if any(r.get(s) for r in ok)]
    for style in styles:
        x = [r[style] for r in ok if r.get(style)]
        h = [y["h"] for y in x]
        inside = sum(3 <= v <= 5 for v in h) * 100 / len(h)
        sets = [set(y["levels"]) for y in x]
        f5 = [set(y["levels"][:5]) for y in x]
        print(f"  {style}")
        print(f"    length    goal {statistics.median(h):.1f} h (8 in 10 seeds {q(h, .1):.1f}-{q(h, .9):.1f}); "
              f"{inside:.0f}% of seeds within 3-5 h; checks {statistics.median(y['checks'] for y in x):.0f}, "
              f"wasted {statistics.median(y['wasted'] for y in x) if x[0]['wasted'] is not None else float('nan'):.0f}")
        top = Counter(l for s_ in sets for l in s_).most_common(4)
        print(f"    variety   levels played {statistics.median(len(s_) for s_ in sets):.0f}; overlap "
              f"{V.overlap(sets) * 100:.0f}% (first 5: {V.overlap(f5) * 100:.0f}%); first 5 difficulty "
              f"{statistics.mean(y['first5_diff'] for y in x):.1f}, hardest of the first 5 "
              f"{statistics.median(y['first5_max'] for y in x):.1f} (above 7 in "
              f"{sum(y['first5_max'] > 7 for y in x) * 100 // len(x)}% of seeds); most played: "
              + ", ".join(f"{l} {c * 100 // len(x)}%" for l, c in top))
        if case["locks"]:
            opened = Counter()
            for y in x:
                opened.update(y["opened"])
            total = Counter(k for r in ok if r.get(style) for lock in r["locks"].values() for k in lock)
            print(f"    locks     opened before the goal {sum(opened.values()) / len(x):.1f} of "
                  f"{sum(total.values()) / len(x):.0f} ("
                  + ", ".join(f"{k} {opened[k] / len(x):.1f}/{total[k] / len(x):.1f}" for k in TOKENS if total[k])
                  + f"); worked towards {statistics.mean(y['chased'] for y in x):.1f}; opened but skipped "
                  f"{statistics.mean(y['skipped'] for y in x):.1f}; never opened "
                  f"{statistics.mean(y['never_opened'] for y in x):.1f}")
        l5 = [y["last5"] * 60 for y in x if y.get("last5") is not None]
        if l5:
            print(f"    last 5    the last 5 goal tokens took {statistics.median(l5):.0f} min (8 in 10 seeds "
                  f"{q(l5, .1):.0f}-{q(l5, .9):.0f} min)")
        if case.get("masks") or case.get("characters"):
            owned = statistics.median(y["gates_at_goal"] + y["start_gift"] for y in x)
            gifts = Counter(y["start_gift"] for y in x)
            swaps = sum(y["start_swaps"] > 0 for y in x) * 100 // len(x)
            print(f"    gates     masks / characters owned at the goal {owned:.0f} of "
                  f"{statistics.median(y['gates_total'] for y in x):.0f}; given at the start: "
                  + ", ".join(f"{k}: {c * 100 // len(x)}%" for k, c in sorted(gifts.items()))
                  + f"; a starting level swapped in {swaps}% of seeds")
        if case.get("other"):
            wait = [y["waited"] * 60 for y in x]
            keys_there = Counter(r["keys_in_other"] for r in ok)
            print(f"    other     waited for the other game {statistics.median(wait):.0f} min (8 in 10 seeds "
                  f"{q(wait, .1):.0f}-{q(wait, .9):.0f}); keys placed in the other game: "
                  + ", ".join(f"{k}: {c * 100 // len(ok)}%" for k, c in sorted(keys_there.items()))
                  + f"; items received from it {statistics.median(y['from_other'] for y in x):.0f}; the other player "
                  f"had done {statistics.median(y['other_done'] for y in x):.0f} of 250 checks and sat idle "
                  f"{statistics.median(y['other_idle'] for y in x) * 60:.0f} min by then")
        if case.get("keys"):
            l1 = [y["last1"] * 60 for y in x if y.get("last1") is not None]
            ks = Counter(y["keys_at_start"] for y in x)
            print(f"    keys      the last key took {statistics.median(l1):.0f} min (8 in 10 seeds {q(l1, .1):.0f}-"
                  f"{q(l1, .9):.0f} min); keys in the 2 open starting levels: "
                  + ", ".join(f"{k}: {c * 100 // len(x)}%" for k, c in sorted(ks.items())))
        if case.get("progressive"):
            pg = [y["passes_at_goal"] for y in x]
            print(f"    passes    progressive passes owned at the goal {statistics.median(pg):.0f} of 9 "
                  f"(8 in 10 seeds {q(pg, .1)}-{q(pg, .9)})")
        if case.get("passes") or case.get("progressive"):
            fp = [y["first_pass"] * 60 for y in x if y["first_pass"] is not None]
            print(f"    passes    first dimension opened after {statistics.median(fp):.0f} min (8 in 10 seeds "
                  f"{q(fp, .1):.0f}-{q(fp, .9):.0f} min); passes in the 2 starting levels: "
                  + ", ".join(f"{k}: {c * 100 // len(x)}%" for k, c in
                              sorted(Counter(y["start_passes"] for y in x).items())))
        print(f"    choices   decisions {statistics.mean(y['decisions'] for y in x):.1f} of "
              f"{statistics.mean(y['choices'] for y in x):.1f}; stuck {statistics.mean(y['stuck'] for y in x):.2f}")
    print(f"  items     progression items {statistics.median(r['progression'] for r in ok):.0f} of 368 (median)")
    labels = sorted({r["goal_label"] for r in ok})
    if len(labels) > 1:
        for lab in labels:
            rs = [r for r in ok if r["goal_label"] == lab]
            parts = []
            for style in ("chaser", "rusher", "thorough"):
                hs = [r[style]["h"] for r in rs if r.get(style)]
                if hs:
                    parts.append(f"{style} {statistics.median(hs):.1f} h")
            gap = [r["rusher"]["h"] - r["chaser"]["h"] for r in rs if r.get("rusher") and r.get("chaser")]
            print(f"  goal {lab:18} {len(rs):3} seeds: " + ", ".join(parts)
                  + (f"; chaser faster in {sum(g > 0.05 for g in gap) * 100 // len(gap)}%" if gap else ""))
    pay = [r["thorough"]["h"] / r["chaser"]["h"] for r in ok if r.get("thorough") and r.get("chaser")]
    line = f"  payoff    thorough / chaser {statistics.median(pay):.2f}"
    gap = [r["rusher"]["h"] - r["chaser"]["h"] for r in ok if r.get("rusher") and r.get("chaser")]
    if gap:
        line += (f"; rusher minus chaser {statistics.median(gap) * 60:+.0f} min (median), chaser faster in "
                 f"{sum(g > 0.05 for g in gap) * 100 // len(gap)}% of seeds, slower in "
                 f"{sum(g < -0.05 for g in gap) * 100 // len(gap)}%")
    print(line)
    if case["locks"]:
        sizes = {k: [lock[k] for r in ok for lock in r["locks"].values() if k in lock] for k in TOKENS}
        print("  lock kinds per seed: " + ", ".join(f"{k} {len(v) / n:.1f}" for k, v in sizes.items())
              + f"; switched kind (min 2) {statistics.mean(r['switched'] for r in ok):.1f} per seed")
        print("  lock sizes, median (max): " + ", ".join(
            f"{k} {statistics.median(v):.0f} ({max(v)})" for k, v in sizes.items() if v))
        by_group = {}
        for r in ok:
            for key, lock in r["locks"].items():
                for k, v in lock.items():
                    by_group.setdefault(r["lock_group"][key], {}).setdefault(k, []).append(v)
        for gi in sorted(by_group):
            if gi in (1, 2, 4, 7, 10, max(by_group)):
                print(f"    group {gi:2}: " + ", ".join(f"{k} {statistics.median(v):.0f}"
                                                        for k, v in sorted(by_group[gi].items())))


def main():
    seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 200
    names = sys.argv[2:] or list(CASES)[:5]
    with Pool(2) as pool:
        for name in names:
            rows = pool.map(one, [(name, s) for s in range(seeds)])
            report(name, rows, seeds)
            sys.stdout.flush()


if __name__ == "__main__":
    main()
