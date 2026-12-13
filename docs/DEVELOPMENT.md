# Developing Crash 4 Archipelago

For players: see the [README](../README.md). This page is for working on the project: how the parts fit together,
the layout, the tests and developer mode. The project's rules for working on it (also for AI helpers) are in
[`CLAUDE.md`](../CLAUDE.md); `docs/DESIGN.md` says what and why, `docs/ROADMAP.md` where we are.

## How it fits together

Three parts talk to each other:

```
Archipelago server  <-websocket->  client (Python)  <-files ("bridge")->  game mod (UE4SS Lua, inside Crash 4)
```

UE4SS Lua cannot open network connections, so the client and the mod share a folder,
`%LOCALAPPDATA%\Crash4AP\<seed>_<slot>\` (inbox.txt, outbox.txt, slot_data.lua; see `worlds/crash4/client.py`).

## Layout

```
worlds/crash4/            the apworld (zip it with tools/build_apworld.py -> dist/crash4.apworld)
  data.py                 game data: levels, keys, masks, difficulty, relic times, ids (no Archipelago imports)
  __init__.py             generation: dimension order, shuffle, locks, keys, regions and rules, slot data, spoiler
  items.py locations.py options.py
  client.py               the client: Archipelago server <-> bridge folder
  bridge_io.py            the client's file handling, as plain testable functions
  bridge_format.py        writes slot_data.lua
  feed.py                 the in-game message feed: which server messages, their colours, feed.txt lines
  status.py               the connection status for the game (status.txt), closing with the game
  last_connect.py         the remembered connection (last_connect.txt) and the game's connect requests
  chat.py                 chat from the game (chat.txt)
mod/Crash4AP/scripts/     the UE4SS mod (copy mod/Crash4AP into the game's ...\Win64\Mods\ folder)
  main.lua                bridge: reads inbox / slot data, writes checks to the outbox, keeps lua_state.txt
  sync.lua                makes the save match Archipelago (re-sync on connect, received items only)
  hooks.lua               save scan (what the save holds), effect / DeathLink entry points
  core.lua                the game-side core: settings, set-up (install) and the 2 s watcher loop; loads:
    diag.lua              the shared table (Diag.<name>): only names several files use; each file keeps its own
                          names in its own table (Map, Panel, Locks, Effects, ...), listed at the top of the file
    util.lua              small helpers; game objects by name (find, named) and kept widgets with a guard (keep)
    kinds.lua             check kind numbers and save field names, built from generated_data.lua
    locks.lua             level requirements, locked-node text, check state, slot data
    level_panel.lua       the map's level panel: text, items line, gem outlines
    map_shuffle.lua       level shuffle on the map nodes, arrival / Enter hooks, islands
    level_results.lua     level end, gems, tapes, relics, N. Sane relic, level watch
    effects.lua           deaths, DeathLink, item effects, lives
    ui_feed.lua           the in-game message feed (reads feed.txt; bottom left on the map and in levels)
    ui_items.lua          the collected-items panel on the map (passes as pictures, Progression row; missing faded)
    ui_common.lua         shared UI helpers (colours) and what UI experiment 1 taught us
    ui_status.lua         the connection status (map and level line, feed lines) and starting / closing the client
    ui_connectbox.lua     the connect box (F1, map and levels)
    ui_chat.lua           the chat box (F2, map and levels; /show, /hide, /restart)
    debug_probes.lua      developer tools: F9 snapshot, debug panel, test keys (developer mode only)
  generated_data.lua      GENERATED from data.py: python tools/gen_lua_data.py (never edit by hand)
tools/                    gen_lua_data.py, build_apworld.py, check_apworld.py, difficulty_rating.py,
                          lua_check.py, real_generate.py, multiworld_check.py
tests/                    python -I tests/<file>.py for each test_*.py (no Archipelago install needed)
docs/                     DESIGN.md (what and why), ROADMAP.md (progress, findings), GAME_DATA.md, FINDING_HOOKS.md
```

## Tests

```
python -I tests/test_world.py           generation logic on stand-ins for Archipelago (also checks generated_data.lua)
python -I tests/test_ap_rules.py        Archipelago's own world checks (test/general), copied for our world
python -I tests/test_real_ap.py [AP]    the REAL Archipelago's general tests, our world tests (worlds/crash4/test) and
                                        real seeds (skips without a folder)
ruff check                              the linter (ruff.toml): unused imports, undefined names, long lines
python -I tests/test_bridge_format.py   slot_data.lua writing (Lua round trip with texlua if available)
python -I tests/test_feed.py            the in-game message feed: which messages, colours, line format
python -I tests/test_bridge_io.py       the client's bridge files: outbox reading, client state, seed folder names
python -I tests/test_client_bridge.py   the real client.py: reconnects, restarts, DeathLink counting, scouting
python -I tests/test_mod_main.py        the mod's main.lua under texlua: held checks, GOAL, saved effects
python -I tests/test_mod_lua.py         every mod Lua file loads under texlua with stand-ins (tests/lua/)
python -I tests/test_status.py          the connection status: states, plain-word reasons, closing with the game
python -I tests/test_last_connect.py    remembered connection details and connect requests
python -I tests/test_chat.py            chat lines from the game
python -I tests/test_report.py          bug reports: what goes into the zip, and what never does
python -I tests/test_package.py         the release files: what each holds, and nothing else
```

GitHub runs all of this by itself on every push and pull request (`.github/workflows/tests.yml`; green tick or red
cross on the commit): on Linux with Lua 5.4, on Windows, and against real Archipelago 0.6.7 and 0.6.8.

## Making a release

`python tools/package_release.py` builds `dist/release/`: the apworld, the game files zip (UE4SS from
`vendor/ue4ss/`, see its README, plus the mod), the example YAML and the release page's text (`docs/release_notes.md`, which must start with the version in `worlds/crash4/archipelago.json`).

The stand-ins in `tests/ap_stubs.py` count and sweep like Archipelago (only progression items change the logic),
but they are still stand-ins. Against real Archipelago (a copy of its source): `python -I tests/test_real_ap.py
<archipelago folder>` copies `worlds/crash4` in and runs Archipelago's `test/general` plus real seeds;
`python tools/real_generate.py <archipelago folder> [seeds]` runs `Generate.py` on the option sets and presets;
`python tools/multiworld_check.py <archipelago folder>` compares versions in real multiworlds (Branch 2: 360 real
seeds and 780 multiworld seeds, no failures).

## Developer mode

The mod's test tools are off for players. To switch them on, create an empty file `dev_mode.txt` in
`%LOCALAPPDATA%\Crash4AP\` and start the game (delete it and restart to switch off). Then:

- test keys: F4 full shuffle on / off, F5 replay first-arrival cutscenes, F6 open every map path, F7 every lock
  off / on, F8 save scan, F9 snapshot, Ctrl+O object scan (all write to `UE4SS.log`)
- the debug panel (`mod/Crash4AP/debug_panel.py`, writes `debug_state.lua`) is read every 2 s
- without a seed, the made-up test locks in `requirements.lua` show on the map

F1 (connect), F2 (chat) and F3 (bug report) always work. The log says which mode is on: `[dev] developer mode ...`.
