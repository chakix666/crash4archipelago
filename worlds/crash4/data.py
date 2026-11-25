"""Static game data for Crash Bandicoot 4: It's About Time.

Everything that describes the *game* (levels, collectibles) lives here so the
rest of the apworld can stay generic. This file has NO Archipelago imports, so
it can be unit-tested on its own.

Sources: level order / boss positions / tape levels from PowerPyx guides;
per-level gem objectives from Activision's support article. Items marked
VERIFY are things I could not confirm from a source and you should check
while playing.
"""
from typing import Dict, List, NamedTuple, Optional


class Level(NamedTuple):
    name: str
    dimension: str
    index: int          # 1..43, story order
    is_boss: bool


# (dimension, [(level name, is_boss), ...]) in story order.
# Boss levels are 7, 16, 26, 35, 43 (confirmed). The hub grouping below follows
# the PowerPyx level list; the 43 total and boss indices both check out.
_DIMENSIONS = [
    ("N. Sanity Island", [("Rude Awakening", False), ("N. Sanity Peak", False)]),
    ("The Hazardous Wastes", [("A Real Grind", False), ("Crash Compactor", False),
                              ("Hit the Road", False), ("Truck Stopped", False),
                              ("Stage Dive", True)]),
    ("Salty Wharf", [("Booty Calls", False), ("Thar He Blows!", False),
                     ("Hook, Line, and Sinker", False), ("Jetboard Jetty", False)]),
    ("Tranquility Falls", [("Give It a Spin", False), ("Potion Commotion", False),
                           ("Draggin' On", False), ("Off-Balance", False),
                           ("Trouble Brewing", True)]),
    ("Mosquito Marsh", [("Off Beat", False), ("Home Cookin'", False),
                        ("Run It Bayou", False), ("No Dillo Dallying", False)]),
    ("The 11th Dimension", [("Snow Way Out", False), ("Ship Happens", False),
                            ("Stay Frosty", False), ("Bears Repeating", False),
                            ("Building Bridges", False), ("4th Time's a Charm", True)]),
    ("Eggipus Dimension", [("Blast to the Past", False), ("Fossil Fueled", False),
                           ("Dino Dash", False), ("Rock Blocked", False)]),
    ("Bermugula's Orbit", [("Out for Launch", False), ("Shipping Error", False),
                           ("Stowing Away", False), ("Crash Landed", False),
                           ("A Hole in Space", True)]),
    ("The Sn@xx Dimension", [("Food Run", False), ("Rush Hour", False),
                             ("The Crate Escape", False)]),
    ("Cortex Island", [("Nitro Processing", False), ("Toxic Tunnels", False),
                       ("Cortex Castle", False), ("Seeing Double", False),
                       ("The Past Unmasked", True)]),
]

DIMENSIONS: List[str] = [d for d, _ in _DIMENSIONS]
STARTING_DIMENSION = DIMENSIONS[0]

LEVELS: List[Level] = []
for _dim, _levels in _DIMENSIONS:
    for _name, _boss in _levels:
        LEVELS.append(Level(_name, _dim, len(LEVELS) + 1, _boss))

LEVEL_BY_NAME: Dict[str, Level] = {lv.name: lv for lv in LEVELS}

FINAL_LEVEL = "The Past Unmasked"

# N. Verted mode unlocks after the N. Brio boss, "Trouble Brewing" (save key 4-BOSS). Confirmed in game:
# the game's own setting (ULavaGameSettings.BZUnlockLevel) is 4-BOSS.
NVERTED_UNLOCK_LEVEL = "Trouble Brewing"

# 21 Flashback Tapes, by the level each is hidden in (tape number -> level).
# A tape only counts if you reach it without dying.
TAPE_LEVELS: Dict[int, str] = {
    1: "Crash Compactor", 2: "Hit the Road", 3: "Booty Calls", 4: "Jetboard Jetty",
    5: "Give It a Spin", 6: "Draggin' On", 7: "Off-Balance", 8: "Off Beat",
    9: "Run It Bayou", 10: "Snow Way Out", 11: "Stay Frosty", 12: "Bears Repeating",
    13: "Blast to the Past", 14: "Dino Dash", 15: "Out for Launch",
    16: "Stowing Away", 17: "Crash Landed", 18: "Food Run",
    19: "Nitro Processing", 20: "Toxic Tunnels", 21: "Cortex Castle",
}

# Level key strings the game uses in its save (ULavaSaveManager). Read from a
# real save file: "<dimension number>-<level>", a trailing B for the second level
# of a hub, and BOSS in capitals. Confirmed against a near-complete save, where
# the Sn@xx Dimension's third level is "9-3B" (the plain "9-3" is absent).
GAME_KEYS: Dict[str, str] = {
    "Rude Awakening": "1-1", "N. Sanity Peak": "1-2",
    "A Real Grind": "2-1", "Crash Compactor": "2-2", "Hit the Road": "2-3",
    "Truck Stopped": "2-3B", "Stage Dive": "2-BOSS",
    "Booty Calls": "3-1", "Thar He Blows!": "3-1B", "Hook, Line, and Sinker": "3-2",
    "Jetboard Jetty": "3-3",
    "Give It a Spin": "4-1", "Potion Commotion": "4-1B", "Draggin' On": "4-2",
    "Off-Balance": "4-3", "Trouble Brewing": "4-BOSS",
    "Off Beat": "5-1", "Home Cookin'": "5-2", "Run It Bayou": "5-3",
    "No Dillo Dallying": "5-3B",
    "Snow Way Out": "6-1", "Ship Happens": "6-1B", "Stay Frosty": "6-2",
    "Bears Repeating": "6-3", "Building Bridges": "6-3B", "4th Time's a Charm": "6-BOSS",
    "Blast to the Past": "7-1", "Fossil Fueled": "7-2", "Dino Dash": "7-3",
    "Rock Blocked": "7-3B",
    "Out for Launch": "8-1", "Shipping Error": "8-1B", "Stowing Away": "8-2",
    "Crash Landed": "8-3", "A Hole in Space": "8-BOSS",
    "Food Run": "9-1", "Rush Hour": "9-2", "The Crate Escape": "9-3B",
    "Nitro Processing": "10-1", "Toxic Tunnels": "10-2", "Cortex Castle": "10-3",
    "Seeing Double": "10-3B", "The Past Unmasked": "10-BOSS",
}


