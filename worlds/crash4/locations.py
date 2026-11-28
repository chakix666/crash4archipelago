from typing import Dict, List, NamedTuple

from BaseClasses import Location

from .data import (GEM_OBJECTIVES, WUMPA_GEM_COUNT, LEVELS, RELIC_KIND_BASE, RELIC_TIERS, Level, has_relic,
                   location_id, tape_for_level)


class Crash4Location(Location):
    game = "Crash Bandicoot 4"


class LocData(NamedTuple):
    code: int
    level: str
    kind: str   # "clear", "gem", "nv_clear", "nv_gem", "tape", "relic"


def _build_all() -> Dict[str, LocData]:
    """Every location the game could ever have. Which ones are used for a given
    seed is decided by the player's options in locations_for_options()."""
    table: Dict[str, LocData] = {}
    for lv in LEVELS:
        table[f"{lv.name} - Clear"] = LocData(location_id(lv, 0), lv.name, "clear")
        if lv.is_boss:
            continue  # bosses have no gems, no tape, and (v0.1) no N. Verted check
        for i, obj in enumerate(GEM_OBJECTIVES):
            table[f"{lv.name} - {obj}"] = LocData(location_id(lv, 1 + i), lv.name, "gem")
        table[f"{lv.name} (N. Verted) - Clear"] = LocData(location_id(lv, 11), lv.name, "nv_clear")
        for i, obj in enumerate(GEM_OBJECTIVES):
            table[f"{lv.name} (N. Verted) - {obj}"] = LocData(
                location_id(lv, 12 + i), lv.name, "nv_gem")
        if tape_for_level(lv.name) is not None:
            table[f"{lv.name} - Flashback Tape"] = LocData(location_id(lv, 30), lv.name, "tape")
        if has_relic(lv):
            table[f"{lv.name} - N. Sane Relic"] = LocData(location_id(lv, 31), lv.name, "nsane")
            for i, tier in enumerate(RELIC_TIERS):
                table[f"{lv.name} - {tier} Relic"] = LocData(
                    location_id(lv, RELIC_KIND_BASE + i), lv.name, "relic")
    return table


ALL_LOCATIONS: Dict[str, LocData] = _build_all()
LOCATION_NAME_TO_ID: Dict[str, int] = {n: d.code for n, d in ALL_LOCATIONS.items()}


def locations_for_level(level: Level, include_gems: bool, include_nverted: bool,
                        include_tapes: bool, relic_tiers: tuple = (), include_nsane: bool = False,
                        include_wumpa: bool = True) -> List[str]:
    """Names of the locations that live in this level for the given options."""
    names = [f"{level.name} - Clear"]
    if level.is_boss:
        return names
    gems = GEM_OBJECTIVES if include_wumpa else GEM_OBJECTIVES[WUMPA_GEM_COUNT:]
    if include_gems:
        names += [f"{level.name} - {o}" for o in gems]
    if include_nverted:
        names.append(f"{level.name} (N. Verted) - Clear")
        if include_gems:
            names += [f"{level.name} (N. Verted) - {o}" for o in gems]
    if include_tapes and tape_for_level(level.name) is not None:
        names.append(f"{level.name} - Flashback Tape")
    if include_nsane and has_relic(level):
        names.append(f"{level.name} - N. Sane Relic")
    if has_relic(level):
        names += [f"{level.name} - {t} Relic" for t in RELIC_TIERS if t in relic_tiers]
    return names
