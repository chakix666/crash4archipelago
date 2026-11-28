# Roadmap

Based on `DESIGN.md` (v3). Legend: `[x]` done and confirmed, `[ ]` not done,
**TEST** = needs an experiment in the real game before we can build on it,
**BUILD** = implementation once the test passes. Each phase ends with an exit
check so we know when to stop.

Rule for risky game calls: one new risky call per test round, so a crash points
at one thing.

---

## Phase 0: Foundations (done)

- [x] Repo structure, apworld skeleton, client with file bridge, Lua mod skeleton
- [x] UE4SS runs in the game (`HookInitGameState=0`, `HookLoadMap=0`)
- [x] Mod loads and talks to the bridge folder
- [x] Level keys found from real saves (`1-1`, `2-3B`, `10-BOSS`, `9-3B` ...);
      all 43 levels mapped (`GAME_KEYS`)
- [x] Detect level clears, gems and tapes by scanning `GetLevelCompletionData`
- [x] Detect deaths by polling the game's death counter (native death hook never fires)
- [x] Boss levels and levels with no end screen are caught by the periodic scan
- [x] Stub-based apworld test passes (`tests/test_world.py`)

---

## Phase 1: Finish detection

- [x] **TEST** Read relic fields from the level record: Time Trial relic and its tier (2026-11-27:
      `TimeTrialRelic` = ELavaMedalType, -1 none, 0 Sapphire, 1 Gold, 2 Platinum, 3 Developer).
      N. Sane relic (`bHasNSaneSkull`) still to check against a save that has one.
- [x] **TEST** Time-trial relic checks + received relics in the save (tested 2026-11-27/28, see Notes).
- [ ] **TEST** Read the Wumpa gem flags (40/60/80%) end to end (fields already
      read; confirm with a level that has them).
- [ ] **TEST** N. Verted flags: clear and gems (needs N. Verted unlocked; first
      boss done).
- [ ] **BUILD** Locations for relic tiers (3 time-trial tiers + N. Sane per
      level), YAML toggle for per-tier vs single check.
- [ ] **BUILD** YAML toggles: Wumpa gems (off by default), N. Verted (off).
- [ ] Add the 3 Wumpa gems and relics to `data.py`, regenerate `generated_data.lua`.
- [ ] Update `tests/test_world.py` for the new locations.
- **Exit:** completing a level with a relic and a Wumpa gem produces the right
  location ids in the outbox file.

---

## Phase 2: Game data we are missing

- [ ] **TEST** Mask dispenser logging: when a level loads, log which
      `LavaMaskDispenser` / mask types exist (class and mask type).
- [ ] Play each level once (or load it) to fill `LEVEL_MASK_REQUIREMENTS`
      (43 levels + B levels). Can be done gradually while playing normally.
- [ ] **TEST** Which character plays each of the ten `B` levels (player pawn
      class on level load).
- [ ] Record the data in `data.py` (`LEVEL_MASK_REQUIREMENTS`,
      `LEVEL_CHARACTER`), regenerate Lua data.
- [ ] Confirm which levels have a tape (`TAPE_LEVELS`) against a save.
- [ ] Confirm boss levels have which gems (probably none of the Wumpa/crate ones).
- **Exit:** every level has a known mask set and a known character.

---

## Phase 3: Feasibility spikes for the world map

Do these before designing the generator around them. One risky test per round.

- [x] **TEST A: Read the level table safely.** Skipped: we already know the 43 keys
      (`GAME_KEYS`). `GetDataTableRowNames` with an out-param crashed the game; don't retry.
- [ ] **TEST B: Display lock text.** Not done. Leads: `UI_SP_OverlandMapTooltipOverlay`
      ("Show Level Tooltip") and `UI_SP_Map_Level_Info` are Blueprint widgets (hookable). Fallback:
      companion text file.
- [x] **TEST C: Walk the map while locked.** Works: set `bUnlocked = true` on every
      `LavaOverlandMapPath` (F6). The game has no native lock check when entering a level.
