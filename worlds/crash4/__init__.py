"""Archipelago world for Crash Bandicoot 4: It's About Time.

Generation side only: decides which items sit in which locations and what is
required to reach each location. The part that talks to the running game is the
UE4SS Lua mod (mod/) plus the client in client.py.
"""
from typing import Any, Dict, List, Set

from BaseClasses import ItemClassification, Region, Tutorial
from worlds.AutoWorld import WebWorld, World
from worlds.generic.Rules import add_rule, set_rule

from .data import (CHARACTERS, DIMENSIONS, FINAL_LEVEL, LEVEL_CHARACTER_REQUIREMENTS,
                   LEVEL_MASK_REQUIREMENTS, LEVELS, MASKS,
                   NVERTED_UNLOCK_LEVEL, STARTING_DIMENSION, Level, levels_in_dimension)
from .items import (FILLER_ITEMS, ITEM_NAME_TO_ID, ITEM_TABLE, TRAP_ITEMS, Crash4Item,
                    character_item_name, dimension_pass_name, mask_item_name)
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


class Crash4WebWorld(WebWorld):
    theme = "ocean"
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

    # ------------------------------------------------------------ helpers
    def _masks_needed_for(self, level_name: str) -> List[str]:
        if not self.options.shuffle_masks:
            return []
        return LEVEL_MASK_REQUIREMENTS.get(level_name, [])

    def _progression_masks(self) -> Set[str]:
        needed: Set[str] = set()
        for masks in LEVEL_MASK_REQUIREMENTS.values():
            needed.update(masks)
        return needed

    def _character_needed_for(self, level_name: str) -> List[str]:
        if not self.options.shuffle_characters:
            return []
        ch = LEVEL_CHARACTER_REQUIREMENTS.get(level_name)
        return [ch] if ch else []

    def _mask_rule(self, level_name: str):
        """Items a level itself needs (masks and its character). Name kept for history."""
        names = [mask_item_name(m) for m in self._masks_needed_for(level_name)]
        names += [character_item_name(c) for c in self._character_needed_for(level_name)]
        player = self.player
        return lambda state: all(state.has(n, player) for n in names)

    def _level_locations(self, lv: Level) -> List[str]:
        o = self.options
        return locations_for_level(lv, bool(o.include_gems), bool(o.include_nverted),
                                   bool(o.include_tapes), self._relic_tiers(),
                                   bool(o.include_nsane), bool(o.include_wumpa_gems))

    # -------------------------------------------------------- generation
    def create_item(self, name: str) -> Crash4Item:
        data = ITEM_TABLE[name]
        classification = data.classification
        # A mask only matters to logic once some level requires it.
        for mask in MASKS:
            if name == mask_item_name(mask) and mask in self._progression_masks():
                classification = ItemClassification.progression
        if name in CHARACTERS and name in LEVEL_CHARACTER_REQUIREMENTS.values():
            classification = ItemClassification.progression
        return Crash4Item(name, classification, data.code, self.player)

    def get_filler_item_name(self) -> str:
        if self.random.randrange(100) < self.options.trap_percentage.value:
            return self.random.choice(list(TRAP_ITEMS))
        return self.random.choice(list(FILLER_ITEMS))

    def _relic_tiers(self):
        from .data import RELIC_TIERS
        return tuple(RELIC_TIERS[:int(self.options.relic_checks.value)])

    def create_regions(self) -> None:
        player = self.player
        opts = self.options

        menu = Region("Menu", player, self.multiworld)
        self.multiworld.regions.append(menu)

        level_regions: Dict[str, Region] = {}
        for lv in LEVELS:
            region = Region(lv.name, player, self.multiworld)
            names = self._level_locations(lv)
            for loc_name in names:
                loc = Crash4Location(player, loc_name, ALL_LOCATIONS[loc_name].code, region)
                region.locations.append(loc)
            level_regions[lv.name] = region
            self.multiworld.regions.append(region)

        # Victory event sits in the final level.
        victory =Crash4Location(player, "Beat the Game", None, level_regions[FINAL_LEVEL])
        victory.place_locked_item(Crash4Item("Victory", ItemClassification.progression,
                                             None, player))
        level_regions[FINAL_LEVEL].locations.append(victory)

        # --- connections -------------------------------------------------
        prev_dim_last: Region = menu
        for dim in DIMENSIONS:
            dim_levels = levels_in_dimension(dim)
            first = level_regions[dim_levels[0].name]

            if dim == STARTING_DIMENSION:
                menu.connect(first, f"Start -> {dim}")
            elif opts.shuffle_dimensions:
                pass_name = dimension_pass_name(dim)
                menu.connect(first, f"Menu -> {dim}",
                             lambda state, n=pass_name: state.has(n, player))
            else:
                prev_dim_last.connect(first, f"Story -> {dim}")

            # Levels inside a dimension are played in order, so beating level N
            # (which may need a mask) is what opens level N+1.
            for a, b in zip(dim_levels, dim_levels[1:]):
                level_regions[a.name].connect(
                    level_regions[b.name], f"{a.name} -> {b.name}", self._mask_rule(a.name))
            prev_dim_last = level_regions[dim_levels[-1].name]

    def set_rules(self) -> None:
        player = self.player
        opts = self.options
        for lv in LEVELS:
            mask_rule = self._mask_rule(lv.name)
            for loc_name in self._level_locations(lv):
                loc = self.multiworld.get_location(loc_name, player)
                set_rule(loc, mask_rule)
                if "(N. Verted)" in loc_name:
                    add_rule(loc, lambda state: state.can_reach_region(
                        NVERTED_UNLOCK_LEVEL, player))
        self.multiworld.completion_condition[player] = lambda state: state.has("Victory", player)

    def create_items(self) -> None:
        opts = self.options
        pool: List[Crash4Item] = []

        if opts.shuffle_dimensions:
            pool += [self.create_item(dimension_pass_name(d))
                     for d in DIMENSIONS if d != STARTING_DIMENSION]
        if opts.shuffle_masks:
            pool += [self.create_item(mask_item_name(m)) for m in MASKS]
        if opts.shuffle_characters:
            pool += [self.create_item(character_item_name(c)) for c in CHARACTERS]

        total_locations = sum(1 for loc in self.multiworld.get_locations(self.player)
                              if loc.address is not None)
        while len(pool) < total_locations:
            pool.append(self.create_item(self.get_filler_item_name()))
        self.multiworld.itempool += pool

    def fill_slot_data(self) -> Dict[str, Any]:
        o = self.options
        return {
            "death_link": bool(o.death_link),
            "include_gems": bool(o.include_gems),
            "include_wumpa_gems": bool(o.include_wumpa_gems),
            "include_nverted": bool(o.include_nverted),
            "include_tapes": bool(o.include_tapes),
            "include_nsane": bool(o.include_nsane),
            "relic_checks": int(o.relic_checks.value),  # 0 none, 1 sapphire, 2 +gold, 3 +platinum, 4 +developer
            "shuffle_dimensions": bool(o.shuffle_dimensions),
            "shuffle_masks": bool(o.shuffle_masks),
            "shuffle_characters": bool(o.shuffle_characters),
        }
