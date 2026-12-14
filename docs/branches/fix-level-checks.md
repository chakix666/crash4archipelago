# Branch fix/level-checks: checks that did not count in the 1.0 playthrough

The owner's first full playthrough after the 1.0 release (5 bug reports, F3, all from one game session) found:

1. Gems not sent on some levels: Thar He Blows! (Dingodile), Ship Happens (Cortex) and Run It Bayou (Crash) sent only
   their Clear. The owner sent the rest by hand with `/send_location`.
2. Time Trial relics not sent on Truck Stopped (Tawna): two runs the game saved as Gold read as 268.06 s and 150.79 s.
3. A big lag spike when an extra or trap arrives in a level.
4. Slower loading screens than before 1.0 (owner: every load; the UE4SS settings file is the suspect).

GitHub issues: gems #12, Time Trial relics #13, item lag #14, loading #15.

## 1. Gems

What the logs show:
- On the levels that worked (Off Beat, Truck Stopped, Off-Balance, Bears Repeating, Rude Awakening, The Crate
  Escape) the results screen's blackboard was read 2-4 s after the finish, and the end-of-level object's own answers
  (`GetHas...Gem`) were the same every time ("compare ... -> same", 6 of 6).
- On Thar He Blows!, Ship Happens and Run It Bayou: "no gem results found on the results screen" after the five
  tries, although the game's end-of-level code had run ("game ran end-of-level OnEndTriggered"). So the blackboard
  could not be read, but the end-of-level object was there. Why the blackboard failed is not known yet.

Fix: when the blackboard cannot be read, the gems come from the end-of-level object (never after a completed Time
Trial, where the game hands out no gems). The give-up line now also says why the blackboard failed (no blackboard /
how many of the six answers were worked out). Test: `tests/lua/test_load.lua`, "level gems".

Proof line in `UE4SS.log`: `[results] <level>: results screen not readable (...); gems read from the end-of-level
object`, followed by `gems this run: ...`.

## 2. Time Trial relics

What the logs show: the relic check takes the run's time from the Time Trial rules object, and with several copies
around it took the BIGGEST time of all of them. Truck Stopped had been restarted several times (a new level flow at
11:40, 11:41, 11:42 and again at 11:50), so older copies were still around. The save scan straight after both runs
shows the game saved relic tier 1 (Gold), the same as after Off-Balance's and Rude Awakening's Gold runs, which were
read right.

Fix: the "Time Trial completed" hook keeps the NAME of the rules object it ran on (`Diag.tt_rules`, the crash rule),
and the time is read from that one. Fallback when it is not known: the smallest time (not the biggest). The relic log
line is followed by where the time came from, with every copy's time. Test: "time trial" in `test_load.lua`.

Proof line: `[relic] the time came from the finished run's own rules object; N rules object(s) with a time: ...`.

## 3. Lag spike on an arriving extra or trap

What the logs show: `item check took 628 ms` (Wumpa Drain Trap) and `638 ms` (Wumpa Bundle), of which the effect
itself took 382 / 317 ms. The slow lookups by name are the likely cause (each 200-360 ms earlier in the session), but
the log stops reporting them after 40 per game start, so this round only measures:
- every slow lookup by name while an effect runs is logged (`... during effect <name> ...`), past the 40-line cap;
- `[time] effect X took N ms (saving the state A ms, the effect itself B ms)`;
- `[time] inbox changed: ... (applying new items A ms, saving the state B ms)`.

The fix follows once a log shows where the time goes.

## Round 1 results (owner, a new solo seed hosted locally)