- [x] **TEST D: Block entering a level. WORKS (blank-target trick).** The map reads the node's
      `TargetLevel` once on arrival (inside `ArrivedAtLocation`, see TEST E2). If that row name is
      not a real level (we use `"Locked"`), pressing Enter does nothing, walking is unaffected, and
      the node is restored to its real level 600 ms later so the camera is fine. Side effect: the
      info panel keeps showing the PREVIOUS node's text (it fails to read a row), so locked nodes
      need their own panel text (next spike).
      Dead ends (none blocks the select): `node.bUnlocked=false`, `node.bActive=false`, save
      `bUnlocked`, `SetPlayerControlsEnabled(false)` (map input is UI events, not pawn input),
      cancelling `LevelSelect` from a Lua hook (docs/behaviour: pre-hooks cannot cancel; the event
      arrives through `TfbUIEventHandler:SignalEvent` BY VALUE so its `_key` cannot be read there;
      inside `LevelSelect` the event reads fine: key `map-LevelSelect`).
      Never read extra params in a hook (`function(self,a,b,c)` on a 1-param function crashed
      the game at launch).
- [x] **TEST E: Shuffle spike. WORKS.** Writing `node.TargetLevel.RowName` changes which
      level the info panel shows and which level loads, **but only if written before you arrive
      on the node** (the panel reads it on arrival via `RetrieveLevelRowNameFromOverlandMap`).
      Rotating all 28 normal nodes by one worked and loaded the right levels. Writes made
      after arrival or at select time have no effect. Needs re-applying every time the map loads.
      Not yet checked: bosses, B-levels, flashback nodes, character/mask setup, completion
      saved under the shuffled key.
      Dead ends: hooking `LavaGameFlow:LoadLevel` (never called by the game; calling it
      crashes), hooking engine `OpenLevel`/`LoadStreamLevel` (crashes), rewriting hook
      return values on Blueprint functions (post-hooks never fire).