# The six per-level gem objectives (same list for normal and N. Verted).
# N. Verted uses Bumpa berries instead of Wumpa, but the thresholds match.
GEM_OBJECTIVES = [
    "40% Fruit",
    "60% Fruit",
    "80% Fruit",
    "All Crates",
    "Deaths 3 or Fewer",
    "Hidden Gem",
]

# Quantum Masks. Which levels REQUIRE a mask is not confirmed from a source, so
# LEVEL_MASK_REQUIREMENTS below starts empty. Fill it in while playing, e.g.
#   "A Real Grind": ["Lani-Loli"],
MASKS = ["Lani-Loli", "Akano", "Kupuna-Wa", "Ika-Ika"]
LEVEL_MASK_REQUIREMENTS: Dict[str, List[str]] = {}  # VERIFY / fill in

# Playable characters other than Crash/Coco. The B levels are played as one of them.
# Which B level uses which character is not confirmed yet, so this also starts empty, e.g.
#   "Snow Way Out": "Tawna",   (level name -> character)
CHARACTERS = ["Tawna", "Dingodile", "Cortex"]
LEVEL_CHARACTER_REQUIREMENTS: Dict[str, str] = {}  # VERIFY / fill in

# The first three gem objectives are the Wumpa (fruit) gems; they have their own option.
WUMPA_GEM_COUNT = 3


# ---------------------------------------------------------------- ID scheme
BASE_ID = 4_940_000

# Items
ITEM_ID_DIMENSION_PASS = BASE_ID + 0      # + dimension index
ITEM_ID_MASK = BASE_ID + 100              # + mask index
ITEM_ID_FILLER = BASE_ID + 200            # extra life, wumpa
ITEM_ID_TRAP = BASE_ID + 300
ITEM_ID_CHARACTER = BASE_ID + 150         # + character index
ITEM_ID_FINAL_BOSS_PASS = BASE_ID + 50     # the Final Boss Pass
# Collectible items (gems, relics, N. Sane relics, tapes): one per location of that kind, using the SAME
# level index * 100 + kind numbering as the locations, on their own base so item and location ids never meet.
ITEM_ID_COLLECTIBLE_BASE = BASE_ID + 10000


# Filler / trap names and their offsets from the bases above. Shared with the
# Lua generator, which is why they live here and not in items.py.
FILLER_NAMES = {"Extra Life": 0, "Wumpa Bundle": 1}
TRAP_NAMES = {"Wumpa Drain Trap": 0, "Nitro Trap": 1}


def location_id(level: Level, kind: int) -> int:
    """kind 0 = clear, 1..6 = normal gems, 11 = N. Verted clear,
    12..17 = N. Verted gems, 30 = flashback tape,
    31 = N. Sane relic, 40..43 = time-trial relics (Sapphire, Gold, Platinum, Developer).
    One block of 100 ids per level, so adding kinds later never shifts ids."""
    return BASE_ID + 1000 + level.index * 100 + kind


def levels_in_dimension(dimension: str) -> List[Level]:
    return [lv for lv in LEVELS if lv.dimension == dimension]


# Time-trial relic tiers. Location kind = RELIC_KIND_BASE + tier index (40..43).
RELIC_TIERS = ["Sapphire", "Gold", "Platinum", "Developer"]
RELIC_KIND_BASE = 40


def has_relic(level: Level) -> bool:
    """Time-trial relics exist on normal levels only (game keys like 2-1), not on
    bosses or the B levels of a hub (keys ending in B / BOSS)."""
    return not level.is_boss and not GAME_KEYS[level.name].endswith("B")


def tape_for_level(level_name: str) -> Optional[int]:
    for num, name in TAPE_LEVELS.items():
        if name == level_name:
            return num
    return None


# Spellings to try if the primary key reads back empty.
GAME_KEYS_ALT: Dict[str, str] = {"The Crate Escape": "9-3"}


def collectible_item_id(level: Level, kind: int) -> int:
    """Item id for the gem / relic / N. Sane relic / tape item that belongs to this level and kind
    (kinds as in location_id: 1..6 gems, 12..17 N. Verted gems, 30 tape, 31 N. Sane, 40..43 relics)."""
    return ITEM_ID_COLLECTIBLE_BASE + level.index * 100 + kind


def dimension_number(node_key: str) -> int:
    """'3-1B' -> 3 (the dimension a map NODE sits in, whatever level the shuffle put there)."""
    return int(node_key.split("-")[0])


# The two map nodes of the starting dimension (N. Sanity Island).
START_NODES = ["1-1", "1-2"]
