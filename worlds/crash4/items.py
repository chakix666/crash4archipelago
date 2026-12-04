from typing import Dict, List, NamedTuple, Optional

from BaseClasses import Item, ItemClassification

from .data import (CHARACTERS, DIMENSIONS, FILLER_NAMES, GEM_OBJECTIVES, ITEM_ID_CHARACTER,
                   ITEM_ID_DIMENSION_PASS, ITEM_ID_FILLER, ITEM_ID_FINAL_BOSS_PASS, ITEM_ID_MASK,
                   ITEM_ID_NVERTED_PASS, ITEM_ID_TRAP, ITEM_ID_TRIPLE_SPIN, LEVELS, MASKS, RELIC_KIND_BASE,
                   RELIC_TIERS, RETIRED_TRAPS, STARTING_DIMENSION, TRAP_NAMES, Level, collectible_item_id, has_relic,
                   tape_for_level)


class Crash4Item(Item):
    game = "Crash Bandicoot 4"


class ItemData(NamedTuple):
    code: Optional[int]
    classification: ItemClassification


def dimension_pass_name(dimension: str) -> str:
    return f"{dimension} Pass"


def mask_item_name(mask: str) -> str:
    return f"{mask} Mask"


def character_item_name(character: str) -> str:
    return character  # "Tawna", "Dingodile", "Cortex"


FINAL_BOSS_PASS = "Final Boss Pass"
TRIPLE_SPIN = "Triple Spin"
NVERTED_PASS = "N. Verted Pass"


# ------------------------------------------------------------- collectibles
# Every gem / relic / N. Sane relic / tape LOCATION has its own ITEM, tied to the same level:
#   location "Rude Awakening - Hidden Gem"  <->  item "Hidden Gem (Rude Awakening)"
# Receiving the item is what makes the gem / relic / tape appear in the game.
def _gem_label(objective: str) -> str:
    return objective if objective.endswith("Gem") else f"{objective} Gem"


def collectible_item_name(level: Level, kind: int) -> str:
    if 1 <= kind <= 6:
        return f"{_gem_label(GEM_OBJECTIVES[kind - 1])} ({level.name})"
    if 12 <= kind <= 17:
        return f"N. Verted {_gem_label(GEM_OBJECTIVES[kind - 12])} ({level.name})"
    if kind == 30:
        return f"Flashback Tape {tape_for_level(level.name)} ({level.name})"
    if kind == 31:
        return f"N. Sane Relic ({level.name})"
    if RELIC_KIND_BASE <= kind < RELIC_KIND_BASE + len(RELIC_TIERS):
        return f"{RELIC_TIERS[kind - RELIC_KIND_BASE]} Relic ({level.name})"
    raise ValueError(kind)


class CollectibleData(NamedTuple):
    level: Level
    kind: int
    group: str   # "gem", "relic", "nsane", "tape" (what a lock counts)


COLLECTIBLES: Dict[str, CollectibleData] = {}
for _lv in LEVELS:
    if _lv.is_boss:
        continue
    for _k in list(range(1, 7)) + list(range(12, 18)):
        COLLECTIBLES[collectible_item_name(_lv, _k)] = CollectibleData(_lv, _k, "gem")
    if tape_for_level(_lv.name) is not None:
        COLLECTIBLES[collectible_item_name(_lv, 30)] = CollectibleData(_lv, 30, "tape")
    if has_relic(_lv):
        COLLECTIBLES[collectible_item_name(_lv, 31)] = CollectibleData(_lv, 31, "nsane")
        for _t in range(len(RELIC_TIERS)):
            COLLECTIBLES[collectible_item_name(_lv, RELIC_KIND_BASE + _t)] = CollectibleData(
                _lv, RELIC_KIND_BASE + _t, "relic")

# location name -> the item that belongs to it
def collectible_for_location(level: Level, kind: int) -> str:
    return collectible_item_name(level, kind)


# Progression: passes, masks/characters (when a level needs them), collectibles (locks count them).
# Collectibles skip progression balancing: there are hundreds and only their COUNT matters.
ITEM_TABLE: Dict[str, ItemData] = {}

for _i, _dim in enumerate(DIMENSIONS):
    if _dim == STARTING_DIMENSION:
        continue
    ITEM_TABLE[dimension_pass_name(_dim)] = ItemData(
        ITEM_ID_DIMENSION_PASS + _i, ItemClassification.progression)

ITEM_TABLE[FINAL_BOSS_PASS] = ItemData(ITEM_ID_FINAL_BOSS_PASS, ItemClassification.progression)
# Triple Spin: useful for now. The rule "Platinum / Developer relics need it" (then progression; an extra without
# those checks) is planned for Branch 2: tried in the code review fixes (2026-11-30), real seeds with hard locks +
# Platinum / Developer relics never finished filling.
ITEM_TABLE[TRIPLE_SPIN] = ItemData(ITEM_ID_TRIPLE_SPIN, ItemClassification.useful)
# N. Verted Pass: every N. Verted check needs it (only in a seed with N. Verted checks).
ITEM_TABLE[NVERTED_PASS] = ItemData(ITEM_ID_NVERTED_PASS, ItemClassification.progression)

for _i, _mask in enumerate(MASKS):
    ITEM_TABLE[mask_item_name(_mask)] = ItemData(
        ITEM_ID_MASK + _i, ItemClassification.useful)

for _i, _ch in enumerate(CHARACTERS):
    ITEM_TABLE[character_item_name(_ch)] = ItemData(
        ITEM_ID_CHARACTER + _i, ItemClassification.useful)

for _name, _c in COLLECTIBLES.items():
    ITEM_TABLE[_name] = ItemData(collectible_item_id(_c.level, _c.kind),
                                 ItemClassification.progression_skip_balancing)

FILLER_ITEMS = {n: ItemData(ITEM_ID_FILLER + off, ItemClassification.filler)
                for n, off in FILLER_NAMES.items()}
TRAP_ITEMS = {n: ItemData(ITEM_ID_TRAP + off, ItemClassification.trap)
              for n, off in TRAP_NAMES.items()}
# what a new seed may draw (the retired Nitro Trap stays in ITEM_TABLE only, so old seeds still read)
ACTIVE_TRAPS = [n for n in TRAP_ITEMS if n not in RETIRED_TRAPS]
ITEM_TABLE.update(FILLER_ITEMS)
ITEM_TABLE.update(TRAP_ITEMS)

ITEM_NAME_TO_ID: Dict[str, int] = {n: d.code for n, d in ITEM_TABLE.items()}

# Groups (also useful for players: "!hint Gems" etc.)
ITEM_GROUPS: Dict[str, set] = {
    "Gems": {n for n, c in COLLECTIBLES.items() if c.group == "gem"},
    "Relics": {n for n, c in COLLECTIBLES.items() if c.group == "relic"},
    "N. Sane Relics": {n for n, c in COLLECTIBLES.items() if c.group == "nsane"},
    "Flashback Tapes": {n for n, c in COLLECTIBLES.items() if c.group == "tape"},
    "Dimension Passes": {dimension_pass_name(d) for d in DIMENSIONS if d != STARTING_DIMENSION},
    "Masks": {mask_item_name(m) for m in MASKS},
    "Characters": set(CHARACTERS),
    "Extras": set(FILLER_ITEMS),
    "Traps": set(ACTIVE_TRAPS),
    "Unlocks": {TRIPLE_SPIN, NVERTED_PASS},
}