- [x] **TEST E2: Full shuffle across dimensions, camera and exit. WORKS (tested on a fresh save).**
      A node's TargetLevel is only read in a short window, so the mod shuffles it on a schedule:
      1. Nodes rest on their REAL levels. On `BP_L111_CameraInfluencer_C:ArrivedAtLocation`
         (pre-hook) the arrived node is set to its shuffled level; ~600 ms later it is put back,
         so panel, confirmation and loader see the shuffled level but the camera controller
         (which reads it later and flies to `CamLoc_<dimension>`) sees the real one.
      2. After a level, the game places the player on the node whose TargetLevel equals the
         played level, so at map start-up the shuffle is applied first, held ~1.5 s, then nodes
         go back to real and the camera is nudged by calling `ArrivedAtLocation(nearest node)`
         ourselves (our hook ignores it via a bypass flag).
      3. The node the player lands on is re-set to its shuffled level and held until
         `PlayerLeftLocation`, then put back to real.
      4. Levels in dimensions you have not reached: the game refuses nothing, but the island
         under the last node of each dimension (it sits on the NEXT dimension's island) stays
         culled. Calling `node:PreArrive(false)` on the node being ARRIVED at reveals it.
         `Arrive()` also reveals but drags the mover/camera to that node; `Unlock()`,
         `PreArrive` on the target level's node and `CullComponent:ActivateCullVolumes()`
         (always errors from Lua) did not help. `SetLevelUnocked(level, true)` (sic) on the
         save manager marks the shuffled level unlocked in memory (the mod does this).
      Notes: `F10` is a Windows system key (freezes input), never bind it.
- [x] **Crash hunt (exit crashes).** Cause: the death-watcher polled `GetPlayerDeaths()` on a
      cached game-state object that can be half-destroyed during level teardown (all crash dumps
      show a fault inside UE4SS's Lua call). Polling is now off (`Diag.poll_deaths`); 4 exits, no
      crash. Death detection must be rebuilt without touching objects during transitions.
      Also: never write to a cached actor after the map unloads (check `IsValid`; still unsafe if
      freed) and `UE4SS.log` is wiped on relaunch, so read it before restarting after a crash.
- [ ] Decide from E: full shuffle (now feasible), shuffle within a hub only, or the fallback.
      Remaining open problem: blocking entry to a locked level.
- **Exit:** a written decision for shuffle, lock display and map travel, with
  what each test showed, added to `DESIGN.md`.

---

## Phase 4: Lock system in the generator (apworld)

- [ ] Replace dimension passes with: Gem / Relic / Tape tokens (progression items).
- [ ] Mask items (4) and character items (3), required by levels per Phase 2 data.
- [ ] Level order (shuffle as decided in Phase 3).
- [ ] Random lock per level and boss (token counts), seeded.
- [ ] Hub boss unlocks the next hub; final boss = goal.
- [ ] Guarantee beatability: logic through `set_rule`, plus a generation test
      over many seeds that always finds a path to the goal.
- [ ] Prioritise progression: make sure tokens and masks are placed in reachable
      checks (`progression` item classification, fill order).
- [ ] YAML options: lock difficulty (how high requirements go), token counts,
      shuffle mode, trap percentage, DeathLink, toggles from Phase 1.
- [ ] Slot data: send each level's lock, mask/character need and shuffle to the mod.
- [ ] Tests: many seeds, edge settings, all toggles.
- **Exit:** the stub test and a real Archipelago generation pass for 100+ seeds,
  and every seed is completable.

---

## Phase 5: Mod enforcement

- [ ] Mod receives slot data and the received-item list from the client.
- [ ] Block levels whose lock isn't met, or use the fallback from Phase 3.
- [ ] Show the lock text for every level and boss: requirement, what you have,
      what the level actually is if shuffled.
- [ ] Mask / character gating: don't allow a level without its mask or character.
- [ ] Persist received items across game restarts (state file in the bridge folder).
- [ ] Handle seeds: a different save slot per seed, or a clear warning.
- **Exit:** in a real run, you cannot enter a locked level, and the screen tells
  you why.

---

## Phase 6: Effects and DeathLink

One risky call per round.

- [ ] **TEST** Extra Life (find the lives counter and its setter).
- [ ] **TEST** Wumpa bundle (already `AddWumpa(10)`; confirm in a level).
- [ ] **TEST** Wumpa Drain (set `CollectedWumpa`).
- [ ] **TEST** Nitro Trap / kill player (damage or death call, safely).
- [ ] **BUILD** DeathLink: send our death, kill on received (avoid ping-pong
      loops and the death-count gem being unfairly affected, decide the rule).
- [ ] Don't apply effects outside a level (queue them until you're in one).
- **Exit:** every filler and trap item visibly does its thing in game.

---

## Phase 7: Client and real Archipelago

- [ ] Install a real Archipelago (current release) and run the apworld in it.
- [ ] Fix anything the stub test missed (imports, option classes, `fill_slot_data`,
      item classification, rules).
- [ ] Client runs against a real server: receive items, send checks, DeathLink,
      reconnect after a restart.
- [ ] Two-player test (this game + any simple second game).
- [ ] Packaging: `.apworld`, mod zip, README and setup guide.
- **Exit:** a full multiworld session with two slots works end to end.

---

## Phase 8: Polish

- [~] Remove or gate the diagnostic hooks (lag, log noise); keep a debug flag. Partly done: `AP.quiet` (main.lua) mutes the chatty per-move
      log tags, `Diag.timing_on` gates the timing log, the old lock-UI probes are gone. Still to do: remove the remaining spike code paths.
- [ ] Setup guide for other players (UE4SS install, mod install, client).
- [ ] Tracker support (Universal Tracker or a simple in-client list).
- [ ] Handle game updates breaking keys or hooks (version check at startup).
- [x] Relic defaults decided: one choice option (none / Sapphire / Sapphire+Gold (default) / +Platinum / +Developer). N. Sane relic and N. Verted checks are off by default.
- [ ] POSSIBLE ISSUE (looked at later): on the level info panel the six N. Verted gem outlines look dimmer and greyer than the normal six
      (which are clearly red/green). Check whether our outline recolour is applied to them, or whether it is the game's own look.
- [ ] LATER: mask icons in the "Requires:" line. For now masks stay as plain names ("Akano", no word "mask"); characters already use game icons (Tawna, Dingo, Cortex).
      Findings: the four mask pictures are UI_OptionsMasks_001..004 (Lani-Loli, Kupuna-Wa, Akano, Ika-Ika; confirmed by the user) but they are NOT in the
      rich-text icon table (RichTextBlockControlImageTable), and the table's rows cannot be read or changed from Lua (RowMap is not iterable;
      calling DataTableFunctionLibrary:GetDataTableRowNames CRASHED the game: never call it).
      Options: (1) draw the masks as separate Image widgets next to the line (all Lua, ships with the mod, positioning is fixed);
      (2) a patch pak replacing the icon table with extra rows (proper inline icons, reusable for more icons, but needs UAssetGUI, an extra file
      for every player, and breaks on game updates). Preferred: do (1) if wanted soon, revisit (2) if many extra icons are needed.
