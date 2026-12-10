from typing import Dict, List, NamedTuple, Optional

from BaseClasses import Item, ItemClassification

from .data import (CHARACTERS, DIMENSIONS, FILLER_NAMES, GEM_OBJECTIVES, ITEM_ID_CHARACTER,
                   ITEM_ID_DIMENSION_PASS, ITEM_ID_FILLER, ITEM_ID_FINAL_BOSS_KEY, ITEM_ID_MASK,
                   ITEM_ID_NVERTED_PASS, ITEM_ID_PROGRESSIVE_PASS, ITEM_ID_TRAP, ITEM_ID_TRIPLE_SPIN, LEVELS, MASKS,
                   RELIC_KIND_BASE, RELIC_TIERS, RETIRED_TRAPS, STARTING_DIMENSION, TRAP_NAMES, Level,
                   collectible_item_id, has_relic, tape_for_level)


class Crash4Item(Item):
    game = "Crash Bandicoot 4"


class ItemData(NamedTuple):
    code: Optional[int]
    classification: ItemClassification


def dimension_pass_name(dimension: str) -> str:
    """The nine named passes (one per dimension) of the old design. Kept with their code but not used by new seeds
    (owner, 2026-12-10: Progressive Dimension Pass instead)."""
    return f"{dimension} Pass"


def mask_item_name(mask: str) -> str:
    return mask  # "Akano" (owner, 2026-12-10: no "Mask" after it)


def character_item_name(character: str) -> str:
    return character  # "Tawna", "Dingodile", "Cortex"


PROGRESSIVE_PASS = "Progressive Dimension Pass"
FINAL_BOSS_KEY = "Progressive Final Boss Key"
TRIPLE_SPIN = "Triple Spin"
NVERTED_PASS = "N. Brio's Potion"    # opens N. Verted (was "N. Verted Pass"; the constant keeps its old name)


# ------------------------------------------------------------- tokens (collectibles)
# Every gem / relic / N. Sane relic / tape LOCATION has its own ITEM ("token"), tied to the same level, so the mod
# can tick that exact gem / relic / tape in the game's save when it arrives. The name starts with the kind of token
# (owner, 2026-12-10: "Token (Location - type of check, if any)"):
#   location "Rude Awakening - Hidden Gem"     <->  item "Gem (Rude Awakening - Hidden)"
#   location "Rude Awakening - Sapphire Relic" <->  item "Sapphire Relic (Rude Awakening)"
def _gem_type(objective: str) -> str:
    return objective[:-len(" Gem")] if objective.endswith(" Gem") else objective   # "Hidden Gem" -> "Hidden"


def collectible_item_name(level: Level, kind: int) -> str:
    if 1 <= kind <= 6:
        return f"Gem ({level.name} - {_gem_type(GEM_OBJECTIVES[kind - 1])})"
    if 12 <= kind <= 17:
        return f"N. Verted Gem ({level.name} - {_gem_type(GEM_OBJECTIVES[kind - 12])})"
    if kind == 30:
        return f"Flashback Tape ({level.name})"
    if kind == 31:
        return f"N. Sane Relic ({level.name})"
    if RELIC_KIND_BASE <= kind < RELIC_KIND_BASE + len(RELIC_TIERS):
        return f"{RELIC_TIERS[kind - RELIC_KIND_BASE]} Relic ({level.name})"
    raise ValueError(kind)


class CollectibleData(NamedTuple):
    level: Level
    kind: int
    group: str   # "gem", "nvgem", "relic", "nsane", "tape"


COLLECTIBLES: Dict[str, CollectibleData] = {}
for _lv in LEVELS:
    if _lv.is_boss:
        continue
    for _k in range(1, 7):
        COLLECTIBLES[collectible_item_name(_lv, _k)] = CollectibleData(_lv, _k, "gem")
    for _k in range(12, 18):
        COLLECTIBLES[collectible_item_name(_lv, _k)] = CollectibleData(_lv, _k, "nvgem")
    if tape_for_level(_lv.name) is not None:
        COLLECTIBLES[collectible_item_name(_lv, 30)] = CollectibleData(_lv, 30, "tape")
    if has_relic(_lv):
        COLLECTIBLES[collectible_item_name(_lv, 31)] = CollectibleData(_lv, 31, "nsane")
        for _t in range(len(RELIC_TIERS)):
            COLLECTIBLES[collectible_item_name(_lv, RELIC_KIND_BASE + _t)] = CollectibleData(
                _lv, RELIC_KIND_BASE + _t, "relic")


