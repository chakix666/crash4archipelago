"""Static game data for Crash Bandicoot 4: It's About Time.

Everything that describes the *game* (levels, collectibles) lives here so the
rest of the apworld can stay generic. This file has NO Archipelago imports, so
it can be unit-tested on its own.

Sources: level order / boss positions / tape levels from PowerPyx guides;
per-level gem objectives from Activision's support article. Items marked
VERIFY are things I could not confirm from a source and you should check
while playing.
"""
from typing import Dict, List, NamedTuple, Optional, Tuple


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

# (In the game N. Verted unlocks after the N. Brio boss, "Trouble Brewing", save key 4-BOSS: the game's setting
#  ULavaGameSettings.BZUnlockLevel. Since 2026-11-30 an item opens it instead (the N. Verted Pass, renamed N. Brio's
#  Potion in Branch 2); the mod redirects that setting.)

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

# Quantum Masks, in the order the story hands them out:
#   Lani-Loli after N. Sanity Peak, Akano after Jetboard Jetty, Kupuna-Wa after Run It Bayou,
#   Ika-Ika after Dino Dash.
MASKS = ["Lani-Loli", "Akano", "Kupuna-Wa", "Ika-Ika"]

# Masks each level needs, read from the game's own level maps (FModel export, 2026-11-26): every mask
# pickup in a level is a BP_LavaMaskDispenser whose MaskActorClass names the mask
# (PhaseShift = Lani-Loli, DarkMatter = Akano, TimeSlow = Kupuna-Wa, InvertGravity = Ika-Ika).
# The map folder of each level is listed in docs/GAME_DATA.md.
#
# Some map folders hold TWO levels (a Crash level and its character "B" level). Their pickups can't be split
# between the two yet, so only the level confirmed by the Bandipedia wiki gets the masks; the other level of
# the pair is left out until checked. Levels not listed need no mask (their maps have no pickups) or are one
# of those unchecked pair levels: Truck Stopped, Potion Commotion, Dino Dash, Rock Blocked, Shipping Error,
# Seeing Double.
_L, _A, _K, _I = MASKS
LEVEL_MASK_REQUIREMENTS: Dict[str, List[str]] = {
    "A Real Grind": [_L],
    "Crash Compactor": [_L],
    "Hit the Road": [_L],           # pair map with Truck Stopped; wiki confirms Hit the Road
    "Stage Dive": [_L],
    "Jetboard Jetty": [_L],
    "Give It a Spin": [_A],         # pair map with Potion Commotion; wiki confirms Give It a Spin
    "Draggin' On": [_A],
    "Off-Balance": [_L, _A],
    "Trouble Brewing": [_A],
    "Off Beat": [_L],
    "Snow Way Out": [_K],           # pair map with Ship Happens; wiki confirms both
    "Ship Happens": [_K],
    "Stay Frosty": [_K],
    "Bears Repeating": [_K],        # pair map with Building Bridges; wiki confirms both
    "Building Bridges": [_K],
    "4th Time's a Charm": [_K],     # no pickup in the boss map (the boss script hands it out); wiki confirms
    "Blast to the Past": [_K],
    "Out for Launch": [_I],         # pair map with Shipping Error; wiki confirms Out for Launch
    "Stowing Away": [_A, _I],
    "Crash Landed": [_I],
    "A Hole in Space": [_L, _A, _K, _I],
    "Food Run": [_L, _A, _K, _I],
    "Nitro Processing": [_K, _I],
    "Cortex Castle": [_L, _A, _K, _I],  # pair map with Seeing Double; wiki confirms Cortex Castle
}