- [ ] Mod test settings in diagnostics.lua (Diag.nverted_enabled, nsane_enabled, relic_enabled) are all ON for testing; replace with slot data.

---

## Stretch goals

- [ ] Crate checks (every N crates, or each crate), needs per-crate ids.
- [ ] Flashback levels as extra levels (21).
- [ ] Time Trial and N. Sane runs as their own check types.
- [ ] Colour gems.
- [ ] Skins: unlocking a skin is a location, skins are items (one option, default off; see DESIGN.md). Detect via the save, never hook SetRewardUnLocked.
- [ ] Skin locks: option (default off) letting level locks require specific skins or a number of skins. Needs skins as items first.
- [ ] Co-op / second-player awareness.

---

## Current position

(Updated 2026-11-28.) The core is built and tested in game: every check type is detected (clears, gems, tapes,
time-trial relics on all 38 normal levels, N. Sanely Perfect relics, N. Verted), every item has an effect (passes,
masks, characters, collectibles in the save, Extra Life, Wumpa Bundle, Wumpa Drain, Nitro Trap), DeathLink works
both ways, the save re-syncs on connect, Universal Tracker works. 748 locations at most. The code-review fixes of
2026-11-28 (client bridge state, held checks, GOAL once, N. Verted event) are in; see "Code review 2026-11-28" below.
How each part works and what was tested: the TEST sections and the notes at the end of this file.

Next: merge into main (E3), the stretch goals.

Follow-ups from the 2026-11-24 design decisions (see DESIGN.md):
- [x] apworld: separate "Wumpa Gem Checks" toggle (40/60/80%), default on.
- [x] apworld: character items (Tawna, Dingodile, Cortex).
- [x] Shuffle: include the 10 B levels; bosses stay on their own nodes (stretch: shuffle bosses between boss nodes).
- [x] Mod: remove the "clears" lock count kind (Level Clear is a location, not a token). Done 2026-11-28.
- [x] apworld: model the level shuffle and level locks in the generator.
- [~] New save: skip the two opening levels (2026-11-25). Works by hand (F3 = LavaSPGameFlow:LoadLevel("L111_MASTER")).
      Automatic: on a new save with a seed, the mod marks 1-1 and 1-2 COMPLETED (otherwise the game keeps sending you
      back into Rude Awakening) and loads the map, retrying every 5 s. Consequence: those two "completed" flags mean
      nothing for Archipelago; their Level Clear checks need another detection (level-end screen). TODO.
- [~] Islands on the world map (2026-11-25). Cause: the game decides which island to keep from the level you just
      played; islands of dimensions you never played a level in vanish when you walk off them. Works now after any
      level quit/complete (mod: unlock all levels in the save + "camera trick" = point the standing node at one level
      per dimension and call BP_L111_CameraInfluencer:ArrivedAtLocation). NOT solved when a save is loaded straight
      from the menu. Tried without effect: PreArrive on all nodes, emptying CullVolumesToDeactivate / CullVolumes,
      ActivateCullVolumes (needs 3 params), DisableCulling (no cheat manager), path OnUnlocked()/Unlock(), repeats at
      4 s / 8 s. Decision (user): leave it; locked dimensions hide it and the first level played fixes it.
      Fallback idea if needed: load + quit one level automatically on a new save.
- [ ] LATER (not priority): "N. Verted Unlock" as an Archipelago item. Feasible: the mod already blocks N. Verted by pointing
      ULavaGameSettings.BZUnlockLevel at a non-existent row (works, 2026-11-25); restore it when the item is received.

Next up, in order:
1. Drive the mod from Archipelago slot data instead of test switches (`Diag.nverted_enabled`, `nsane_enabled`,
   `relic_enabled`, the test locks in `requirements.lua` / `debug_state.lua`).
2. Client bridge: send checks, receive items (masks, characters, tokens).
3. Generator rules for locks (Phase 4).
4. First end-to-end test with a real seed.


