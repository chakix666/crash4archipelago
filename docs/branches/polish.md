# Branch 3: Polish (`feature/polish`)

The working file for this branch (rule in `CLAUDE.md`): checklist, decisions, tries and findings. Lasting game
facts move to `docs/FINDING_HOOKS.md` at the merge. Started 2026-12-11 from `main` after the Branch 2 merge (PR #8).

## Checklist

1. [x] **Brainstorm** the scope with the owner (2026-12-11, "Scope" below).
2. [ ] Build and test one piece at a time (anything in `mod/` tested in game by the owner, one risky change per
       round, a proof log line and exact test steps each time).
3. [ ] Polish: anything that came up on the way.
4. [ ] Code review of the whole branch.
5. [ ] Fix what the review finds.
6. [ ] Merge into `main` (pull request, owner reviews, GitHub checks green).

## Scope (agreed with the owner, 2026-12-11)

Order of work. The P numbers are the ones used in the brainstorm with the owner.

Smoother play:
1. **P2** The ~150 ms freeze on the first extra or trap in a level: most of it is finding the level's lives rules
   (`FindAllOf`). Cache them per level or look them up once at level start.
2. **P14** The hitch when coming back to the map: one 2 s step took 106-172 ms right after a level (save scan,
   received items put into the save, map work). Measure the parts, then spread them over steps.

Things the owner hit:
3. **P1** Skip the story cutscene when an alternate-character level (Tawna, Dingodile, Cortex) is entered from the
   map (seen on The Crate Escape).
4. **P3** Move the F11 test key (F11 also leaves fullscreen).

Logs and reports:
5. **P13** A quieter log: a third of the lines in normal play are `[time]` traces (`Diag.timing_on = true`). Traces
   only in developer mode; real warnings (slow steps) always.
6. **P17** `/report`: a bug report for players.
   - `/report [note]` in the in-game chat (F2) and in the client window (owner: both); the note is optional (owner).
   - The client builds `Crash4AP_report_<date-time>.zip` and opens its folder; the feed says "Report saved".
   - In the zip: the note, the mod and apworld versions, the UE4SS log and the previous session's copy, the client
     log, the seed's bridge files (slot settings, inbox, outbox, lua_state, status) and which seed / slot.
   - Never in it: the room password or server login. Crash dumps (`crash_*.dmp`) stay out (owner); asked for by
     hand when needed.
   - The client keeps a copy of the UE4SS log when the game closes (the game overwrites it on start).
   - The mod's `loaded.` line names the mod and apworld versions.
   - Cost in play: nothing until asked (the client does the work); one file copy when the game closes.

Small extras:
7. **P4** Show the starting items to the player on the first map load ("You start with: ...").
8. **P7** Time trial: does a time exactly equal to a goal time earn the relic? (`<=` in level_results.lua now.)

Safety:
9. **P9** Game update safety: at start-up check the game build and the classes the mod needs, and say so clearly
   if they are not the ones it was made for.

Clean-up (no change in play):
10. **P10 + P15** Remove item 3's research hooks (`Diag.cinematic_hooks`, the `[where]` lines). Keep names, not objects (the crash rule): the level panel widget (`Diag.panel_cache`, found in
    item 2), the end-of-level rules (`Diag.eol_rules`, found in item 3), the chat / connect boxes' and items
    panel's own widgets (item 3's crash round).
    Remove finished experiments: about 12 always-off switches and their code (`probe_results`,
    `probe_timetrial`, `no_culling`, `reload_after_arrival`, `unlock_node`, `arrive_node`, `cull_activate`,
    `lock_controls_test`, `lock_active_test`, `level_end_hooks`, `log_signal_hook`, `death_probe`), map_shuffle's
    test rotation and "strategy" modes, and the finished probes in `debug_probes.lua` (move `island_probe` and
    `outline_probe` out first: they run in normal play).
