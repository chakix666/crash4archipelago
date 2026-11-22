# Crash Bandicoot 4 - Archipelago (v0.1 scaffold)

```
worlds/crash4/        the apworld (generation logic). Zip the folder as crash4.apworld.
  data.py             levels, tapes, gem objectives, id scheme (no Archipelago imports)
  items.py locations.py options.py __init__.py   standard AP world files
  client.py           Python client: AP server <-> bridge folder
mod/Crash4AP/         UE4SS Lua mod. Copy into UE4SS's Mods folder.
  scripts/main.lua    bridge + state (done, untested in game)
  scripts/hooks.lua   game-specific hooks (TODO, see docs/FINDING_HOOKS.md)
  scripts/generated_data.lua   generated from data.py: python tools/gen_lua_data.py
tests/                stub-based logic tests: python -I tests/test_world.py
```

## What exists
- 43 levels, 5 bosses, 21 tapes, 6 gem objectives per level, N. Verted checks (558 locations at most)
- Items: 9 dimension passes, 4 masks, extra lives, wumpa, 2 traps
- Logic: levels chain in story order, a pass opens each dimension, N. Verted needs Stage Dive,
  masks gate levels listed in `LEVEL_MASK_REQUIREMENTS` (currently empty, fill in while playing)

## What does not exist yet
- Any code that detects checks in the real game (hooks.lua TARGETS are empty)
- Enforcement of passes/masks inside the game
- Timeline levels (Cortex / Dingodile / Tawna), boss N. Verted, Flashback levels as locations
- Verification against a real Archipelago install (see below)

## Before trusting it
1. Drop `worlds/crash4` into Archipelago's `worlds` folder (or zip it as `crash4.apworld`), then generate a
   seed with the real generator; the stubs in tests/ only prove my code is self-consistent.
2. `archipelago.json` is minimal; check the apworld spec for the version of Archipelago you use.
3. The Lua has not been run: no Lua interpreter was available here, and it needs the game anyway.
