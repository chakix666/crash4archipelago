# Developing Crash 4 Archipelago

For players: see the [README](../README.md). This page is for working on the project: how the parts fit together,
where everything is, how to try a change in the game, the tests, developer mode and making a release.

The project's rules for working on it (also for AI helpers) are in [`CLAUDE.md`](../CLAUDE.md).
[`DESIGN.md`](DESIGN.md) says what the randomiser does and why, [`ROADMAP.md`](ROADMAP.md) what is done and what
comes next, and [`FINDING_HOOKS.md`](FINDING_HOOKS.md) how the mod reads and changes the game.

## How it fits together

Three parts talk to each other:

```
Archipelago server  <-websocket->  client (Python)  <-files ("bridge")->  game mod (UE4SS Lua, inside Crash 4)
```

- The **apworld** (`worlds/crash4/`) is what Archipelago uses to generate a seed: the items, the checks, the locks
  and the rules.
- The **client** (`worlds/crash4/client.py`) talks to the Archipelago server.
- The **game mod** (`mod/Crash4AP/`) runs inside the game through UE4SS. UE4SS Lua cannot open network connections,
  so the client and the mod share a folder, `%LOCALAPPDATA%\Crash4AP\<seed>_<slot>\` (inbox.txt, outbox.txt,
  slot_data.lua; the file list is at the top of `client.py`).

## Where everything is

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
  game_process.py         is the game running? (a client the game started closes with it)
  one_client.py           only one client at a time (client.lock)
  chat.py                 chat from the game (chat.txt)
  report.py               bug reports (/report, F3): the zip
  docs/                   the game page and the setup guide that Archipelago shows
  test/                   Archipelago-style tests of the world (run by tests/test_real_ap.py)
mod/Crash4AP/             the game mod (enabled.txt switches it on in UE4SS)
  debug_panel.py          developer mode's debug panel (writes debug_state.lua)
  scripts/
    main.lua              bridge: reads inbox / slot data, writes checks to the outbox, keeps lua_state.txt
    safefile.lua          safe file writes (a crash never leaves a half-written file)
    sync.lua              makes the save match Archipelago (re-sync on connect, received items only)
    hooks.lua             save scan (what the save holds), effect / DeathLink entry points
    core.lua              the game-side core: set-up (install) and the 2 s watcher loop; loads:
      diag.lua            the shared table (Diag.<name>): only names several files use; each file keeps its own
                          names in its own table (Map, Panel, Locks, Effects, ...), listed at the top of the file
      util.lua            small helpers; game objects by name (find, named), kept widgets with a guard (keep),
                          running a step so that its errors are logged (guard), now or later (later)
      kinds.lua           check kind numbers and save field names, built from generated_data.lua
      locks.lua           level requirements, locked-node text, check state, slot data
      level_panel.lua     the map's level panel: text, items line, gem outlines
      details.lua         the checks on a level's gems, tape, relic and star (for the next two)
      journal.lua         the Tracker (the game's Level Stats): its menu button, the seed's order, locked levels, checks
      preview.lua         the level preview (Play Level / N. Verted): the same checks
      map_shuffle.lua     level shuffle on the map nodes, arrival / Enter hooks, what runs when the map loads
      map_setup.lua       getting the map ready: levels unlocked, paths open, islands loaded, slow starts
      level_results.lua   level end, gems, tapes, relics, N. Sane Relics, level watch
      effects.lua         deaths, DeathLink, the waiting list of received extras and traps, lives
      item_effects.lua    what each extra and trap does: one entry each (a new one goes here)
      nitro.lua           the Nitro Countdown Trap
      ui_feed.lua         the in-game message feed (reads feed.txt; bottom left on the map and in levels)
      ui_items.lua        the collected-items panel on the map (passes as pictures, Progression row)
      ui_common.lua       shared UI helpers (colours, drawing places)
      ui_status.lua       the connection status (map and level line, feed lines); starting / closing the client
      ui_connectbox.lua   the connect box (F1, map and levels)
      ui_chat.lua         the chat box (F2, map and levels; /show, /hide, /restart)
      debug_probes.lua    developer tools: F9 snapshot, debug panel, test keys (developer mode only)
    requirements.lua      made-up test locks, used only in developer mode without a seed
    generated_data.lua    GENERATED from data.py: python tools/gen_lua_data.py (never edit by hand)
vendor/ue4ss/             UE4SS and its Crash 4 settings, shipped in the release (see its README)
examples/                 the example player YAML shipped in the release
tools/
  build_apworld.py        builds dist/crash4.apworld
  package_release.py      builds the release files (see "Making a release")
  gen_lua_data.py         writes generated_data.lua from data.py and the version
  lua_check.py            the mod's Lua: syntax, undefined names, the load tests (tests/lua/load_*.lua)
  compare_visit.py        what does the mod do differently from an older version? (a scripted visit)
  read_log.py             errors and slow steps of a game session
  check_apworld.py        checks a built apworld's manifest against a real Archipelago
  real_generate.py        generates real seeds with a real Archipelago
  multiworld_check.py     compares versions of the world over many real multiworlds
  difficulty_rating.py    works out the levels' difficulty ratings for data.py
tests/                    the tests (below); tests/lua/ holds the Lua ones
docs/                     the documents above, plus GAME_DATA.md, HOW_IT_WORKS.md (for players),
                          release_notes.md and branches/ (each branch's full story)
.github/                  the GitHub checks (workflows/tests.yml), the pull request list, the issue forms
LICENSE                   MIT
```