### TEST F - lock text in the level info panel (works; SUPERSEDED by TEST J for how text is written)
- The panel (`UI_SP_Map_Level_Info_C`, the live one with `Crash_C_` in its path) has ONE scramble widget (`UI_SP_TextScramble_Widget`); it draws the top (dimension) line. `scramble:SetText(FText("..."))` changes it. Passing a plain Lua string to SetText crashes the game, always pass FText.
- The level name is drawn by the NEWEST `RichTextBlock` inside the panel (the game creates a new one on each refresh, so the count grows). Setting the named `levelName`/`WorldName` widgets does nothing visible. Write the lock text into the last RichTextBlock found under the live panel path.
- Do it in the 1000 ms lock block, after the arrival window.
- Deploy gotcha: after editing a file, wait a few seconds before device_commit_files and re-stage the device copy to check its byte size (an early commit pushed the old file).

### TEST G - map node survey and the flashback-tape crash hunt
- All 53 map nodes are `BP_MapLocation_C`: 28 normal levels (`1-1`), 5 bosses (`2-BOSS`,`4-BOSS`,`6-BOSS`,`8-BOSS`,`10-BOSS`), B-levels / N. Verted (`3-1B`,`4-1B`,`5-3B`,... names end in `B`) and 10 flashback nodes (`FBNode_01`..`FBNode_10`). F2 now lists them with `[nodes]`.
- Flashback nodes open the tape menu, not a level. Our arrival hook skips them ("node not in shuffle list") and writes nothing.
- Crash hunt: the game crashed when opening / switching tapes in the flashback menu (log: "UFunction::FuncPtr hook ... no function map entry", then heap corruption). Disabling the SignalEvent logger and the level-end hooks (`Diag.log_signal_hook=false`, `Diag.level_end_hooks=false`) made it stop. After that, re-enabling the select-button hook (`LevelSelect`) and the death hook (`GameEvent_PlayerDied`) one at a time, and finally everything with F4 shuffle on, gave no crash in repeated runs. Treat these two hooks as possibly risky (the crash looked intermittent) and keep an eye on them; the safer death route is the `SetDeathCountInLevel` hook.
- Test habit: when a crash appears, bisect by blocking hook groups with a wrapper around `RegisterHook` in hooks.lua (a `BLOCKED` list). The wrapper is still in hooks.lua with an empty list.

### TEST H - locking bosses and B-levels (works)
- Bosses (`N-BOSS`) and B-levels (names ending in `B`) are not in the shuffle list, so they get their own branch in the arrival hook (`Diag.lock_special`, `true` = lock all, or a table of level names). Same trick as normal levels: blank the node's `TargetLevel` row to `"Locked"` on arrival, restore after 600 ms, write the lock text at 1000 ms (`Diag.write_lock_text`: scramble `SetText("LOCKED")` plus the newest `RichTextBlock`).
- User-verified: Enter does nothing on locked bosses and B-levels, normal levels still open, no camera/character oddities.
- Still open for the real mod: drive `lock_special` / `lock_levels` from Archipelago slot data instead of the test lists.

### TEST I - the menu crashes (skins + flashback tapes): found and fixed
- Symptom: the game crashed when the skins menu (Space Bar) or the flashback tape menu opened or was used. Log: "UFunction::FuncPtr hook ... no function map entry" then heap corruption.
- Method: block-list / isolation switch in `hooks.lua` (`ONLY` = register just these hooks, `NEVER` = never register these). Bisected: all hooks off = fine; first 8 save-manager hooks fine; the 6 others (skull, notebook, 3 relics, best time) fine; `SetHasSeenCinematic` fine; `UpdateSlotTotals`, `OnCollectionSuccess`, `GameEvent_PlayerDied`, `LevelSelect` fine; **`LavaSaveManager:SetRewardUnLocked` crashes the skins menu**. Everything else on + F4 shuffle/lock = no crashes in repeated runs.
- Cause (best understanding): a Blueprint menu calls that native function; hooking it with UE4SS breaks when called that way. Only HOOKING crashes; calling the function ourselves should be fine.
- Rule: do not hook game functions that Blueprint menus call; poll or call them instead (death detection: use `SetDeathCountInLevel` or polling, not a hook on the menu path). `SetRewardUnLocked` is on the `NEVER` list and is not needed by the design (rewards/skins are not checks).
- Earlier crashes in the flashback menu probably had other causes that we removed along the way (SignalEvent logger, level-end hooks). Intermittent behaviour: a crash does not always reproduce.

