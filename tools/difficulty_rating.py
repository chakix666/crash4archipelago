"""Works out the 1-10 difficulty rating of every level (LEVEL_DIFFICULTY in worlds/crash4/data.py).

Run:  python tools/difficulty_rating.py          -> prints the ratings, ready to paste into data.py
To re-tune: change WEIGHTS, the community lists or the data below, run again, paste the result.

Ingredients (each scaled 0..1 across the levels, then weighted):
  community - places on "hardest levels" lists (higher place = more points); a level nobody mentions gets 0
  length    - Gold time-trial relic time
  story     - position in the normal game (1-1 easiest)
  masks     - number of masks the level needs (data.LEVEL_MASK_REQUIREMENTS)
  tightness - how close the developer time is to the Gold and Platinum times (less room for mistakes)
  boxes     - box count; NOT used for Dingodile levels (vacuum levels are full of boxes, which says nothing
              about difficulty there)
Bosses have no relic times or boxes, so their rating uses the other ingredients.

Sources (read 2026-11-27):
  Box counts and relic times: Bandipedia level pages (crashbandicoot.fandom.com), "boxes", "relictimes", "developertime"
  WhatCulture, "Crash Bandicoot 4: 10 Hardest Levels Ranked"
  GamingBolt, "Crash Bandicoot 4: It's About Time - 15 Hardest Levels"
  Game Rant, "Crash Bandicoot hardest levels" (mentions Rush Hour, The Crate Escape, Toxic Tunnels)
  WatchMojo, "10 Hardest Crash Bandicoot Levels" (includes The Crate Escape, Toxic Tunnels)
  Fandom, "Top 5 Hardest Crash Bandicoot Levels" (Cortex Castle #3)
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "worlds", "crash4"))
import data as d  # noqa: E402

WEIGHTS = {"community": 0.35, "length": 0.20, "story": 0.15, "masks": 0.15, "tightness": 0.10, "boxes": 0.05}

# Hardest first.
WHATCULTURE_TOP10 = ["Toxic Tunnels", "Rush Hour", "Bears Repeating", "The Crate Escape", "Draggin' On",
                     "Run It Bayou", "Crash Landed", "Out for Launch", "Off-Balance", "Cortex Castle"]
GAMINGBOLT_TOP15 = ["Cortex Castle", "Food Run", "Nitro Processing", "Dino Dash", "Fossil Fueled", "A Hole in Space",
                    "Stowing Away", "Toxic Tunnels", "Snow Way Out", "Rush Hour", "The Crate Escape", "Draggin' On",
                    "Jetboard Jetty", "Give It a Spin", "Off Beat"]
# Game Rant, WatchMojo, Fandom
MENTIONS = {"Rush Hour": 5, "The Crate Escape": 10, "Toxic Tunnels": 10, "Cortex Castle": 8}

BOXES = {
    "Rude Awakening": 104, "N. Sanity Peak": 86, "A Real Grind": 153, "Crash Compactor": 136, "Hit the Road": 168,
    "Truck Stopped": 193, "Booty Calls": 173, "Thar He Blows!": 283, "Hook, Line, and Sinker": 100,
    "Jetboard Jetty": 196, "Give It a Spin": 212, "Potion Commotion": 175, "Draggin' On": 139, "Off-Balance": 187,
    "Off Beat": 215, "Home Cookin'": 398, "Run It Bayou": 272, "No Dillo Dallying": 502, "Snow Way Out": 153,
    "Ship Happens": 176, "Stay Frosty": 137, "Bears Repeating": 227, "Building Bridges": 228,
    "Blast to the Past": 110, "Fossil Fueled": 101, "Dino Dash": 159, "Rock Blocked": 317, "Out for Launch": 189,
    "Shipping Error": 230, "Stowing Away": 152, "Crash Landed": 234, "Food Run": 171, "Rush Hour": 441,
    "The Crate Escape": 122, "Nitro Processing": 135, "Toxic Tunnels": 273, "Cortex Castle": 170,
    "Seeing Double": 129
}

RELIC_TIMES = d.RELIC_TIMES_TEXT  # level | Sapphire | Gold | Platinum | Developer (see data.py)
def secs(t: str) -> float:
    p = t.replace(".", ":").split(":")
    if len(p) != 3:
        raise ValueError(f"time {t!r} is not m:ss.cc")
    return int(p[0]) * 60 + int(p[1]) + int(p[2]) / 100


def scaled(values):
    lo, hi = min(values.values()), max(values.values())
    if hi == lo:  # every value the same: no spread to scale
        return {k: 0.0 for k in values}
    return {k: (v - lo) / (hi - lo) for k, v in values.items()}


def ratings():
    times = {}
    for line in RELIC_TIMES.splitlines():
        n, s, g, p, dv = line.split("|")
        times[n] = {"gold": secs(g), "plat": secs(p), "dev": secs(dv)}
    community = {}
    for rank, n in enumerate(WHATCULTURE_TOP10, 1):
        community[n] = community.get(n, 0) + 11 - rank
    for rank, n in enumerate(GAMINGBOLT_TOP15, 1):
        community[n] = community.get(n, 0) + (16 - rank) * 10 / 15
    for n, pts in MENTIONS.items():
        community[n] = community.get(n, 0) + pts
    top = max(community.values())
    dingo = {n for n, cs in d.LEVEL_CHARACTER_REQUIREMENTS.items() if "Dingodile" in cs}
    ing = {
        "community": {lv.name: community.get(lv.name, 0) / top for lv in d.LEVELS},
        "story": scaled({lv.name: lv.index for lv in d.LEVELS}),
        "masks": {lv.name: len(d.LEVEL_MASK_REQUIREMENTS.get(lv.name, [])) / 4 for lv in d.LEVELS},
        "length": scaled({n: t["gold"] for n, t in times.items()}),
        "tightness": scaled({n: (t["dev"] / t["gold"] + t["dev"] / t["plat"]) / 2 for n, t in times.items()}),
        # scaled across ALL levels (as in the table agreed on 2026-11-27), then left out for Dingodile levels
        "boxes": {n: v for n, v in scaled(BOXES).items() if n not in dingo},
    }
    score = {}
    for lv in d.LEVELS:
        parts = {k: v[lv.name] for k, v in ing.items() if lv.name in v}
        score[lv.name] = sum(WEIGHTS[k] * x for k, x in parts.items()) / sum(WEIGHTS[k] for k in parts)
    lo, hi = min(score.values()), max(score.values())
    # one decimal: whole numbers threw away the differences inside a step (e.g. 4.0 and 4.4 both became 4)
    return {n: round(1 + 9 * (s - lo) / (hi - lo), 1) for n, s in score.items()}


if __name__ == "__main__":
    r = ratings()
    for lv in d.LEVELS:
        print(f'    "{lv.name}": {r[lv.name]},')
