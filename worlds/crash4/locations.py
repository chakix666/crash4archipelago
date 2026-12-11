from typing import Dict, List, NamedTuple

from BaseClasses import Location

from .data import (GEM_OBJECTIVES, KIND_CLEAR, KIND_NSANE, KIND_NV_CLEAR, KIND_TAPE, LEVELS, RELIC_KIND_BASE,
                   RELIC_TIERS, WUMPA_GEM_COUNT, Level, gem_kind, has_relic, location_id, tape_for_level)


class Crash4Location(Location):
    game = "Crash Bandicoot 4"


class LocData(NamedTuple):
    code: int
    level: str
    kind: str   # "clear", "gem", "nv_clear", "nv_gem", "tape", "nsane", "relic"
    num: int    # the kind's number (data.py KIND_ names): the id's last two digits
    check: str  # the name after " - ", e.g. "Hidden Gem", "Gold Relic", "Clear"

    @property
    def nverted(self) -> bool:
        return self.kind in ("nv_clear", "nv_gem")


def _build_all() -> Dict[str, LocData]:
    """Every location the game could ever have. Which ones are used for a given
    seed is decided by the player's options in locations_for_options()."""
    table: Dict[str, LocData] = {}

    def add(lv: Level, nverted: bool, check: str, num: int, kind: str) -> None:
        name = f"{lv.name}{' (N. Verted)' if nverted else ''} - {check}"
        table[name] = LocData(location_id(lv, num), lv.name, kind, num, check)

    for lv in LEVELS:
        add(lv, False, "Clear", KIND_CLEAR, "clear")
        if lv.is_boss:
            continue  # bosses have no gems, no tape, and no N. Verted check
        for i, obj in enumerate(GEM_OBJECTIVES):
            add(lv, False, obj, gem_kind(i), "gem")
        add(lv, True, "Clear", KIND_NV_CLEAR, "nv_clear")
        for i, obj in enumerate(GEM_OBJECTIVES):
            add(lv, True, obj, gem_kind(i, nverted=True), "nv_gem")
        if tape_for_level(lv.name) is not None:
            add(lv, False, "Flashback Tape", KIND_TAPE, "tape")
        if has_relic(lv):
            add(lv, False, "N. Sane Relic", KIND_NSANE, "nsane")
            for i, tier in enumerate(RELIC_TIERS):
                add(lv, False, f"{tier} Relic", RELIC_KIND_BASE + i, "relic")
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