11. **P11** Rename the "..._test" switches that are real features (`lock_invalid_test`, `lock_text_test`).
12. **P12** Split the shared `Diag` table gradually (one file per round, tested in game).
13. **P16** Optional: read only the new inbox lines (if P14's measuring shows it matters).

Moved out (owner, 2026-12-11):
- P5 mask pictures on the "Requires:" line: Branch 7 (the client inside the game).
- P8 mask data for the six shared-map levels: Branch 5 (masks don't unlock anything now).
- P6 N. Verted gem outlines: look fine in game, dropped.

## Work log

### Item 1 (P2): the first-extra freeze (2026-12-11)

Cause: the first extra or trap of a level looks up the level's lives rules with `FindAllOf`, which walks every
object in the game (`[time] item check took 156 ms` in the owner's test; the effect itself was 28 ms). The result was
already kept per level, so only the first lookup in each level froze.

The game's class dump (`CXXHeaderDump/TfbCore.hpp`) shows `ATfbCoreGameState.ActiveObjectRules`: the level's game
state lists its active rules. `Diag.level_rules` now reads that list first (`Diag.rules_from_state`: GameplayStatics
`GetGameState`, then `IsA` on each entry), and only searches every object if the rules are not in the list. Used
for the lives, Wumpa and time-trial rules.

Proof: one `[rules] <class>: from the level's rules list (N ms)` line per level and rules class; if the list ever
misses, `[rules] <class>: not in the level's rules list: searched every object (N ms)`.

Owner's test (2026-12-11, 15:42-15:44): `[rules] ObjectRules_PlayerLives: from the level's rules list (22 ms)` and
`[rules] ObjectRules_Wumpa: ... (0 ms)`: the list works. Extra Lives after the first showed no slow step. But the
first Wumpa Bundle still took 88 ms (`item check took 88 ms`; the effect itself 25 ms): its readiness check found
the player state with `FindFirstOf("LavaPlayerState")`, the same kind of search. Now `Diag.player_state` takes it from
the controller (`pc.PlayerState`), search as the fallback; proof `[rules] PlayerState: from the player's controller`.
Left as is: each effect takes ~24 ms itself (the game redrawing its counter).

Owner's test 2 (2026-12-11, 15:47; no lag seen): `PlayerState: from the player's controller (0 ms)`, but the first
Wumpa Bundle still took 119 ms in all (effect 51 ms with the first rules read 22 ms). The rest: the player's
controller, found with `FindFirstOf("LavaPlayerController")` the first time in each level. Now
`Diag.find_player_controller` asks the game (GameplayStatics `GetPlayerController(flow, 0)`) with the level's game
flow, whose path `ui_common.lua` keeps when the game creates it; the search stays as the fallback. Proof:
`[rules] PlayerController: from the level's game flow (N ms)`.

Owner's test 3 (2026-12-11, 15:51; "the fps dip a bit, but not a lot"): `PlayerController: from the level's game
flow (52 ms)`, player state 0 ms, Wumpa rules 1 ms, effect 32 ms; the first Wumpa Bundle's step still 120 ms. So the
lookups themselves are fast now, but the first game calls of a level cost ~50 ms whichever way the objects are found;
each effect then costs ~30 ms (the game updating its counter). Now `Diag.warm_level_lookups` does the effects'
lookups 4.5 s after a level starts (next to the lives reset), so the first extra finds them ready. Proof:
`[rules] level start: lookups for the effects done in N ms`, and the first extra's `item check` near 40 ms.

Owner's test 4 (2026-12-11, 15:56; "I think it was the same"): the warm-up ran at level start (`lookups for the
effects done in 37 ms`, the controller's first call 50 ms of it, during the level's start work). Then the first Extra
Life's step took 35 ms (was 120-156 ms) and the Wumpa Bundle's 62 ms (effect 28 ms). What is left is the effect
itself (~25-30 ms: the game's own counter update) plus reading the inbox (~8 ms) and, for the first Wumpa Bundle,
~30 ms more (likely the first `AddWumpa` / Wumpa `UpdateUI` call). A dip of 2-4 frames, which feels like the old one.

Item 1 closed by the owner (2026-12-11): stop here. The large freeze is gone; what is left is the game's own work for
an effect (~25-30 ms) plus reading the inbox. Splitting the step over two frames was offered and not needed.

### Item 2 (P14): the hitch when coming back to the map (2026-12-11)

Logs: one 2 s step on the map took 164-182 ms right after a level. Round 1 measures only: the
`[time] background check took N ms` line now names every part of the step that took 2 ms or more
(`hooks`, `level end`, `top line`, `panel`, `unlocks`, `re-sync`, `N. Verted`, `save scan`, `save items`,
`level watch`), e.g. `[save scan 31, panel 74]`. Nothing changes in play.

Owner's test (2026-12-11, 16:00-16:02), three returns to the map: 164 ms `[unlocks 29, re-sync 103, save scan 2,
save items 30]` (the first after connecting), 107 ms `[panel 47, unlocks 28, save items 30]`, 61 ms `[unlocks 27,
save items 30]`; `unlocks` ~28 ms also at every level start. Cause: `FindFirstOf("LavaSaveManager")` (~28 ms a search)
in 13 places of normal play (the Triple Spin check, `Sync.enforce` / `Sync.tick`, level results, map code, the new-save
log line), while the save scan already kept the object (`save scan 2`).

Round 2: `Diag.save_manager()` (diag.lua) finds the save manager once and keeps it while it is valid; it is
forgotten at the main menu (`Diag.save_may_change`, another save may be loaded). All 13 places use it (only the
research file `debug_probes.lua` still searches). The re-sync's "is the map loaded?" uses `Diag.on_map()` instead of
a search. Expected: `unlocks` and `save items` near 0, map returns around 50 ms (`panel` once), the first one after
connecting below 100 ms.

Owner's test (2026-12-11, 16:13-16:16): **the game crashed leaving the second level** (Rude Awakening, quit after
~15 s). The log stops after the level's last 2 s step; no map game flow. The game's crash report
(`Saved/Crashes/UE4CC-Windows-5CE8392E...`): access violation inside UE4SS at `UE4SS+87a0d4`, Lua frames under it,
called from a game function through UE4SS's ProcessEvent hook: a mod hook read a deleted object while the level was
torn down. The same signature as the Branch 1 crashes (kept finish-line object). Cause: round 2 kept the save
manager OBJECT (`Diag.save_mgr`), breaking the rule in `docs/FINDING_HOOKS.md` ("never keep a game object between
uses: keep its name"); the level-end hooks then asked a deleted object `IsValid()`.

Fix (round 3): `Diag.save_manager()` keeps only the save manager's path and looks it up by name for every use
(`StaticFindObject`, a direct lookup); one search when the name finds nothing (logged once:
`[save] save manager found by a search: <path>`, which also shows whether the game makes a new one per level).
`hooks.lua`'s scan no longer keeps it between scans either. The old map code's kept `Diag.save_mgr` (an older risk of
the same kind) goes through it too. Lua test: only the name is kept; a deleted one is never read.
Before the next test, round 2's measurements (same session): returns to the map 11 ms (first, with the re-sync 6 ms)
and 49 ms (`panel 46`); `unlocks` gone, `save items 2`.

Owner's test (2026-12-11, 16:21-16:28; five levels, finished, quit to map and quit right after entering): **no
crash**. `[save] save manager found by a search: /Engine/Transient.GameEngine_...:BP_GameInstance_Crash_C_...
.LavaSaveManager...` only twice, both at game start (the main menu forgets the name once): the save manager belongs
to the game instance, so the name stays good all session. Returns to the map: 41, 44, 42, 49 ms (were 61-164),
`[panel 37-46, save items 2-3]`; the first after connecting 9 ms. `level end` ~20 ms at each level start / exit
(loading screens) and 97 ms once at a finish (the results).

Left: `panel` (37-46 ms) is the level panel found with `FindAllOf("UI_SP_Map_Level_Info_C")` while the map fades
in. Found on the way: `Diag.panel_cache` KEEPS the panel widget object between uses (the rule above). Moved to the
clean-up item (10), to switch it to its name.

### Item 3 (P1): skip the story cutscene of alternate-character levels (2026-12-11)

Class dump (`Lava.hpp`): the level table row has `OverlandLevelSelectCinematicName` (a cinematic played on the map
when the level is selected); the map has states `CinematicMovePlayer` and `LevelCinematic`; every cinematic is run
by a `LavaCinematicController` (`FriendlyName`, `bCanBeSkipped`, `bMovePlayerIntoPosition`, `BP_SkipCinematic`).
Data table rows cannot be changed from Lua (level_panel.lua: reading them crashed), so the way in is the controller.

Round 1, research (log only): hooks (`function(self)` only) on the controller's `BP_OnCinematicStarted`,
`BP_OnCinematicSkipped`, `BP_EndCinematic`, `OnPlayerGotoCompleted`, the cinematic flow state's `OnCutsceneSkipped`
and the game flow's `GameFlowCinematicStart`. Each logs `[cinematic] ...`: the controller's name and class, skippable,
move-player, map / level, and the level last entered.

Found on the way: `Diag.eol_rules = self:get()` (level_results.lua) keeps the end-of-level rules object and reads it
later: the same crash rule. Added to the clean-up item (10).

Owner's test (2026-12-11, 16:32-16:35): hooks loaded (`GameFlowCinematicStart` could not be hooked);
`BP_OnCinematicStarted` NEVER fired, only `BP_EndCinematic` and the player's skip. Every level entered from the map:
1. On the map: `Start_9-3` / `Start_5-2` (`OLMap_BuddyStartCinematic_C`) for The Crate Escape and Home Cookin'
   (Dingodile), `Generic_LevelStart` (`OLMap_LevelStartCinematic_C`) for Dino Dash (Crash). All skippable,
   `move_player=false`. The owner skipped two of them on the map.
2. In the level: `LevelIntroCinematicSequenceController_C_0` or `LevelIntroCinematicMovieController_C_0` (5-2): the
   level's intro, skippable; the owner skipped each one.
So the "jump to the story spot" is the map-side `OLMap_BuddyStartCinematic_C` (character levels only).

**Crash again** on the last quit (Home Cookin', 16:35:27, ~19 s into the level): the same crash report as 16:16
(`UE4SS+87a0d4`, the same game frames), now with the save manager found by name. So another kept object. UE4SS runs
`ExecuteInGameThread` jobs from inside the game's ProcessEvent, so any game-thread job fits the crash report. The
feed checks its kept level-screen widget every 250 ms (`valid(host.overlay)`), and only forgets it when the next game
flow is made, after the screen is gone. The status marker and the level-screen watcher keep level-screen widgets too.

Fix (crash round 2, `util.lua`): `U.host(overlay, tree, kind, gen)` makes a drawing place that keeps only NAMES;
`host.overlay` / `host.tree` look the widgets up by name on every read (nil once deleted), so the feed, status
marker, chat and connect boxes and the items panel are all covered without changing how they use a host. The
feed's line widgets (`m.widget_path`, `Diag.feed_widgets`) and the status marker keep names too (`U.find`).
Lua tests. Still keeping objects (clean-up item 10): the chat / connect boxes' own widgets, the items panel's, the
level panel (`Diag.panel_cache`), the end-of-level rules (`Diag.eol_rules`).

Owner's test of the crash fix (2026-12-11, 16:46-16:50): **no crash** in 5 level trips, two of them quit while the
feed was drawing on the level screen (the case that crashed). Seen on the way: `item check took 105 ms` (three Extra
Lives at once, one applied) and 231 ms (received while a level loaded: behind the loading screen);
`PlayerController: from the level's game flow` 17 ms once, 174 ms once (level start, during the intro).

Owner's choice (2026-12-11): skip the map jump only (the character levels' map cinematic); every level's own intro
stays as in the game.

Round 2: `Diag.skip_map_cinematic_soon` runs when a level is picked on the map (the `[enter]` line): 200, 500, 900
and 1500 ms later it looks for a running `OLMap_BuddyStartCinematic_C` (`FindAllOf` on the map, `IsInCinematic()`)
and calls its own `BP_SkipCinematic` (once). Nothing is kept between looks. Proof:
`[cinematic] skipped the map cinematic Start_9-3 (character level) ok`. The research hooks stay in for this test.

Owner's test (2026-12-11, 16:57): "the cutscene still played". The log: `[cinematic] skipped the map cinematic
Start_5-3B ... ok` one second after entering The Crate Escape, then `BP_EndCinematic: Start_9-3`: the WRONG one was
skipped. Every controller answers `IsInCinematic()` true, so the first in the list was taken. Round 3: the entered
level's own controller, by name: `"Start_" .. save key`, then without a trailing B (9-3B -> `Start_9-3`, 5-2 ->
`Start_5-2`); tried at each of the four looks until `BP_EndCinematic` reports a `Start_...` one ended (a skip sent
before it really started may do nothing). Skipping the wrong one did nothing visible.

Owner's test (2026-12-11, 17:01-17:03): "all worked" (`skipped the map cinematic Start_9-3 (9-3B) ok`, `Start_5-2`
too, each ~1 s after the pick; the Crash level's `Generic_LevelStart` untouched), "though the camera did jump for the
cutscene to start". The skip can only come once the cinematic has started; its first frame is the camera cut.

Round 4, experiment (owner: yes): `Diag.rename_map_cinematic` runs in the LevelSelect hook, before the game handles
the pick: the entered level's controller gets `FriendlyName` `<name>_skip`, so the game's request by name should find
nothing. The skip stays as the fallback (it also looks for the new name). Unknown: what the game does when the
cinematic is not found (the class dump has a "cinematic failed" path). Proof: `[cinematic] renamed Start_9-3 ->
Start_9-3_skip ...`; then either no `BP_EndCinematic: Start_9-3...` and the level loads, or the map gets stuck.

Owner's test (2026-12-11, 17:08-17:11): round 4 was the best case (`renamed Start_9-3 -> Start_9-3_skip ok`,
`Start_5-2` too: no cinematic, no camera jump). But after The Crate Escape the player came back on the 9-3 story
spot, not node 3-2 (after Home Cookin' on node 10-2 as it should; owner: only this time, only The Crate Escape).
The class dump: map cinematics have an initial and a final location (`IOLMCinematicInterface` `GetInitialLocation` /
`GetFinalLocation`); the cinematic moves the player to the final one even when skipped. With no cinematic that move
never happened (for Home Cookin' the two may match). The save keeps `MapLocation` but has no setter.

Round 5: the rename is off (kept for reference). The entered level's map cinematic is skipped the moment the game
accepts it: post hook on the controller's `StartCinematicEventCallback`, then `BP_SkipCinematic` if its class is
`OLMap_BuddyStartCinematic_C` and its name the entered level's. The cinematic still runs its end (the player's
location). The looks at 200-1500 ms stay as the fallback. Proof: `[cinematic] StartCinematicEventCallback: ...` and
`[cinematic] skipped Start_9-3 at its start ... ok`.

Slowdowns seen in that test, for after this round: the tracker panel drawn on map return (`[items] panel drawn: 6 rows`
123 / 355 / 275 / 68 ms) and the player's controller at level start (`[rules] PlayerController ...` 50-283 ms).

Owner's test (2026-12-11, 17:18-17:19): `StartCinematicEventCallback` never fired (hooked, no line); the fallback
look at 200 ms skipped `Start_9-3` and the camera still jumped; and after The Crate Escape the player came back on
`FBNode_01` (the 9-3 story spot) WITH the skip too. Home Cookin' fine again. So the wrong spot is not the rename's
doing (the earlier right returns were timing / chance). Owner: the rename was better (no jump).

Round 6: the rename is back on. Research (log only) for the return spot: `[where] after the pick / 1000 ms / 2500 ms
after the pick: current location <actor> (holds <row>)` from the map game flow's `GetCurrentLocation()` (its path
kept, looked up each time). With the `[camfix] PreArrive on ...` line on the return, it shows where the game moves
the player and when.

Owner's test (2026-12-11, 17:24-17:27): The Crate Escape came back on node 3-2 both times (`[where] after the pick:
current location MapLocation3-2`; the map game flow is gone 1 s later, so the later `[where]` lines say "no map game
flow"). The wrong return spot did not show again; left open, watched.

New bug (owner: it was fixed before, came back): walking 5-2 -> 5-1 played the node's first-arrival cinematic
(`BP_EndCinematic: Arrive5-1 (OLMap_CinematicController_C) | map`), and the panel showed Off Beat (the node's real
level) instead of Jetboard Jetty: the game refilled the panel 1.3 s after the arrival, after the cinematic, when the
mod had already put the node's row back on its real level (`title 'OFF BEAT' ... +1309 ms after arrival`). Later
visits showed Jetboard Jetty. (The Nov 25 fix `a51fc0f` was a different cause: a second hook on the panel's functions;
the panel hooks are all registered this time.)

Fix: with a seed, `Diag.mark_arrival_cinematics_seen` marks every node's `PlayerFirstArrivesCutscene` as already seen
in the save (`SetHasSeenCinematic(name, true)`, the call the F5 test key undoes), at map load, in the loop over the
nodes that already runs there; each name once per game session. Proof: `[cinematic] first-arrival cinematics marked
as seen (N): Arrive5-1, ...` on the first map load. Lua test.

Owner's test (2026-12-11, ~17:30): the arrival cinematics fix works ("Seems to be working").

### Slowdowns found during item 3 (2026-12-11)

1. The tracker panel on returning to the map: `[items] pictures ... (317-342 ms)` (the game frees some of the panel's
   pictures during a level; all were loaded again at once) plus `panel drawn: 6 rows (84-273 ms)`, in the same step:
   a 400-600 ms freeze as the map appears. Now spread over steps: at most 2 pictures LOADED per step (found ones are
   free), the panel waits for them (at most 4 s), then 2 rows drawn per step; while there is work the items step runs
   every 250 ms instead of once a second (`Diag.items_busy`, ui_feed.lua). Proof: `[items] pictures ... (N ms in K
   steps, L loaded)` and `[items] panel drawn: 6 rows (N ms in K steps)`. Lua tests.
2. The player's controller at level start (`PlayerController: from the level's game flow` 17-283 ms): log only for
   now, the line splits the time into "flow by name" and "call".

Owner's test (2026-12-11, 17:37-17:38; "looks better"): `[items] panel drawn: 6 rows (2 / 114 / 209 ms in 3 steps)`;
`[items] pictures (621-673 ms in 4-5 steps, 7-9 loaded)`: ~75 ms per picture, ~150 ms per step. The pictures finish
about 1 s after the map's game flow is made (while the map appears), so there is little room to load them earlier.
`PlayerController` split: once "flow by name 0 ms, call 21 ms", once "flow by name 28 ms, call 0", once "flow by
name 188 ms, call 0": the slow part moves around, so it is the game being busy at that moment of level start, not
one slow call. (`[camfix] PreArrive on FBNode_01` at map load is the camera fix's first node, not where the player
stands: the `[where]` lines showed node 1-1.)

Owner (2026-12-11, 17:41): the tracker panel's lag is not an issue; keep 2 pictures per step (~1 s). Slowdowns and
item 3 closed. Item 3 result: character levels' map cinematic renamed before the pick (no jump), first-arrival
cinematics marked seen; the research hooks (`Diag.cinematic_hooks`, `[where]` lines) go in the clean-up item (10).

### Item 4 (P3): the F11 test key (2026-12-11)

F11 ran `Diag.obj_scan` (a finished research probe, developer mode only) and also toggles the game out of
fullscreen. Moved to **Ctrl+O** (`Diag.test_key(Key.O, ..., { ModifierKey.CONTROL })`). Keys in use: UE4SS's Ctrl+J,
Ctrl+H, Ctrl+Numpad 6-9; the mod's F1, F2, F3-F9 (developer mode), Ctrl+K/H/L/W (death probe, off). (Ctrl+H is also
UE4SS's header dump: a clash only with the death probe on.) Lua tests: Ctrl+O registered with its modifier; no F11.

### Item 5 (P13): a quieter log that still diagnoses problems (2026-12-11; owner: keep what helps diagnose)

One filter in main.lua's `log()`; nothing changes at the ~25 places that write lines. In normal play the
moment-to-moment traces are dropped by their prefix (`[time]`, `[mapready]`, `[islands]`, `[camfix]`, `[selkey]`,
`[rules]`, `[ui]`, `[where]`, the cinematic research lines, `[map] LevelSelect finished`, `[map] entering a level`,
`[newsave] map object`, `[status] level marker`, `[items] pictures`, `[items] panel drawn`), except:
- a trace that reports a cost of `AP.slow_ms` (50) or more (`took N ms`, `in N ms`, `(N ms)`; not "+N ms after
  arrival") is written as `[slow] ...`, with its breakdown;
- a trace naming a failure (`FAILED`, `error`, `search`, `MISSING`) is written as it is.
Everything else is always written: start-up, seed and settings, hooks, items received, checks, effects, levels
entered and finished, results, save scans, re-syncs, unlocks, progress, status, the node / level played, the mod's
own actions (cinematics renamed / marked, save manager found), errors. Developer mode (`dev_mode.txt`) writes it all
(`AP.dev_log`, set in hooks.lua). The old quiet tags (`[cam]`, `[lock]`, ...) stay off, as before.
The owner's 17:37 session through the same rules: 201 lines -> 65 (12 of them `[slow]`). Lua tests with real lines.

Owner (2026-12-11): item 5 installed; on to item 6. Owner's addition: a hotkey that works with developer mode off,
preferably a free F key.

### Item 6 (P17): `/report`, bug reports for players (2026-12-11)

No F key was free (F1 connect, F2 chat, F3-F9 developer test keys, F10 the console mod, F11 the game's fullscreen,
F12 Steam's screenshot). F3's test (load the world map from a level, a finished experiment for the new-save skip)
moved to developer-only Ctrl+M; **F3 is the bug report key for every player**.

- Mod: F3 (`Diag.report_key`, ui_chat.lua) writes `/report (F3 in the game)` to chat.txt like the chat box, nothing
  while typing in a box; the feed says "Making a bug report...". At start-up main.lua writes `<bridge>/mod_info.txt`:
  `MOD_DIR` (the scripts folder, from `debug.getinfo`) and `UE4SS_LOG` (three folders up: `Win64\UE4SS.log`).
- Client: `/report [note]` (`_cmd_report`, client window or chat box; chat-box "/" lines already reach the client's
  commands and answer in the feed) -> `ctx.make_report` -> `report.py` `build_report`:
  `<bridge>/reports/Crash4AP_report_<date>_<time>.zip` with `report.txt` (note, time, apworld build, Archipelago
  version, seed folder, slot, server, connected, a fingerprint of every mod script: name, bytes, SHA-256 start; the
  mod has no version number yet: Branch 4 packaging), `UE4SS.log`, `UE4SS.previous.log`, `client.log`, `seed/`
  (slot_data, inbox, outbox, lua_state, client_state, feed), `bridge/` (status, active, game, mod_info,
  last_connect WITHOUT its PASSWORD line). Never: connect.txt (may hold a password), crash dumps. Files over 20 MB
  keep their last part. From the game the answer goes to the feed and no folder opens (it would pull the player out
  of a fullscreen game); typed in the client window the folder opens (`os.startfile`).
- When the game closes (the client started by the game sees it gone), the client first copies the game's log to
  `<bridge>/logs/UE4SS.previous.log` (`keep_previous_log`), so a report made after a crash and a restart has it.
- Found on the way: `self.auth` (the slot name) does not exist before a login: the report uses `getattr`. And the
  flaky "no items yet: still waiting" test: two connects in one millisecond got the same session number; a new
  connect's session is now always higher (`max(now_ms, session + 1)`), with a test.
- Tests: `tests/test_report.py` (new), client `/report` from the game and from the window, Lua F3 and mod_info.

Owner's test (2026-12-11, 18:02): "it all looks fine". The chat box's help line (shown in the feed the first time F2
is opened) now lists `/report <what happened> (or F3)` too. Item 6 done.

### Item 7 (P4): show the starting items (2026-12-11)

Starting items today: the YAML's `start_inventory` (Archipelago's common option) and what the generator gives at the
start (only with the hidden mask / character options). Archipelago sends them with location -2. Client only, no mod
change: on the first `ReceivedItems` (index 0) of a seed, `starting_item_names` (location -2, a repeated item as
"x2") -> one feed line `You start with: ...` (the game shows it when the map appears) and the client log. Once per
seed: `START_SHOWN 1` in client_state.txt (bridge_io.py), kept over reconnects and client restarts. Nothing when
there are none. Tests: test_bridge_io (START_SHOWN), test_client_bridge (names, once, nothing when none).

Owner's test (2026-12-11, 18:10): "it works" (a seed with start_inventory Progressive Dimension Pass 2, Triple Spin 1).
Item 7 done.

### Item 8 (P7): a time equal to a goal time (2026-12-11)

Not testable in play (a run would have to land on a goal time to the hundredth; the game measures finer than that)
and harmless either way in a randomiser. Owner: keep `<=`, and log a tie: `[relic] <level> time trial: N s tied the
<tier> time (N s): counted as earned` (within 0.005 s), so a report would show it at once. Log only; Lua test (a time
equal to the Gold time earns Gold with the tie line; a hundredth slower: Sapphire, no line).

### Item 9 (P9): game update safety (2026-12-11)

Three seconds after start-up (`Diag.game_check`, diagnostics.lua), once, read-only: 30 of the game's built-in
classes and functions the mod relies on are looked up by name (`StaticFindObject("/Script/...")`: the save
manager's reads and writes, the map's LevelSelect / GetCurrentLocation, PreArrive, the cinematic skip, lives,
time trial, end of level, N. Verted, Wumpa, masks, KillPlayer, GameplayStatics, and the classes holding
ActiveObjectRules and BZUnlockLevel, as properties cannot be looked up by name). All checked against the owner's
class dump first. Blueprint screens and panels are left out (they load later: false alarms). The build:
CrashBandicoot4.exe's size (73,440,520 bytes on the owner's Steam build; plain Lua reads no file dates;
`AP.game_dir` from main.lua's mod_info). Log: `[game] game check: 30 of 30 game functions found; CrashBandicoot4.exe
73440520 bytes (the build the mod was made for)`. Feed (orange), only when something differs: a missing function ->
"Warning: this game version may not match the mod (...). Check for a mod update."; another exe size -> "Note: the
game was updated since this mod was made. ...". Lua tests (all found; other size; one missing).
Owner test 2026-12-11: works. Log: `[game] game check: 30 of 30 game functions found; CrashBandicoot4.exe 73440520
bytes (the build the mod was made for)`, no feed warning. Item 9 done.

### Item 10, Round A (P10a): the finished research code removed (2026-12-11)

About 1,650 lines of code that no longer ran, or only logged, removed. Everything is in the git history and what it
found is in docs/FINDING_HOOKS.md and these notes.
- Cutscenes: the research hooks became ONE hook the skip needs: `BP_EndCinematic` -> `Diag.cinematic_ended` (logs
  `[cinematic] ended: <name>`; a `Start_` one stops the skip tries). Removed: the round-5 skip at the start (it never
  fired), the `[where]` lines.
- Switches that were always off, and their code: probe_results, probe_timetrial, death_probe (+ its Ctrl+K/H/L/W keys),
  poll_deaths, no_culling (DisableCulling), reload_after_arrival, unlock_node, arrive_node, cull_activate,
  lock_controls_test, lock_active_test, level_end_hooks (the level-end Blueprint hooks: never set up),
  log_signal_hook (the SignalEvent logger), items_centre_labels.
- map_shuffle's test modes: the "lazy" shuffle (`Diag.map_load`, never called) and the block / redirect strategies
  (strategy 0 = off).
- Ctrl+M (the map-load experiment) is gone; developer mode keys are now F4-F9 and Ctrl+O.
- debug_probes.lua: 1,290 -> 200 lines. Kept (they help find problems): F9 snapshot (`Diag.dump`, simplified), Ctrl+O
  object scan, F5 replay of the arrival cutscenes, the debug panel file and its save-sync button (these now use
  `Diag.save_manager()`, the crash rule). `island_probe` / `outline_probe` turned out to be finished, switched-off
  probes (they returned at once), so they went too instead of being moved. debug_panel.py: the two probe buttons.
- Kept on purpose: `AP.on_level_end` in hooks.lua (tested; no caller now that the level-end hooks are gone; for the
  Round B review).
- Tests: a check that the removed names stay gone and the developer tools stay; the cutscene end test.
- Proof line (log, level start): `[cinematic] end hook: true` (was `[cinematic] research hooks: ...`).
Owner's test of Round A (2026-12-11, 21:02-21:10): works. Log: game check 30 of 30, `renamed Start_2-3B ->
Start_2-3B_skip ok`, no errors. But the wrong return spot came back: Truck Stopped (2-3B, a Tawna level) entered
from node 1-2, and the player came back on another node. The player-mode log does not say where the player came
back (the `[camfix]` lines are developer-mode only), so:

Return-spot line (log only, always written): at level entry the node and level are remembered
(`Diag.return_expected`); 2.5 s after the map is ready, `Diag.check_return` logs `[return] back on node X (it holds
R) after L (entered from node Y): OK / WRONG NODE`. It shows how often it happens and for which levels, and is in
every player's bug report. Lua tests.
Owner (21:14): after Truck Stopped (entered from node 1-2) he came back on node 2-3B, the level's own home node.
Owner's test 21:16-21:22 (two character levels, both quit to the map early): `[return] back on node 2-3B (it holds
Locked) after 2-3B (entered from node 1-2): WRONG NODE` and `[return] back on node 3-1B (it holds Locked) after 3-1B
(entered from node 10-2): WRONG NODE`. So for alternate-character (B) levels the game puts the player on the LEVEL's
own node, finished or not; it does not look for the node holding the level (node 2-3B held "Locked" at that moment,
not 2-3B). Class dump options: `LavaOverlandMapGameFlow:PathToLocation(node)` (walk the player to a node) and
`LavaSaveManager:DebugSetLastLevel(row)` (the save's last level, which may decide the return spot).
Owner's test of option B (21:29-21:31): `[return] last level set to 1-2 (in the level / map created) FAILED: function:
...` (the debug function does not work from Lua: UE4SS gave back an error object); Truck Stopped from node 1-2 came
back on node 8-1B, a node in dimension 9, the node the start-up hold swap had given Truck Stopped (`it holds 1-2`
afterwards); and the game CRASHED leaving 3-1B (entered from node 10-2) just after the "map created" call. Option B
undone (reverted).
What it shows: during the start-up hold the game DID put the player on a node holding the level played, but only
when that node was itself an alternate-character node (8-1B). With the plain hold (only normal node 1-2 holds 2-3B)
the game used the level's own node. Likely rule: back from an alternate-character level, the game looks only among
the alternate-character nodes, and falls back on the level's own node. Next: option A (walk the player back).
Owner's test 21:41-21:42, The Crate Escape (9-3B) twice from node 3-2 in one session: the first came back WRONG
(`back on node 9-3B (it holds Locked)`), the second straight after came back OK (`back on node 3-2 (it holds 9-3B)`).
Tonight so far: 5 wrong, 1 right. The right ones (this and 17:24-17:27) were the same B level played again right
after; Truck Stopped then 3-1B (different B levels in a row) were both wrong. Next: the same runs in developer mode
(the [camfix] / [cam] / [mapready] lines show when the game places the player and what the nodes hold).
Owner's test 2026-12-12 11:54-11:56: `[cinematic] character-level map cinematics marked as seen (13): ... Start_2-3B
... Start_9-3 | already seen (0)`, then Truck Stopped from node 8-1: OK, Truck Stopped again straight after: WRONG
(node 2-3B), The Crate Escape from node 3-2: WRONG (node 9-3B). The cutscene theory is wrong; the marking was undone.
Every wrong return is the "fresh" map start (`opened 106 paths ... and 53 nodes`, first on FBNode_01); every right one
the "return" start (`opened 0 ... 0 nodes`, arrival on the entry node at once). Same level, same node, a few seconds
apart, gave both, so it is not the level, the node, finishing or seeing a cutscene. Also: this seed never runs the
start-up hold (no `[shuffle]` lines), so the 8-1B landing in the option B test was not the hold swap either. Open:
does a normal level ever get the "fresh" start (nobody would notice: it may land right anyway)?
Owner's test 2026-12-12 11:58-12:02, normal levels too: 5-1 from 9-2 OK, 6-1 from 8-1B OK, 7-1 from 7-3B WRONG (back on
7-1), Draggin' On (4-2) from 5-3 WRONG (back on 4-2), The Crate Escape again WRONG. So it is NOT only character
levels: every "fresh" map start puts the player on the played level's own node. The level entries and exits look the
same in the log for right and wrong ones (deaths, time in the level, time on the map: no pattern).
The real finding: the START-UP HOLD (Phase 3, 2026-11-23: the fix that makes the game find the entry node: nodes hold
the shuffled levels for 1.5 s while the map places the player) never runs. Its hooks (`hook_auto_shuffle`: the map
tooltip / level info widgets' Construct and the map's start states) log "[shuffle] auto hook ok" when set up, and no
log has that line (not tonight, not in the 18:02 bug report). They fail silently (pcall). Owner also: the routes are
not redrawn after leaving a level any more, which worked before.
Round: log why the hooks fail (once per hook, with the error).
CORRECTION (12:10 test): the hold DOES run. "[shuffle]" lines are never written at all: main.lua's quiet mode
(`AP.quiet`, on in developer mode too) drops that tag, so "no [shuffle] line" proved nothing. The 12:10 log:
5-1 OK; Truck Stopped WRONG; 7-3 from node 2-3 WRONG (a normal level again).
What fits: the hold is a fixed 1.5 s from the map's start-up. On a normal return the game places the player at
once (inside the hold); on the slow start the player stands on FBNode_01 at 1.5 s (`nudge ... on FBNode_01`) and is
put on a node about 2-4 s later, after the hold, when every node rests on its real level, so the game finds the
played level on its own node.
Round: the hold lasts until the game has put the player on a level node (an arrival after the hold began), at least
1.5 s, at most 8 s. New visible log tag `[hold]`: "start-up hold begins" and "start-up hold over after N ms: the
player was placed on node X" (or "gave up waiting"). The routes (owner, 12:07: not drawn after a level any more):
the 8 s pass skips the path Unlock() call once you walked; looked at after this round.
Owner's test 12:14-12:18: "I think it worked". Log: 8 returns, all OK (3-1, 3-2, 4-2, 3-3 twice, The Crate Escape
three times), each `[hold] start-up hold over after 1500/1750 ms: the player was placed on node ...`. RETURN SPOT
FIXED (the slow starts this time placed the player within 1.75 s; the hold would have waited up to 8 s).
New: Hook, Line, and Sinker (3-2, a normal level) played its story map cinematic `Enter_3-2` on entry. Round: the
skip / rename also looks for "Enter_" + key, among every cinematic controller (`LavaCinematicController`; the class
of the Enter_ ones is not known yet), and the end hook now logs each ended cinematic's class.
Owner's test 12:22-12:24: works. `renamed Enter_3-2 -> Enter_3-2_skip ... ok` twice, no cinematic; The Crate Escape's
skip still works; all returns OK. (Ended cinematics' class logged: LevelIntroCinematicSequenceController_C, the
in-level intros.)
Owner: frames seem to drop on loading screens. What the log has around loading: entering a level, the 2 s loop's
"level end" part 19-22 ms (one StaticFindObject and a flag read: the work is tiny, so the time is mostly the game
loading); back on the map, the first arrival's panel work 93-96 ms (no panel known yet: a FindAllOf over every
widget), islands 48-51 ms, the 2 s loop's "panel" part 35-37 ms (the same widget search, live_panel). NOTE: the
mod's timer (Diag.now_ms = os.clock) is the PROCESS's CPU time, all threads together, so during loading (the game
loads on other threads) every number is inflated. Next: an A/B test with the mod switched off, then remove the
widget searches at map return (Round B's panel names fit here).

### The routes (owner 2026-12-12: not drawn after a level any more)
The game draws a path with its own `Unlock()`. The mod called it only at the 8 s map pass and skipped it once the
player had walked (it can move the camera: 2026-11-28), so after a level the routes often stayed hidden. Now
`Diag.unlock_paths` runs once per map load right when the start-up hold has placed the player (before they can walk),
log `[routes] called the game's own path Unlock() on 106 paths (the player was just placed)`; the 8 s pass is the
fallback (skipped when already done). Lua test. Owner decided (12:27): routes first, then Round B together with
removing the widget searches at map return.
Owner's test 12:30-12:32: routes drawn after the first level (a normal return), NOT after the second (Truck Stopped:
a slow map start, `opened 106 paths ... and 53 nodes`), although the Unlock() call ran at placement (12:31:53). On a
slow start the game sets the map up again a few seconds later and that hides the routes (the reason the 8 s call
was first added, for a save loaded from the menu). Round: a slow start (10+ nodes closed when the map is ready) is
noted (`Diag.slow_start_gen`), and the 4 s pass (it waits until the player stands still) calls Unlock() again:
`[routes] ... (4 s pass, after a slow map start)`. Lua tests.
Owner's test 12:35-12:36: "now it did not work at all". Both returns were slow starts; the second Unlock() ran at
4 s (`4 s pass, after a slow map start`) and the routes still stayed hidden: 4 s is before the game's late set-up.
The old working call was at 8 s. Round: after a slow start the second call is at the 8 s pass (waits until the
player stands still on a node, then calls Unlock() even if they walked): `[routes] ... (8 s pass, after a slow map
start)`.
Owner's test 12:41: 8 s worked the first time, not the second. Owner: the redraw should follow a game event, not a
time, so it works on slower and faster PCs. Research round (log only): hooks on the map's own events
(`LavaOverlandMapPath:OnUnlocked`, `LavaOverlandMapLocation:OnLocationUnlocked / OnLocationComplete /
OnLocationArrive`), grouped per burst into one line `[mapevents] the game called ...` (the mod's own calls are left
out: `Diag.our_map_calls`), and the map start-up steps (`State_OLMap_DefaultState / GrabPlayer BP_Enter`, the panel
widgets' Construct) are now logged as `[mapevents] map start-up step: ...` (they were hidden by the quiet "[shuffle]"
tag). Goal: find the game's last step of a slow start and redraw the routes right after it.
Owner's test 12:46-12:49: routes after the 4 returns: no, no, yes, yes. The two "no" were slow starts (Unlock() at
placement and at 8 s both ran), the two "yes" normal returns. The research hooks logged NOTHING from the game
(no `[mapevents] the game called` line): the game does not go through those events here. The likely reason the
Unlock() calls did nothing: the mod had already marked every path unlocked at 1.5 s (open_everything), and the
game's Unlock() skips a path that is already unlocked. Round: `Diag.unlock_paths` marks each path locked first, then
calls Unlock(), and logs how many the game really unlocked: `... on 106 paths, 106 unlocked by the game (...)`.
Owner's test 12:52-12:55: routes after all 5 returns: NO. All 5 were slow starts; the game really unlocked all 106
paths each time (`106 unlocked by the game`) and still nothing was drawn. Found in the history (ROADMAP, 2026-11-25):
for a save loaded from the menu (the same slow start) path OnUnlocked()/Unlock(), PreArrive, the culling calls and
4 s / 8 s repeats were ALL tried without effect; the owner decided then to leave it ("the first level played fixes
it"). So the routes appear only when the game itself does a normal return; on a slow start nothing found so far
draws them. Open question: why slow starts now happen after most levels (5 of 5 in this test).

### Slow starts research (owner 2026-12-12 12:58: "let's do more tests on slow starts")
Test 1: each level row names an unlock cinematic (`OverlandUnlockCinematicName`) that the map plays when a level
becomes unlocked; the save remembers which were seen (`Get/SetHasSeenUnlockCinematic(LevelID)`). The mod unlocks
levels in the save itself, so these may never be marked seen and the map may start the slow way to show them. At each
map start: `[mapstart] SLOW start / normal start; levels whose unlock cinematic is not seen: N (...)`, then (with a
seed) all are marked seen: `[mapstart] marked N unlock cinematics as seen`. If the slow starts stop from the next
level on, that was it. The routes' redraw attempts stay in for now (harmless; they show whether a start was slow).
Owner's test 13:02-13:05: the first map load had 43 unseen unlock cinematics (every level) and was slow; all were
marked seen. Then: normal (1-1), SLOW (2-1 from node 1-2, Crash died once), normal (7-3, died once), normal (9-3B).
Routes: yes, no, yes, yes: missing exactly on the slow start. Big improvement (before: 5 of 5 slow), so the unseen
unlock cinematics were a cause, not the only one. The marking stays (it is the fix for that part).
Test 2 (log only): the [mapstart] line also says the level, the node, finished or not, deaths and seconds in the
level, to find what the remaining slow starts have in common.
Owner's test 13:07-13:13 (test 2): every map start SLOW except the last: the load from the menu, 9-3B (quit, 1 death),
7-3 (quit, 0 deaths), 2-1 (finished, 1 death, 199 s), 1-1 from 1-1 twice (quit, 0 deaths), then 1-1 again: normal.
Unseen unlock cinematics: 0 throughout. So the 3-of-4 normal starts at 13:03 were not the marking's doing either;
no pattern in level, node, finishing, deaths or time (1-1 from 1-1, the same 15 s quit, gave slow, slow, normal).
It looks like a race inside the game's map loading. Test 3: OBSERVE-ONLY mode: with `observe_only.txt` in the
bridge folder the mod does nothing but log `[observe] map load N: X of 53 nodes closed at 1.5 s -> SLOW / normal`.
If slow starts happen without the mod working, they are the game's own; if not, something the mod does during
loading (the per-widget notification on every UMG widget, the work at the map flow's creation) makes them happen.
Test 3 result (13:18-13:21, observe-only, 8 map loads incl. the load from the menu): ALL NORMAL (`0 of 53 nodes
closed at 1.5 s`). So the slow starts are caused by the MOD (even the slow start after loading a save from the menu,
taken in November for the game's own). observe_only.txt now needs the word "on" in it (the empty file left on the
owner's PC no longer switches the mod off).
Test 4 (bisect): developer-mode switch file `test_off.txt` (words): "hold" = no start-up hold (nodes rest on their
real levels at once; the wrong returns will come back during this test), "widgets" = no watch on every new UI widget.
First run: "hold" off. Log: `[dev] TEST: switched off by test_off.txt: hold`, `[hold] TEST: ...`, `[mapstart] ...`.
Test 4a (13:25-13:28, "hold" off): still slow starts: 2 of 6 (2-1 from 1-2, 3-1 from 7-1); normal after 1-1, 7-3,
9-3B and the menu load. So the hold is not (the only) cause. Every return was a wrong node, as expected without the
hold. Test 4b: "widgets" off (hold back on).
Test 4b (13:30-13:31, "widgets" off): the load from the menu was SLOW, then the game CRASHED going back to the map
after Dino Dash (the last log line: the map's start-up). Without the widget watch the mod never forgets an old level
screen's widgets, so it read a deleted one (the crash rule): this switch is unsafe, never use it again (test_off.txt
emptied straight away). It also showed the widget watch is not the cause: the menu load was slow without it.
Test 5 (log only): every save write the MOD makes is counted (hooks on the save manager's setters) and listed in
the [mapstart] line: "the mod's save writes since the last map start: SetLevelUnocked x2, ..." / "none".
Test 5 (13:37-13:40): no link to save writes: SLOW after "none", normal after "SetLevelUnocked x1" and the other way
round. Save writes ruled out.
THE FINDING (from all tests): a "slow start" is not a different way of starting; it is the game opening the map
LATE (in observe mode, mod idle, it always had every node open 1.5 s in; with the mod's loading work it sometimes
had not yet). At 1.5 s the mod then opened every node and path ITSELF (open_everything sets the "unlocked" flags), so
when the game got there it found every path already unlocked and drew none: the missing routes. (The same for a save
loaded from the menu in November.) Round: `Diag.open_when_game_ready` waits until the game has opened the map
itself (fewer than 10 nodes closed; checked every 250 ms, at most 10 s), then opens what is left; the 4 s / 8 s passes
only open once that happened. Log: `[mapready] waiting for the game to open the map itself (53 nodes closed)` and
`[mapready] the game opened the map after N more ms (M nodes still closed)`. Today's route attempts (Unlock() at
placement, the 4 s / 8 s slow-start redraws, marking paths locked) are removed again; the 8 s pass is as before.
Lua tests.
Owner's test 13:45-13:48: "I think it worked" (routes). Log: the slow starts now say `waiting for the game to open
the map itself (53 nodes closed)` and `the game opened the map after 250 more ms (0 nodes still closed)`; all returns
OK. ROUTES FIXED (to be confirmed over more play).
One small thing: back from The Crate Escape on node 3-2 the panel title said "HOOK, LINE, AND SINKER" (node 3-2's
real level). The log: the hold's camera nudge (ArrivedAtLocation) makes the game refill the panel while the node
rests on its real level; the shuffled level is put back 1.2 s later, too late for the title. Round: once it is back,
the node's own `OnLocationHovered()` event is called to make the game refill the panel; the node is kept by name
across the wait (crash rule). Log: `[hold] after the start-up hold: asked node 3-2 to refill the panel (9-3B) ok`.
Owner's test 13:50-13:54: "All seems to work now" (panel names right: `asked node 3-2 to refill the panel (9-3B) ok`
each return; routes; return spot). New (owner): a big hitch "when entering a node". Our own arrival code takes 2-3 ms
(`ArrivedAtLocation: our code took`), but each arrival also calls PreArrive on the shown level's REAL node
(`Diag.uncull_target`, from before every island was loaded at map load), which makes the game load that node's
island: the likely hitch. To do with the performance work (Round B).

### Performance round 1: the hitch when entering a level (owner 13:56: "a and b, but b is more noticeable")
(b) Picking a level: the LevelSelect hook renamed the map cinematic after searching every object twice (FindAllOf
on two classes, `LavaCinematicController` being the base of many), and the skip then looked 4 more times over 1.5 s
(8 more searches), for EVERY level, also those with no map cinematic. Now: `Diag.index_map_cinematics` indexes the
map's Start_ / Enter_ cinematics once per map load (in map_ready, names -> object paths); picking a level looks up
only the wanted names by path; the skip tries run only if a wanted cinematic exists AND the rename failed. Proof:
`[cinematic] map cinematics indexed: N (… ms)` at map load and `[time] LevelSelect: our code took N ms` (a
`[slow]` line in the player log if 50 ms or more). Lua tests. (a) walking onto a node: next round (the PreArrive
island load on each arrival).
Owner's test 14:35-14:36: "looks good". `[time] LevelSelect: our code took 1 ms` (was 10 object searches).
`[cinematic] map cinematics indexed: 14 (86-89 ms)` once per map load (to make cheaper later: one class may do).
Performance round 2 (a), walking onto a node: `Diag.uncull_target = false`: no more PreArrive on the shown level's
real node at each arrival (an island load; every island is already loaded at map load). If an island goes missing
when arriving somewhere, switch it back.
Owner 14:40: walking was "working great" (round 2). Then, starting a NEW SAVE, the game CRASHED right after the
mod's "go to the map" (LoadLevel) when the map started (crash report: UE4SS+87a0d4, a deleted object read). Cause:
the shuffle list (`shuffle_state`, every map node), the held node, the map flow (`Diag.gameflow`) and the level panel
caches were kept as OBJECTS from one map to the next; the next map's start-up called IsValid() on the old nodes, which
reads the deleted object. After a level it happened to survive; after the menu and a new save the memory was reused.
Fix: `Diag.forget_map_objects()` drops them all, untouched, the moment a level or menu game flow is created. Lua test.
(Round B will turn the remaining kept objects into names.)

### New save: faster start, green levels and islands on the first map (owner 14:50)
Owner: the New Game clicks are fine; shorten the intro cutscene and the 5 s wait. Levels are not green and the
islands are missing on a NEW SAVE's first map until a level is played (the November problem).
Round: `Diag.newsave_to_map` (from the intro level's flow): (1) every level is unlocked in the save BEFORE the map
loads (it used to happen at the map's start-up, too late for the first map, so the game drew it with nothing open);
(2) the first map request ~1 s in (was 5 s; the request also ends the intro cutscene); (3) another request only if
the level is still there 6 s after a request that worked (the crash at 14:40 had a second request 1 s before the
map started); (4) the level's flow is kept by name. And after a slow start (the game opened the map late), the
islands are loaded again once it has (`[mapready] islands loaded again after a slow start`). Lua tests.
Owner's test 14:54-14:57 (new save): not sent to the map (quit by hand); on the map everything worked (green levels,
islands, routes), but "couldn't go back to the last island until I played a level", and a few hitches walking.
Log: LoadLevel at 1 s and 7 s returned ok but did nothing: the intro movie (LevelIntroCinematicMovieController) ran
13 s and the game ignores the request while it plays. The first map waited the full 10 s for the game ("10 nodes still
closed": the flashback nodes stay closed on a new save), so the mod opened the rest only 10 s in, after the player had
walked (the likely cause of the blocked island). The mod's own work while walking: 2-5 ms per arrival, nothing slow
logged (the hitches look like the game's own first-visit loading on a new save; to watch).
Round: (1) at 1 s the intro movie is skipped (its BP_SkipCinematic) and the map is asked for the moment it has ended
(`Diag.cinematic_ended`), tries every 5 s as the fallback, never two within 6 s; (2) the game counts as ready when at
most half the nodes closed at first are still closed (or fewer than 10). Lua tests.
Owner's test 15:02-15:04 (new save): the map fix worked (`the game opened the map after 500 more ms (10 nodes still
closed)`), performance good; the cutscene skip did not work: `intro movie not running` 1 s in (it starts later), so
nothing was skipped; the movie ended 14 s in and the request right after it was blocked by the 6 s rule (a try 2 s
earlier, ignored by the game during the movie); the map came 8 s after the movie. Round: the movie is watched every
0.5 s (found once by a search, then by name) and skipped as soon as it plays; when it has ended the map is asked for
at once (tries made while it played do not count for the 6 s rule). Lua tests.
Owner's test 15:08: the movie was skipped (`intro movie playing (3635 ms in): skipped ok`) but the map did not come
at once: the request the moment the movie ended was ignored too; try 2 at 10 s worked (map 2 s later). And an FPS dip
to ~100 on the first map, then stable. Log: the first map waited the full 10 s again (`waiting ... (10 nodes
closed)`: on a new save the game had ALREADY opened everything but the 10 flashback nodes), and then loaded every
island a second time; `feed redraw took 144 ms` (NOTE: Diag.now_ms is os.clock, the process's CPU time on all
threads, so right after a load every number is inflated by the game's loading threads). Round: (1) after the movie:
a request 1.5 s later, then every 2.5 s while the level is still there; (2) a start counts as slow only if 20+ nodes
are closed at first (no 10 s wait and no second island load on a new save's first map). Lua tests.
Owner's test 15:14 (new save): "all works great" (movie skipped, map soon after, no long wait, FPS fine).

### Item 10, Round B1: the level panel by name (2026-12-12; owner: push, close the map-loading issue, then Round B)
Pushed `feature/polish`; GitHub issue #2 (islands after a load from the menu) closed with the explanation; ROADMAP
ticked.
B1: the map's level panel is kept by NAME (`Diag.panel_path`, from the game's DataUpdate), looked up on each use;
`Diag.live_panel()` never searches; `live_panel(true)` may search once per map load, only for the 2 s loop's late
redraw after a return (the 35-95 ms widget searches at each return are gone: the first arrival's overlay waits for
the game's DataUpdate instead). The gem outline cache (`Diag.ov_cache`) keeps the panel's and the 12 gem widgets'
names; the outline materials are asked for on each draw (never kept). The 14-step title watch after each arrival
runs in developer mode only. Proof: no `[slow]` panel lines at returns; `[time] ArrivedAtLocation` at a return a few
ms (was ~95). Lua tests.
Owner's test of B1 (15:20-15:28): "all works great"; arrivals now 2-6 ms (the 95 ms return cost is gone).

### Item 10, Round B2: the rest by name (2026-12-12)
- Connect box and chat box: their widgets and the player controller are kept by name through `U.named` (util.lua: a
  table that stores a game object's name and looks it up when read; plain values unchanged).
- Items (tracker) panel: the drawn rows are kept by name (removed through a lookup); the pictures list keeps each
  picture's object name (`Diag.items_tex`), looked up when drawn (text if gone).
- End-of-level rules: `Diag.eol_rules` is its name.
- Map: the held node and the blanked node are kept by name; the start-up hold, the arrival's 600 ms row reset and
  the lock timer stop (touch nothing) when the map is being left (a level entered during the hold).
Left as objects on purpose: the shuffle list's nodes, used only while on the map and dropped untouched when a level
or menu starts (`Diag.forget_map_objects`). Lua tests.

### Item 10, Round B follow-up: the F1 slowdown on the map (2026-12-12)

- Owner: "on the map there is a big slowdown if you press f1".
- The log showed one connect box check of 200-230 ms right after each F1 (the check runs every 0.05 s while the box is open).
- Changes:
  - the player controller for the box (F1) and the chat (F2) now comes from the game flow by name
    (`Diag.find_player_controller`), with the object search only as a fallback;
  - the check now times its parts and names the slow one: `[time] connect box check took N ms [where X, form Y, ...]`;
  - opening/closing is timed: `[time] F1 connect box: our code took N ms`.
- Test: on the map press F1, wait 2 s, press F1 again (3 times). Send UE4SS.log.
- Result (15:50): still slow. Opening F1 took 826-897 ms of our code; the box check was slow in "form" (206 ms),
  which is ONE lookup of the form by name. The feed redraw took 204 ms while the chat was open. So looking up our
  own new widgets by name (Round B2) seems to cost ~200 ms each.
- Next round: every lookup by name over 20 ms is logged with its name (`[time] slow lookup by name`), to see which
  kinds of names are slow before changing how the boxes keep their widgets.
- Result (15:54): the FIRST lookup of any new screen widget's name is slow: 140-210 ms for the mod's own widgets on
  the map screen (connect box, chat, feed lines, items rows), ~57 ms for each of the 12 gems of the level panel
  (so a panel update took ~750 ms). Later lookups of the same name are fast.
- Fix (one change): `U.keep(widget, guard)` keeps a widget together with the name of the screen part it lives in.
  `U.find` hands the kept widget out only while that guard is found by name (a repeated, cheap lookup); the game
  deletes a screen's widgets with the screen. The mod forgets kept widgets when it takes them off (`U.drop`,
  `U.drop_named`) and all of them when the game flow changes (`U.drop_all` in `Diag.forget_map_objects`).
  Used for: the connect box, the chat box, the feed lines, the items rows, the level panel's gems.
- Test: F1 and F2 twice each on the map; walk onto a few nodes; play a level and quit it from the pause menu
  (the old crash case); back on the map, F1 again.
- Result (16:00, owner: "looks good"): F1 now 20-54 ms the first time, 0-3 ms after; the panel update 1-61 ms
  (was ~750 ms); no slow lookups of our own widgets; level entered and quit from the pause menu, no crash.

### Item 10, tidy-up: the slow-starts research removed (2026-12-12)

- Removed (their questions are answered, see the slow-starts findings above):
  - the observe-only mode (main.lua, `observe_only.txt`);
  - the test switches (`test_off.txt`: "hold", "widgets");
  - the save-write counters (`Diag.hook_save_writes`) and their part of the `[mapstart]` line;
  - the map-events research hooks (`Diag.hook_map_events_research`).
- Kept: the `[mapstart]` line (slow/normal start, where the player came from) and marking unlock cinematics seen;
  the slow-lookup log, now in developer mode only.
- Left as it is: the cinematic index (~90 ms once per map load, during loading): not worth the risk.
- Test: start the game, load the save, play one level and come back; F1 and F2 once.

### Item 11: the lock switches renamed (2026-12-12)

- `Diag.lock_invalid_test` -> `Diag.lock_nodes`, `Diag.lock_text_test` -> `Diag.lock_text` (diagnostics.lua, the two
  uses in map_shuffle.lua), each with a one-line comment on what it does. Names only: nothing else changed.
- Test (Lua): the new names are on and the old ones are gone.
- Game test: walk onto a locked node (it shows what it needs and cannot be entered) and an open one (it can).

### Item 12, round 1: the chat box gets its own table (2026-12-12)

- The plan for item 12: one file per round. Each file keeps its own names in its own table (returned by
  `require`), and only the names other files use stay on the shared `Diag` table.
- Round 1, `ui_chat.lua` (the smallest UI file with few outside users): 17 names moved to `Chat` (e.g.
  `Diag.chat_close` -> `Chat.close`, `Diag.chat_route` -> `Chat.route`, `Diag.report_key` -> `Chat.report_key`).
  Still on Diag: `Diag.chat` (the open box), `Diag.typing`, `Diag.chat_install`, `Diag.chat_key`, `Diag.chat_tick`,
  `Diag.chat_write` (used by ui_connectbox, ui_common, ui_feed, ui_status, diagnostics).
- Tests reach the moved names through `require("ui_chat")`; a test checks the moved names are off Diag.
- Game test: F2 on the map, type a message, Enter; Up brings it back; Esc closes; F3 makes a bug report.

### Item 12, round 2: the connect box gets its own table (2026-12-12)

- Round 1 tested OK by the owner (16:51: F2 send, history, Esc, F3).
- Round 2, `ui_connectbox.lua`: 25 names moved to `Box` (e.g. `Diag.cbox_open` -> `Box.open`, `Diag.cbox_key` ->
  `Box.key`). Still on Diag: `Diag.cbox` (the open box), `Diag.cbox_install`, `Diag.cbox_auto_open` (ui_status), and
  the shared helpers defined in this file (`Diag.ui_input_lib`, `Diag.ui_text_box`, `Diag.typing`).
- A test checks the moved names are off Diag.
- Game test: F1 on the map opens the box filled in; Tab moves between fields; clicking Connect (or Enter on the
  password) connects; F1 or Esc closes.

### Item 12, round 3: four low-risk files at once (2026-12-12)

- Round 2 tested by the owner (F1). Owner: do every file, and several low-risk ones together.
- A helper (`split.py`, not in the repo) moves the names a file defines and only it uses into the file's own table,
  and rewrites the tests the same way. Names other files use stay on Diag (listed at the top of each file).
- Moved: `ui_items.lua` 42 names to `Items` (7 stay), `ui_status.lua` 24 to `Status` (8 stay), `ui_feed.lua` 16 to
  `Feed` (10 stay), `debug_probes.lua` 4 to `Probes` (5 stay). A test checks samples of each.
- Game test: the tracker panel on the map (items, pictures); the connection status line; messages in the feed
  (send one with F2); in developer mode F9 still dumps.

### Item 12, round 4: effects, level results, UI helpers (2026-12-12)

- Round 3 tested OK by the owner (17:01: tracker, status, F1, F2, feed, a level).
- Moved: `effects.lua` 48 names to `Effects` (12 stay), `level_results.lua` 14 to `Results` (13 stay),
  `ui_common.lua` 1 to `Common` (13 stay: it is mostly shared helpers). A test checks samples.
- Game test: receive an item and a trap (or use the debug keys) in a level; finish a level: the gems and the
  checks are sent; a time trial relic if handy.

### Item 12, round 5: locks and the level panel (2026-12-12)

- Round 4 tested OK by the owner (17:16: an item, a trap, a finished level).
- Moved: `locks.lua` 33 names to `Locks` (30 stay: the map and the panel ask the locks a lot), `level_panel.lua`
  19 to `Panel` (12 stay). A test checks samples.
- Game test: a locked node shows what it needs and cannot be entered; an open node's panel shows the checks left
  (gem outlines, the "Checks:" line); a boss / final boss node's lock text; enter and finish a level.

### Item 12, round 6: the map shuffle and the core file (2026-12-12)

- Round 5 tested OK by the owner (17:21: locks, panel, a level).
- Moved: `map_shuffle.lua` 25 names to `Map` (20 stay), `diagnostics.lua` 30 to `Core` (25 stay).
- Found by the tests: hooks.lua uses what `require("diagnostics")` returns as the shared table (`Diag.install`,
  `Diag.level_gen`, `Diag.apply_effect`, ...), so diagnostics.lua still returns Diag, keeps `install` and `level_gen`
  on it, and its own table is `Diag.core` (for the tests).
- Item 12 done: 13 files have their own tables; about 300 names left the shared table.
- Game test: start the game (the map opens: routes, islands, green levels); walk around; enter a level and come back
  to the right node; a map cutscene is skipped (e.g. Hook, Line, and Sinker); F1 / F2 once.

### Item 13: skipped (2026-12-12)

- Owner: skip. A full inbox read is ~8 ms (item 1's measuring) and runs only when the file changed; the latest log
  has no read of 5 ms or more. Reading the whole file keeps the mod in step when the client rewrites it.

## Code review (2026-12-12)

- Polish done (items 1-13). Owner: the review is done by outside reports, as for Branch 2; each point is verified
  against the code before anything is fixed. Pushed for the reviewers: `feature/polish` at the commit with this note.

## Polish of the polish (2026-12-12, before the code review)

Owner: look back over the branch for what to polish, delete or change. Done in one round (5, the 8 s path Unlock
pass, comes after the owner's test, on its own):
1. The map's game flow, the last game object kept between uses, is now kept by name (`Diag.gameflow_path`,
   `Diag.map_flow()`); `Diag.on_map` / `Diag.current_node` never ask an old object `IsValid()`. Test: deleted flow =
   off the map, never touched.
2. Lessons written down: docs/FINDING_HOOKS.md (deleted objects and IsValid; the slow first lookup and the guard;
   the slow map start); README file list (own tables per file, util's keep / named).
3. Deleted: the PreArrive island load on arrival (`Diag.uncull_target`, off since the hitch fix), the dev-only title
   timing watch (`Diag.watch_title`), the never-switched-on panel timing hooks (`Panel.hook_panel_timing`), the
   "[newsave] map object" probe line.
4. The level panel and its gems are kept with a guard from the same map screen (`Panel.guard`: a part the feed or the
   tracker already looks up), so the ~60 ms first lookup at each map visit is gone; the level's status marker is kept
   with a guard too.
6. Lines made longer by item 12's renames wrapped (no line added since item 12 is over 121 characters).
- Game test: load the save (map normal), walk onto nodes (panel, gem outlines, lock text), a level and back (right
  node, panel updated), F1 / F2; the connection marker in a level.
- Owner's test of the round above (17:41): all works.
5. The 8 s pass's path `Unlock()` call is switched off (`Core.paths_unlock_call = false`); proof line
   `[mapready] 8 s pass: the path Unlock() call is switched off`. Test: routes on a NEW save's first map, after
   LOADING a save (restart the game), and after a level (finished and quit). If any are missing: back to true.
- Owner's test (17:46): routes fine on a loaded save, after a finished and a quit level (a slow start among them),
  and on a new save's first map; the log shows the 8 s line each time. So the call and `Core.unlock_paths` are
  removed for good. Polish of the polish done.

### Review fixes, rounds 1-4 (2026-12-12): no game test needed

Two reports (A: "Code review: crash4archipelago, branch feature/polish"; B: "Crash 4 Archipelago - Code Review
Report"). Owner's decisions: F2 = accept and document (b); D1 = keep at-most-once; L8 = also test 0.6.7 in CI;
L9 = author "Chaki" everywhere (GitHub links keep the account name chakix666); L2 = no "save overlap" line ever seen
(the detector goes in a mod round). Rounds 1-4 at once (owner), verified by the tests.
1. Round 1 (A-H2, A-M3, A-L8): the stray file `.\Crash4AP\mod_info.txt` (committed with item 6; Windows cannot check
   it out) removed; the Lua tests run in a temporary folder; CI fails when a test leaves a file behind, runs the
   tests on Windows too, and runs real Archipelago 0.6.7 as well as 0.6.8.
2. Round 2 (A-H1, A-M1 = B-F1, A-M2, B-F4 = A-L7, B-F5): the F1 password at a password prompt (old connection
   closed first; its prompt sends nothing); the bridge files retried every 0.5 s (DeathLink and scouting first); no
   login in server addresses (status line, last_connect.txt, reports); unique report names; the privacy sentence
   (log line, setup guide, which now lists F3 and /report); the previous game log copied in 1 MB pieces.
3. Round 3 (B-F3, A-L6, A-L5): Universal Tracker rebuilds the trap share and weights; a rebuilt world has its map
   order; a failed launcher registration is logged.
4. Round 4 (A-M4, A-L3, D1, F2, A-L9): DESIGN.md / ROADMAP.md / data.py brought up to date; seven broken comments
   repaired; the two kept trade-offs written down (DESIGN.md section 8) with a test for DeathLink at most once; the
   F2 follow-up and the reviewer's suggestions on the roadmap; author "Chaki".
- Still to do, in the game, one round each: A-H3 (the level watch's save manager by name), A-L1 (lua_state.txt
  written once per tick), A-L2 + A-L4 (the save overlap detector, the double game-thread step, one lookup helper).

### Review fix round 5 (2026-12-12): A-H3, the level watch's save manager by name

- `Diag.watch_level_start` kept the save manager object in `Diag.level_watch`, and `watch_level_poll` read it every
  2 s and when leaving the level: the same kept object that crashed the game on leaving a level (UE4SS+87a0d4).
  Now only the level's key, name and flags are kept; each poll looks the save manager up by name
  (`Diag.save_manager`). Proof line, once per visit: `[levelwatch] save manager looked up by name (not kept)`.
- Lua test: no game object kept; each poll looks it up; a boss beaten now is sent; none found = nothing read.
- Game test: finish a normal level; quit a level from the pause menu; restart a level; beat a boss (e.g. Stage Dive).
- Round 5 tested OK by the owner (18:50; the proof line each visit, no crash).

### Review fix round 6 (2026-12-12): A-L1, lua_state.txt saved once per tick

- Every check rewrote lua_state.txt (the whole file, ~750 SENT lines) on the game thread; checks sent together
  (held ones after a re-sync, a level's gems at the finish) meant one rewrite each in one frame. Now a sent check
  only marks the state "dirty"; `AP.save_if_dirty()` saves once at the end of the 2 s tick and of `AP.flush_held`.
  Kept immediate: held checks, effects, deaths, GOAL. Safe: a check in the outbox but not yet saved as SENT is
  written again after a crash, and the server ignores repeats. Proof line when several are saved together:
  `[state] lua_state.txt saved once for N checks`.
- The owner's report (A-L2): no `[state] save overlap` line was ever seen; the detector goes in the next round.
- Lua test: 20 held checks, one tick, one save, all 20 SENT.
- Game test: finish a level with a few gems: the checks arrive, then the proof line; restart the game: nothing sent
  twice in the feed, the checks still shown as done.
- Round 6 tested OK by the owner (19:05).

### Review fix round 7 (2026-12-12): A-L2 and A-L4, small mod tidy-ups

- L2: the save overlap detector (debug.getinfo up to 6 times on every save) removed: everything runs on the game
  thread and the owner never saw a `[state] save overlap` line. A received DeathLink now kills straight away inside
  the 2 s round (it was queued with ExecuteInGameThread from code already on the game thread: one frame later).
- L4: one lookup by name for the whole mod: `Diag.by_path` / `Diag.obj_path` are util.lua's `U.find` /
  `U.path_of`, and `Diag.save_manager` uses `U.find` (so the slow-lookup timing and the guards apply everywhere).
- Tests: the save without the detector; one lookup function.
- Game test: receive an item and a trap in a level; a DeathLink (or `/deathlink` test from another player) kills
  once; finish a level (checks sent); F1 / F2 once; back on the map.
- Round 7 tested OK by the owner (19:12): an extra (Wumpa Bundle) and a trap (Nitro Countdown) worked in a level.
- Every point of both reviews is fixed, decided (D1, F2) or on the roadmap (the rare unfillable seed, the
  reviewers' suggestions). Branch 3 is ready to merge.
