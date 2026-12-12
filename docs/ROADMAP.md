# Roadmap

Progress, what is left, and what we learned on the way. `DESIGN.md` says what the randomiser is and why;
`FINDING_HOOKS.md` is the short "what works in the game" guide; this file is the history and the to-do list.

Legend: `[x]` done and confirmed in game, `[~]` partly done, `[ ]` not done.
Rule for risky game calls: one new risky change per test round, with a log line that proves it worked.

---

## Where we are (2026-12-12)

The randomiser is playable end to end, tested in game with a real Archipelago server and a second game
(Crash Team Racing) in the same multiworld:

- **Checks:** level clears (bosses included), the six gems, flashback tapes, time-trial relics (Sapphire to
  Developer, progressive) and N. Sanely Perfect relics on all 38 normal levels, N. Verted clears and gems.
  At most 748 locations.
- **Items:** Dimension Passes, the four Quantum Masks, Tawna / Dingodile / Cortex, the collectibles (put into the
  save so the game shows them), Extra Life, Wumpa Bundle, Wumpa Drain Trap, Nitro Trap.
- **World map:** levels shuffled between nodes, locked nodes show "Locked: ..." and what they need, the level panel
  shows the checks still to do and what is behind them, gem outlines red / green / purple.
- **Generator:** progressive level locks (CTR style), difficulty curve, final boss options, Universal Tracker
  support. Passes Archipelago's own test suite and real `Generate.py` runs (see E2 below).
- **Client and bridge:** checks are never lost or sent twice over reconnects and restarts, DeathLink both ways,
  the save re-syncs with Archipelago on every connect.
- **Code:** the mod is split into one file per feature (code review phase D); tests for the client, the bridge,
  the mod's main.lua and every Lua file (`tools/lua_check.py`).
