"""Archipelago world for Crash Bandicoot 4: It's About Time.

Generation side only: decides which items sit in which locations and what is
required to reach each location. The part that talks to the running game is the
UE4SS Lua mod (mod/) plus the client in client.py.

How the world is modelled (see docs/DESIGN.md):
  * The map has fixed NODES ("2-1", "3-1B", "4-BOSS" ...). Each node's dimension needs that dimension's
    Dimension Pass (N. Sanity Island is open from the start).
  * The seed SHUFFLES the 38 non-boss levels over the 38 non-boss nodes (bosses and flashback nodes stay).
  * Every level can get a random LOCK (gem / relic / tape items received), plus its own mask / character.
  * Gems, relics, N. Sane relics and tapes are ITEMS, one per location, tied to their level.
  * Goal: beat the final boss (The Past Unmasked), which has its own requirement (YAML option).
"""
import logging
import math
import random
from typing import Any, Dict, List, Optional, Set

from BaseClasses import ItemClassification, Region, Tutorial
from Options import OptionError
from worlds.AutoWorld import WebWorld, World
from worlds.generic.Rules import add_item_rule, add_rule, set_rule

from .data import (CHARACTERS, DIMENSIONS, FINAL_LEVEL, GAME_KEYS, LEVEL_BY_NAME,
                   LEVEL_CHARACTER_REQUIREMENTS, LEVEL_MASK_REQUIREMENTS, LEVELS, MASKS,
                   RELIC_KIND_BASE, level_difficulty, START_NODES, STARTING_DIMENSION, Level,
                   dimension_number)
from .items import (ACTIVE_TRAPS, NVERTED_PASS, TRIPLE_SPIN, COLLECTIBLES, FILLER_ITEMS, FINAL_BOSS_PASS,
                    ITEM_GROUPS, ITEM_NAME_TO_ID, ITEM_TABLE, TRAP_ITEMS, Crash4Item, character_item_name,
                    collectible_item_name, dimension_pass_name, mask_item_name)
from .locations import (ALL_LOCATIONS, LOCATION_NAME_TO_ID, Crash4Location,
                        locations_for_level)
from .options import Crash4Options

try:  # Launcher integration; harmless if the launcher API changes.
    from worlds.LauncherComponents import Component, Type, components, launch_subprocess

    def _launch_client(*args: str) -> None:
        from .client import launch
        launch_subprocess(launch, name="Crash4Client", args=args)

    components.append(Component("Crash Bandicoot 4 Client", func=_launch_client,
                                component_type=Type.CLIENT))
except Exception:  # pragma: no cover
    pass


# (Until 2026-11-30 an event item "N. Verted Unlocked" sat in Trouble Brewing; now N. Verted opens with the item
#  N. Verted Pass, owner's choice: see create_items and set_rules.)
# Lock strictness: (chance a level gets a lock, largest share of a kind's items one lock may ask for)
STRICTNESS = {0: (0.0, 0.0), 1: (0.30, 0.06), 2: (0.50, 0.12), 3: (0.75, 0.20)}
# Progressive lock scaling (idea from the Crash Team Racing world): the generator walks through the game in the
# order it is likely played and sizes each lock from what could have been collected by then.
#   LOCK_PROGRESS_SHARE: share of the reachable gems / relics / tapes a lock asks for (easy / medium / hard)
#   LOCK_SOFTEN_CHANCE / LOCK_SOFTEN_TO: this often, a lock is cut further to 60% (so not every lock is a stretch)
#   LOCK_STAGES: the walk is split into 4 stages; stage n may ask for at most n/4 of the strictness maximum
LOCK_PROGRESS_SHARE = {1: 0.4, 2: 0.6, 3: 0.8}
LOCK_SOFTEN_CHANCE = 0.66
LOCK_SOFTEN_TO = 0.6
LOCK_STAGES = 4
LOCK_KINDS = ("gems", "relics", "tapes", "nsane")
GROUP_TO_KIND = {"gem": "gems", "relic": "relics", "tape": "tapes", "nsane": "nsane"}
# Running counts kept in the CollectionState (see collect / remove): a lock asking for 30 gems used to add up
# hundreds of item counts every time Archipelago checked it (code review 2026-11-29, M5).
COUNTER = {kind: f"_crash4_count_{kind}" for kind in LOCK_KINDS}
# How often a character level may stay on a starting node (its character must then come early).
B_LEVEL_ON_START_CHANCE = 0.2
# Difficulty curve: random spread added to each level's difficulty rating (1.0..10.0) before sorting.
# Measured over 200 seeds (average rating of the first 8 map nodes): off 4.27, balanced 3.17, gentle 2.29,
# strict 1.85. A hard level (rated 7+) on one of those nodes: off 76% of seeds, balanced 19%, gentle/strict never.
CURVE_SPREAD = {1: 5.0, 2: 2.0, 3: 20.0}  # 1 gentle, 2 strict, 3 balanced
# Early progress: keep opening dimensions early until about this many checks can be played (30: almost always
# exactly 2 passes early; 40 gave 3 passes in 2 seeds out of 3).
EARLY_OPEN_CHECKS = 30
EARLY_OPEN_CHECKS_HARD_LOCKS = 40
# ...and never fewer than this many, even when the start checks are full (extra items are then given at the start).
EARLY_MIN_CHECKS = 6

