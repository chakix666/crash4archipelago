# Branch fix/level-stats: levels started from the Level Stats screen (#20)

## The report (issue #20, ninpalk, 1.0.2)

From the map's Level Stats screen any level can be started, locked or not, and its checks count. The reporter goaled
by starting The Past Unmasked from there with 17 of 20 Final Boss Keys.

## What their bug report shows (31 Dec)

- 07:36 Blast to the Past (7-1) entered from the map (`[enter] node 5-3B -> playing 7-1`).
- Then, with no `[enter]` line (so not from the map): `L082` (07:46), `L074` three times (07:47-07:50), `L096`
  (07:54, the final boss).
- **Checks for the wrong level:** the mod still took the level to be 7-1 (`Diag.entered_level`), so a Time Trial in
  `L074` (Rock Blocked, 3-2) sent Blast to the Past's Sapphire and Gold.
- **The goal while locked:** 07:58 the save scan saw the final boss beaten (`10-BOSS`): its check and GOAL were sent.
  Nothing checks a level is open in the seed before sending (`send_location`, `AP.goal` in `main.lua`).

## Why

1. Locked levels are only blocked on the map (the blank-target trick); the Level Stats screen does not use the map.
2. The level being played is taken from the last map spot entered (`Diag.entered_level`, set by the LevelSelect
   hook), not from the game.
3. Sending a check or the goal never asks whether the level is open in the seed.

## Findings

- A level's game flow names its map folder (`LavaSPGameFlow /L074/Maps/...`). From the owner's logs and this report,
  26 folders matched to levels; **the A and B levels share a folder** (2-3 and 2-3B both `L078`, 6-3 and 6-3B
  `L084`, 5-3 and 5-3B `L082`, 7-3 and 7-3B `L088`), so the folder alone does not name the level.

## Plan

To be agreed with the owner (see the conversation): fix the Level Stats screen itself, and keep checks for levels
that are not open in the seed until they are.
