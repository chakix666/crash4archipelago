# Game data read from the game files

Which map folder holds which level, and which Quantum Masks each map hands out. This is where the mask data in
`worlds/crash4/data.py` (`LEVEL_MASK_REQUIREMENTS`) comes from. Read from an FModel export of the PC game files
(`Output/Exports/Lava/Plugins/Levels/SinglePlayer`).

## Map folder -> level

Matched by the cutscene names in each folder (e.g. `C_GIntro_078_Waste3` + `..._Buddy`).
Folders marked "pair" hold a Crash level and its character (B) level in the same maps.

| Folder | Level(s) |
|---|---|
| L134 | 1-1 Rude Awakening |
| L045 | 1-2 N. Sanity Peak |
| L077 | 2-1 A Real Grind |
| L062 | 2-2 Crash Compactor |
| L078 | pair: 2-3 Hit the Road + 2-3B Truck Stopped |
| Boss/L092 | 2-BOSS Stage Dive |
| L057 | pair: 3-1 Booty Calls + 3-1B Thar He Blows! |
| L074 | 3-2 Hook, Line, and Sinker |
| L079 | 3-3 Jetboard Jetty |
| L113 | pair: 4-1 Give It a Spin + 4-1B Potion Commotion |
| L071 | 4-2 Draggin' On |
| L080 | 4-3 Off-Balance |
| Boss/L093 | 4-BOSS Trouble Brewing |
| L127 | 5-1 Off Beat |
| L068 | 5-2 Home Cookin' |
| L082 | pair: 5-3 Run It Bayou + 5-3B No Dillo Dallying |
| L038 | pair: 6-1 Snow Way Out + 6-1B Ship Happens |
| L083 | 6-2 Stay Frosty |
| L084 | pair: 6-3 Bears Repeating + 6-3B Building Bridges |
| Boss/L094 | 6-BOSS 4th Time's a Charm |
| L059 | 7-1 Blast to the Past |
| L076 | 7-2 Fossil Fueled |
| L088 | pair: 7-3 Dino Dash + 7-3B Rock Blocked |
| L087 | pair: 8-1 Out for Launch + 8-1B Shipping Error |
| L085 | 8-2 Stowing Away |
| L086 | 8-3 Crash Landed |
| Boss/L095 | 8-BOSS A Hole in Space |
| L089 | 9-1 Food Run |
| L090 | 9-2 Rush Hour |
| L047 | 9-3B The Crate Escape |
| L049 | 10-1 Nitro Processing |
| L036 | 10-2 Toxic Tunnels |
| L091 | pair: 10-3 Cortex Castle + 10-3B Seeing Double |
| Boss/L096 | 10-BOSS The Past Unmasked |
| L111 | the world map |

Boss folders are assumed to be in story order (L092..L096); their mask pickups agree with the wiki.

## Mask pickups per map

A mask pickup is a `BP_LavaMaskDispenser` (or native `LavaMaskDispenser`) actor; its `MaskActorClass` says which
mask (default when unset: PhaseShift). Pickups were found in the `design`, `design_2`, `Enemy` and `Crates` sub-maps.

| Folder | Pickups |
|---|---|
| L077 | Lani-Loli x4 |
| L062 | Lani-Loli x2 |
| L078 | Lani-Loli x1 |
| L092 | Lani-Loli x1 |
| L079 | Lani-Loli x1 |
| L113 | Akano x4 |
| L071 | Akano x5 |
| L080 | Akano x4, Lani-Loli x1 |
| L093 | Akano x1 |
| L127 | Lani-Loli x4 |
| L038 | Kupuna-Wa x4 |
| L083 | Kupuna-Wa x4 |
| L084 | Kupuna-Wa x5 |
| L059 | Kupuna-Wa x1 |
| L088 | Lani-Loli x1 |
| L087 | Ika-Ika x8 |
| L085 | Ika-Ika x3, Akano x3 |
| L086 | Ika-Ika x3 |
| L095 | all four |
| L089 | all four |
| L049 | Kupuna-Wa x1, Ika-Ika x1 |
| L091 | all four |
| none | L134, L045, L057, L074, L068, L082, L094 (boss script), L076, L090, L047, L036, L096 |

Still open: in a pair folder it is not known which pickups belong to which of the two levels. Where the fan wiki
confirms one level of the pair, that level gets the masks; the other six (Truck Stopped, Potion Commotion, Dino Dash,
Rock Blocked, Shipping Error, Seeing Double) need no mask in logic until they are checked in the game (on the
roadmap, New Items).
