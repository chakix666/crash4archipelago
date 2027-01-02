"""Archipelago world for Crash Bandicoot 4: It's About Time.

Generation side only: decides which items sit in which locations and what is
required to reach each location. The part that talks to the running game is the
UE4SS Lua mod (mod/) plus the client in client.py.

How the world is modelled (Branch 2 design, docs/branches/archipelago-updates.md; see also docs/DESIGN.md):
  * The map has fixed NODES ("2-1", "3-1B", "4-BOSS" ...). N. Sanity Island (2 nodes) is open from the start.
    With Dimension Passes "progressive", the other nine dimensions open one by one in an order picked per seed:
    the n-th Progressive Dimension Pass opens the n-th of them. With "open", every dimension is open.
  * The seed SHUFFLES the 38 non-boss levels over the 38 non-boss nodes; bosses stay on their own nodes. With a
    difficulty curve, easier levels go to the nodes that open first.
  * Every level except the two starting ones and the final boss gets a LOCK: a number of tokens of one kind
    (gems, N. Verted gems, any gem, Sapphire / Gold / any relic, tapes, N. Sane Relics), sized on what the levels
    opened before it could give (65%), dimension by dimension, in waves inside a dimension.
  * Tokens (gems, relics, N. Sane Relics, tapes) are ITEMS, one per location, tied to their level.
  * Goal: beat the final boss (The Past Unmasked), which opens with enough Progressive Final Boss Keys.
"""
import math
import random
from typing import Any, Dict, List, Set

from BaseClasses import ItemClassification, Region, Tutorial
from Options import OptionError
from worlds.AutoWorld import WebWorld, World
from worlds.generic.Rules import add_rule

from .data import (CHARACTERS, DIMENSIONS, FINAL_LEVEL, GAME_KEYS, LEVEL_CHARACTER_REQUIREMENTS,
                   LEVEL_MASK_REQUIREMENTS, LEVELS, MASKS, RELIC_TIERS, level_difficulty, START_NODES,
                   STARTING_DIMENSION, Level, dimension_number)
from .items import (ACTIVE_TRAPS, COLLECTIBLES, FILLER_ITEMS, FINAL_BOSS_KEY, ITEM_GROUPS, ITEM_NAME_TO_ID,
                    ITEM_TABLE, NVERTED_PASS, PROGRESSIVE_PASS, TRIPLE_SPIN, Crash4Item, character_item_name,
                    collectible_item_name, mask_item_name, relic_tier)
from .locations import (ALL_LOCATIONS, LOCATION_NAME_TO_ID, Crash4Location,
                        locations_for_level)
from .options import OPTION_GROUPS, OPTION_PRESETS, Crash4Options

try:  # Launcher integration; harmless if the launcher API changes.
    from worlds.LauncherComponents import Component, Type, components, launch_subprocess

    def _launch_client(*args: str) -> None:
        from .client import launch
        launch_subprocess(launch, name="Crash4Client", args=args)

    # supports_uri + game_name: the website's slot links (archipelago://...?game=Crash%20Bandicoot%204) open this
    # client through the Launcher.
    components.append(Component("Crash Bandicoot 4 Client", func=_launch_client, component_type=Type.CLIENT,
                                game_name="Crash Bandicoot 4", supports_uri=True))
except ImportError:  # pragma: no cover  (no launcher here: the tests' stand-ins, a bare generator)
    pass
except Exception:  # pragma: no cover
    # said, not hidden: otherwise the client would just be missing from the launcher
    import logging
    logging.getLogger(__name__).warning("Crash 4: could not add the client to the launcher", exc_info=True)