### TEST J - level info panel: text, icons, speed (works, user-verified 2026-11-24)
**How the panel is written now**
- Live panel = `UI_SP_Map_Level_Info_C` whose path contains `Crash_C_` (cached in `Diag.live_panel()`).
- Big title: the `levelName` wrapper. Top line: the `WorldName` wrapper (rich text, can draw icons). Both via
  `SetTextAndRebuild(FText(..))`. The plain scramble widget (`UI_SP_TextScramble_Widget`) is collapsed (`SetVisibility(1)`).
- Inline icons: `<img id="Gem"/>`. Known ids: Gem, GemNverted, RelicT1/T2/T3 (Sapphire/Gold/Platinum), TFB (Developer),
  VHS, Nsane, WUMPA, Crash, Coco, Cortex, Dingo, Tawna, BERRY, Crate, TimeTrials, Death. Masks have NO icon id (see Phase 8).
- Panel Blueprint hooks (post): `DataUpdate` (game filled the panel; write our text, also covers the first node on map load),
  `SetRichTextNames`, `PlayIntro`, `PlayIntroSubtitle` (re-assert our text), and `PlayOutro` (pre: hide our top line).
- Do NOT hook `ScrambleToNewTextIfDifferent`: it has FText parameters, UE4SS logs
  "[push_textproperty] Operation::GetParam is not supported" on every call and it costs fps.
- Rule: hooks on functions with FText parameters are slow and noisy; hook the neighbouring functions instead.

**Lessons from the speed work (measured with the `[time]` log)**
- The game sets the level name about 30 ms after arrival; a 1 s delay we saw was OUR bug: we cached "last text written"
  and skipped writing, but the game had overwritten the widget. Fix: compare against the widget's real text (`GetText()`).
- Delayed callbacks (`ExecuteWithDelay`) must check they still belong to the current node: `Diag.node_gen` is bumped on
  `PlayerLeftLocation`, callbacks compare it, otherwise old text reappears after you moved on.
- Costs found per node move: log lines (UE4SS console is slow, ~1-3 ms each; `AP.quiet` mutes them), `FindAllOf` scans
  (cache widgets), `GetFullName` in loops (cache names), `LavaSaveManager:SetLevelUnocked` (~28 ms: call once per level per
  session). Result: our code takes about 1-2 ms per move (was ~31 ms), fps back to normal.
- Timing tool: set `Diag.timing_on = true` and restart. It logs our code time per move, sub-steps (`Diag.tmark`), when each
  panel Blueprint function starts, and when the title text changes.

**Other findings this session**
- N. Verted unlock: the game's own `IsAnyBZModeUnlocked` tells whether N. Verted is unlocked (default: after N. Brio, `2-BOSS`).
  N. Verted checks are only shown once it is unlocked.
- Time-trial relics (confirmed 2026-11-27 on A Real Grind): the save's `TimeTrialRelic` is the game's ELavaMedalType
  (-1 none, 0 Sapphire, 1 Gold, 2 Platinum, 3 Developer) and `TimeTrialTime` the best time. CHECKS come from the run
  itself: the hook `ObjectRules_TimeAttack:CompletedTimeAttack` fires at the finish, `GetTimeTrialSaveTime()` then
  gives the run's final time (crate freezes taken off), compared with `D.relic_times` (wiki goal times, in data.py;
  matched both test runs). Progressive: a Gold run sends Sapphire + Gold. `SetTimeTrialStartTime` fires at every
  start / restart. The save shows the highest RECEIVED tier (`SetTimeTrialRelic`). Listing a UI blackboard's entries
  (`_entries:ForEach`) does not work in this UE4SS build.
- Results freshness (2026-11-27, tested): writing the results screen values (`TfbUIBlackboard:UpdateData`) never
  works from Lua (any struct; the error comes back as a function), so there is no level-start reset. Instead the
  hook `ObjectRules_SPEndOfLevel:OnEndTriggered` fires at every level finish (the other end-of-level functions do not
  fire); level_results only reads the results once it ran in this level. The end-of-level object's own getters
  (GetHasWumpaLowPctGem ... GetHasCollectiblesGem = Hidden Gem) agreed with the results screen in both test levels:
  a possible direct source later.
