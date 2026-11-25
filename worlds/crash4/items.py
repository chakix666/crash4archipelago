from typing import Dict, NamedTuple, Optional

from BaseClasses import Item, ItemClassification

from .data import (CHARACTERS, DIMENSIONS, FILLER_NAMES, ITEM_ID_CHARACTER, ITEM_ID_DIMENSION_PASS,
                   ITEM_ID_FILLER, ITEM_ID_MASK, ITEM_ID_TRAP, MASKS, STARTING_DIMENSION, TRAP_NAMES)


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


# Progression: passes. Useful: masks (become progression once a level requires
# them, see __init__.generate_early). Filler / trap: the rest.
ITEM_TABLE: Dict[str, ItemData] = {}

for _i, _dim in enumerate(DIMENSIONS):
    if _dim == STARTING_DIMENSION:
        continue
    ITEM_TABLE[dimension_pass_name(_dim)] = ItemData(
        ITEM_ID_DIMENSION_PASS + _i, ItemClassification.progression)

for _i, _mask in enumerate(MASKS):
    ITEM_TABLE[mask_item_name(_mask)] = ItemData(
        ITEM_ID_MASK + _i, ItemClassification.useful)

for _i, _ch in enumerate(CHARACTERS):
    ITEM_TABLE[character_item_name(_ch)] = ItemData(
        ITEM_ID_CHARACTER + _i, ItemClassification.useful)

FILLER_ITEMS = {n: ItemData(ITEM_ID_FILLER + off, ItemClassification.filler)
                for n, off in FILLER_NAMES.items()}
TRAP_ITEMS = {n: ItemData(ITEM_ID_TRAP + off, ItemClassification.trap)
              for n, off in TRAP_NAMES.items()}
ITEM_TABLE.update(FILLER_ITEMS)
ITEM_TABLE.update(TRAP_ITEMS)

ITEM_NAME_TO_ID: Dict[str, int] = {n: d.code for n, d in ITEM_TABLE.items()}