KEY_TO_LEVEL: Dict[str, Level] = {GAME_KEYS[lv.name]: lv for lv in LEVELS}


class Crash4WebWorld(WebWorld):
    theme = "ocean"
    bug_report_page = "https://github.com/chakix666/crash4archipelago/issues"
    tutorials = [Tutorial(
        "Multiworld Setup Guide",
        "How to install the Crash 4 UE4SS mod and connect it to an Archipelago multiworld.",
        "English", "setup_en.md", "setup/en", ["Marcin"])]


class Crash4World(World):
    """Crash Bandicoot 4: It's About Time. Spin through 43 levels across ten dimensions,
    recover the Quantum Masks and stop Neo Cortex and N. Tropy."""

    game = "Crash Bandicoot 4"
    web = Crash4WebWorld()
    options_dataclass = Crash4Options
    options: Crash4Options

    item_name_to_id = ITEM_NAME_TO_ID
    location_name_to_id = LOCATION_NAME_TO_ID
    item_name_groups = ITEM_GROUPS

    # Universal Tracker: it rebuilds this world from the seed's slot data (see generate_early), so it needs no YAML.
    ut_can_gen_without_yaml = True

    # Options that are stored in slot data, so a regenerated world (Universal Tracker) uses the seed's values.
    SLOT_OPTIONS = ("include_gems", "include_wumpa_gems", "include_nverted", "include_tapes", "include_nsane",
                    "relic_checks", "shuffle_dimensions", "shuffle_masks", "shuffle_characters", "death_link",
                    "show_level_items")

    @staticmethod
    def interpret_slot_data(slot_data: Dict[str, Any]) -> Dict[str, Any]:
        """Universal Tracker hook: returning the slot data makes it regenerate this world with it
        (passed back in as multiworld.re_gen_passthrough["Crash Bandicoot 4"])."""
        return slot_data

    def _mask_reqs(self) -> Dict[str, List[str]]:
        return getattr(self, "mask_reqs", LEVEL_MASK_REQUIREMENTS)

    def _char_reqs(self) -> Dict[str, List[str]]:
        return getattr(self, "char_reqs", LEVEL_CHARACTER_REQUIREMENTS)

    # ------------------------------------------------------------ helpers
    def _relic_tiers(self):
        from .data import RELIC_TIERS
        return tuple(RELIC_TIERS[:int(self.options.relic_checks.value)])

    def _level_locations(self, lv: Level) -> List[str]:
        o = self.options
        return locations_for_level(lv, bool(o.include_gems), bool(o.include_nverted),
                                   bool(o.include_tapes), self._relic_tiers(),
                                   bool(o.include_nsane), bool(o.include_wumpa_gems))

    def _items_needed_for(self, level_name: str) -> List[str]:
        """Items a level itself always needs: its masks and its character(s)."""
        names: List[str] = []
        if self.options.shuffle_masks:
            names += [mask_item_name(m) for m in self._mask_reqs().get(level_name, [])]
        if self.options.shuffle_characters:
            names += [character_item_name(c) for c in self._char_reqs().get(level_name, [])]
        return names

    def _level_collectibles(self, lv: Level) -> List[str]:
        """The gem / relic / N. Sane / tape items that belong to one level's locations."""
        out = []
        for loc in self._level_locations(lv):
            kind = ALL_LOCATIONS[loc].code - ALL_LOCATIONS[f"{lv.name} - Clear"].code
            if kind != 0 and kind != 11:   # clears are locations only
                out.append(collectible_item_name(lv, kind))
        return out

    def _collectible_items_in_seed(self) -> List[str]:
        """The gem / relic / N. Sane / tape items of this seed: one per collectible location."""
        return [n for lv in LEVELS for n in self._level_collectibles(lv)]

    def _level_lock_supply(self, lv: Level) -> Dict[str, int]:
        """How many gems / relics / tapes this level's checks hold (what playing it adds towards locks)."""
        out = {k: 0 for k in LOCK_KINDS}
        for n in self._level_collectibles(lv):
            kind = GROUP_TO_KIND.get(COLLECTIBLES[n].group)
            if kind:
                out[kind] += 1
        return out

    def _pick_lock_kind(self, candidates: List[str], rnd: Optional[random.Random] = None) -> Optional[str]:
        """Weighted pick (Lock Weight options) among the lock kinds that are possible here."""
        o = self.options
        weights = {"gems": int(o.lock_weight_gems.value), "relics": int(o.lock_weight_relics.value),
                   "tapes": int(o.lock_weight_tapes.value), "nsane": int(o.lock_weight_nsane.value)}
        kinds = [k for k in candidates if weights[k] > 0]
        if not kinds:
            return None
        return (rnd or self.random).choices(kinds, weights=[weights[k] for k in kinds])[0]

    def _group_names(self, group: str) -> List[str]:
        return [n for n in self.seed_collectibles if COLLECTIBLES[n].group == group]

    @staticmethod
    def _count_rule(kind: str, need: int, player: int):
        """At least `need` gem / relic / tape / N. Sane items: one look at the running count (see collect)."""
        name = COUNTER[kind]
        return lambda state: state.has(name, player, need)

    def collect(self, state, item) -> bool:
        changed = super().collect(state, item)
        if changed and item.name in COLLECTIBLES:
            kind = GROUP_TO_KIND.get(COLLECTIBLES[item.name].group)
            if kind:
                state.prog_items[self.player][COUNTER[kind]] += 1
        return changed

    def remove(self, state, item) -> bool:
        changed = super().remove(state, item)
        if changed and item.name in COLLECTIBLES:
            kind = GROUP_TO_KIND.get(COLLECTIBLES[item.name].group)
            if kind:
                counts = state.prog_items[self.player]
                counts[COUNTER[kind]] -= 1
                if counts[COUNTER[kind]] < 1:
                    del counts[COUNTER[kind]]
        return changed

    # -------------------------------------------------------- generate_early
    def _use_slot_data(self, slot: Dict[str, Any]) -> None:
        """Rebuild this world exactly as the seed was generated (Universal Tracker), from its slot data."""
        for name in self.SLOT_OPTIONS:
            if name in slot:
                getattr(self.options, name).value = int(slot[name])
        self.seed_collectibles = self._collectible_items_in_seed()
        if "requirements" in slot:  # older seeds don't have it: then the tables in data.py are used
            self.mask_reqs = {KEY_TO_LEVEL[k].name: list(v.get("masks", [])) for k, v in slot["requirements"].items()}
            self.char_reqs = {KEY_TO_LEVEL[k].name: list(v.get("characters", []))
                              for k, v in slot["requirements"].items()}
        self.node_to_level = dict(slot["shuffle"])
        self.level_to_node = {v: k for k, v in self.node_to_level.items()}
        self.locks = {k: {kind: int(n) for kind, n in v.items()} for k, v in slot.get("locks", {}).items()}
        fb = slot.get("final_boss", {})
        self.final_needs_passes = bool(fb.get("passes", True))
        self.final_gems = int(fb.get("gems", 0))
        self.final_relics = int(fb.get("relics", 0))
        # Items handed out at the start of the real seed come from the server as received items, so nothing is
        # given or placed early here.
        self.early_plan = []

    def generate_early(self) -> None:
        rnd = self.random
        slot = getattr(self.multiworld, "re_gen_passthrough", {}).get(self.game)
        if slot:
            self._use_slot_data(slot)
            return
        self.seed_collectibles = self._collectible_items_in_seed()

        # 1. SHUFFLE: the 38 non-boss levels over the 38 non-boss nodes (always on). Bosses stay.
        non_boss_keys = [GAME_KEYS[lv.name] for lv in LEVELS if not lv.is_boss]
        #    Nodes are listed in story order, so with a difficulty curve the levels are sorted by
        #    difficulty (plus a random spread) and laid over the nodes from first to last.
        spread = CURVE_SPREAD.get(int(self.options.difficulty_curve.value))
        levels = list(non_boss_keys)
        for _ in range(50):
            if spread is None:
                rnd.shuffle(levels)
            else:
                levels = sorted(non_boss_keys, key=lambda k: level_difficulty(KEY_TO_LEVEL[k].name)
                                + rnd.uniform(0, spread))
            on_start = [levels[non_boss_keys.index(k)] for k in START_NODES]
            # Character levels need a character item; allow them on a starting node only rarely
            if all(not LEVEL_CHARACTER_REQUIREMENTS.get(KEY_TO_LEVEL[k].name)
                   or rnd.random() < B_LEVEL_ON_START_CHANCE for k in on_start):
                break
        self.node_to_level: Dict[str, str] = dict(zip(non_boss_keys, levels))
        for lv in LEVELS:
            if lv.is_boss:
                self.node_to_level[GAME_KEYS[lv.name]] = GAME_KEYS[lv.name]
        self.level_to_node: Dict[str, str] = {v: k for k, v in self.node_to_level.items()}

        # A level on a starting node that needs items (mask / character): give them at the start.
        for node in START_NODES:
            lv = KEY_TO_LEVEL[self.node_to_level[node]]
            for name in self._items_needed_for(lv.name):
                self.multiworld.push_precollected(self.create_item(name))

        # 2. LOCKS: random gem / relic / tape requirements per level (not on the starting nodes,
        #    not on the final boss, which has its own requirement). Then the EARLY PASSES: N. Sanity Island has
        #    only two levels (~20 checks), too few for Archipelago to place everything reliably, so two random
        #    Dimension Passes are placed in checks reachable from the start.
        #    Progressive locks need to know which dimensions open first, so there the early plan comes first.
        pools = {"gems": len(self._group_names("gem")), "relics": len(self._group_names("relic")),
                 "tapes": len(self._group_names("tape")), "nsane": len(self._group_names("nsane"))}
        self.locks: Dict[str, Dict[str, int]] = {}
        if int(self.options.lock_scaling.value) == 1:
            # a first plan (no locks yet) says which dimensions open first; the locks are sized along that order;
            # then the real plan runs with the locks in place, keeping those dimensions first (and adding one
            # more if the locks left the start too tight). If it does add one, the locks are sized again along the
            # final order (each level has its own random numbers, so levels that kept their place keep their lock).
            lock_seed = self.random.getrandbits(64)
            self._plan_early_progress(dry=True)
            first_dims, keep = list(self.early_dims), set(self.early_open_levels)
            self._make_locks_progressive(pools, lock_seed, keep)
            self._plan_early_progress(prefer_dims=first_dims)
            if self.early_dims != first_dims:
                self.locks = {}
                self._make_locks_progressive(pools, lock_seed, keep | self.early_open_levels)
        else:
            self._make_locks_classic(pools)
            self._plan_early_progress()

        # 3. FINAL BOSS requirement
        mode = int(self.options.final_boss_requirement.value)
        self.final_needs_passes = mode in (0, 2)
        self.final_gems = min(int(self.options.final_boss_gems.value), pools["gems"]) if mode in (1, 2) else 0
        self.final_relics = min(int(self.options.final_boss_relics.value), pools["relics"]) if mode in (1, 2) else 0
        if mode == 1 and not self.final_gems and not self.final_relics:
            # "gems and relics" with nothing to count (gem / relic checks off, or both numbers 0): the final boss
            # would need only its node's pass, so the goal could come very early. Fall back to the passes
            # (code review 2026-11-30; owner agreed).
            logging.warning(f"Crash 4 (player {self.player}): the final boss requirement counts no gems or relics "
                            f"in this seed, so it needs every dimension pass instead.")
            self.final_needs_passes = True

    def _make_locks_classic(self, pools: Dict[str, int]) -> None:
        """Classic locks: each level may get a lock of any size up to the strictness maximum, wherever it is."""
        rnd = self.random
        chance, share = STRICTNESS[int(self.options.lock_strictness.value)]
        for lv in LEVELS:
            key = GAME_KEYS[lv.name]
            if lv.name == FINAL_LEVEL or self.level_to_node[key] in START_NODES:
                continue
            if rnd.random() >= chance:
                continue
            kind = self._pick_lock_kind([k for k in LOCK_KINDS if pools[k] > 0 and int(pools[k] * share) >= 1])
            if kind:
                self.locks[key] = {kind: rnd.randint(1, max(1, int(pools[kind] * share)))}

    def _walk_order(self) -> List[str]:
        """Map nodes (not the starting ones) in the order they are likely opened: the dimensions the early plan
        opens first, then the rest in story order; inside a dimension, story order."""
        story = [GAME_KEYS[lv.name] for lv in LEVELS]      # node keys are level keys in story order
        first_dims = list(getattr(self, "early_dims", []))
        def rank(node: str):
            d = dimension_number(node)
            return (first_dims.index(d) if d in first_dims else len(first_dims) + d, story.index(node))
        return sorted((n for n in self.node_to_level if n not in START_NODES), key=rank)

    def _make_locks_progressive(self, pools: Dict[str, int], seed: int, keep_open: Set[str]) -> None:
        """Progressive locks (idea from the Crash Team Racing world). Walk the map in the likely play order and
        keep a running count of the gems / relics / tapes whose checks could have been done so far. A level that
        gets a lock asks for part of that count (LOCK_PROGRESS_SHARE, sometimes cut to 60%), never more than the
        stage cap. Then its own checks join the count. So a lock never asks for more than the levels before it
        could give, and locks grow as the game goes on. The levels in keep_open (the early plan relies on them)
        stay unlocked. Each level draws from its own random generator (from seed), so its lock only changes when
        its place in the walk does."""
        strictness = int(self.options.lock_strictness.value)
        chance, share = STRICTNESS[strictness]
        if chance <= 0:
            return
        progress_share = LOCK_PROGRESS_SHARE[strictness]
        have = {k: 0 for k in LOCK_KINDS}
        for node in START_NODES:
            for k, n in self._level_lock_supply(KEY_TO_LEVEL[self.node_to_level[node]]).items():
                have[k] += n
        order = self._walk_order()
        for pos, node in enumerate(order):
            key = self.node_to_level[node]
            lv = KEY_TO_LEVEL[key]
            rnd = random.Random(f"{seed}-{key}")
            if lv.name != FINAL_LEVEL and key not in keep_open and rnd.random() < chance:
                stage = 1 + pos * LOCK_STAGES // len(order)
                caps = {k: math.ceil(pools[k] * share * stage / LOCK_STAGES) for k in LOCK_KINDS}
                kind = self._pick_lock_kind([k for k in LOCK_KINDS if have[k] > 0 and caps[k] >= 1], rnd)
                if kind:
                    need = have[kind] * progress_share
                    if rnd.random() < LOCK_SOFTEN_CHANCE:
                        need *= LOCK_SOFTEN_TO
                    self.locks[key] = {kind: max(1, min(math.ceil(need), caps[kind], have[kind]))}
            for k, n in self._level_lock_supply(lv).items():
                have[k] += n

    def _plan_early_progress(self, dry: bool = False, prefer_dims: Optional[List[int]] = None) -> None:
        """Make sure the game can get going. At the start only the two N. Sanity Island nodes are playable
        (~20 checks, or just 2 with gems/tapes/relics off). Two dimensions are opened early (their passes go in
        those first checks), and each must contain a level that can really be played: one with no lock whose
        masks/characters are owned. If a dimension has none, the cheapest level's missing items go early too.
        Anything that doesn't fit in the first checks is given at the start instead.
        dry: only work out the plan (early_dims / early_open_levels), hand nothing out.
        prefer_dims: open these dimensions first, in this order (the progressive locks were sized for it)."""
        rnd = self.random
        owned = {i.name for i in self.multiworld.precollected_items.get(self.player, [])}
        early: List[str] = []

        def playable(lv: Level, have: Set[str]) -> int:
            """How many of a level's checks can be played with these items: its N. Verted checks need the N. Verted
            Pass (Branch 2, from the Branch 1 code review #12: they were counted as playable from the start)."""
            locs = self._level_locations(lv)
            if NVERTED_PASS not in have:
                locs = [n for n in locs if "(N. Verted)" not in n]
            return len(locs)

        capacity = sum(playable(KEY_TO_LEVEL[self.node_to_level[n]], owned) for n in START_NODES)
        # dimensions opened early, in order (progressive locks walk these first)
        self.early_dims: List[int] = []
        self.early_open_levels: Set[str] = set()  # the playable level the plan found in each (kept unlocked)

        def missing_for(lv: Level) -> List[str]:
            return [n for n in self._items_needed_for(lv.name) if n not in owned and n not in early]

        def cheapest(nodes: List[str]):
            """(missing items, level) for the easiest unlocked level on these nodes, or None."""
            best = None
            for node in nodes:
                lv = KEY_TO_LEVEL[self.node_to_level[node]]
                if lv.name == FINAL_LEVEL or GAME_KEYS[lv.name] in self.locks:
                    continue
                miss = missing_for(lv)
                if best is None or len(miss) < len(best[0]):
                    best = (miss, lv)
            return best

        nodes_by_dim: Dict[int, List[str]] = {}
        for node in self.node_to_level:
            nodes_by_dim.setdefault(dimension_number(node), []).append(node)

        if self.options.shuffle_dimensions:
            dims = [i for i, d in enumerate(DIMENSIONS, start=1) if d != STARTING_DIMENSION]
            rnd.shuffle(dims)
            def free_checks(i: int) -> int:
                """Checks in dimension i playable right away (unlocked levels whose items are owned)."""
                total = 0
                for node in nodes_by_dim[i]:
                    lv = KEY_TO_LEVEL[self.node_to_level[node]]
                    if lv.name != FINAL_LEVEL and GAME_KEYS[lv.name] not in self.locks and not missing_for(lv):
                        total += playable(lv, owned | set(early))
                return total
            # dimensions that already have a playable level first, then the cheapest ones; among equals the one
            # that opens the most checks (more room early, without needing more passes). Ties stay random.
            dims.sort(key=lambda i: (len((cheapest(nodes_by_dim[i]) or ([0] * 99, None))[0]), -free_checks(i)))
            if prefer_dims:
                dims = list(prefer_dims) + [i for i in dims if i not in prefer_dims]
            def open_checks() -> int:
                """Checks playable with the start items + the early plan (counting only unlocked levels)."""
                have = owned | set(early)
                total = 0
                for node, key in self.node_to_level.items():
                    d = dimension_number(node)
                    if d != 1 and dimension_pass_name(DIMENSIONS[d - 1]) not in have:
                        continue
                    lv = KEY_TO_LEVEL[key]
                    if lv.name == FINAL_LEVEL or key in self.locks:
                        continue
                    if all(n in have for n in self._items_needed_for(lv.name)):
                        total += playable(lv, have)
                return total

            # at least two dimensions, more while fewer than the target number of checks are playable. Hard locks
            # lock most levels, so the start needs more room there (else ~1 seed in 40 could not be filled).
            target = EARLY_OPEN_CHECKS_HARD_LOCKS if int(self.options.lock_strictness.value) >= 3 else EARLY_OPEN_CHECKS
            for n, i in enumerate(dims):
                have_open = open_checks()
                if n >= 2 and (have_open >= target
                               or (len(early) >= capacity and have_open >= EARLY_MIN_CHECKS)):
                    break
                early.append(dimension_pass_name(DIMENSIONS[i - 1]))
                self.early_dims.append(i)
                found = cheapest(nodes_by_dim[i])
                if found:
                    early += found[0]
                    self.early_open_levels.add(GAME_KEYS[found[1].name])
        else:
            # every dimension is open: just make sure some level beyond the start can be played
            others = [n for n in self.node_to_level if n not in START_NODES]
            found = cheapest(others)
            if found:
                early += found[0]
                self.early_open_levels.add(GAME_KEYS[found[1].name])

        early = list(dict.fromkeys(early))  # keep order, drop repeats
        if dry:
            return
        room = capacity
        placed = self.multiworld.early_items.setdefault(self.player, {})
        for name in early[:room]:
            placed[name] = 1
        for name in early[room:]:            # no room left: hand it over at the start
            self.multiworld.push_precollected(self.create_item(name))
        self.early_plan = early

    # -------------------------------------------------------- generation
    def create_item(self, name: str) -> Crash4Item:
        data = ITEM_TABLE[name]
        classification = data.classification
        # A mask / character only matters to logic once some level requires it.
        if name in self._needed_mask_and_char_items():
            classification = ItemClassification.progression
        # A gem / relic / tape / N. Sane item only matters when this seed COUNTS its kind (a lock, or the final
        # boss). Otherwise it is filler: not shown as important to other players or in hints, and Archipelago
        # can put it anywhere, excluded locations too (code review 2026-11-29, M6; owner agreed).
        if name in COLLECTIBLES and not self._kind_counted(GROUP_TO_KIND.get(COLLECTIBLES[name].group)):
            classification = ItemClassification.filler
        return Crash4Item(name, classification, data.code, self.player)

    def _kind_counted(self, kind: Optional[str]) -> bool:
        """Does any lock or the final boss count this kind in this seed? (Before the locks exist: yes, to be safe.)"""
        locks = getattr(self, "locks", None)
        if kind is None or locks is None:
            return True
        if any(kind in lock for lock in locks.values()):
            return True
        return (kind == "gems" and bool(getattr(self, "final_gems", 0))) or \
            (kind == "relics" and bool(getattr(self, "final_relics", 0)))

    def _needed_mask_and_char_items(self) -> Set[str]:
        """Masks and characters some level requires. Worked out once, the first time an item is made (it used to be
        rebuilt for each of the ~700 items, code review 2026-11-29); the requirements are fixed by then."""
        cached = getattr(self, "_needed_items_cache", None)
        if cached is None:
            cached = {mask_item_name(m) for ms in self._mask_reqs().values() for m in ms}
            cached |= {character_item_name(c) for cs in self._char_reqs().values() for c in cs}
            self._needed_items_cache = cached
        return cached

    def get_filler_item_name(self) -> str:
        """Trap Percentage decides extra or trap; Extra Weights / Trap Weights decide which one (owner 2026-11-30).
        All weights 0: the plain Wumpa Bundle / Wumpa Drain Trap, so a seed never fails over the weights."""
        if self.random.randrange(100) < self.options.trap_percentage.value:
            names, weights, fallback = ACTIVE_TRAPS, self.options.trap_weights.value, "Wumpa Drain Trap"
        else:
            names, weights, fallback = list(FILLER_ITEMS), self.options.extra_weights.value, "Wumpa Bundle"
        w = [max(0, int(weights.get(n, 0))) for n in names]
        if not any(w):
            return fallback
        return self.random.choices(names, weights=w)[0]

    def _level_rule(self, lv: Level):
        """What playing this level needs, on top of reaching its node: its own items + its random lock."""
        player = self.player
        items = self._items_needed_for(lv.name)
        lock = self.locks.get(GAME_KEYS[lv.name], {})
        parts = [lambda state, n=n: state.has(n, player) for n in items]
        for kind, need in lock.items():
            parts.append(self._count_rule(kind, need, player))
        if lv.name == FINAL_LEVEL:
            if self.final_needs_passes:
                names = [FINAL_BOSS_PASS]
                if self.options.shuffle_dimensions:
                    names += [dimension_pass_name(d) for d in DIMENSIONS if d != STARTING_DIMENSION]
                parts += [lambda state, n=n: state.has(n, player) for n in names]
            if self.final_gems:
                parts.append(self._count_rule("gems", self.final_gems, player))
            if self.final_relics:
                parts.append(self._count_rule("relics", self.final_relics, player))
        return lambda state: all(p(state) for p in parts)

    def create_regions(self) -> None:
        player = self.player
        mw = self.multiworld

        menu = Region("Menu", player, mw)
        mw.regions.append(menu)

        # One region per dimension (the NODES of that dimension), one per level.
        dim_regions: Dict[int, Region] = {}
        for i, dim in enumerate(DIMENSIONS, start=1):
            region = Region(dim, player, mw)
            mw.regions.append(region)
            dim_regions[i] = region
            if dim == STARTING_DIMENSION or not self.options.shuffle_dimensions:
                menu.connect(region, f"Menu -> {dim}")
            else:
                pass_name = dimension_pass_name(dim)
                menu.connect(region, f"Menu -> {dim}", lambda state, n=pass_name: state.has(n, player))

        self.level_regions: Dict[str, Region] = {}
        for lv in LEVELS:
            region = Region(lv.name, player, mw)
            for loc_name in self._level_locations(lv):
                region.locations.append(Crash4Location(player, loc_name, ALL_LOCATIONS[loc_name].code, region))
            mw.regions.append(region)
            self.level_regions[lv.name] = region
            node = self.level_to_node[GAME_KEYS[lv.name]]
            dim_regions[dimension_number(node)].connect(region, f"{node} -> {lv.name}", self._level_rule(lv))

        victory = Crash4Location(player, "Beat the Game", None, self.level_regions[FINAL_LEVEL])
        victory.place_locked_item(Crash4Item("Victory", ItemClassification.progression, None, player))
        self.level_regions[FINAL_LEVEL].locations.append(victory)

        # (N. Verted: no event any more. Since 2026-11-30 the item N. Verted Pass opens it; see set_rules.)

    def set_rules(self) -> None:
        player = self.player
        for lv in LEVELS:
            for loc_name in self._level_locations(lv):
                if "(N. Verted)" in loc_name:
                    add_rule(self.multiworld.get_location(loc_name, player),
                             lambda state: state.has(NVERTED_PASS, player))
        self.multiworld.completion_condition[player] = lambda state: state.has("Victory", player)
        self._keep_key_items_off_start()

    def _keep_key_items_off_start(self) -> None:
        """The two starting levels may only hold the key items the early plan put there (passes, masks, characters,
        Final Boss Pass, N. Verted Pass). Every other key item has to be found further out, so the start doesn't hand
        out half the game (decided 2026-11-27). Items for other games, collectibles and filler can still go there."""
        player = self.player
        key = {dimension_pass_name(d) for d in DIMENSIONS} | {mask_item_name(m) for m in MASKS} \
            | {character_item_name(c) for c in CHARACTERS} | {FINAL_BOSS_PASS, NVERTED_PASS}
        allowed = set(getattr(self, "early_plan", []))
        start_levels = {KEY_TO_LEVEL[self.node_to_level[n]].name for n in START_NODES}
        for lv_name in start_levels:
            for loc_name in self._level_locations(LEVEL_BY_NAME[lv_name]):
                add_item_rule(self.multiworld.get_location(loc_name, player),
                              lambda item: item.player != player or item.name not in key or item.name in allowed)

    def create_items(self) -> None:
        opts = self.options
        pool: List[Crash4Item] = []
        precollected = {i.name for i in self.multiworld.precollected_items.get(self.player, [])} \
            if hasattr(self.multiworld, "precollected_items") else set()
        if opts.shuffle_dimensions:
            pool += [self.create_item(dimension_pass_name(d)) for d in DIMENSIONS
                     if d != STARTING_DIMENSION and dimension_pass_name(d) not in precollected]
        if self.final_needs_passes:
            pool.append(self.create_item(FINAL_BOSS_PASS))
        if opts.shuffle_masks:
            pool += [self.create_item(mask_item_name(m)) for m in MASKS if mask_item_name(m) not in precollected]
        if opts.shuffle_characters:
            pool += [self.create_item(character_item_name(c)) for c in CHARACTERS
                     if character_item_name(c) not in precollected]
        pool += [self.create_item(n) for n in self.seed_collectibles]
        pool.append(self.create_item(TRIPLE_SPIN))            # an item you keep (Branch 1, owner 2026-11-30)
        if opts.include_nverted:
            pool.append(self.create_item(NVERTED_PASS))     # opens N. Verted; every N. Verted check needs it

        total_locations = sum(1 for loc in self.multiworld.get_locations(self.player)
                              if loc.address is not None)
        if len(pool) > total_locations:
            raise OptionError(f"Crash 4 (player {self.player}): {len(pool)} items but only {total_locations} "
                              f"locations. Turn on more checks (gems, tapes, relics) or shuffle fewer items.")
        while len(pool) < total_locations:
            pool.append(self.create_item(self.get_filler_item_name()))
        self.multiworld.itempool += pool

    def fill_slot_data(self) -> Dict[str, Any]:
        o = self.options
        return {
            "death_link": bool(o.death_link),
            "show_level_items": bool(o.show_level_items),
            "include_gems": bool(o.include_gems),
            "include_wumpa_gems": bool(o.include_wumpa_gems),
            "include_nverted": bool(o.include_nverted),
            # N. Verted opens with the item N. Verted Pass, not by beating N. Brio (seeds from 2026-11-30 on; the
            # mod keeps the old way for older seeds, which do not have this key)
            "nverted_item": True,
            # the triple spin is an item too (seeds from 2026-11-30 on): the mod keeps the save's triple spin in step
            # with it (older seeds leave the game's own triple spin alone)
            "triple_spin_item": True,
            "include_tapes": bool(o.include_tapes),
            "include_nsane": bool(o.include_nsane),
            "relic_checks": int(o.relic_checks.value),  # 0 none, 1 sapphire, 2 +gold, 3 +platinum, 4 +developer
            "shuffle_dimensions": bool(o.shuffle_dimensions),
            "shuffle_masks": bool(o.shuffle_masks),
            "shuffle_characters": bool(o.shuffle_characters),
            # map node -> level shown there (game keys, e.g. "3-1" -> "7-2")
            "shuffle": dict(self.node_to_level),
            # level -> lock, e.g. "7-2" -> {"gems": 5}
            "locks": {k: dict(v) for k, v in self.locks.items()},
            # level -> masks / characters it needs, e.g. "6-1B" -> {"masks": [...], "characters": ["Cortex"]}
            "requirements": {GAME_KEYS[lv.name]: {"masks": list(self._mask_reqs().get(lv.name, [])),
                                                   "characters": list(self._char_reqs().get(lv.name, []))}
                             for lv in LEVELS
                             if self._mask_reqs().get(lv.name) or self._char_reqs().get(lv.name)},
            "final_boss": {"passes": self.final_needs_passes, "gems": self.final_gems,
                           "relics": self.final_relics},
        }
