from typing import Dict, NamedTuple, Optional

from BaseClasses import Item, ItemClassification

from .data import (CHARACTERS, FILLER_NAMES, GEM_OBJECTIVES, ITEM_ID_CHARACTER, ITEM_ID_FILLER,
                   ITEM_ID_FINAL_BOSS_KEY, ITEM_ID_MASK, ITEM_ID_NVERTED_PASS, ITEM_ID_PROGRESSIVE_PASS, ITEM_ID_TRAP,
                   ITEM_ID_TRIPLE_SPIN, KIND_GEM_FIRST, KIND_NSANE, KIND_TAPE, LEVELS, MASKS, NV_GEM_OFFSET,
                   RELIC_KIND_BASE, RELIC_TIERS, TRAP_NAMES, Level, collectible_item_id, gem_kind, has_relic,
                   tape_for_level)


class Crash4Item(Item):
    game = "Crash Bandicoot 4"


class ItemData(NamedTuple):
    code: Optional[int]
    classification: ItemClassification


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


_GEMS = len(GEM_OBJECTIVES)


def collectible_item_name(level: Level, kind: int) -> str:
    gem = kind - KIND_GEM_FIRST
    if 0 <= gem < _GEMS:
        return f"Gem ({level.name} - {_gem_type(GEM_OBJECTIVES[gem])})"
    if 0 <= gem - NV_GEM_OFFSET < _GEMS:
        return f"N. Verted Gem ({level.name} - {_gem_type(GEM_OBJECTIVES[gem - NV_GEM_OFFSET])})"
    if kind == KIND_TAPE:
        return f"Flashback Tape ({level.name})"
    if kind == KIND_NSANE:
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
    for _i in range(_GEMS):
        for _nv, _group in ((False, "gem"), (True, "nvgem")):
            _k = gem_kind(_i, nverted=_nv)
            COLLECTIBLES[collectible_item_name(_lv, _k)] = CollectibleData(_lv, _k, _group)
    if tape_for_level(_lv.name) is not None:
        COLLECTIBLES[collectible_item_name(_lv, KIND_TAPE)] = CollectibleData(_lv, KIND_TAPE, "tape")
    if has_relic(_lv):
        COLLECTIBLES[collectible_item_name(_lv, KIND_NSANE)] = CollectibleData(_lv, KIND_NSANE, "nsane")
        for _t in range(len(RELIC_TIERS)):
            COLLECTIBLES[collectible_item_name(_lv, RELIC_KIND_BASE + _t)] = CollectibleData(
                _lv, RELIC_KIND_BASE + _t, "relic")


def relic_tier(name: str) -> Optional[str]:
    """'Gold Relic (Stay Frosty)' -> 'Gold'; None for anything that is not a time-trial relic token."""
    c = COLLECTIBLES.get(name)
    if c is None or c.group != "relic":
        return None
    return RELIC_TIERS[c.kind - RELIC_KIND_BASE]


ITEM_TABLE: Dict[str, ItemData] = {}

# (The nine named dimension passes, the Final Boss Pass and the Nitro Trap were removed in Branch 2: seeds from
#  before it are not supported. Their ids stay reserved in data.py.)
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
ACTIVE_TRAPS = list(TRAP_ITEMS)  # (every trap in the list can be drawn)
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
    # masks and characters: hidden options (Branch 5)
    "Masks": {mask_item_name(m) for m in MASKS},
    "Characters": set(CHARACTERS),
}