# --------------------------------------------------------------------------------------------- the design's numbers
# (the research: docs/branches/archipelago-updates.md)
# A lock asks for this share of the tokens of its kind that the levels before it are expected to hold (65% had the
# most seeds in 3-5 h and still left room to skip levels), and never fewer than LOCK_MIN.
LOCK_SHARE = 0.65
LOCK_MIN = 2
# Inside a dimension the levels are cut into waves (map order); wave 1 is sized on everything before the dimension,
# each later wave also counts the waves before it. By the dimension's number of lockable levels (bosses counted).
WAVES_BY_SIZE = {1: [1], 2: [1, 1], 3: [1, 1, 2], 4: [1, 1, 2], 5: [1, 2, 2], 6: [1, 2, 3]}
# The kinds a lock can ask for, all equally likely (a kind the seed doesn't have is skipped; "any gem" only when the
# seed has both gem kinds, "any relic" only with two or more relic tiers, so no kind is the same as another).
LOCK_KINDS = ("gems", "nvgems", "anygems", "sapphire", "gold", "relics", "tapes", "nsane")
# Running counts kept in the CollectionState (see collect / remove), so a lock asking for 30 gems does not add up
# hundreds of item counts every time Archipelago checks it.
COUNTER = {kind: f"_crash4_count_{kind}" for kind in LOCK_KINDS}
# Difficulty curve: random spread added to each level's rating (1.0..10.0) before sorting (2 easy, 3 balanced).
CURVE_SPREAD = {2: 2.0, 3: 20.0}
# How often a character level may stay on a starting node (only when characters are shuffled: hidden for now).
B_LEVEL_ON_START_CHANCE = 0.2

KEY_TO_LEVEL: Dict[str, Level] = {GAME_KEYS[lv.name]: lv for lv in LEVELS}
FINAL_KEY = GAME_KEYS[FINAL_LEVEL]


def token_kinds(name: str) -> List[str]:
    """Every lock kind one token counts for: a gem counts as "gems" and "anygems", a Gold relic as "gold" and
    "relics", and so on. Empty for anything that is not a token."""
    c = COLLECTIBLES.get(name)
    if c is None:
        return []
    if c.group == "gem":
        return ["gems", "anygems"]
    if c.group == "nvgem":
        return ["nvgems", "anygems"]
    if c.group == "relic":
        tier = relic_tier(name)
        return ["relics"] + (["sapphire"] if tier == "Sapphire" else ["gold"] if tier == "Gold" else [])
    if c.group == "tape":
        return ["tapes"]
    if c.group == "nsane":
        return ["nsane"]
    return []


def wave_sizes(n: int) -> List[int]:
    return list(WAVES_BY_SIZE.get(n, [1, 2, n - 3]))


class Crash4WebWorld(WebWorld):
    theme = "ocean"
    bug_report_page = "https://github.com/chakix666/crash4archipelago/issues"
    tutorials = [Tutorial(
        "Multiworld Setup Guide",
        "How to install the Crash 4 UE4SS mod and connect it to an Archipelago multiworld.",
        "English", "setup_en.md", "setup/en", ["Chaki"])]
    option_groups = OPTION_GROUPS
    options_presets = OPTION_PRESETS