## Trying a change in the game

Once:

1. Install the game files from a release as a player would (the
   [setup guide](../worlds/crash4/docs/setup_en.md)): that puts UE4SS, its Crash 4 settings and the mod in
   `...\Lava\Binaries\Win64\`.
2. Create `dev_mode.txt` in `%LOCALAPPDATA%\Crash4AP\` for the test keys and fuller logs (see "Developer mode").

After each change:

- **Mod:** copy `mod/Crash4AP/scripts/` over `...\Win64\Mods\Crash4AP\scripts\` and start the game. The mod writes
  its lines to `...\Win64\UE4SS.log`, each starting with `[Crash4AP]`.
- **Game data** (`data.py`): run `python tools/gen_lua_data.py` first, and copy the new `generated_data.lua` too.
- **Apworld or client:** `python tools/build_apworld.py`, then double-click `dist/crash4.apworld` to install it into
  Archipelago.

The first start after new files went into the game folder sometimes closes the game after a few seconds, with no
error; starting again works.

## Tests

Run every test after every change: `python -I tests/<name>.py` for each `tests/test_*.py` (no Archipelago install
needed; the Lua ones need `texlua`). Each prints `ok` / `FAIL` lines and ends with "all good" or the list of
failures. `python -m pytest tests` runs them too.

```
python -I tests/test_world.py           generation logic on stand-ins for Archipelago (also checks generated_data.lua)
python -I tests/test_ap_rules.py        Archipelago's own world checks (test/general), copied for our world
python -I tests/test_real_ap.py [AP]    the REAL Archipelago's general tests, our world tests (worlds/crash4/test) and
                                        real seeds (skips without an Archipelago folder)
python -I tests/test_bridge_format.py   slot_data.lua writing (Lua round trip with texlua if available)
python -I tests/test_feed.py            the in-game message feed: which messages, colours, line format
python -I tests/test_bridge_io.py       the client's bridge files: outbox reading, client state, seed folder names
python -I tests/test_client_bridge.py   the real client.py: reconnects, restarts, DeathLink counting, scouting
                                        (the stand-ins for Archipelago are in tests/client_stubs.py)
python -I tests/test_client_trouble.py  the real client.py when something goes wrong: the connection breaks, a second
                                        client, files the game holds
python -I tests/test_mod_main.py        the mod's main.lua under texlua: held checks, GOAL, saved effects
python -I tests/test_mod_lua.py         the mod under texlua with stand-ins for UE4SS: tests/lua/load_*.lua, one file per
                                        part of the mod (the stand-ins are in tests/lua/standins.lua)
python -I tests/test_status.py          the connection status: states, plain-word reasons, closing with the game
python -I tests/test_game_process.py    how the client sees that the game was closed
python -I tests/test_last_connect.py    remembered connection details and connect requests
python -I tests/test_tracker_tables.py  the Tracker's own tables against data.py and docs/GAME_DATA.md
python -I tests/test_chat.py            chat lines from the game
python -I tests/test_report.py          bug reports: what goes into the zip, and what never does
python -I tests/test_package.py         the release files: what each holds, and nothing else
ruff check                              the linter (ruff.toml): real mistakes and lines over 120 characters
luacheck mod                            the linter for Lua (.luacheckrc): unused and shadowed names (Debian / Ubuntu:
                                        apt install lua-check)