- Tape already received (2026-11-27, tested on Booty Calls): on Enter, a level whose tape check is still to do gets
  its received tape hidden in the save for the run (state 0 -> 2 when picked up); Sync.enforce puts it back on the map.
- N. Sanely Perfect relic (2026-11-27, tested on Rude Awakening): the save flag `bHasNSaneSkull` switches on at
  the finish of a perfect run (all gems but the hidden one, no deaths). Checks = flag off at Enter, on after the
  finish; a received one is hidden for the run like the tape.
- Deaths (2026-11-28, tested): `LavaGameMode:GameEvent_PlayerDied` never fires, but
  `ObjectRules_PlayerDeaths:OnPlayerDied` (and `ObjectRules_PlayerLives:OnPlayerDied`) fire once per death; the HUD
  blackboard key `totalDeaths` counts them. Used for DeathLink out.
- Killing Crash (2026-11-28, tested): `TfbCombatFunctionLibrary.KillPlayer(pc, pawn, pawn, damage type)` with
  `/CharacterCommon/Data/DT_NitroDamage.DT_NitroDamage_C` = Nitro explosion death. Did NOT work: console `KillMe`
  (not in the release build), the cheat object's KillMe, `ApplyMaxDamage` / `SetActorHealth(0)` (Crash has no
  health, -1/-1), `DT_FallToDeath` (needs a pit?). Used for DeathLink in and the Nitro Trap.
- Extra life: `ObjectRules_PlayerLives:UpdatePlayerLives(pc, 1, false)` is real and the counter redraws (Retro;
  Modern has no lives: bCanLoseLives false). Wumpa: `LavaPlayerState:AddWumpa(n)` is real, the HUD counter only
  catches up at the next fruit picked up (`GameEvent_WumpaCollected` does nothing). Wumpa Drain = AddWumpa(-n),
  untested. Effects received outside a level wait for the next level (not kept over a restart).
- Tested 2026-11-28 on a fresh seed (death_link + include_nsane on): relics on the Tawna / Dingodile / Cortex levels,
  N. Sanely Perfect relic checks, DeathLink both ways, the lives reset at the first level (counter redraws).
- UE4SS keys: Ctrl+J dumps every object to UE4SS_ObjectDump.txt (~130 MB): useful to find asset paths.
- Map panel: levels of other characters (Tawna / Dingodile / Cortex) use another info panel than Crash's; the gem
  outlines are drawn on the panel the game's DataUpdate hands over (fixed 2026-11-27).
- Inbox: re-read only when the file changed (it was rebuilt from ~700 lines every 2 s; suspected small hitch).
- Time-trial relic only from `CompletedTimeAttack`: picking up the clock and dying cancels the Time Trial
  (no level-end fallback; tested 2026-11-27).
- All 38 normal levels have time-trial and N. Sanely Perfect relics, the Tawna / Dingodile / Cortex (B) levels too
  (the apworld left the B levels out until 2026-11-27).
