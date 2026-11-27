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
MENTIONS = {"Rush Hour": 5, "The Crate Escape": 10, "Toxic Tunnels": 10, "Cortex Castle": 8}  # Game Rant, WatchMojo, Fandom

BOXES = {"Rude Awakening":104,"N. Sanity Peak":86,"A Real Grind":153,"Crash Compactor":136,"Hit the Road":168,"Truck Stopped":193,
"Booty Calls":173,"Thar He Blows!":283,"Hook, Line, and Sinker":100,"Jetboard Jetty":196,"Give It a Spin":212,"Potion Commotion":175,
"Draggin' On":139,"Off-Balance":187,"Off Beat":215,"Home Cookin'":398,"Run It Bayou":272,"No Dillo Dallying":502,"Snow Way Out":153,
"Ship Happens":176,"Stay Frosty":137,"Bears Repeating":227,"Building Bridges":228,"Blast to the Past":110,"Fossil Fueled":101,
"Dino Dash":159,"Rock Blocked":317,"Out for Launch":189,"Shipping Error":230,"Stowing Away":152,"Crash Landed":234,"Food Run":171,
"Rush Hour":441,"The Crate Escape":122,"Nitro Processing":135,"Toxic Tunnels":273,"Cortex Castle":170,"Seeing Double":129}

# level | Sapphire | Gold | Platinum | Developer  (the wiki writes two of them with ":" instead of ".")
RELIC_TIMES = """Rude Awakening|1:40.98|1:20.45|0:53.97|0:39.27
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


def secs(t: str) -> float:
    p = t.replace(".", ":").split(":")
    return int(p[0]) * 60 + int(p[1]) + int(p[2]) / 100


def scaled(values):
    lo, hi = min(values.values()), max(values.values())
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