python -I tests/test_searches.py        performance: how often the mod searches the whole game, in the scripted visit
python -I tests/test_read_log.py        the log reader
python -I tests/test_house_rules.py     the house rules (below)
python tools/lua_check.py               the mod's Lua: syntax, undefined names, the load tests
```

An error inside a step of the mod is caught so the other steps go on, and written to the log as `[error] file:line: what`
(`U.guard` in `util.lua`). A plain `pcall` is for what may fail in normal play, such as reading a game object that is
going away.

Two tools go with every round in the game:

- **Before it, `python tools/compare_visit.py [version]`.** `version` is the branch yours goes into, `1.0.4` or
  `1.1`. The mod plays a fixed story twice on stand-ins for the game, once as it was in `version` (`main` when you
  give none) and once as it is now, and the tool shows every step that is not the same: log lines, game functions
  called, values written. The story (`tests/lua/visit.lua`): the map opens, walking over open and locked spots,
  items that open them, Enter, a level, a quick restart, back to the map, a new save. The tool does not know what is
  right: you read the differences, and each must be one you meant to make. It only sees what is in the story: the
  Tracker, the finish line and the effects are not, they have their own tests.
- **After it, `python tools/read_log.py [log or bug report zip]`.** Shows every error, and the steps that took longest,
  those felt in play first.

The stand-ins in `tests/ap_stubs.py` count and sweep like Archipelago (only progression items change the logic),
but they are stand-ins. So when the apworld changes, also test against a real Archipelago (a copy of its source):

- `python -I tests/test_real_ap.py <archipelago folder>`: Archipelago's `test/general`, our world tests and real
  seeds;
- `python tools/real_generate.py <archipelago folder> [seeds]`: `Generate.py` on every option set and preset;
- `python tools/multiworld_check.py <archipelago folder>`: compares versions of the world in real multiworlds.

GitHub runs the tests by itself on every pull request and every push to `main`, `1.0.4` and `1.1`
(`.github/workflows/tests.yml`; a green tick or a red cross on the commit): on Linux and on Windows with Lua 5.4,
the linters, and against real Archipelago 0.6.7 and 0.6.8.

## House rules

`tests/test_house_rules.py` checks what a computer can check; the rest is for the code review (the list in
`.github/pull_request_template.md`).

**Quality comes first, size is only a sign.** What we want is code that can be changed without fear: you find the place
quickly, read one part without knowing all the others, and a test says when it breaks. Length does not decide that, but
code that lost it is nearly always long, and length is the part a computer can count. So a limit asks a question: *is
this still one thing?*

- **Yes, and it reads well from top to bottom** (a window being laid out, a table of data): leave it, and put it in
  `ALLOWED` in the test with the reason.
- **No, it does two things, or you need "and" to say what it does:** split it where the two meet. Each part gets a name
  that says what it does.
- **Never split only to get under the number.** `part1` / `part2`, or a part that needs ten values handed to it, is worse
  than one long function.

The checked rules:

| Rule | Why |
|---|---|
| A file has at most 1,000 lines, a function 100 | beyond that it is usually more than one thing |
| A function takes at most 30 decisions (if, loop, and, or) | each one is another way through it to keep in your head |
| No search of the whole game while playing or standing on the map (`tests/test_searches.py`) | one takes 35-95 ms: a stutter |
| The mod runs a whole step with `U.guard`, not `pcall`, and a later one with `U.later` | an error must be seen in the log |
| A name several files of the mod share is listed at the top of the file it belongs to | you see what a change can break |
| No dates, review numbers or rounds in the code | a comment says what the code does now; the story is in the branch file |
| No link to a chat anywhere | the repository is public |
| The roadmap links to every file in `docs/branches/` | nothing gets lost |

For the tests:

- **One file for one part of the project**, and no test needs another one to have run before it.
- **A test checks what the code does, not how it is written.** If tidying breaks a test although nothing changed for the
  player, the test was too close to the code.
- **A bug gets a test that fails without the fix.** That matters more than how many tests there are. We do not aim for a
  number or a percentage.
- **Some repetition is fine in a test** when it lets you read the test on its own; in the code it is not: the third copy
  becomes one function.

## Developer mode

The mod's test tools are off for players. To switch them on, create an empty file `dev_mode.txt` in
`%LOCALAPPDATA%\Crash4AP\` and start the game (delete it and restart to switch off). Then:

- test keys: F4 full shuffle on / off, F5 replay first-arrival cutscenes, F6 open every map path, F7 every lock
  off / on, F8 save scan, F9 snapshot, Ctrl+O object scan (all write to `UE4SS.log`)
- the full trace log (a player's log keeps only what helps find a problem)
- the debug panel (`mod/Crash4AP/debug_panel.py`, writes `debug_state.lua`) is read every 2 s
- without a seed, the made-up test locks in `requirements.lua` show on the map
- with `test_gem_fallback.txt` also in that folder, the results screen is not used for gems: every level's gems come
  from the end-of-level object (the backup), so it can be tried on any level

F1 (connect), F2 (chat) and F3 (bug report) always work. The log says which mode is on: `[dev] developer mode ...`.

## Making a release

1. Set the new version in `worlds/crash4/archipelago.json` (`world_version`), then run `python tools/gen_lua_data.py`:
   the mod and the client both know their version and tell the player when they are from different releases.
2. Update `docs/release_notes.md`: its first line must name that version (the build stops otherwise), and it is the
   text of the GitHub release page.
3. Run every test, then `python tools/package_release.py`. It builds `dist/release/`:
   - `crash4.apworld`: the Archipelago world;
   - `Crash4AP_game_files_v<version>.zip`: UE4SS from `vendor/ue4ss/` plus the mod in `Mods/Crash4AP/`;
   - `Crash4_Player.yaml`: the example settings;
   - `RELEASE_NOTES.md`: the release page's text.

   The same commit always gives the same files, byte for byte.
4. Install the game files zip into a clean game folder and play a little (the setup guide, step by step).
5. Tag the commit (`v<version>`) and make a GitHub release from the tag: the text from `RELEASE_NOTES.md`, the
   other three files attached.