- **Relics (#13): fixed.** Truck Stopped after a few deaths in the Time Trial: "96.83 s -> Gold ... the time came
  from the finished run's own rules object; 2 rule object(s) with a time: 96.83, 317.02". The old code would have
  taken 317.02 s.
- **Gems (#12):** Truck Stopped (results screen left up) and Thar He Blows! (skipped fast) both read the results
  screen fine this time, so the fallback was not needed; it is covered by the test. Skipping fast is not the cause.
- **Loading (#15):** with the old settings file (UE4SS's Crash 4 config) the owner found loading fast again.
- **Item lag (#14):** the cause is the FIRST lookup of each kept name (~170 ms; the second costs nothing). Wumpa
  Drain Trap 352 ms = two first lookups (one in the "is the game ready" check, one in the effect: the Wumpa rules,
  169 ms); Extra Life 182 ms = one; Aku Aku 23 ms, Wumpa Bundle 5 ms, Low Gravity 5 ms (names already looked up).

## Round 2

- **Item lag:** after the level start warm-up, each kept name (controller, player state, lives rules, Wumpa rules)
  is looked up once more, one every 400 ms, so the slow first lookup falls in the level's intro instead of in play.
  Proof line: `[rules] level start: names looked up once (pc N ms, ps N ms, lives N ms, wumpa N ms)`; then an
  arriving item's `item check took` should stay small. Test: "level start names" in `test_load.lua`.
- **Loading:** a variant of the old settings with UE4SS's two debug windows off (`ConsoleEnabled = 0`,
  `GuiConsoleVisible = 0`), so players do not see them. If loading stays fast, that file ships in `vendor/ue4ss/`.

## Round 2 results: loading and two crashes

- **Item lag (#14): fixed.** Wumpa Drain Trap and Extra Life arrived in 3 ms each; the first lookups moved to the
  level start (`names looked up once (pc 0 ms, ps 519 ms, lives 407 ms, wumpa 399 ms)` after a restart).
- **Loading (#15): UE4SS is the cause, not the mod.** With the mod off (UE4SS on) restarts were still slow; with
  UE4SS off (`dwmapi.dll` renamed) quick. The log shows the mod's lookups by name at ~35 ms on a level's first load
  and ~400-500 ms after a restart, with the release settings and with the old settings minus the debug windows
  alike: each restart leaves more behind.
- Settings tried so far:
  1. release (UE4SS v3.0.1 default + `HookInitGameState = 0`): slow;
  2. the owner's old file (UE4SS's Crash 4 config with both debug windows on): felt fast (no restarts measured);
  3. 2 with `ConsoleEnabled = 0`, `GuiConsoleVisible = 0`: slow;
  4. 3 with `bUseUObjectArrayCache = false` (as UE4SS's current Crash 4 config has it): **crashed twice**, both
     ~1-2 s after a level had loaded (once with Quit to Map, once with Restart), at `UE4SS+87a0d4` (the mod reading
     an object being deleted), after the mod's level-start tape check (`FindAllOf("LavaFlashbackCollectible")`).
     Without the cache, "find all" walks the raw object list, which holds the dying copies of the level being left.
     **Never ship `bUseUObjectArrayCache = false` with this mod.**
- Next: file 2 again, with restarts, measured by the lookup times in the log.

## Round 3: the settings, by stopwatch (owner: restart a level, from clicking Restart until Crash can move)

| File | Text console | Debug window | Restart |
|---|---|---|---|
| owner's old file (UE4SS's Crash 4 config + `HookInitGameState = 0`) | on | shown | 9.96 / 9.89 s |
| release (UE4SS v3.0.1 default + `HookInitGameState = 0`) | off | hidden | 42.13 / 39.79 s |
| old, both off | off | hidden | 42.26 s |
| old, text console on | on | hidden | ~41.24 s |
| old, debug window shown only | off | shown | ~10 / 9.92 s |
| **old, debug window switched off** (`GuiConsoleEnabled = 0`) | off | off | **~9.68 s** |

So the slow loading (#15) is UE4SS's debug window existing but hidden. Likely why: it still collects every log line
and handles them in a slow way while a level loads. The last file ships as `vendor/ue4ss/UE4SS-settings.ini`
(test: the debug window off and the object cache on). Played by the owner, so the play-test rule for `vendor/` is
met.

## Round 4: testing the gems fallback on purpose

The original fault (results screen not readable) could not be made to happen on demand. A developer-mode test
switch makes it: with `%LOCALAPPDATA%\Crash4AP\test_gem_fallback.txt` present, the results screen is not read and
every level's gems come from the end-of-level object (log: `results screen not readable (test switch: ...); gems read
from the end-of-level object`). Delete the file to switch it off. Every level played normally also logs the
comparison of the two (`compare ... -> same`): 10 of 10 the same so far.

## New: issue #16 (owner, solo seed)

After a map cutscene while travelling (`Forward_6B`, `Forward_8-BOSS`, class `OLMap_CinematicController_C`), the
node shows its original level and Enter starts it, not the shuffled one. The mod handles the "Arrive...",
"Start_..." and "Enter_..." map cinematics, not "Forward_...". To look at after the gems test.

## Round 4 results: the gems fallback, forced on (owner, solo seed)

Ship Happens, Crash Compactor and Run It Bayou, each with the test switch on: every level's gems came from the
end-of-level object and were sent (outbox checked: Ship Happens 40/60/80 %, All Crates, Hidden Gem; Crash Compactor
40/60/80 %, Deaths, Hidden Gem; Run It Bayou 40/60 %, Deaths). Tapes too (Crash Compactor, Run It Bayou: state 2,
sent). Flaw found: in the test the "compare" line compared the end-of-level object with itself. Fixed: the results
screen is still read (not used) in the test, and the compare line shows its answers ("?" when not readable).

## Round 5: issue #16 (map cutscene shows the node's real level)

Why: with the shuffle, a node holds its shuffled level only for a short window after the player arrives (the
arrival hook sets the row, then puts the real level back after `Map.cam_delay_ms`); the game fills the panel and the
Enter target in that window. After a map cutscene (`Forward_...`, class `OLMap_CinematicController_C`) the game reads
the row when the cutscene ENDS, after the window, so it found the real level (the same reason locked nodes keep
their blank row until the player leaves).

Fix: when a map cutscene ends while on the map (`Core.cinematic_ended` -> `Diag.after_map_cinematic`), the node the
player stands on holds its shuffled level until they leave (`Map.held`, by name, like after the start-up hold) and
is asked to fill the panel again (`OnLocationHovered`, which worked for the hold). Locked nodes and level starts
(off the map) are left alone. Test: "map cutscene" in `test_load.lua`. Proof line: `[cinematic] after Forward_...:
node X (row was ...) holds its shuffled level Y until you move; panel refilled: true`.

## Round 5 results (owner, solo seed)

Works: the log shows `after Arrive5-1`, `after Forward_6B` and `after Forward_8-BOSS` holding the shuffled levels,
and the panel and the level entered were the shuffled ones. Issues #12-#16 closed with a comment each.

## Polish

- `docs/FINDING_HOOKS.md`: the gems' backup source, the Time Trial object copies, the first-lookup cost in levels,
  the map cutscene timing, and two UE4SS settings never to ship (cache off, debug window hidden).
- `docs/DEVELOPMENT.md`: the `test_gem_fallback.txt` switch in Developer mode.
- `docs/ROADMAP.md`: this branch as Patch 1.0.1.
- Version 1.0.1 (`world_version`) and the 1.0.1 release notes (what was fixed, how to update from 1.0.0). The
  generation did not change, so 1.0.0 seeds keep working.

## Code review (two reviewers) and round 6: all fixes in one test round (owner's choice)

Both reviews: good to merge once the Time Trial points are dealt with. Done, all in one round at the owner's
request (normally one risky change per round):

- **Time Trial time (both reviews):** the finished run's own rules object is read first and alone; every copy is
  searched (`FindAllOf`) only when its name is not known or it is gone. Then a time is used only if exactly one copy
  has one: with several, nothing is sent (the smallest time could be an abandoned attempt's and send every relic; a
  wrong check cannot be taken back, a missed one can be sent by hand). If the own object has no time yet, no other
  copy's time is taken.
- **Time Trial retry (both reviews):** `Results.tt_finish` tries 3 times, 500 ms apart (`Diag.level_later`, so a new
  level stops it; a new attempt, `Diag.tt_attempt`, stops it too), then logs `[relic] time trial finished, but no
  usable time could be read after 3 tries (...)`.
- **Map hold (F3, F4):** the arrival's "put the real level back" step (`Map.after_arrival_wait`) leaves a held node
  alone (`[cam] node X is held: ...`), and holding a node (`Map.hold`, used by the start-up hold and map cutscenes)
  puts the node held before back on its real level first.
- **Warm-up order (F7):** the items that arrived during loading are applied by the warm-up's last step, after the
  last name lookup, with the line `[rules] level start: warm-up over, applying the items that came while loading`
  (only when there are some); a safety timer at 9 s applies them if the warm-up could not run. (First try: a timer at
  6500 ms. The round 6 log showed it firing BEFORE the last lookups: the steps' delays and lookup times add up.)
- **Log lines (F5, F6):** the gems compare line says `results screen not readable` instead of `DIFFERENT` when there
  were no screen answers; more than one results blackboard is logged.
- **Clean-ups (F9):** a stale comment (relics never come from the level end), the parameter `try` renamed `attempt`
  (it hid `util.lua`'s `try`), a note on `os.clock()`, and the release notes' loading wording.
- **Accepted (F8):** when the results screen is not readable on the first try, the end-of-level object is used at
  once (no waiting): the two sources agreed every time both were read.
- Not an issue: one reviewer could not run ruff, the real Archipelago test or the full world test; all pass here.

Tests: "time trial" (own object with no search, several copies -> nothing, one copy, no time yet, 3 tries, a time on
a later try used once, a new attempt stops the tries), "level gems" (compare line, two blackboards), "map cutscene"
(held node kept, others put back, the old held node released), "level start names" (items after the warm-up).

## Round 6 results (owner, solo seed)

- Time Trial (A Real Grind, restarts): `66.04 s -> Gold ... checks: Sapphire, Gold`, the time from the finished
  run's own rules object. Works.
- Map cutscenes: `after Arrive5-1`, `Forward_6B`, `Forward_8-BOSS` hold the shuffled levels (panel refilled, via
  `Map.hold`). Works.
- Gems: A Real Grind's results screen was not readable (5 of 6 answers worked out); the end-of-level object gave
  the gems and the compare line said `results screen not readable`. Works.
- Warm-up order: wrong. `warm-up over` was logged before `names looked up once` (the timer approach, see above);
  now the last warm-up step applies the items. No item arrived during loading in this round: still to test.
- The blank gem answer (5 of 6 on A Real Grind): the owner already had one of its gems as an item. Idea: the
  results screen skips gems already owned. The log now names a blank answer (`not worked out: All Crates = -1`).

## Round 7 results (owner, solo seed)

- Items from loading: a Wumpa Bundle sent during Dino Dash's loading waited, then `names looked up once` ->
  `warm-up over, applying the items that came while loading` -> `+10 Wumpa`, in that order. Works.
- The owned-gem idea is NOT confirmed: Dino Dash (40% Fruit already received) had a fully readable results screen
  (`-> same`), and so did Hit the Road (no gems received). The cause of the blank answers stays unknown; the
  backup covers it and the log now names the blank answer if it happens again.