- Never call `DataTableFunctionLibrary:GetDataTableRowNames` (crashed the game). DataTable rows cannot be read from Lua.
- Asset browsing: FModel exports live under `D:\Downloads\0b91b3ee7f8cb266fa022533170cc62e6a43900c\Output\Exports\Lava\`.
- Lua syntax check without the game: `texlua` (a small script that calls `loadfile` on each file) catches typos before deploy.
- Debug state: `debug_panel.py` writes `%LOCALAPPDATA%\Crash4AP\debug_state.lua` (re-read every 2 s); its lock requirements
  OVERRIDE `requirements.lua`.


## Code review 2026-11-28

Three code reviews (by other AI agents, on older commits) were checked against the code. Done:
- Client (A): client_state.txt keeps the outbox position and the DeathLink count, so a reconnect never re-sends old
  deaths and a client restart keeps counting DeathLinks; only complete outbox lines are read; seed names are cleaned
  before becoming folder names; missing scouts are asked again. Plain functions in bridge_io.py, with tests.
- Mod (B): checks made during the pending re-sync, or whose outbox write failed, are held and written later (also
  over a restart) and the re-sync does not clear them; GOAL is written once; waiting effects are kept in
  lua_state.txt; bridge folder fallback agrees with the client; active.txt must be a plain folder name.
- Logic (C1): N. Verted checks need the event item "N. Verted Unlocked" from Trouble Brewing.
- Docs (E1): README, DESIGN counts, FINDING_HOOKS.md, CLAUDE.md.
- Mod restructure (D, 2026-11-28, TESTED in game the same day, TEST P): diagnostics.lua split into one file per
  feature (see README layout; moved byte for byte, same 196 Diag names); hooks.lua lost the save-setter hooks,
  learn mode and probes that never fired; kinds.lua builds the check kind numbers and save gem fields from
  generated_data.lua; Diag.level_gen / Diag.level_later skip delayed result reads once a new level has started;
  one batch of save scans per level end. In-game checklist: "TEST P" below.
- Real Archipelago check (E2, 2026-11-28): with Archipelago 0.6.7's own source (only Crash 4, the generic world and
  its APQuest example loaded), Archipelago's test suite `test/general` passed (208 tests, 3677 sub-checks: ids,
  names, options, fill, reachability, ...), and its real Generate.py made 50/50 seeds (5 option sets x 10 seeds,
  two Crash 4 players each: example YAML; everything on + hard locks; clears only, nothing shuffled; classic locks +
  tapes only + 100% traps; gems+relics goal at the maximum 456 / 140). Re-run with `tools/real_generate.py`. The
  workspace had no package downloads: schema 0.7.8 and jellyfish 0.10 (pure Python) came from GitHub, bsdiff4 was a
  stand-in (only ROM games use it), SKIP_REQUIREMENTS_UPDATE=1 stops Generate.py asking to install packages.
Still to do:, optional CI and merging into
main (E3), and the mask data of the six shared-map levels (C2, needs the game).

### TEST P - phase D restructure (PASSED 2026-11-28)
Result: map, shuffle, clears, gems, Hidden Gem, N. Sane relic, relics (Sapphire + Gold), tape, Wumpa effects, DeathLink,
Nitro Trap, reconnect and boss clear all worked. Found and fixed during the test: own DeathLink bounced back and killed
Crash again (client ignores deaths from its own slot); camera jump on the first walk after a map load (the camera
nudge used the nearest SHUFFLED node, so on a boss node it named the neighbour; path redraws also wait until you
stand still); stale / placeholder panel top line after coming back (redrawn from the level you played; empty line on
finished levels). Not a mod problem: the server froze for 7 min (most likely a click in its console window, which
pauses a Windows console program until Esc).
Checklist used:
Copy ALL files in mod/Crash4AP/scripts (there are new ones) and delete nothing else. Then, with the seed connected:
1. Start the game. UE4SS.log: no "[Crash4AP] diagnostics not loaded" and no Lua errors; "[slot] checks: ..." appears.
2. World map: the shuffle is applied, locked nodes show "Locked: ..." with the requirement line; the level panel of
   an open level shows the items line and gem outlines (red to do / green done / purple off) as before.
3. Play a normal level to the end (e.g. Rude Awakening). Log: "[levelend] finished", ONE
   "[scan] level end: save scans in 0.5 / 3 / 8 s", then "[results] ... gems this run". The clear and gems arrive
   in the client.
4. Time Trial on a level: the relic check(s) arrive ("[relic] ...").
5. Collect a flashback tape in a level that has one: "[results] ... tape: state 2" and the check arrives.
6. Die once: DeathLink goes out (if on). Receive a Nitro Trap / Extra Life / Wumpa: effect happens.
7. Finish a level and START ANOTHER LEVEL quickly (within ~10 s of the results screen): if a result read was still
   waiting you see "[results] skipped ...: a new level started before it ran" and no checks for the wrong level.
8. Reconnect the client: the re-sync runs ("[sync] ...") and no checks are lost or re-sent.
9. Boss level (still from the backburner): beat one; "[levelwatch] ... was beaten during this visit" and its clear arrives.
If anything breaks: the commit before phase D is ea8aa4c (git checkout ea8aa4c -- mod/ restores the old mod).