# Playable characters other than Crash/Coco. Each B level is played as one (Rush Hour as two).
# Source: the crashbandicootwiki.com level table.
CHARACTERS = ["Tawna", "Dingodile", "Cortex"]
LEVEL_CHARACTER_REQUIREMENTS: Dict[str, List[str]] = {
    "Truck Stopped": ["Tawna"],
    "Thar He Blows!": ["Dingodile"],
    "Hook, Line, and Sinker": ["Tawna"],
    "Potion Commotion": ["Tawna"],
    "Home Cookin'": ["Dingodile"],
    "No Dillo Dallying": ["Dingodile"],
    "Ship Happens": ["Cortex"],
    "Building Bridges": ["Tawna"],
    "Fossil Fueled": ["Cortex"],
    "Rock Blocked": ["Dingodile"],
    "Shipping Error": ["Cortex"],
    "Rush Hour": ["Dingodile", "Tawna"],
    "The Crate Escape": ["Cortex"],
    "Seeing Double": ["Cortex"],
}


# Difficulty rating per level, 1.0 (easiest) to 10.0 (hardest), one decimal. Worked out by
# tools/difficulty_rating.py (2026-11-27) from six ingredients, each scaled 0..1 across the levels, then weighted:
#   community 35%  - places on "hardest levels" lists (WhatCulture top 10, GamingBolt top 15, Game Rant, WatchMojo,
#                    Fandom); a level nobody complains about scores 0
#   length    20%  - Gold time-trial relic time (Bandipedia)
#   story     15%  - position in the normal game (1-1 easiest)
#   masks     15%  - number of masks the level needs (LEVEL_MASK_REQUIREMENTS)
#   tightness 10%  - how close the developer time is to the Gold / Platinum times
#   boxes      5%  - box count (Bandipedia); left out for Dingodile levels (vacuum levels are full of boxes)
# Bosses have no relic times or boxes, so they use the rest. To be re-tuned after more play-testing.
LEVEL_DIFFICULTY: Dict[str, float] = {
    "Rude Awakening": 1.2,
    "N. Sanity Peak": 1.0,
    "A Real Grind": 2.0,
    "Crash Compactor": 1.4,
    "Hit the Road": 2.9,
    "Truck Stopped": 2.4,
    "Stage Dive": 1.5,
    "Booty Calls": 2.0,
    "Thar He Blows!": 1.1,
    "Hook, Line, and Sinker": 2.3,
    "Jetboard Jetty": 2.5,
    "Give It a Spin": 3.2,
    "Potion Commotion": 1.9,
    "Draggin' On": 5.3,
    "Off-Balance": 4.3,
    "Trouble Brewing": 2.1,
    "Off Beat": 3.0,
    "Home Cookin'": 3.7,
    "Run It Bayou": 4.7,
    "No Dillo Dallying": 3.6,
    "Snow Way Out": 4.4,
    "Ship Happens": 3.0,
    "Stay Frosty": 3.2,
    "Bears Repeating": 5.3,
    "Building Bridges": 3.6,
    "4th Time's a Charm": 2.9,
    "Blast to the Past": 3.2,
    "Fossil Fueled": 4.2,
    "Dino Dash": 4.9,
    "Rock Blocked": 4.3,
    "Out for Launch": 4.3,
    "Shipping Error": 4.3,
    "Stowing Away": 5.3,
    "Crash Landed": 5.3,
    "A Hole in Space": 7.8,
    "Food Run": 7.8,
    "Rush Hour": 9.8,
    "The Crate Escape": 8.0,
    "Nitro Processing": 7.5,
    "Toxic Tunnels": 9.6,
    "Cortex Castle": 10.0,
    "Seeing Double": 4.2,
    "The Past Unmasked": 3.4,
}


def level_difficulty(level_name: str) -> float:
    """Difficulty rating of a level, 1.0 (easiest) to 10.0 (hardest); used by the difficulty curve option."""
    return LEVEL_DIFFICULTY.get(level_name, 5)

# The first three gem objectives are the Wumpa (fruit) gems; they have their own option.
WUMPA_GEM_COUNT = 3


# ---------------------------------------------------------------- ID scheme
BASE_ID = 4_940_000

