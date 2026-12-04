# Branch 1: Traps and Extras (`feature/traps-and-extras`)

The working file for this branch: its checklist, what was decided, what we tried and what we found. The roadmap
(`docs/ROADMAP.md`, "Release plan") only lists the branch and links here. Lasting facts about the game also go into
`docs/FINDING_HOOKS.md` when the branch is merged.

## Checklist

1. [x] **Brainstorm** the scope with the owner (2026-11-30, below).
2. [x] **Research round**: one developer-mode test key per effect (`extras_probe.lua`), tested in game (5 rounds).
3. [x] **Build** (one game test per step; all five steps tested in game 2026-11-30):
   - [x] Step 1, counters (GitHub issue #1, closed 2026-11-30): the existing Extra Life, Wumpa Bundle, Wumpa Drain and the lives reset
         at the start of a seed use the level's own lives rules and the Wumpa redraw (`effects.lua`:
         `Diag.level_rules`, `Diag.lives_rules`, `Diag.change_lives`, `Diag.wumpa_redraw`). Tested in game 2026-11-30 with real items: both counters
         change at once.
   - [x] Step 2, the generator (built and tested 2026-11-30: a seed with the new YAML generates and connects):
     - extras Extra Life, Wumpa Bundle, **Aku Aku**, **Invincibility**, **Small Crash**; traps Wumpa Drain Trap,
       **Lose Aku Aku Trap**, **Nitro Countdown Trap**, **Lose a Life Trap**, **Low Gravity Trap**, **Big Crash
       Trap** (item ids: extras 4940200 + 0..4, traps 4940300 + 0, 2..6);
     - the Nitro Trap (4940301) is never drawn again but keeps its id (`RETIRED_TRAPS`);
     - options `extra_weights` / `trap_weights` (Archipelago's "name: weight" option, 0-100; a name left out
       counts as 0; all 0 = plain Wumpa Bundle / Wumpa Drain Trap) on top of `trap_percentage`; defaults extras
       25 / 35 / 25 / 5 / 10, traps 25 / 20 / 15 / 15 / 15 / 10;
     - **Triple Spin** (4940060, useful for now) in every seed; **N. Verted Unlock** (4940061, progression) only
       with N. Verted checks on, and every N. Verted check needs it (the old "N. Verted Unlocked" event in Trouble
       Brewing is gone); slot data `nverted_item = true` tells the mod (step 5);
     - item groups "Extras" and "Traps" (for `!hint`).
     Checked: local tests, Archipelago 0.6.7 `test/general` (208 passed), real `Generate.py` 18/18 seeds. Until
     steps 3-5 the new items arrive but do nothing in game, and N. Verted still opens the old way.
   - [x] Step 3, the new effects in game (tested 2026-11-30; `effects.lua`): Aku Aku (one mask
         level more, max 3), Invincibility (level 3), Small Crash (x0.6, speed x1.15), Lose Aku Aku Trap, Lose a Life
         Trap (never below 1), Big Crash Trap (x1.5, speed x0.85), Low Gravity Trap (x0.5; 0.65 was not strong enough); timed ones last 10 s
         (`Diag.timed_change`: one change per kind at a time, measured from Crash's normal values, the last one to
         end puts them back; a new level means nothing to undo). Effects wait on the map as before.
         Owner's test 2026-11-30: **all work**, but each effect made the game **stutter**. Cause (most likely):
         every effect searched all game objects several times (`FindFirstOf` / `FindAllOf` for the controller, the
         lives rules, the Wumpa rules, the player state). Fix: `Diag.cached` finds each one once per level and keeps
         it until the next game flow (`Diag.ui_level_gen`), checked as valid before each use; a `[time] effect ...
         took N ms` line when an effect is still slow (15 ms or more). Owner: "that worked well" (2026-11-30).
   - [x] Step 4, the Nitro countdown (built 2026-11-30, owner: "the trap works great"; `effects.lua`, `Diag.nitro_start` /
         `Diag.nitro_tick`): 0:30 on the game's timer (set to 30 before it shows, updated every second, stands
         still while the game is paused); a feed line "Nitro! Break 10 crates in 30 seconds"; 10 crates broken
         (`GetScoredCrateCount` minus the count at the start; fewer if the level has fewer left, none left =
         skipped) = "Nitro defused!"; time up = Crash killed with Nitro (a real death, sent as a DeathLink like
         the old Nitro Trap). Stops without a boom when Crash dies anyway, the level changes or it is finished
         (never hides the timer on a screen being taken down). A second one while one runs: back to 30 s and 10
         more crates.
         Changes after the test (owner, 2026-11-30): the timer style is now format 4 (the 3rd Ctrl+H option,
         "works well"; `Diag.NITRO.timer_format`). In a time trial the game's timer is the time trial clock (both
         fought over it), so there the countdown is a feed line every 5 s ("Nitro! 25 s, 7 crates left") and the
         clock is never touched (`Diag.in_time_trial`: `Diag.tt_active`, set by the game's time trial start hook).
         The clock picked up while a countdown runs: it moves to the feed at once (`Diag.nitro_to_text`, from
         that hook and checked every second) and leaves the timer to the clock.
         Owner's test (2026-11-30): (1) after dying in a time trial the next countdown still used the feed: dying
         cancels a time trial but the flag stayed on until the next level. Now the death hook clears it, and a
         death stops a running countdown at once with "Nitro stopped: Crash died" in the feed. (2) Crates did not
         seem to count in a time trial: cause unknown; a log line `(time trial): crate count X of Y (game state)`
         every time the count changes, to find out. Death test: passed (owner, 2026-11-30).
         Crate research round 1 (log 17:31): in a time trial `GetScoredCrateCount` stays 0 (0 of 86 for 8 s of
         breaking crates, the level's own fresh game state); normal run just before: defused with 11. Round 2
         logs every LavaGameState's count, the time trial rules' `GetTotalTimeTrialPauseTime`, and the calls of
         the finish-line Blueprint's `UpdateCrateCounts` (developer mode only, counting only).
         Round 2 result (log 17:38): one game state, count stays 0; `UpdateCrateCounts` runs ~5 times a second
         whatever happens (a tick, useless); **`GetTotalTimeTrialPauseTime` grows with each crate** (0, 2, 5, 7, 8,
         10, 14: time trial crates freeze the clock 1-3 s each). The research searched all objects every second
         and lagged badly. Owner's choice: in a time trial the goal is **10 s of frozen clock** (about 5 crates;
         `Diag.NITRO.freeze`), the time trial rules found once per countdown. Research code removed. A crash on
         entering a level from the map 4 s after arriving (17:35, before any trap or research code ran) did not
         happen again: noted for the code review (the map screen being freed while we draw on it?).
         Owner (2026-11-30): the time trial version "all works" (freeze goal, no lag).
   - [x] Step 5, Triple Spin and N. Verted Unlock in game (built 2026-11-30; owner: "all works": N. Verted closed
         until the item, opened by it; triple spin off until the item, on with it). Both only for
         seeds made from now on (slot data `nverted_item` / `triple_spin_item`; older seeds keep the game's own).
         `main.lua` remembers the items as `received.triplespin` / `received.nvunlock`.
         N. Verted (`locks.lua`, `Diag.nverted_wanted_row`): checks off = blocked ("AP_NVerted_Off"); on = blocked
         until the N. Verted Unlock item, then the unlock level becomes Rude Awakening ("1-1", always done in a
         seed), which opens N. Verted at once (research round 3).
         Triple spin (`Diag.apply_triple_spin`, every 2 s in the watcher but acts only once per level and value):
         `LavaSaveManager:SetTripleSpinUnlockStatus(want, false)` so the save's triple spin equals "Triple Spin
         received" (on with the item, taken out without it, also from a save that had it from normal play).
         Log lines `[nverted] unlock level ...` and `[triplespin] false -> true (Triple Spin received)`.
   - [x] **Polish** (owner picked all ten ideas, 2026-11-30; all done and tested):
     - [x] Round A, feed lines (owner: "all works"; low gravity then set to 35%, owner's request): (1) timed effects say "X wore off" (Invincibility: the
           mask level is checked each second until the game drops it below 3); (2) an effect that does nothing says
           so ("Lose a Life: spared (last life)", "Wumpa Drain: no Wumpa to take", "Aku Aku: already at full power",
           "Lose Aku Aku: no Aku Aku to lose", no lives in Modern mode, Nitro with no crates); (3) an effect received
           off a level says "X waits for the next level"; (7) "Nitro! 3... 2... 1..." in the last seconds; (9)
           "Triple Spin unlocked!" / "N. Verted is now open!" when the item arrives while playing (not at every
           game start).
     - [x] Round B (owner: "all works"): (4) no crates (a boss level, or all broken): the Nitro Countdown
           goes back on the effects list, says "no crates here, waits for the next level", is skipped for the rest
           of this level visit (the effects behind it still run) and starts at the next level (`Diag.nitro_defer`,
           `Diag.effect_deferred`). (5) Big and Small Crash at once: the newest takes over with a fresh 10 s (one
           "size" slot); tested in round A ("all works").
     - [x] Round C: (8) the map items panel has an "Unlocks:" row with Triple Spin and
           N. Verted Unlock (white = have, grey = not yet; words, no pictures; only for seeds with these items,
           N. Verted Unlock only with N. Verted checks on). (10) the level panel's top line adds "Requires: N.
           Verted Unlock" when the level has an N. Verted check (clear or gem) still to do and the item has not
           arrived (`Diag.nverted_needs_unlock`, `Diag.level_has_nverted_todo`).
           Fix after the owner's test: a closed N. Verted shows its checks "off", so the requirement never showed;
           `check_state(key, ck, past_nv_lock)` now looks behind the lock. Owner's changes (2026-11-30): the item
           is renamed **N. Verted Pass** (same id 4940061) and sits last in the Passes row of the items panel with
           the Wumpa Berry picture (`RichIcons_WumpaBerry`, as the N. Verted Clear check); the Triple Spin keeps its
           own "Unlocks:" row with Aku Aku's picture (`ICONS/UI_AkuAku_001`; the game files have no Triple Spin
           picture: searched the FModel export's UI folders and the object dump). The owner then moved the N. Verted
           Pass back to the "Unlocks:" row (with its Wumpa Berry picture); the passes are 10 again (5 + 5).
     - [x] Round C: owner "all works" (after the fixes and the N. Verted Pass changes above).
     - [x] Round D: (6) Shrink / Grow / Low Gravity tested on Coco, Tawna, Dingodile and Cortex (owner: "all works").
           Renamed (owner, 2026-11-30): **Small Crash -> Shrink**, **Big Crash Trap -> Grow Trap** (same item ids;
           the extra_weights / trap_weights keys changed with them).
4. [x] **Code review** of the whole branch (2026-11-30: two agent reports, `CODE_REVIEW_traps-and-extras.md` (14
       findings) and the secondary review (CR4-001..009)). Owner's decisions: cap a second Nitro at the crates left
       (none left: wait for the next level); final boss with no gems / relics to count falls back to the passes; N.
       Verted Pass kept off the starting levels; Triple Spin and N. Verted Pass are progression (the Triple Spin
       opening Platinum / Developer relics: tried in fix round 1, real seeds with hard locks + those relics never
       finished generating, so the owner moved it back to Branch 2);
       the game's own triple spin unlock left as is (note in Branch 5); Shrink / Grow / Low Gravity stay on in
       time trials; Universal Tracker on older seeds not supported; early plan and N. Verted -> Branch 2.
   - [x] Fix round 1, Python side: final boss fallback (with a warning), N. Verted Pass kept off the start
         (the Triple Spin rule was built and taken out again, see above), item group "Unlocks", relic limit 152, unused NVERTED_UNLOCK_LEVEL removed,
         `tests/conftest.py` (pytest runs each script as one test; CR4-006), player text (N. Verted / relic
         options, README, game page, Ctrl+R in the setup guide), ROADMAP notes.
   - [x] Fix round 2, the mod (owner: all tests pass, optional ones too, 2026-12-01, after the fix below): only filler and traps are effects (the Triple Spin and
         N. Verted Pass went on the effects list; both reviews); a second Nitro asks at most for the crates the
         level still has (none to spare: it waits for the next level; #2); the time trial freeze counts from the
         first successful read (CR4-002); a triple spin change that did not happen (read back) is tried again
         (CR4-003); Low Gravity waits for Crash's movement part (CR4-005), the Nitro for the crate count (#7);
         the Wumpa redraw keeps only the level's own rules (#8); the level panel's "Items:" line shows the N.
         Verted Pass (Wumpa Berry) and "Triple Spin" (#9); a Nitro stopped by a new screen in the same level says
         "Nitro stopped" (#10).
         Owner's test (2026-12-01): everything failed. Cause: a second Triple Spin (sent again for the test) made
         `own_item` index the plain flag `owned.triplespin` as a list; the error repeated on every poll and stopped
         every item after it (a step 5 bug, only seen with a duplicate unlock item). Fixed (only lists are indexed)
         with a test. Also: reading the triple spin back right after the change still gives the old value although
         the change works, so the read-back is out again; only an error is tried again.
   - [x] Fix round 3 (#5, the crash entering a level ~4 s after reaching the map): from
         Enter on an open level (`Diag.leaving_map_start`, LevelSelect hook) until the next game flow, `Diag.on_map()`
         is false: the 4 s / 8 s map passes and the map set-up are skipped (`[mapready] ... skipped: entering a
         level`), the feed lets go of the map screen without touching it, the items panel forgets it. No level
         within 10 s: back on the map.
         Owner's test (2026-12-01 16:28): crash when going back to the map (pause menu, Quit to Map). The game's
         crash reports (`%LOCALAPPDATA%\CrashBandicoot4\Saved\Crashes\*\CrashContext.runtime-xml`) show the same
         access violation inside UE4SS (UE4SS+87a0d4, Lua frames under it) for this crash, for 2026-11-30 17:35 and
         for 2026-11-30 11:57: the mod calling a game object the game has deleted. So the map-pass theory was not
         the cause. Likely culprit: the finish-line object (`Diag.level_end_actor`) kept and read every 2 s, also
         after Quit to Map, on the loading screen and on the map, until the read failed. Fix: hooks on the game's
         pause / game-over menu choices (`LavaGameFlowState_Menu:OnQuitToMapSelected / OnRestartSelected /
         OnSkipLevelSelected`, names from the CXXHeaderDump) let go of the level at once (finish-line object, cached
         objects, feed / status on the level screen); the finish-line object is also dropped whenever a map or menu
         loads. Owner's test (16:39-16:48): no crash in 6 level trips and a finish, but the pause-menu hooks
         loaded and NEVER fired (5 Quit to Map, no "leaving the level" line): the game does not call those
         functions in a way UE4SS sees. Removed. Instead (more solid, needs no "leaving" signal): the mod keeps
         only the NAMES of game objects (the finish line, the per-level cache `Diag.cached`, the time trial rules)
         and looks each one up for every use (`Diag.by_path` = StaticFindObject, a direct lookup, not a search),
         which finds nothing once the game has deleted it. Owner (2026-12-04): "All worked!" (no crash).
   - [~] Fix round 4: `extras_probe.lua` and the Ctrl+N hook removed; stale comment (4-BOSS); FINDING_HOOKS.md
         (lasting findings: names not objects, crash reports, lives / Wumpa / Aku / size / gravity / timer /
         triple spin / N. Verted / crates / frozen time) and DESIGN.md (N. Verted Pass, Triple Spin, extras and
         traps) updated. Left: the owner deletes `dev_mode.txt`, then the pull request and merge.
5. [ ] **Fix** what the review finds; remove the research keys (`extras_probe.lua`); the owner deletes
       `dev_mode.txt`.
6. [ ] **Merge** into `main` (pull request, checks green).

## Scope (from the brainstorm)

- **Triple Spin** = the power-up the game gives for beating the final boss (spin faster). An item you keep once
  received. In this branch: the item and its effect only. Later: in Branch 2 (Archipelago updates) Platinum and
  Developer relics are only in logic with it (too hard otherwise); in 1.1 it is the base of Progressive Speed
  Running. Found in the game (object dump): `LavaSaveManager:GetTripleSpinUnlockStatus()` /
  `SetTripleSpinUnlockStatus(bIsUnlocked, bSaveToDisk)`, and `LavaOverlandMapGameFlow:TripleSpinUnlockLevel` (the
  level that unlocks it, like `BZUnlockLevel` for N. Verted: point it at a missing row so the game never unlocks
  it by itself). The save re-sync must take it out of a save that has it without the item.
- **N. Verted Unlock** = an item that opens all N. Verted checks (and N. Verted in the game). Only in the item
  pool when N. Verted checks are on. Replaces "beat Trouble Brewing" (now an event in the generator): the N. Verted
  locations need this item in logic. In game: N. Verted stays blocked (the existing `BZUnlockLevel` trick) until
  the item arrives.
- **Extras** (owner 2026-11-30): Wumpa (exists), Extra Life (exists), one Aku Aku mask, Invincibility, Small Crash
  (Crash smaller to see and to hit, and a little faster).
- **Traps** (owner 2026-11-30): lose your Aku Aku, Nitro in 30 s unless you break 10 crates, Wumpa Drain (exists,
  untested), lose a life without dying, gravity shift, Big Crash (bigger to hit, a little slower). **The Nitro Trap is dropped** (its item id stays
  reserved so old seeds still read).
- All power-ups are **one-off** (nothing adds up over the run).
- **Options:** the existing trap percentage, then a share per type.
- Settled (owner 2026-11-30): **Big Crash is a trap**, not an extra; timed effects last **10 s**; extras get a share
  per type too; lose a life only when you have more than 1 (never a game over); the Nitro countdown's X is
  **break 10 crates** within the 30 s.
- Nothing else for this branch.
- Next: the research round (one developer-mode test key per effect, tested in game), then build what works.


## Research round (2026-11-30, `extras_probe.lua`, developer mode, Ctrl + key)
- Found in the game: `LavaMaskManagerFunctionLibrary:GrantAkuAkuMask(character, level, show)` with levels Regular /
  Gold / **Invulnerable** (invincibility is the game's own third mask) and `RemoveAllAkuMasks(character)`;
  `ObjectRules_PlayerLives:UpdatePlayerLives(controller, n, bMaxWumpaReached)`; Crash's `CharacterMovement`
  (`GravityScale`, `MaxWalkSpeed`) and his actor scale; `LavaGameState:GetScoredCrateCount()` (crates broken);
  `LavaUIFunctionLibrary:HudTimerShow / UpdateTime / Hide` (the game's own timer on the HUD); the triple spin and
  N. Verted switches above.
- [x] Round 1 (owner, 2026-11-30): **works**: Aku Aku (but only one level), invincibility, lose Aku Aku, Small /
      Big Crash, low gravity ("great, maybe a bit heavier"), Wumpa Drain, triple spin ("works great"), the HUD timer
      (buggy). **Did not work**: lose a life, Extra Life the "100 Wumpa" way (4 -> 4), the counters (issue #1).
      Heavy gravity: boring, cut. Found: timed effects never ended (our "same Crash?" check compared two copies of
      one object); Ctrl+R is UE4SS's own "reload all mods" key (EnableHotReloadSystem = 1 in the owner's settings:
      mention in the setup guide); Ctrl+N did open N. Verted, but "N. Verted off for this seed" closed it again a
      second later; the HUD timer in "Seconds" format shows tenths without a point (30 s as "300") and only moves
      when we update it.
- [x] Round 2 (owner, 2026-11-30): **works**: one mask level per press (0 -> 1 -> 2 -> 3), lose a life (4 -> 3,
      but the counter does not show it), Small / Big Crash now end after 10 s, **Wumpa Drain with the Wumpa rules'
      `UpdateUI`: the counter updates at once** (half of issue #1 solved), crates broken (`GetScoredCrateCount`, 0 ->
      4 of 153), N. Verted opens when its unlock level points at Rude Awakening (`IsAnyBZModeUnlocked` true; the test
      code then put 4-BOSS back, the real item keeps it). **Not yet**: Extra Life shows no change (1 -> 1; probably
      "banked" and counted at the next change, like issue #1 says); the lives rules' `UpdateUI` redraws nothing; the
      HUD timer reads tenths (30.0 showed 0:300).
- [x] Round 3 (owner, 2026-11-30): **Wumpa Bundle + the Wumpa `UpdateUI` works** (Wumpa half of issue #1 done for
      both items). Extra Life adds nothing, even at 4 lives (4 -> 4, still 4 after 3 s; max 99), although the same
      call worked on 2026-11-28; the lives widget's `ExtraLifeEvent` / `DeathUpdate` change nothing on screen. The
      HUD timer shows M:SS plus a stray last digit (3.0 -> "0:030", so 30.0 was right: "0:300" = 0:30 + "0") and
      appears slowly.
- [x] Round 4 (owner, 2026-11-30): Retro mode (so not the difficulty). Lives still unchanged; the log shows the search
      for the lives rules returns different objects at different times (one "can lose lives: false" that ignored
      -1, probably the game's "Default__" template). HUD timer: **format 0 (M:SS) looks best**; it starts with the
      old value (0:20 from the press before) until our first update.
- [x] Round 5 (from scratch, owner's request; owner: "now it works perfectly"): every lives-rules object listed,
      only the one in Crash's level changed. **Extra Life and lose a life now show on the counter at once.**

## Findings

- **The lives counter belongs to the level's own `ObjectRules_SPPlayerLives_C`** (a Blueprint subclass), and its twin
  `ObjectRules_BonusPathLives`, both inside the level's game state (`BP_GameState_Crash_C`); they share one lives
  value. Several leftover copies sit in `/Engine/Transient` and report lives too, but the screen does not follow
  them. `FindFirstOf("ObjectRules_PlayerLives")` (exact class name) never finds the level's object, only leftovers:
  that is why the counter waited until the next change (issue #1) and why +1 sometimes did nothing. Pick the lives
  rules whose full name holds Crash's level path (`/Lxxx/Maps/Lxxx_MASTER.Lxxx_MASTER:PersistentLevel`), never
  `Default__` or `/Engine/Transient`; then `UpdatePlayerLives(pc, n, false)` and `UpdateUI(pc, false)`.
- **Wumpa counter:** `ObjectRules_Wumpa:UpdateUI(controller, pawn, pawn, 0)` right after `AddWumpa` redraws it at once.
- **Aku Aku:** `LavaMaskManagerFunctionLibrary:GrantAkuAkuMask(character, level, show)` SETS the level (0 none,
  1 regular, 2 gold, 3 invulnerable); one item = current level + 1, like a mask crate. `RemoveAllAkuMasks(character)`.
- **Size and speed:** `pawn:SetActorScale3D` (0.6 small, 1.5 big; collision follows) and
  `pawn.CharacterMovement.MaxWalkSpeed` (x1.15 / x0.85; normal 250). **Gravity:** `CharacterMovement.GravityScale`
  (0.5 in the end: 0.65 felt too weak as a trap; heavy gravity was boring).
- **Searches stutter in levels:** `FindFirstOf` / `FindAllOf` walk every object; a few per effect were felt as a
  stutter. Find once per level (`Diag.cached`, cleared by the next game flow) and check `IsValid` before each use.
- **Timed effects:** to know it is still the same Crash, compare `GetAddress()` (two copies of one game object are
  never `==` in Lua).
- **Crates broken:** `LavaGameState:GetScoredCrateCount()` (and `GetTotalCrateCount()`).
- **Countdown:** `LavaUIFunctionLibrary:HudTimerShow(world, 30.0, 0)` (format 0 = M:SS looks best; the display adds a
  stray last digit in other formats), `HudTimerUpdateTime` once a second (it does not count by itself),
  `HudTimerHide`. It appears after a short animation and shows its old value until updated: set 30 first.
- **Triple spin:** `LavaSaveManager:Get / SetTripleSpinUnlockStatus` works at once ("works great").
- **N. Verted:** pointing `LavaGameSettings.BZUnlockLevel` at `1-1` (Rude Awakening, always done with a seed)
  opens N. Verted at once (`IsAnyBZModeUnlocked` true).
- **UE4SS's Ctrl+R reloads all mods** when `EnableHotReloadSystem = 1` (the owner's settings): never use Ctrl+R as a
  key; mention it in the setup guide.