- **In-game UI (merged into `main` 2026-11-30, pull request #5):** a colour-coded message feed (map and levels) and a
  collected-items panel with pictures on the map. Both tested in game 2026-11-28. Connection status and the game starting / closing the client done 2026-11-29. All five UI steps done and tested 2026-11-29 (feed, items panel, status + the game starting the client, F1
  connect box, F2 chat), then polished: hidden client (`/show` opens its window), short status on the map with key
  hints and the wordy part in the feed, the connect box opening by itself for a new player, chat history (Up /
  Down), `/hide` and `/restart`, F1 and F2 in levels too, a status line in levels at all times. Level restarts no
  longer crash (two fixes, see Findings). Then the two code reviews of 2026-11-29, worked through in eight rounds
  (below), each tested in game. Then Branch 1 of the release plan (Traps and Extras), merged 2026-12-04, and
  Branch 2 (Archipelago updates), merged 2026-12-11, and Branch 3 (Polish), merged 2026-12-12 (pull request #9).
  Now: Branch 4 (Admin, [`docs/branches/admin.md`](branches/admin.md)), then the 1.0 release candidate.

Merged into `main` on 2026-11-28 (pull request #3), 2026-11-30 (pull request #5) and 2026-12-04 (pull request #7,
Branch 1). New work: the release plan below, one branch per feature.

---

## Release plan (owner, 2026-11-30)

Every branch follows the same steps, and keeps its own working file `docs/branches/<branch name>.md` (owner,
2026-11-30): the checklist of what was done, the decisions, the tries and the findings. This roadmap only lists the
branch and links to that file; lasting facts about the game go into `docs/FINDING_HOOKS.md` when it is merged.
1. **Brainstorm** the exact scope with the owner (what is in, what is out) and write it into the branch file.
2. Build and test one piece at a time (anything in `mod/` tested in game by the owner, one risky change per round).
3. **Polish** (owner, 2026-12-04: every branch from Branch 2 on): anything that came up on the way.
4. **Code review** of the whole branch.
5. Fix what the review finds.
6. **Merge** into `main` (pull request, owner reviews, GitHub checks green).

### Release 1.0

#### Branch 1: Traps and Extras ([`docs/branches/traps-and-extras.md`](branches/traps-and-extras.md))
- [x] Brainstorm and research round (2026-11-30).
- [x] Build: counters (issue #1), the generator's new items, the new effects, the Nitro countdown, Triple Spin and
      N. Verted Pass; then ten polish items.
- [x] Code review (two agent reports), fixes in four rounds, merged 2026-12-04 (pull request #7).

#### Branch 2: Archipelago updates
Merged 2026-12-11 (pull request #8), working file `docs/branches/archipelago-updates.md`. The items below were
closed in Branch 4 (owner, 2026-12-12: generation and locks, tuning and item names are done; the submission check
is in Branch 4).
- [x] `archipelago.json` manifest in the apworld, with a version number (`tools/build_apworld.py`). Archipelago 0.6.7
      warns "Invalid or missing manifest file ... This apworld will stop working with Archipelago 0.7.0."
- [x] A newer Archipelago version: moved to 0.6.8 (2026-12-04).
- [x] Submission requirements, technical side: checked in Branch 4 (`docs/branches/admin.md`).
- [x] Generation and locks:
  - N. Sane relic locks: maybe a bigger share than other kinds (only 38 exist, so medium locks top out near 5,
    early ones at 2; e.g. up to 25%).
  - Hard locks: late locks are big (avg ~31 items); hard + progressive fails the test fill about 1 seed in 200.
  - (Lock ideas moved to Branch 5, owner 2026-12-04.)
  - The early-progress plan counts a level's N. Verted checks as playable at the start (room for early items, the
    "about 30 open checks" target), but they need the N. Verted Pass: leave them out of both counts unless the
    pass is early (Branch 1 code review, #12; does not break generation).
  - **Triple Spin rule** (owner, Branch 1 code review): Platinum / Developer relics need the Triple Spin; it is then
    a progression item (an extra when those relics are off) and a key item kept off the starting levels. Tried
    2026-11-30: real seeds with hard locks + Platinum / Developer relics never finished filling (Archipelago ran out
    of reachable spots and kept swapping; medium locks were fine), so it waits for the hard-lock work above.
  - Not planned: Universal Tracker on seeds made before 2026-11-30 (no N. Verted Pass / Triple Spin there); we are
    still in development, older seeds are not supported (owner, Branch 1 code review).
- [x] Tuning: the difficulty ratings (`tools/difficulty_rating.py`; character levels get few community points,
      bosses come out low, no level rated 6 or 9); the difficulty curve together with the pass order (easy levels in
      the dimensions that open first).
- [x] Consistent item names ("tokens"), cosmetic (owner, 2026-12-04; after the brainstorm).

#### Branch 3: Polish
Merged 2026-12-12 (pull request #9), working file [`docs/branches/polish.md`](branches/polish.md): items 1-13, then
two outside code reviews fixed in seven rounds (each mod round tested in game). Scope agreed with
the owner 2026-12-11 (mask data moved to Branch 5, mask pictures to Branch 7, N. Verted outlines look fine: dropped).
- [x] 1. The ~150 ms freeze on the first extra or trap in a level (finding the lives rules).
- [x] 2. The hitch when coming back to the map after a level (106-172 ms in one step; now 41-49 ms).
- [x] 3. Skip the story cutscene when an alternate-character level is entered from the map (and the first-arrival
      cinematics of map nodes).
- [x] 4. Move the F11 test key (F11 also leaves fullscreen): now Ctrl+O.
- [x] 5. A quieter log: timing traces only in developer mode, real warnings always ([slow], 50 ms or more).
- [x] 6. `/report`: a bug report zip for players (in-game chat, client window, F3; optional note).
- [x] 7. Show the starting items to the player on the first map load.
- [x] 8. Time trial: does a time exactly equal to a goal time earn the relic? (`<=` in level_results.lua now.)
- [x] 9. Game update safety: check the game build and the classes the mod needs at start-up, say so if not.
- [x] 10. Clean-up, in two rounds (plus the slow-starts research tidy-up).
      - [x] Round A: the finished research code (cinematic research hooks, `[where]` lines, the always-off experiment
        switches and their code, map_shuffle's test modes, the research probes in `debug_probes.lua`).
      - [x] Round B: game objects kept between uses, keep their names instead (the crash rule): the level panel
        `Diag.panel_cache`, the end-of-level rules `Diag.eol_rules`, the chat / connect box widgets, the tracker
        panel's widgets and pictures; also the map-arrival code that holds a node across delayed calls. Screen
        widgets are kept with a "guard" (the screen part they live in): the first lookup of a new name was slow.
      - [x] Tidy-up: the slow-starts research removed (observe-only mode, `test_off.txt`, the save-write counters,
        the map-events research hooks); slow lookups by name are logged in developer mode only.
- [x] 11. Rename the "..._test" switches that are real features (`lock_invalid_test`, `lock_text_test`): now
      `lock_nodes` and `lock_text`.
- [x] 12. Split the shared `Diag` table gradually (tested in game after every round): every file keeps its own
      names in its own table (`Chat`, `Box`, `Items`, `Status`, `Feed`, `Probes`, `Effects`, `Results`, `Common`,
      `Locks`, `Panel`, `Map`, `Core`); only names other files use stay on `Diag`, listed at the top of each file.
- [x] 13. Optional: read only the new inbox lines. Skipped (owner, 2026-12-12): a full read takes ~8 ms and only
      when the file changed; reading it all keeps the mod in step with the client's rewrites. Revisit if a big seed
      makes `[time] inbox changed` lines appear often.
- Later (code review 2026-12-12, F2): a level the save re-sync could not read or fix after five tries keeps its
  save-based checks back until it is fixed, with a feed line (today the re-sync carries on: see DESIGN.md, section 8).
- Later (owner, 2026-12-12: released with it): about 1 default seed in 700 cannot be filled (seed 624 in
  Archipelago's test harness; found by the 0.6.7 GitHub job). Only N. Sanity Island's 18 checks are open at the
  start, and almost every item is progression. Making the first pass an early item made it worse (5 in 700). Idea:
  only as many tokens of a kind progression as the biggest lock of that kind needs, plus a margin; measure on
  hundreds of seeds before and after.
- Later (code review 2026-12-12, owner's suggestions): move the history out of code comments into the branch files,
  rename `diagnostics.lua` (it is the core), tests as pytest, smaller Archipelago stand-ins in the tests.

#### Branch 4: Admin
Current branch: `feature/admin`, working file [`docs/branches/admin.md`](branches/admin.md). Version 1.0.0 (owner).
- [x] Release packaging: `tools/package_release.py` builds the apworld, the mod zip and the example YAML into
      `dist/release/`, with the release page's text (`docs/release_notes.md`).
- [ ] Setup guide checked against a clean install (UE4SS, the mod, the apworld, the client).
- [ ] Roadmap brought up to date.
- [ ] DESIGN.md refreshed (many "[planned]" marks are built by now).
- [x] CLAUDE.md mentions `GLOSSARY.md` and `docs/adr/`, which do not exist: the mention is dropped (owner).
- [ ] Delete merged and unused branches: `feature/ingame-ui`, `ci/github-checks`, `spike/map-probe` (GitHub),
      `docs/roadmap-merged` (local), and this plan's `docs/release-plan` once merged.
- [ ] Review every document one by one with the owner: keep, change or remove.
- [ ] Submission requirements, paperwork side (docs, guide, descriptions).
- [ ] Review with the owner what goes into Branches 5 and 6, and whether they should be one branch (owner,
      2026-12-11).

#### Release candidate
- [ ] Cut `release/1.0` from `main`, tag `v1.0.0-rc1`, play-test from a clean install. Only fixes go into
      `release/1.0` (`rc2`, ...), merged back into `main`. Then tag `v1.0.0` and publish the GitHub release.
- [ ] After the release: the Archipelago Wiki page (plan and draft in `docs/branches/admin.md`), then link it from
      the README.

### Release 1.0.1 (optional)
- [x] Islands when a save is loaded straight from the menu (GitHub issue #2): islands of dimensions you have not
      played a level in can vanish until you play one. FIXED in Branch 3 (2026-12-12): the cause was the mod itself.
      A load from the menu (and many returns after a level) is a "slow start": the game opens the map late, and the
      mod opened everything and loaded the islands before the game had set the map up, which undid it (and hid the
      routes). The mod now waits until the game has opened the map, then opens the rest and loads the islands again
      (`Diag.open_when_game_ready`); a new save also gets every level unlocked before its first map. Owner-tested
      on new saves (green levels, islands, routes on the first map). See docs/branches/polish.md.

### Release 1.1

#### Branch 5: New Checks and Locks
- [ ] Skins as checks and items (option, default off). Detect skins from the save, never hook `SetRewardUnLocked`
      (crashes the skins menu). The game's skin list (`SPSkinDataTable_PC`, in `Plugins/Global/GlobalDataTables`)
      gives every skin's name, Crash or Coco, the level that unlocks it and its portrait.
- [ ] Skins and colour gems as lock conditions (options).
- [ ] Crate checks (every N crates, or each crate).
- [ ] Colour gems as checks.
- [ ] Flashback levels as checks.
- [ ] Shuffle bosses between the boss nodes.
- [ ] More traps and power-ups (moved from DESIGN.md; each idea first needs a quick test that the mod can trigger it;
      traps should make a seed harder, never impossible). Power-ups: Aku Aku at level start, a "Wumpa magnet", a
      checkpoint shield (the next death does not count for the Deaths gem), a slow-motion burst (Kupuna-Wa's time
      slow), permanent upgrades such as one free Aku Aku per level. Traps: Nitro rain or a Nitro next to you, reversed
      or slippery controls, heavy gravity, a camera shake, a short HUD blackout. Options: power-up strength, a per-item
      on / off list, trap durations.
- [ ] Lock ideas (from Branch 2, owner 2026-12-04): a second lock per level (e.g. for its N. Verted or relic checks,
      like CTR's two-stage pads), locks that mix kinds.
- [ ] A client icon in the Launcher (from Branch 2, owner 2026-12-11): none for now (Archipelago's default). No
      AI-made art and no game art shipped in the apworld; an icon the owner makes, or a human-made free-licence one
      (credited). Wiring it in: a PNG in the apworld, `icon_paths` and the Component's `icon=`.
- [ ] Token counts on the Tab tracker (from Branch 2, owner 2026-12-10): a "Tokens" section listing gems, N. Verted
      gems and each relic tier, tapes, N. Sane relics.
- [ ] Lock share as a player setting (from Branch 2, owner 2026-12-10): Branch 2 fixes it at 65% (research: 65% had
      the most seeds in 3-5 h and still left room to skip; 40-95% sweep in docs/branches/archipelago-updates.md).
- [ ] Other goal modes (from Branch 2, owner 2026-12-10): Branch 2's goal is Final Boss Keys (4 of 8 by default);
      the old goals (gems / relics / passes, the Final Boss Pass) are removed. Look into other modes later.
- [ ] Progressive N. Verted power-ups (from Branch 2, owner 2026-12-10): replace the single N. Verted Pass with
      progressive N. Verted items. The first one opens the N. Verted levels; later ones make them easier (ideas
      to find: e.g. fewer mirror / visual effects, extra checkpoints or lives in N. Verted). Branch 2 keeps the
      N. Verted Pass as an early item (placed in the starting levels) for now: one item gating half the map made
      34 of 200 research seeds fail to generate (2 with the early pass); the owner doesn't like the early pass long
      term (docs/branches/archipelago-updates.md, round 2: failures).
- [ ] Masks and characters back (from Branch 2, owner 2026-12-05): taken out of the new design because they made too
      many seeds fail (Branch 2 research: 8 / 22 / 70 of 200 with characters / masks / both; the start has to hold a
      pass, the first tokens and the mask or character the first dimension needs). Keep all the code that exists for
      them (options Shuffle Masks / Shuffle Characters, the rules, the Tab tracker rows, the level panel's
      "Requires"); when Branch 2 builds the new design, only switch them off and keep them out of the tracker UI (the
      tracker already hides those rows when the seed doesn't shuffle them). To bring them back: try "the first
      dimension always has a level that needs nothing new" (docs/branches/archipelago-updates.md, round 2).
- [ ] Mask data for the six shared-map levels (from Branch 3, owner 2026-12-11: only needed once masks unlock
      things again). Six map folders hold two levels each (a Crash level and its "B" level) and their mask pickups
      cannot be split from the files: Truck Stopped, Potion Commotion, Dino Dash, Rock Blocked, Shipping Error,
      Seeing Double. Play or load each one with mask logging on and record the masks in `data.py`
      (`LEVEL_MASK_REQUIREMENTS`). (Owner: check in game, no guessed data.)
- [ ] Boss locks (from Branch 2, owner 2026-12-05): bosses stay on their own nodes and are locked like any level
      in their dimension's last wave. Look again once more checks / items are added (a boss holds one check today,
      so a special lock is rarely worth it). Options from the Branch 2 research: "clear the dimension first" (sized
      on everything before plus its own dimension, a final step after the waves), a two-kind lock, or the boss
      holding the next progressive pass. If bosses leave the waves, still count them when picking the "by size"
      pattern, or almost every dimension drops to 1>1>2 (docs/branches/archipelago-updates.md, round 2).
- [ ] Review the game's own triple spin unlock (`LavaOverlandMapGameFlow:TripleSpinUnlockLevel`): beating the final
      boss still turns it on (the mod takes it out again at the next level visit without the Triple Spin item).
      Accepted for 1.0 because that is the goal; look again if a harder win condition comes (Branch 1 code review,
      #11).

#### Branch 6: New Tokens (design and research first)
- [ ] Progressive Speed Running: makes time-trial relics easier.
- [ ] Progressive Crates: makes finding and / or breaking crates (for the crate gems) easier.
- [ ] Progressive Side Character.
- [ ] Other ideas from the brainstorm.

### Release 2.0

#### Branch 7: Client inside the game
- [ ] Mask pictures on the "Requires:" line (from Branch 3, owner 2026-12-11). Masks are plain names now; their
      pictures (`UI_OptionsMasks_001..004`) are not in the rich-text icon table, which Lua cannot change. Options:
      separate Image widgets next to the line, or a patch pak with extra icon rows (breaks on game updates).
- [ ] A real Archipelago client inside the game: a UE4SS C++ mod using the C++ client library `apclientpp`
      (discussed 2026-11-29). Gains: no Python / Archipelago install for players, instant items and checks (no file
      bridge), hooking native game functions (could fix issue #1 and the results-screen writes), proper typing in
      game, richer UI. Costs: a Windows C++ build, a rewrite of the client, crashes take the game down, breaks more
      easily on UE4SS / game updates. Keep the bridge files as the boundary so it can replace the Python client.

Dropped (owner 2026-11-30): co-op / second-player awareness. Tried and dropped earlier: an outline or badge behind
the item pictures, a pause while F1 / F2 is open, a Disconnect button.

---

## Done

### Phase 0: Foundations
- [x] Repo structure, apworld, client with a file bridge, UE4SS Lua mod (`HookInitGameState=0`, `HookLoadMap=0`).
- [x] Level keys from real saves (`1-1`, `2-3B`, `10-BOSS` ...), all 43 levels mapped (`GAME_KEYS`).

### Phase 1: Detection (every check type)
- [x] Clears, gems and tapes from the level itself (results screen, finish line, tape object), not the save: the save
      only shows received items.
- [x] Time-trial relics from the game's Time Trial finish hook and the run's time against the goal times in `data.py`.
- [x] N. Sanely Perfect relics, N. Verted clears and gems, boss clears (level watch: bosses have no finish line).
- [x] Options for each check type (Wumpa gems, N. Verted, N. Sane, relic tiers, tapes).

### Phase 2: Game data
- [x] Masks per level from the game's own map files (FModel), characters per B level, tape levels, relic goal times.
      Open: the six shared-map levels (Release plan, Branch 3: Polish).

### Phase 3: World map spikes (details in "Test history")
- [x] Walk the map while locked, block entering a level (blank-target trick), full shuffle across dimensions,
      lock text on the level panel, bosses and B levels.

### Phase 4: Generator
- [x] Dimension Passes, masks and characters as items; random level locks counting gems / relics / tapes,
      progressive (CTR style) or classic; level shuffle; difficulty curve; final boss options; slot data for the mod.
- [x] Beatability: logic through rules; generation tests over many seeds (stand-ins), `tools/compare_locks.py`,
      and the real Archipelago check (E2).

### Phase 5: Mod enforcement
- [x] The mod runs from slot data (no test switches), blocks locked levels, shows what they need, gates masks and
      characters, keeps its state in the bridge folder, and makes the save match Archipelago on every connect.

### Phase 6: Effects and DeathLink
- [x] Extra Life, Wumpa Bundle, Wumpa Drain Trap, Nitro Trap; effects received outside a level wait for the next one
      (kept over a restart). DeathLink out (death rule hook) and in (Nitro death); own deaths are not applied back.

### Phase 7: Real Archipelago
- [x] Played with real Archipelago 0.6.7 seeds and server, in a multiworld with Crash Team Racing; reconnects and
      restarts tested. `tools/build_apworld.py` makes `dist/crash4.apworld`.

### Phase 9: In-game client UI and code review fixes (2026-11-28 to 2026-11-30)
- [x] **In-game client UI** (branch `feature/ingame-ui`, plan in DESIGN.md), merged 2026-11-30 (pull request #5):
   - [x] Step 1, message feed (`ui_feed.lua`): bottom left on the map and in levels, only what involves us, colours
         as in Archipelago's client, lines fade after 10 s.
   - [x] Step 2, collected-items panel (`ui_items.lua`): masks, characters and passes as pictures, missing ones
         faded; passes use a skin portrait per dimension.
   - [x] Step 3, connection status (`status.py`, `ui_status.lua`): the client writes `status.txt` in the bridge root
         every 2 s; a line on the map and a feed line on every change. Tested in game 2026-11-29 (no client,
         connected, reconnecting, wrong slot, client closed).
   - [x] Step 3b, the game starts the client by itself (option 1 of "client inside the game", chosen 2026-11-29:
         the Python client keeps the networking; a C++ client inside the game stays a stretch goal). At game start,
         if no client runs: `ArchipelagoLauncher.exe "Crash Bandicoot 4 Client" -- --from-game` (path from the
         client's LAUNCHER line in status.txt, else C:\ProgramData\Archipelago). Such a client closes within ~2 s of
         the game closing (asks Windows for CrashBandicoot4.exe; the game.txt heartbeat is the backup). Tested in game
         2026-11-29.
   - [x] Step 4a, remember the last connection details (`last_connect.py`, `<bridge root>/last_connect.txt`); a client
         the game starts connects with them at once; a refused slot name is forgotten. Tested in game 2026-11-29.
   - [x] Step 4b, the connect box on **F1** (`ui_connectbox.lua`), to switch servers: Server / Slot name / Password
         (dots), filled in from last_connect.txt; Enter / Tab / mouse between fields, Ctrl+V works; a Connect button
         (Connect only, owner's choice); writes `<bridge root>/connect.txt`, the client reconnects with it (or a new
         client starts with it). The game ignores the keys meanwhile and the mod's test keys pause. Tested in game
         2026-11-29 (typing experiment first, then the form; a click hitch found and fixed, see Findings).
   - [x] Step 5, chat from the game (`ui_chat.lua`, `chat.py`): **F2** on the map (owner's choices: F2, map only)
         opens a one-line box above the PLAY LEVEL prompt; Enter sends via `<bridge root>/chat.txt`, and the client
         handles each line like typing in its window (chat, `!` commands, `/` commands). Replies to our own commands
         (PrintJSON "CommandResult") now show in the feed, one feed line per line. Tested in game 2026-11-29.
   - [x] Polish (tested in game 2026-11-29): the client the game starts has no window (`/show` opens it, `/hide`
         hides it again, `/restart` starts it again if it was closed); short status on the map ("[F1] Connect
         [F2] Chat" hints), the wordy part in the feed; the connect box opens by itself for a new player; chat
         history (Up / Down) and a once-per-session help line; F1 and F2 work in levels too (the game keeps running;
         a pause was tried and dropped, it did not stop the relic timer); a status line in levels at all times; a
         client that saw the game close while it was still starting closes too. Level restarts crashed twice and are
         fixed (see Findings).
   - [x] **Test keys out of the player's way (Polish, owner 2026-11-29; code review round 2).** Developer mode:
         F3 to F9 and Ctrl+O (was F11), the debug panel file and the made-up test locks only with `%LOCALAPPDATA%\Crash4AP\
         dev_mode.txt` at game start. Tested in game 2026-11-29 (both modes).
   - [x] The fixes from the two code reviews of 2026-11-29 (eight rounds, see below), then merged (pull request #5,
         2026-11-30; GitHub checks green).

### Phase 8: Polish (so far)
- [x] Log noise: `AP.quiet` mutes the chatty tags, `Diag.timing_on` gates the timing log.
- [x] Relic defaults decided: none / Sapphire / Sapphire+Gold (default) / +Platinum / +Developer; N. Sane and N. Verted
      off by default.
- [x] The "clears" lock kind removed (a clear is a check, not an item).

---

## Code review 2026-11-29 (two reviews of the `feature/ingame-ui` branch)

Both reports were checked against the code; almost everything they found is real. Worked through in rounds (one
risky game change per round):

1. [x] Client and repo (no game test): stray `nul` file removed (it came from `2>nul` in the Lua tests, now gone); Python bridge writes retry while the game has the
   file open and a failed write can no longer drop the server connection; `connect.txt` is taken by renaming it
   first (a newer request is never deleted unread); a failed Windows process check counts as "unknown" (the
   heartbeat decides, the client no longer closes while the game runs); "password needed" instead of "wrong
   password" when a server first asks; the launcher path is one clean line in status.txt; the debug panel uses
   the same AppData folder; a clear error when there are more items than locations; README test list complete.
2. [x] Developer mode (tested in game 2026-11-29): test keys F3-F9 / Ctrl+O (was F11), the debug panel file and the fake
   test locks only with `dev_mode.txt`; "sync gems" refused with a seed loaded; dead experiments that ran file
   contents as code deleted.
3. [x] GOAL and checks wait for the save re-sync, also before the first inbox is read, and a seed switch
   forgets the old seed's server list (H1, H2). The owner's test found one more way in: back at the main menu
   another save can be loaded, and the re-sync had only matched the save loaded before; now the main menu makes
   the re-sync due again. Tested in game 2026-11-30 (a save with the final boss beaten, connected to a new seed: no
   GOAL, the clear taken out). Also in this round (owner's request): feed lines start their 10 s only once they
   can be seen, so a finish-line check shows on the map (tested 2026-11-30).
4. [x] After a reconnect, no new session before the item list arrived (M1). Real: Archipelago empties its item list
   when the connection closes (`reset_server_state`), and the inbox written at Connected had the new session and no
   items. The review's fix ("wait for the first ReceivedItems") alone would wait forever on a slot with no items:
   the server only sends ReceivedItems when there are items (MultiServer.py). So the inbox waits for the items, or
   1 s. Tested in game 2026-11-30 (reconnects: 0 to clear, received gems and relics stay).
5. [x] Mod file writes checked (`safefile.lua`): outbox lines (a line that broke off half-way no longer swallows
   the next), lua_state.txt written whole via .tmp with the previous one kept as .bak and an END line (a cut-short
   file falls back to the backup), chat.txt, connect.txt; a death that could not be written is kept
   (DEATHS_PENDING) and written later; a failed chat / connect write keeps the box and the text. Tested in game
   2026-11-30 (normal play; outbox.txt set read-only: the death waited, retried every 2 s, and DeathLink went out as
   soon as the file was writable again).
6. [x] DeathLink "ignore my next death" is a 4 s window (a kill that never happened no longer hides the next real
   death); a client start command that ran but failed says so (no "Starting the client..."); the launcher path
   from status.txt is only used when it is a plain ...ArchipelagoLauncher.exe path; an item effect whose game
   objects are not loaded yet stays on the list and is tried again (5 tries, 2 s apart; once run, never run
   again). Tested in game 2026-11-30.
7. [x] Generator (2026-11-30):
   - collectibles nothing counts in a seed are filler, not progression (a kind is progression exactly when a lock
     or the final boss counts it);
   - count rules read running totals kept by `collect` / `remove`: real `Generate.py`, 25 seeds (5 option sets x 5,
     two Crash 4 players each) took 19 s instead of 35 s;
   - **N. Sane relics as a lock kind** (owner): option `lock_weight_nsane` (0-10, default 1, like tapes; only with
     N. Sane Relic Checks on); the map shows `1/2 [N. Sane icon]` and opens at the count;
   - "Shuffle dimensions" option text: off = every dimension open (not story order);
   - dimension, mask and character names come from data.py only (generated_data.lua: `D.dimensions`, `D.masks`,
     `D.characters`; locks.lua and the debug panel read them);
   - hint colours as in Archipelago's own client (unspecified white, no priority slate blue, avoid salmon,
     priority plum, found green).
   Checked: all local tests, Archipelago 0.6.7's own `test/general` (208 passed), real `Generate.py` 30/30 seeds
   (new option set "N. Sane relic locks"). Tested in game 2026-11-30 (N. Sane relic locks on the map; early ones are
   0/2 by design: medium strictness allows at most 12% of the 38, a quarter of that in the first stage; owner: fine
   for now, a bigger share for N. Sane relics is an idea for later). Found during this test and fixed: a crash
   after finishing a level (see Findings).
8. [x] Docs and nits (2026-11-30): README, roadmap and setup guide agree on the UI's status; the setup guide says
   the remembered password is kept in plain text; a misplaced and an outdated comment in main.lua. Left as a note:
   a time-trial time exactly equal to a goal time earns the relic (`<=`, level_results.lua), not confirmed in game.

Not changing: the six levels' mask data stays a game check (owner: no guessed data); N. Verted unlocking at
Trouble Brewing (a deliberate simplification); DeathLink "at most once" (a missed death beats a double one);
the saved password in plain text (local only; mentioned in the setup guide).

## Code review 2026-11-28

Three code reviews (by other AI agents, on older commits) were checked against the code and acted on:

- **Client (A):** `client_state.txt` keeps the outbox position and the DeathLink count, so a reconnect never re-sends
  old deaths and a client restart keeps counting; only complete outbox lines are read; seed names are cleaned before
  becoming folder names; missing scouts are asked again. Plain functions in `bridge_io.py`, with tests.
- **Mod (B):** checks made during the pending re-sync, or whose outbox write failed, are held and written later (also
  over a restart) and the re-sync does not clear them; GOAL is written once; waiting effects are kept in
  `lua_state.txt`; the bridge folder fallback agrees with the client; `active.txt` must be a plain folder name.
- **Logic (C1):** N. Verted checks need the event item "N. Verted Unlocked" from Trouble Brewing.
- **Docs (E1):** README, DESIGN counts, FINDING_HOOKS.md, CLAUDE.md.
- **Mod restructure (D):** `diagnostics.lua` split into one file per feature (moved byte for byte, same 196 Diag
  names); `hooks.lua` lost the save-setter hooks, learn mode and probes that never fired; `kinds.lua` builds the check
  kind numbers and save gem fields from `generated_data.lua`; `Diag.level_gen` / `Diag.level_later` skip delayed
  result reads once a new level has started; one batch of save scans per level end. Tested in game: TEST P.
- **Real Archipelago check (E2):** with Archipelago 0.6.7's own source (only Crash 4, the generic world and its
  APQuest example loaded), Archipelago's test suite `test/general` passed (208 tests, 3677 sub-checks: ids, names,
  options, fill, reachability, ...), and its real `Generate.py` made 50/50 seeds (5 option sets x 10 seeds, two
  Crash 4 players each: example YAML; everything on + hard locks; clears only, nothing shuffled; classic locks +
  tapes only + 100% traps; gems+relics goal at the maximum 456 / 140). Re-run with `tools/real_generate.py`.
  The workspace had no package downloads: schema 0.7.8 and jellyfish 0.10 (pure Python) came from GitHub, bsdiff4
  was a stand-in (only ROM games use it), `SKIP_REQUIREMENTS_UPDATE=1` stops `Generate.py` asking to install packages.
- **Merge and GitHub checks (E3):** into `main` on 2026-11-28 (pull request #3); GitHub checks added the same day.
- Left: C2 (mask data), see the release plan (Branch 3: Polish).

---

## Findings worth keeping

How the game's parts behave, learnt by testing. The short version of what works is in `FINDING_HOOKS.md`.

- **Never draw on a finished level's screen (crash 2026-11-30).** From the finish line on, the level's screen is on its
  way out (results, then loading). Feed lines that arrived after the finish line (checks, received items) were drawn
  on it 12 s later, just as the game freed it, and the game crashed. Since then the finish line marks the level as
  over (`Diag.feed_level_over`, cleared by the next game flow): the feed, the status marker and the F1 / F2 boxes let
  go of that screen without touching it, and the lines wait for the map.
- **N. Verted unlock:** the game's `IsAnyBZModeUnlocked` tells whether N. Verted is open (default: after N. Brio).
- **Time-trial relics:** the save's `TimeTrialRelic` is ELavaMedalType (-1 none, 0 Sapphire, 1 Gold, 2 Platinum,
  3 Developer), `TimeTrialTime` the best time. Checks come from the run: `ObjectRules_TimeAttack:CompletedTimeAttack`
  fires at the finish, `GetTimeTrialSaveTime()` gives the final time (crate freezes taken off), compared with
  `D.relic_times` (wiki goal times; matched every test run). A Gold run sends Sapphire + Gold.
  `SetTimeTrialStartTime` fires at every start / restart. Picking up the clock and dying cancels the Time Trial,
  so there is no level-end fallback. The save shows the highest RECEIVED tier.
- **Results freshness:** the results screen values (`TfbUIBlackboard:UpdateData`) cannot be written from Lua, so
  there is no level-start reset. `ObjectRules_SPEndOfLevel:OnEndTriggered` fires at every normal level finish; the
  results are only read once it ran in this level. The end-of-level object's own getters agree with the results
  screen (a possible direct source later). Boss levels have no finish line: the level watch reads the save's
  completed flag switching on during the visit.
- **Tapes and N. Sane relics already received:** for a level whose check is still to do, the received tape or
  N. Sane relic is hidden in the save for the run, then put back on the map. N. Sane = `bHasNSaneSkull` off at Enter,
  on after the finish.
- **Deaths:** `LavaGameMode:GameEvent_PlayerDied` never fires; `ObjectRules_PlayerDeaths:OnPlayerDied` fires once per
  death. The server sends a DeathLink to its sender too: the client ignores deaths from its own slot.
- **Killing Crash:** `TfbCombatFunctionLibrary.KillPlayer(pc, pawn, pawn, DT_NitroDamage_C)` = Nitro death.
  Did not work: console `KillMe` (not in the release build), the cheat object's KillMe, `ApplyMaxDamage` /
  `SetActorHealth(0)` (Crash has no health), `DT_FallToDeath`.
- **Lives and Wumpa:** `ObjectRules_PlayerLives:UpdatePlayerLives(pc, n, false)` and `LavaPlayerState:AddWumpa(n)` are
  real; the counters on screen catch up at the next change (issue #1). Modern mode has no lives.
  `SetPlayerLivesToDefault` changes the value but never the counter.
- **Level panel:** other characters' levels use another info panel than Crash's; draw on the panel the game's
  `DataUpdate` hands over. Levels you have finished keep the top line empty (otherwise the game's placeholder
  "Island Name" shows).
- **Map camera:** after a map load the mod tells the camera which node you stand on; it must search ALL nodes
  (bosses are not shuffled). The paths' "unlocked" event moves the camera, so the map passes that redraw paths wait
  until you stand still.
- **Speed:** log lines, `FindAllOf`, `GetFullName` in loops and `SetLevelUnocked` (~28 ms) are the costs to avoid;
  the inbox is only re-read when it changed. Our code takes about 1-2 ms per map move.
- **Never:** call `DataTableFunctionLibrary:GetDataTableRowNames` (crash); hook `LavaSaveManager:SetRewardUnLocked`
  (crashes the skins menu); declare more hook parameters than the function has (memory corruption); hook functions
  with FText parameters (slow and noisy); bind F10 (Windows system key).
- **Drawing our own UI:** text blocks and pictures only show when added to an Overlay panel (map:
  `Overlay_Button_Bottom_Left` / `_Right` of `UI_SP_Map_Screen_C`; levels: the HUD's root Overlay), never in a
  CanvasPanel or a screen of our own. Write colours into the widget's own struct (a new table arrives as zeros).
  Pictures: `UMG.Image` + `SetBrushFromTexture`, size via `Brush.ImageSize`; textures the map has not loaded are
  loaded with UE4SS `LoadAsset(path)` on the game thread. UI colours only multiply and are capped at full
  brightness, so a picture can be darkened but never turned white. Too many widgets (an outline of 8 copies per
  picture, ~150 pictures) made the map's paths disappear: keep the widget count low. Never keep game objects
  (pictures, widgets) over a level visit: the game frees them, and using the old pointer crashes the game later
  inside its own drawing code, so the crash report shows no UE4SS frames (two crashes 2026-11-29, fixed by finding
  the pictures again on every map screen).
- **Level restarts:** restarting a level builds a new level screen (`UI_SP_HUD_Screen_PC_C`) with no "game flow
  created" event, and frees what we drew on the old one (crash 2026-11-29: the level status line was checked after a
  restart). The mod watches new widgets (`NotifyOnNewObject("/Script/UMG.UserWidget")`, one class-name check each)
  and, on a new level screen, forgets the old one's widgets untouched and draws on the new one a second later. A
  restart makes a NEW GAME FLOW first and the new level screen seconds later: the old screen is forgotten the moment
  any game flow is made (second crash the same day), and in levels the UI never searches for the screen while the
  watcher runs (a search could still find the old one). Level-style screens exist on the title screen too: only a
  level's game flow (LavaSPGameFlow) counts.
- **Buttons from Lua:** Lua cannot receive a UMG Button's OnClicked event; watch it instead (every 50 ms):
  `IsPressed()` going from true to false, or the button taking the keyboard focus (a click gives it). Count a click
  once (500 ms), as Enter on a focused button also triggers it.
- **Hitches from searching:** `FindAllOf("Overlay")` (and similar) on every UI change is felt as a hitch. Find a
  screen place once per map / level and keep it (`feed_local` used to drop the feed's place on every message: two
  searches per connect box click, fixed 2026-11-29). UI work over 15 ms is logged as `[time] ...`.
- **Finding game pictures:** the FModel export has every texture as a `.json` file; the asset path is
  `/<Plugin>/<folder under Content>/<name>.<name>` (e.g. `Plugins/UserInterfaceArtProduction/Content/Textures/ICONS/
  UI_OptionsMasks_001` -> `/UserInterfaceArtProduction/Textures/ICONS/UI_OptionsMasks_001.UI_OptionsMasks_001`).
  Its size is in the `.json` (`SizeX`, `SizeY`). Windows search does not index the export; list the folders instead.
- **Windows server console:** clicking inside it pauses the program until Esc (the 7-minute "freeze" of 2026-11-28).
- **Tools:** Ctrl+J in UE4SS dumps every object (~130 MB). FModel exports: `D:\Downloads\0b91b3ee...\Output\Exports\Lava\`.
  `tools/lua_check.py` checks the mod without the game. `UE4SS.log` is wiped on relaunch: read it before restarting
  after a crash.

---

## Test history

The experiments the design is built on, oldest first. Kept for the dead ends.

### TEST A-E2: the world map (Phase 3)
- **A, level table:** skipped (the 43 keys are known). `GetDataTableRowNames` crashed the game.
- **C, walk while locked:** set `bUnlocked = true` on every `LavaOverlandMapPath`. The game has no lock check on Enter.
- **D, block entering (blank-target trick):** the map reads the node's `TargetLevel` once on arrival. Pointing it at
  a missing row (`"Locked"`) makes Enter do nothing; walking is unaffected; the real row is put back 600 ms later so
  the camera is fine. Dead ends: `node.bUnlocked=false`, `node.bActive=false`, save `bUnlocked`,
  `SetPlayerControlsEnabled(false)`, cancelling `LevelSelect` from a hook (pre-hooks cannot cancel).
- **E, shuffle:** writing `node.TargetLevel.RowName` changes the level shown and loaded, but only if written before
  you arrive. Dead ends: hooking `LavaGameFlow:LoadLevel` (never called; calling it crashes), engine
  `OpenLevel` / `LoadStreamLevel` (crash), changing Blueprint hook return values (post-hooks never fire).
- **E2, full shuffle with camera and exit:** nodes rest on their real levels; on
  `BP_L111_CameraInfluencer_C:ArrivedAtLocation` the arrived node gets its shuffled level and ~600 ms later the real
  one back, so panel and loader see the shuffled level and the camera the real one. After a level the shuffle is
  held ~1.5 s at start-up, then the camera is nudged with `ArrivedAtLocation(node you stand on)`. `PreArrive(false)`
  reveals the island of a node being arrived at; `SetLevelUnocked(level, true)` (sic) marks a level unlocked.
- **Exit crashes:** polling `GetPlayerDeaths()` on a half-destroyed game state during level teardown. Rule: never
  touch cached objects during transitions; check `IsValid`.

### TEST F, H, J: lock text and the level panel
- Live panel = `UI_SP_Map_Level_Info_C` with `Crash_C_` in its path. Big title: the `levelName` wrapper; top line:
  the `WorldName` wrapper (rich text, can draw icons), both via `SetTextAndRebuild(FText(..))`; the plain scramble
  widget is collapsed. Always pass FText (a plain Lua string crashed the game).
- Icons: `<img id="Gem"/>`. Known ids: Gem, GemNverted, RelicT1/T2/T3, TFB, VHS, Nsane, WUMPA, Crash, Coco, Cortex,
  Dingo, Tawna, BERRY, Crate, TimeTrials, Death. Masks have none.
- Panel hooks: `DataUpdate`, `SetRichTextNames`, `PlayIntro`, `PlayIntroSubtitle`, and `PlayOutro` (hide our line).
  Do not hook `ScrambleToNewTextIfDifferent` (FText parameters).
- Compare with the widget's real text before writing (the game overwrites it). Delayed callbacks check
  `Diag.node_gen` so old text does not come back after you moved on.
- Bosses and B levels use the same blank-target trick (H), user-verified.

### TEST G, I: menu crashes
- The skins and flashback-tape menus crashed with hooks on. Bisected with a block list around `RegisterHook`:
  **`LavaSaveManager:SetRewardUnLocked` crashes the skins menu** (a Blueprint menu calls it; only hooking it crashes).
  It stays on the `NEVER` list in `hooks.lua`. Rule: do not hook game functions that Blueprint menus call.
- All 53 map nodes are `BP_MapLocation_C`: 28 normal levels, 5 bosses, the B levels and 10 flashback nodes
  (`FBNode_01..10`, which open the tape menu and are left alone).

### TEST P: phase D restructure (PASSED 2026-11-28)
Map, shuffle, clears, gems, Hidden Gem, N. Sane relic, relics (Sapphire + Gold), tape, Wumpa effects, DeathLink,
Nitro Trap, reconnect and boss clear all worked. Found and fixed during the test: own DeathLink bounced back and
killed Crash again; camera jump on the first walk after a map load; stale or placeholder panel top line after
coming back (now redrawn from the level you played). If the mod ever needs to go back to before phase D:
`git checkout ea8aa4c -- mod/`.

### TEST Q: in-game UI steps 1 and 2 (PASSED 2026-11-28, branch `feature/ingame-ui`)
Message feed on the map and in levels, and the collected-items panel with mask, character and pass pictures, all
showing and updating. Found on the way: only Overlay panels draw added widgets; colours must be written in place;
the mask pictures are not loaded on the map (`LoadAsset` fixes it); an 8-copy outline per picture hid the map's
paths (dropped); a white badge behind pictures looked wrong (dropped).

### TEST R: in-game UI steps 3 to 5 and polish (PASSED 2026-11-29, branch `feature/ingame-ui`)
Connection status, the game starting and closing the client, remembered details, the F1 connect box, F2 chat, the
hidden client with `/show`, `/hide`, `/restart`, F1 / F2 and the status line in levels. Found on the way: the client
ignored connect.txt (a stale apworld; the client now logs a build stamp); clicking Connect lagged (a full object
search on every feed line, fixed); a pause in levels did not stop the relic timer (dropped); level restarts crashed
twice (old level screen used after the game freed it; fixed by forgetting it the moment a new game flow appears).