def relic_tier(name: str) -> Optional[str]:
    """'Gold Relic (Stay Frosty)' -> 'Gold'; None for anything that is not a time-trial relic token."""
    c = COLLECTIBLES.get(name)
    if c is None or c.group != "relic":
        return None
    return RELIC_TIERS[c.kind - RELIC_KIND_BASE]


# location name -> the item that belongs to it
def collectible_for_location(level: Level, kind: int) -> str:
    return collectible_item_name(level, kind)


ITEM_TABLE: Dict[str, ItemData] = {}

# The nine named dimension passes: hidden with their code (not put in new seeds).
for _i, _dim in enumerate(DIMENSIONS):
    if _dim == STARTING_DIMENSION:
        continue
    ITEM_TABLE[dimension_pass_name(_dim)] = ItemData(
        ITEM_ID_DIMENSION_PASS + _i, ItemClassification.progression)

ITEM_TABLE[PROGRESSIVE_PASS] = ItemData(ITEM_ID_PROGRESSIVE_PASS, ItemClassification.progression)
ITEM_TABLE[FINAL_BOSS_KEY] = ItemData(ITEM_ID_FINAL_BOSS_KEY, ItemClassification.progression)
# Triple Spin: progression when Platinum / Developer relic checks are on (they need it in logic), an extra (useful)
# otherwise; the world decides per seed (create_item).
ITEM_TABLE[TRIPLE_SPIN] = ItemData(ITEM_ID_TRIPLE_SPIN, ItemClassification.useful)
# N. Brio's Potion: every N. Verted check needs it (only in a seed with N. Verted checks).
ITEM_TABLE[NVERTED_PASS] = ItemData(ITEM_ID_NVERTED_PASS, ItemClassification.progression)

for _i, _mask in enumerate(MASKS):
    ITEM_TABLE[mask_item_name(_mask)] = ItemData(
        ITEM_ID_MASK + _i, ItemClassification.useful)

for _i, _ch in enumerate(CHARACTERS):
    ITEM_TABLE[character_item_name(_ch)] = ItemData(
        ITEM_ID_CHARACTER + _i, ItemClassification.useful)

# Tokens: locks count them, so they are progression (a kind no lock asks for is made useful in the world's
# create_item). They take part in progression balancing: the multiworld check (Branch 2, A7) showed a little more to
# do early for Crash, at no cost. (The "label fix", keeping only some copies progression, was dropped there too.)
for _name, _c in COLLECTIBLES.items():
    ITEM_TABLE[_name] = ItemData(collectible_item_id(_c.level, _c.kind),
                                 ItemClassification.progression)

FILLER_ITEMS = {n: ItemData(ITEM_ID_FILLER + off, ItemClassification.filler)
                for n, off in FILLER_NAMES.items()}
TRAP_ITEMS = {n: ItemData(ITEM_ID_TRAP + off, ItemClassification.trap)
              for n, off in TRAP_NAMES.items()}
# what a new seed may draw (the retired Nitro Trap stays in ITEM_TABLE only, so old seeds still read)
ACTIVE_TRAPS = [n for n in TRAP_ITEMS if n not in RETIRED_TRAPS]
ITEM_TABLE.update(FILLER_ITEMS)
ITEM_TABLE.update(TRAP_ITEMS)

ITEM_NAME_TO_ID: Dict[str, int] = {n: d.code for n, d in ITEM_TABLE.items()}


def _tokens(*groups: str) -> set:
    return {n for n, c in COLLECTIBLES.items() if c.group in groups}


# Item groups (owner, 2026-12-10): a player can use these names in place of item names in their options and hints.
ITEM_GROUPS: Dict[str, set] = {
    "Tokens": _tokens("gem", "nvgem", "relic", "tape", "nsane"),
    "Gems": _tokens("gem"),
    "N. Verted Gems": _tokens("nvgem"),
    "All Gems": _tokens("gem", "nvgem"),
    "Relics": _tokens("relic"),
    **{f"{tier} Relics": {n for n in _tokens("relic") if relic_tier(n) == tier} for tier in RELIC_TIERS},
    "N. Sane Relics": _tokens("nsane"),
    "Flashback Tapes": _tokens("tape"),
    "Progression": {TRIPLE_SPIN, NVERTED_PASS, PROGRESSIVE_PASS, FINAL_BOSS_KEY},
    "Extras": set(FILLER_ITEMS),
    "Traps": set(ACTIVE_TRAPS),
    # hidden with their code (not in new seeds):
    "Masks": {mask_item_name(m) for m in MASKS},
    "Characters": set(CHARACTERS),
    "Dimension Passes": {dimension_pass_name(d) for d in DIMENSIONS if d != STARTING_DIMENSION},
}