# Items
ITEM_ID_DIMENSION_PASS = BASE_ID + 0      # + dimension index: the nine named passes, retired in Branch 2 (never reuse)
ITEM_ID_MASK = BASE_ID + 100              # + mask index
ITEM_ID_FILLER = BASE_ID + 200            # extra life, wumpa
ITEM_ID_TRAP = BASE_ID + 300
ITEM_ID_CHARACTER = BASE_ID + 150         # + character index
ITEM_ID_FINAL_BOSS_PASS = BASE_ID + 50     # the Final Boss Pass: retired in Branch 2 (never reuse this id)
# Collectible items (gems, relics, N. Sane relics, tapes): one per location of that kind, using the SAME
# level index * 100 + kind numbering as the locations, on their own base so item and location ids never meet.
ITEM_ID_COLLECTIBLE_BASE = BASE_ID + 10000


# Filler / trap names and their offsets from the bases above. Shared with the
# Lua generator, which is why they live here and not in items.py.
# Extras (filler) and traps (Branch 1 "Traps and Extras", owner 2026-11-30). The number after each name is its item
# id offset: never reuse or renumber one (old seeds name items by id).
FILLER_NAMES = {"Extra Life": 0, "Wumpa Bundle": 1, "Aku Aku": 2, "Invincibility": 3, "Shrink": 4}
# (offset 1 was the Nitro Trap: dropped 2026-11-30, removed from the item list in Branch 2; never reuse it)
TRAP_NAMES = {"Wumpa Drain Trap": 0, "Lose Aku Aku Trap": 2, "Nitro Countdown Trap": 3,
              "Lose a Life Trap": 4, "Low Gravity Trap": 5, "Grow Trap": 6}
# Key items of their own (Branch 1)
ITEM_ID_TRIPLE_SPIN = BASE_ID + 60        # the final boss's reward: spin faster (an item you keep)
ITEM_ID_NVERTED_PASS = BASE_ID + 61     # N. Brio's Potion (was "N. Verted Pass"): opens N. Verted
# Branch 2 (owner, 2026-12-10): one progressive pass instead of nine named ones, and the goal's keys
ITEM_ID_PROGRESSIVE_PASS = BASE_ID + 70   # Progressive Dimension Pass: the n-th opens the n-th dimension of the seed
ITEM_ID_FINAL_BOSS_KEY = BASE_ID + 71     # Progressive Final Boss Key: the goal counts them


# Check KINDS: the last two digits of a location id (and of a token item's id). Named here once; locations.py,
# items.py, the world and tools/gen_lua_data.py (-> the mod's D.kind) all use these names (code review 2026-12-11).
KIND_CLEAR = 0
KIND_GEM_FIRST = 1        # gems: KIND_GEM_FIRST .. KIND_GEM_FIRST + 5, in GEM_OBJECTIVES order
KIND_NV_CLEAR = 11
NV_GEM_OFFSET = 11        # an N. Verted gem's kind = NV_GEM_OFFSET + the normal gem's kind (12 .. 17)
KIND_TAPE = 30
KIND_NSANE = 31
RELIC_KIND_BASE = 40      # time-trial relics: RELIC_KIND_BASE + tier index (40 .. 43)


def gem_kind(objective_index: int, nverted: bool = False) -> int:
    """Kind number of a gem (index into GEM_OBJECTIVES, 0-5), normal or N. Verted."""
    return KIND_GEM_FIRST + objective_index + (NV_GEM_OFFSET if nverted else 0)


def location_id(level: Level, kind: int) -> int:
    """A location's id: one block of 100 ids per level (see the KIND_ names above), so adding kinds later never
    shifts ids."""
    return BASE_ID + 1000 + level.index * 100 + kind


# Time-trial relic tiers. Location kind = RELIC_KIND_BASE + tier index (40..43).
RELIC_TIERS = ["Sapphire", "Gold", "Platinum", "Developer"]


def has_relic(level: Level) -> bool:
    """Time-trial relics (and N. Sanely Perfect relics) exist on all 38 normal levels, including the Tawna / Dingodile /
    Cortex levels (keys ending in B); only the 5 bosses have none. (Until 2026-11-27 the B levels were left out.)"""
    return not level.is_boss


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