def _location_groups() -> Dict[str, Set[str]]:
    """Location groups: one per level, one per kind of check, and the bosses."""
    groups: Dict[str, Set[str]] = {}
    for name, data in ALL_LOCATIONS.items():
        groups.setdefault(data.level, set()).add(name)
        check, nverted = data.check, data.nverted
        if check == "Clear":
            groups.setdefault("N. Verted Clears" if nverted else "Clears", set()).add(name)
        elif data.kind in ("gem", "nv_gem"):
            groups.setdefault("N. Verted Gems" if nverted else "Gems", set()).add(name)
            label = check if check.endswith("Gem") else f"{check} Gem"
            groups.setdefault(f"{label}s", set()).add(name)
        elif data.kind == "tape":
            groups.setdefault("Flashback Tapes", set()).add(name)
        elif data.kind == "nsane":
            groups.setdefault("N. Sane Relics", set()).add(name)
        elif data.kind == "relic":
            groups.setdefault(f"{check}s", set()).add(name)
    groups["Bosses"] = {f"{lv.name} - Clear" for lv in LEVELS if lv.is_boss}
    return groups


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
    location_name_groups = _location_groups()

    # Universal Tracker: it rebuilds this world from the seed's slot data (see generate_early), so it needs no YAML.
    ut_can_gen_without_yaml = True

    # Options that are stored in slot data, so a regenerated world (Universal Tracker) uses the seed's values.
    SLOT_OPTIONS = ("include_gems", "include_wumpa_gems", "include_nverted", "include_tapes", "include_nsane",
                    "relic_checks", "dimension_passes", "difficulty_curve", "level_locks", "shuffle_masks",
                    "shuffle_characters", "death_link", "show_level_items")
    # what decides the extras and traps in the item pool: Universal Tracker rebuilds
    # the pool with them too. Not read by the mod.
    FILLER_OPTIONS = ("trap_percentage", "extra_weights", "trap_weights")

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
        return tuple(RELIC_TIERS[:int(self.options.relic_checks.value)])

    def _triple_spin_logic(self) -> bool:
        """Platinum / Developer relic checks are in the seed: the generator counts on them only after Triple Spin."""
        return int(self.options.relic_checks.value) >= 3

    def _progressive(self) -> bool:
        return int(self.options.dimension_passes.value) == 1

    def _level_locations(self, lv: Level) -> List[str]:
        o = self.options
        return locations_for_level(lv, bool(o.include_gems), bool(o.include_nverted),
                                   bool(o.include_tapes), self._relic_tiers(),
                                   bool(o.include_nsane), bool(o.include_wumpa_gems))

    def _items_needed_for(self, level_name: str) -> List[str]:
        """Items a level itself always needs: its masks and its character(s) (only when those are shuffled: hidden
        options, off for now)."""
        names: List[str] = []
        if self.options.shuffle_masks:
            names += [mask_item_name(m) for m in self._mask_reqs().get(level_name, [])]
        if self.options.shuffle_characters:
            names += [character_item_name(c) for c in self._char_reqs().get(level_name, [])]
        return names

    def _level_collectibles(self, lv: Level) -> List[str]:
        """The token items that belong to one level's locations."""
        return [collectible_item_name(lv, ALL_LOCATIONS[loc].num) for loc in self._level_locations(lv)
                if ALL_LOCATIONS[loc].kind not in ("clear", "nv_clear")]   # clears are locations only

    def _collectible_items_in_seed(self) -> List[str]:
        """The token items of this seed: one per gem / relic / N. Sane / tape location."""
        return [n for lv in LEVELS for n in self._level_collectibles(lv)]

    def _token_pool(self) -> Dict[str, int]:
        """How many tokens of each lock kind this seed holds."""
        pool = {k: 0 for k in LOCK_KINDS}
        for n in self.seed_collectibles:
            for k in token_kinds(n):
                pool[k] += 1
        return pool

    def _lock_kinds(self, pool: Dict[str, int]) -> List[str]:
        """The lock kinds this seed can use: no kind missing from the seed, none that is the same as another."""
        kinds = [k for k in LOCK_KINDS if pool[k] > 0]
        if not (pool["gems"] and pool["nvgems"]):
            kinds = [k for k in kinds if k != "anygems"]
        if len(self._relic_tiers()) < 2:
            kinds = [k for k in kinds if k != "relics"]
        return kinds

    @staticmethod
    def _count_rule(kind: str, need: int, player: int):
        """At least `need` tokens of a kind: one look at the running count (see collect)."""
        name = COUNTER[kind]
        return lambda state: state.has(name, player, need)

    def _counts(self, item) -> List[str]:
        """The lock kinds this item adds to. Only progression items count: Archipelago's rule is that other items
        never change the logic (a token kind no lock asks for is useful, and counting it would change nothing)."""
        if item.player != self.player or not item.advancement:
            return []
        return token_kinds(item.name)

    def collect(self, state, item) -> bool:
        """Keep the running token counts (see COUNTER) up to date."""
        changed = super().collect(state, item)
        kinds = self._counts(item)
        if kinds:
            for k in kinds:
                state.prog_items[self.player][COUNTER[k]] += 1
            return True
        return changed

    def remove(self, state, item) -> bool:
        changed = super().remove(state, item)
        kinds = self._counts(item)
        if kinds:
            counts = state.prog_items[self.player]
            for k in kinds:
                counts[COUNTER[k]] -= 1
                if counts[COUNTER[k]] < 1:
                    del counts[COUNTER[k]]
            return True
        return changed

    # -------------------------------------------------------- generate_early
    def _use_slot_data(self, slot: Dict[str, Any]) -> None:
        """Rebuild this world exactly as the seed was generated (Universal Tracker), from its slot data."""
        for name in self.SLOT_OPTIONS:
            if name in slot:
                getattr(self.options, name).value = int(slot[name])
        for name in self.FILLER_OPTIONS:  # (older slot data has none: the defaults stay)
            if name in slot:
                value = slot[name]
                getattr(self.options, name).value = ({k: int(n) for k, n in value.items()} if isinstance(value, dict)
                                                     else int(value))
        self.seed_collectibles = self._collectible_items_in_seed()
        if "requirements" in slot:
            self.mask_reqs = {KEY_TO_LEVEL[k].name: list(v.get("masks", [])) for k, v in slot["requirements"].items()}
            self.char_reqs = {KEY_TO_LEVEL[k].name: list(v.get("characters", []))
                              for k, v in slot["requirements"].items()}
        self.node_to_level = dict(slot["shuffle"])
        self.level_to_node = {v: k for k, v in self.node_to_level.items()}
        self.locks = {k: {kind: int(n) for kind, n in v.items()} for k, v in slot.get("locks", {}).items()}
        self.dim_order = [DIMENSIONS.index(d) + 1 for d in slot.get("dimension_order", [])]
        self.dim_rank = {d: i for i, d in enumerate(self.dim_order, start=1)}
        self.map_order = self._map_order()  # (write_spoiler needs it in a rebuilt world too)
        keys = slot.get("final_boss_keys", {})
        self.keys_total = int(keys.get("in_seed", self.options.final_boss_keys.value))
        self.keys_needed = int(keys.get("needed", self.options.final_boss_keys_needed.value))

    def _map_order(self) -> List[str]:
        """The map's nodes in the order the player reaches them: N. Sanity Island first, then each dimension in the
        seed's pass order (node keys are level keys in story order)."""
        story = [GAME_KEYS[lv.name] for lv in LEVELS]
        return list(START_NODES) + sorted(
            (n for n in story if n not in START_NODES),
            key=lambda n: (self.dim_rank.get(dimension_number(n), 0), story.index(n)))

    def generate_early(self) -> None:
        rnd = self.random
        slot = getattr(self.multiworld, "re_gen_passthrough", {}).get(self.game)
        if slot:
            self._use_slot_data(slot)
            return
        self.seed_collectibles = self._collectible_items_in_seed()
        pool = self._token_pool()
        if self.options.level_locks and not self._lock_kinds(pool):
            raise OptionError(f"Crash 4 (player {self.player}): Level Locks need tokens to count, but this seed has "
                              f"none. Turn on Gem Checks, Flashback Tape Checks, Time Trial Relic Checks or N. Sane "
                              f"Relic Checks, or turn Level Locks off.")

        # 1. DIMENSION ORDER: the nine dimensions after N. Sanity Island, in an order picked for this seed. With
        #    progressive passes the n-th pass opens the n-th; with open dimensions the order still decides where
        #    the difficulty curve puts the easier levels and how big the locks are.
        self.dim_order: List[int] = [i for i, d in enumerate(DIMENSIONS, start=1) if d != STARTING_DIMENSION]
        rnd.shuffle(self.dim_order)
        self.dim_rank: Dict[int, int] = {d: i for i, d in enumerate(self.dim_order, start=1)}
        self.map_order: List[str] = self._map_order()

        # 2. SHUFFLE: the 38 non-boss levels over the 38 non-boss nodes; bosses stay on their own nodes. With a
        #    difficulty curve the levels are sorted by rating (plus a random spread) and laid over the nodes in map
        #    order.
        bosses = {GAME_KEYS[lv.name] for lv in LEVELS if lv.is_boss}
        movable = [n for n in self.map_order if n not in bosses]
        spread = CURVE_SPREAD.get(int(self.options.difficulty_curve.value))
        levels = list(movable)
        for _ in range(50):
            if spread is None:
                rnd.shuffle(levels)
            else:
                levels = sorted(movable, key=lambda k: level_difficulty(KEY_TO_LEVEL[k].name)
                                + rnd.uniform(0, spread))
            if not self.options.shuffle_characters:
                break
            # (characters shuffled, hidden for now) character levels may stay on a starting node only rarely
            on_start = levels[:len(START_NODES)]
            if all(not LEVEL_CHARACTER_REQUIREMENTS.get(KEY_TO_LEVEL[k].name)
                   or rnd.random() < B_LEVEL_ON_START_CHANCE for k in on_start):
                break
        self.node_to_level: Dict[str, str] = dict(zip(movable, levels, strict=True))
        for b in bosses:
            self.node_to_level[b] = b
        self.level_to_node: Dict[str, str] = {v: k for k, v in self.node_to_level.items()}

        # A level on a starting node that needs items (mask / character, hidden options): give them at the start.
        for node in START_NODES:
            lv = KEY_TO_LEVEL[self.node_to_level[node]]
            for name in self._items_needed_for(lv.name):
                self.multiworld.push_precollected(self.create_item(name))

        # 3. LOCKS
        self.locks: Dict[str, Dict[str, int]] = {}
        if self.options.level_locks:
            self._make_locks(pool, rnd.getrandbits(64))

        # 4. GOAL: keys
        self.keys_total = int(self.options.final_boss_keys.value)
        self.keys_needed = min(int(self.options.final_boss_keys_needed.value), self.keys_total)

        # 5. EARLY ITEMS: one item gating many checks made seeds fail to generate, so N. Brio's
        #    Potion (all N. Verted checks) and, when Platinum / Developer relics are on, the Triple Spin are
        #    Archipelago "early items": placed among the first checks you can reach (with locks on: the two starting
        #    levels).
        early = self.multiworld.early_items.setdefault(self.player, {})
        if self.options.include_nverted:
            early[NVERTED_PASS] = 1
        if self._triple_spin_logic():
            early[TRIPLE_SPIN] = 1

    def _make_locks(self, pool: Dict[str, int], seed: int) -> None:
        """Locks by dimension. Every level except the starting ones and the final boss is locked. Dimensions are
        taken in the seed's order; inside a dimension the levels (map order) are cut into waves by the dimension's
        size. A level's lock asks for LOCK_SHARE of the tokens of one kind (picked at random) that the levels before
        its wave are expected to hold, worked out from their number of checks and how common the kind is in the seed
        (items are placed at random, so a seed can come out tighter or looser). At least LOCK_MIN; a kind that can't
        reach that here gives way to another, and when none can (a seed with few kinds, early on), the level has no
        lock: one of LOCK_MIN would ask for more than the checks so far can hold. Each level draws from its own
        random generator."""
        total = sum(len(self._level_locations(lv)) for lv in LEVELS)
        density = {k: pool[k] / total for k in LOCK_KINDS}
        kinds = self._lock_kinds(pool)

        def checks(node: str) -> int:
            return len(self._level_locations(KEY_TO_LEVEL[self.node_to_level[node]]))

        earlier = sum(checks(n) for n in START_NODES)
        for d in self.dim_order:
            here = [n for n in self.map_order if dimension_number(n) == d and n != FINAL_KEY]
            start = 0
            for size in wave_sizes(len(here)):
                wave = here[start:start + size]
                need = {k: math.ceil(LOCK_SHARE * earlier * density[k]) for k in kinds}
                for node in wave:
                    key = self.node_to_level[node]
                    rnd = random.Random(f"{seed}-{key}")
                    kind = rnd.choice(kinds)
                    if need[kind] < LOCK_MIN:
                        ok = [k for k in kinds if need[k] >= LOCK_MIN]
                        if not ok:
                            continue
                        kind = rnd.choice(ok)
                    self.locks[key] = {kind: min(need[kind], pool[kind])}
                earlier += sum(checks(n) for n in wave)
                start += size

    # -------------------------------------------------------- generation
    def create_item(self, name: str) -> Crash4Item:
        data = ITEM_TABLE[name]
        classification = data.classification
        # A mask / character only matters to logic once some level requires it (hidden options).
        if name in self._needed_mask_and_char_items():
            classification = ItemClassification.progression
        if name == TRIPLE_SPIN and self._triple_spin_logic():
            classification = ItemClassification.progression
        # A token only matters when this seed COUNTS its kind (a lock): otherwise it is not progression.
        if name in COLLECTIBLES and not any(k in self._counted_kinds() for k in token_kinds(name)):
            classification = ItemClassification.useful
        return Crash4Item(name, classification, data.code, self.player)

    def _counted_kinds(self) -> Set[str]:
        locks = getattr(self, "locks", None)
        if locks is None:
            return set(LOCK_KINDS)   # before the locks exist: everything, to be safe
        return {k for lock in locks.values() for k in lock}

    def _needed_mask_and_char_items(self) -> Set[str]:
        """Masks and characters some level requires, when they are shuffled. Worked out once (the requirements are
        fixed by then)."""
        cached = getattr(self, "_needed_items_cache", None)
        if cached is None:
            cached = set()
            if self.options.shuffle_masks:
                cached |= {mask_item_name(m) for ms in self._mask_reqs().values() for m in ms}
            if self.options.shuffle_characters:
                cached |= {character_item_name(c) for cs in self._char_reqs().values() for c in cs}
            self._needed_items_cache = cached
        return cached

    def get_filler_item_name(self) -> str:
        """Trap Percentage decides extra or trap; Extra Weights / Trap Weights decide which one.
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
        """What playing this level needs, on top of reaching its node: its own items + its lock; the final boss:
        the keys."""
        player = self.player
        items = self._items_needed_for(lv.name)
        lock = self.locks.get(GAME_KEYS[lv.name], {})
        parts = [lambda state, n=n: state.has(n, player) for n in items]
        for kind, need in lock.items():
            parts.append(self._count_rule(kind, need, player))
        if lv.name == FINAL_LEVEL:
            parts.append(lambda state: state.has(FINAL_BOSS_KEY, player, self.keys_needed))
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
            rank = self.dim_rank.get(i, 0)
            if dim == STARTING_DIMENSION or not self._progressive() or not rank:
                menu.connect(region, f"Menu -> {dim}")
            else:
                menu.connect(region, f"Menu -> {dim}", lambda state, n=rank: state.has(PROGRESSIVE_PASS, player, n))

        self.level_regions: Dict[str, Region] = {}
        for lv in LEVELS:
            region = Region(lv.name, player, mw)
            for loc_name in self._level_locations(lv):
                region.locations.append(Crash4Location(player, loc_name, ALL_LOCATIONS[loc_name].code, region))
            mw.regions.append(region)
            self.level_regions[lv.name] = region
            if lv.name == FINAL_LEVEL:
                # the final boss opens with the keys, whichever dimensions are open
                menu.connect(region, f"Menu -> {lv.name}", self._level_rule(lv))
            else:
                node = self.level_to_node[GAME_KEYS[lv.name]]
                dim_regions[dimension_number(node)].connect(region, f"{node} -> {lv.name}", self._level_rule(lv))

        victory = Crash4Location(player, "Beat the Game", None, self.level_regions[FINAL_LEVEL])
        victory.place_locked_item(Crash4Item("Victory", ItemClassification.progression, None, player))
        self.level_regions[FINAL_LEVEL].locations.append(victory)

    def set_rules(self) -> None:
        player = self.player
        tough = {"Platinum Relic", "Developer Relic"}
        for lv in LEVELS:
            for loc_name in self._level_locations(lv):
                data = ALL_LOCATIONS[loc_name]
                if data.nverted:
                    add_rule(self.multiworld.get_location(loc_name, player),
                             lambda state: state.has(NVERTED_PASS, player))
                if self._triple_spin_logic() and data.check in tough:
                    # logic only: the game never blocks the trial
                    add_rule(self.multiworld.get_location(loc_name, player),
                             lambda state: state.has(TRIPLE_SPIN, player))
        self.multiworld.completion_condition[player] = lambda state: state.has("Victory", player)

    def create_items(self) -> None:
        opts = self.options
        pool: List[Crash4Item] = []
        precollected = {i.name for i in self.multiworld.precollected_items.get(self.player, [])}
        if self._progressive():
            pool += [self.create_item(PROGRESSIVE_PASS) for _ in self.dim_order]
        pool += [self.create_item(FINAL_BOSS_KEY) for _ in range(self.keys_total)]
        if opts.shuffle_masks:
            pool += [self.create_item(mask_item_name(m)) for m in MASKS if mask_item_name(m) not in precollected]
        if opts.shuffle_characters:
            pool += [self.create_item(character_item_name(c)) for c in CHARACTERS
                     if character_item_name(c) not in precollected]
        pool += [self.create_item(name) for name in self.seed_collectibles]
        pool.append(self.create_item(TRIPLE_SPIN))
        if opts.include_nverted:
            pool.append(self.create_item(NVERTED_PASS))

        total_locations = sum(1 for loc in self.multiworld.get_locations(self.player)
                              if loc.address is not None)
        if len(pool) > total_locations:
            raise OptionError(f"Crash 4 (player {self.player}): {len(pool)} items but only {total_locations} "
                              f"locations. Turn on more checks (gems, tapes, relics) or lower Final Boss Keys in "
                              f"the Seed.")
        while len(pool) < total_locations:
            pool.append(self.create_item(self.get_filler_item_name()))
        self.multiworld.itempool += pool

    def fill_slot_data(self) -> Dict[str, Any]:
        # the options the mod and Universal Tracker need, as Archipelago gives them (toggles True / False, choices
        # as numbers: relic_checks 0 none .. 4 +developer, dimension_passes 0 open / 1 progressive), then what the
        # world worked out
        return {
            **self.options.as_dict(*self.SLOT_OPTIONS, *self.FILLER_OPTIONS, toggles_as_bools=True),
            "triple_spin_logic": self._triple_spin_logic(),
            # the dimensions after N. Sanity Island, in the order they open (the n-th pass opens the n-th)
            "dimension_order": [DIMENSIONS[d - 1] for d in self.dim_order],
            # map node -> level shown there (game keys, e.g. "3-1" -> "7-2")
            "shuffle": dict(self.node_to_level),
            # level -> lock, e.g. "7-2" -> {"gold": 5}
            "locks": {k: dict(v) for k, v in self.locks.items()},
            # level -> masks / characters it needs (only when shuffled; hidden options)
            "requirements": {GAME_KEYS[lv.name]: {"masks": list(self._mask_reqs().get(lv.name, [])),
                                                   "characters": list(self._char_reqs().get(lv.name, []))}
                             for lv in LEVELS
                             if self._mask_reqs().get(lv.name) or self._char_reqs().get(lv.name)},
            "final_boss_keys": {"in_seed": self.keys_total, "needed": self.keys_needed},
        }

    # -------------------------------------------------------- spoiler log
    def write_spoiler(self, spoiler_handle) -> None:
        """Our own spoiler sections: the pass order, the map, every lock, the early items."""
        name = self.multiworld.get_player_name(self.player)
        w = spoiler_handle.write
        w(f"\n\nCrash Bandicoot 4 ({name})\n")
        if self._progressive():
            w("\nDimension order (the n-th Progressive Dimension Pass opens the n-th):\n")
        else:
            w("\nDimension order (every dimension is open; the order sizes the locks and the difficulty curve):\n")
        w(f"  start: {STARTING_DIMENSION}\n")
        for i, d in enumerate(self.dim_order, start=1):
            w(f"  {i}: {DIMENSIONS[d - 1]}\n")
        w("\nMap (node: level, lock):\n")
        for node in self.map_order:
            lv = KEY_TO_LEVEL[self.node_to_level[node]]
            lock = self.locks.get(GAME_KEYS[lv.name])
            lock_text = ", ".join(f"{n} {k}" for k, n in lock.items()) if lock else (
                f"{self.keys_needed} Progressive Final Boss Keys" if lv.name == FINAL_LEVEL else "no lock")
            w(f"  {node:7} {DIMENSIONS[dimension_number(node) - 1]:22} {lv.name:24} {lock_text}\n")
        early = sorted(self.multiworld.early_items.get(self.player, {}))
        w(f"\nEarly items (among the first checks you can reach): {', '.join(early) if early else 'none'}\n")
        w(f"Goal: {self.keys_needed} of {self.keys_total} Progressive Final Boss Keys, then {FINAL_LEVEL}\n")