# Time-trial relic goal times per level (from the Crash Bandicoot wiki; two entries there are written with ":" instead
# of "."). A run's relic is the best tier whose goal it beats; relics are progressive (Gold also gives Sapphire).
# Confirmed in game on 2026-11-27: A Real Grind 66.63 s = Gold, 98.18 s = Sapphire.
# level | Sapphire | Gold | Platinum | Developer
RELIC_TIMES_TEXT = """Rude Awakening|1:40.98|1:20.45|0:53.97|0:39.27
N. Sanity Peak|1:22.44|1:07.68|0:43.81|0:31.52
A Real Grind|1:39.18|1:16.41|0:59.11|0:44.61
Crash Compactor|1:17.13|1:06.87|0:42.66|0:26.79
Hit the Road|2:52.60|2:03.55|1:34.11|1:16.30
Truck Stopped|2:04.08|1:43.77|1:18.86|1:09.20
Booty Calls|1:43.94|1:29.16|0:59.56|0:47.84
Thar He Blows!|2:06.44|1:38.68|0:47.79|0:24.06
Hook, Line, and Sinker|2:01.37|1:44.30|1:19.69|1:06.38
Jetboard Jetty|2:07.54|1:37.16|0:53.86|0:32.74
Give It a Spin|2:21.77|1:30.52|1:15.58|1:00.22
Potion Commotion|2:01.86|1:28.80|0:54.61|0:38.00
Draggin' On|3:23.83|2:25.03|1:51.59|1:37.38
Off-Balance|2:46.38|1:58.12|1:28.76|1:16.76
Off Beat|3:06:19|2:20.86|1:09.16|0:41.27
Home Cookin'|3:29.80|2:36.46|1:57.55|1:45.26
Run It Bayou|2:42.61|2:30.33|1:42.97|1:35.30
No Dillo Dallying|3:26.08|2:58.39|1:30.16|1:17.11
Snow Way Out|2:33.75|2:07.08|1:18.81|1:05.19
Ship Happens|3:15.67|2:16.08|1:10.76|0:39.43
Stay Frosty|2:55.91|1:58.81|0:53.50|0:41.40
Bears Repeating|2:46.63|2:09.97|1:29.01|1:10.55
Building Bridges|2:07.91|1:39.47|1:05.44|0:56.15
Blast to the Past|1:28.44|1:18.79|0:52.83|0:43.95
Fossil Fueled|2:46.94|2:09.55|1:20.86|0:52.90
Dino Dash|2:39.69|2:14.35|1:35.70|1:12.38
Rock Blocked|3:19.27|2:44.80|1:43.50|1:34.44
Out for Launch|2:18.80|1:42.20|1:20.01|0:59.45
Shipping Error|3:29.27|3:08.49|2:06.62|1:32:05
Stowing Away|2:52.80|1:56.72|1:13.37|0:51.38
Crash Landed|3:08.83|2:35.82|1:43.15|1:17.84
Food Run|2:32.25|2:05.69|1:44.63|1:26.91
Rush Hour|4:58.04|4:32.23|3:40.61|3:15.47
The Crate Escape|3:01.02|2:22.33|1:47.51|1:29.19
Nitro Processing|3:54.10|2:50.77|2:15.69|2:01.00
Toxic Tunnels|3:25.39|2:32.50|2:01.66|1:47.31
Cortex Castle|2:55.58|2:34.49|1:59.87|1:34.19
Seeing Double|2:47.97|2:25.39|1:25.11|1:08.77"""


def _relic_seconds(text: str) -> float:
    parts = text.replace(":", ".").split(".")   # m:ss.cc (or m:ss:cc)
    return int(parts[0]) * 60 + int(parts[1]) + int(parts[2]) / 100


# level name -> (Sapphire, Gold, Platinum, Developer) goal times in seconds
RELIC_GOAL_TIMES: Dict[str, Tuple[float, float, float, float]] = {
    row.split("|")[0]: tuple(_relic_seconds(t) for t in row.split("|")[1:])  # type: ignore[misc]
    for row in RELIC_TIMES_TEXT.strip().splitlines()
}
