# Branch chore/clean-up: easier to read, easier to check (1.0.4)

Goes into the branch `1.0.4`, and with it into `1.1` (ROADMAP, "Where a branch goes").

Nothing here should change what a player sees, except two things that help with bug reports (see "Seeing problems") and
the bugs the code review found (see "Code review"; `docs/release_notes.md` lists them for players).
It comes from the points the code reviews of 1.0.2 and 1.0.3 left for later (S-, T-, CR- and R numbers below).

## Scope

**Tests** (first: they protect everything after them)
- [x] T-04: the 3,527-line `tests/lua/test_load.lua` split by feature, each part in its own Lua.
- [x] S-05: a stand-in for an object the game deleted, which fails the test when the mod asks it anything.
- [x] T-05: luacheck, a linter for Lua (unused and shadowed names), also in the GitHub checks.
- [x] T-03: the Lua tests run on Windows too, in the GitHub checks.

**Seeing problems**
- [x] S-01 / R10: an error inside a whole step of the mod is logged (once per kind), not swallowed.
- [x] CR-20: the mod and the client know each other's version; a bug report has both, and the game says it when they
      differ.

**Tidying**
- [x] S-07: dead code out.
- [x] S-04: the same code written several times becomes one.
- [x] S-02 / CR-18.5: the lock message gives its two lines back instead of leaving them in shared variables.
- [x] S-03: the longest functions cut into named parts.

**Small, in the client**
- [x] CR-19: no `tasklist` started every 2 seconds.
- [x] CR-18.4: writing a file the game holds open no longer makes the client wait.

**Keeping it that way** (the owner's question: how do we make sure it does not happen again?)
- [x] `tests/test_house_rules.py`: sizes, hidden errors, the story of a change in comments, chat links, the roadmap's links.
- [x] "House rules" in `DEVELOPMENT.md`, with where the line is between length and quality.
- [x] A list on every pull request for what a computer cannot judge.
- [x] A limit of 30 decisions per function (eight older ones are over it and may not grow), ruff's rules for likely bugs.
- [x] `tests/test_searches.py`: how often the mod searches the whole game.
- [x] `tools/compare_visit.py`, the scripted visit as a tool, and `tools/read_log.py`, the log reader; both are steps of
      every round in the game (ROADMAP, "How every branch works").
- [x] Found by the log reader: a restarted level's old tape was looked up at the finish line, which took 319 ms in the
      owner's session of 1 Jan, once more for every restart. Forgotten at the restart now.

Left out: S-06 (switches that are always on: they are useful for testing) and `start_inventory_from_pool` (a new
feature, 1.1).

## Findings

- The split showed two tests that only passed because of what an earlier test had left behind: the level watch and the
  Nitro Countdown (the set-up calls every hook once, in a random order, so it sometimes ended inside a Time Trial). The
  set-up now uses a fixed order and leaves no Time Trial.
- The 599 checks of the old file are all still there.
- The deleted-object test was tried on a copy of the mod that keeps the tape object on purpose: it fails there.
- **A scripted visit as proof** that the tidying changes nothing: every log line, every write to a game object and every
  game call, recorded with the mod of 1.0.3 and with the new one: the same. The first version of the visit (1,510 steps)
  had no real locks in its seed, so it never stood on a locked spot; with them (2,830 steps) it is still the same.
- The version is in `generated_data.lua`, not read from `VERSION.txt`: it is then always the version of the scripts that
  run, also when only the scripts were copied.
- A mod older than 1.0.4 cannot tell its version, so the client tells the player in that case; in every other case the
  mod does.

- The new test found seven more places that hid errors, one of them around reading a level's results
  (`Diag.level_later`), and a 194-line function (`debug_panel.py`, `run_window`). That one stays: one window laid out from
  top to bottom.

## Rounds

1. Everything above, one in-game test (nothing should look different). **Passed** (2 Jan, `read_log.py` on the log): no
   errors; map, Tracker, F1 / F2 / F3, a level started from the Tracker and one from the map, a restart, the finish line
   (the step that took 319 ms the day before: 12 ms), three checks sent, two Extra Lives, the client closed with the game.

2. The code review's findings about the mod (below). **Passed** (2 Jan): mod and client both 1.0.4, no error lines in the
   log, a wrong password refused and the right one accepted, the chat, two Extra Lives, Shrink and the Nitro Countdown,
   Hook, Line, and Sinker finished with its five checks sent, nothing given twice after the restart, and a second save
   in the same session had its arrival cutscene marked as seen. The log is from after the restart only: each game start
   writes a new one, so what happened in the level is known from the client's and the server's logs and the owner.
3. The structure (round 4 of the review). **Passed** (2 Jan): no error lines in the log; all ten other extras and traps did
   what they should (size and gravity back after 10 s, lives 4 -> 5 -> 4, masks 0 -> 1 -> 0 -> 3); one Nitro Countdown
   defused with 10 crates, one ran out; Hit the Road finished; the map, its islands and paths ready all three times; Level
   Stats; the connect box. Enter on a locked spot is not in the log; the scripted visit covers it.

## Code review

Two reports (one with findings CU and ST, one with F). Every finding was checked against the code; all were right, and none
blocked the merge. The owner decided: all of it in this branch, no second clean-up branch, in four rounds. Round 1: the
checks. Round 2: the client. Round 3: the mod. Round 4: the structure, so that 1.1 is easier to build.

| Id | Finding | What was done |
|---|---|---|
| F-01 | A save of `lua_state.txt` that failed counted as done: an item could be given twice after a restart | Round 3: it stays "to be saved" and is tried every 2 s |
| F-02 | Writing the state file could destroy the only good backup | Round 3: a damaged file never becomes the backup; the backup stays until the new file is in place |
| CU-01 | Some seeds cannot be generated (Easy, one player: 1 in 45 in the reviewer's measurement) | Our checks use a fixed seed (round 1), the release notes say it honestly. The cause: in Locks and Goals (owner), where the locks change anyway |
| CU-02 | A Lua test file without `finish()` passed with failed checks | Round 1: it fails |
| CU-03 | `read_log.py` missed some error lines | Round 1, and in round 3 every such line starts with `[error]` |
| CU-04 | The player never saw "wrong password" | Round 2 |
| CU-05 | When the mod failed to start, a bug report did not find the log | Round 3: `mod_info.txt` is written before the game hooks |
| CU-06 | A second save in one session still played the arrival cutscenes | Round 3. The same for levels unlocked in the save |
| CU-07 | A damaged `client_state.txt` sent old deaths again | Round 2 |
| CU-08 | The code for 1.0.4 said 1.0.3 | Round 1 |
| CU-09 | Steps without `U.guard` that the house rule could not see | Round 3, and the rule sees them now |
| CU-10 | One error at the end of `bridge_loop` stopped the bridge | Round 2 |
| CU-11 | A chat line was lost when its file could not be read | Round 2: the same code as the connect request (`HandedOver`) |
| CU-12 | An empty `game.txt` counted as "the game is closed" | Round 2 |
| CU-13 | The crash rule had exceptions that were not written down | Round 3: two removed, the one left (the map's spots) is written down and tested |
| ST-1 | Split `effects.lua`, describe each effect in one place | Round 4: `item_effects.lua` (one entry per extra and trap; a test finds one without) and `nitro.lua`; `effects.lua` 975 lines -> 539 |
| ST-2 | Split `map_shuffle.lua` | Round 4: `map_setup.lua`; 1,007 lines -> 743, its exception is gone |
| ST-3 | Tests that are always true in `Diag.check_state` | Round 4: 49 decisions -> 35; compared with the old one on 20,000 made-up cases, no difference |
| ST-4 | Copies that are left | Round 4: location ids, reading a file's lines, emptying island lists, spots back to their level, writing the lock text again |
| ST-5 | Give `Diag.feed_text` a size | Round 4 |
| ST-6 | One owner for what the map panel shows | Round 4: the small first step. The rest when the panel is next worked on |
| ST-7 | One helper for "later, on the game thread" | `U.later` in round 3 (effects), everywhere in round 4; a house rule keeps it so |
| ST-8 | One comparison in `sync.lua` | The first step of New Checks: it writes the save, so it gets its own round in the game |
| ST-9 | `core.lua` has several jobs | When it is next worked on |
| ST-10 | Split `client.py` | Waits for "Client inside the game": that may replace it |
| - | Comments and documents that no longer fit | Round 1 |
| - | A test for the 5 s limit of a restarted level's old tape | Round 1 |
| - | The Lua tests on Windows | Run since the pull request (T-03), see below |

Found by the first run on Windows (both in the tests, not in the mod):
- A file with backslashes in its name, written by a test run by hand and committed by accident in round 3: Windows could not
  check the project out. Gone; the tests use a temporary folder from the start, and a house rule looks at every file name.
- `test_main.lua` put a Windows path into Lua code, where `\U` has a meaning of its own.

Found while fixing:
- The lists of shared names at the top of the mod's files did not fit any more. They were written again, and a house rule
  compares them with the code.
- `Nitro.tick` had 52 decisions; cut into parts, its exception is gone.
- Changing to another seed threw away a save that was still waiting for the old one. It is tried once more first.
- In a table of `U.named`, a game object put where a plain value was before was kept as an object, not by its name.

**Open:** a Windows user name with special letters. The client writes paths as UTF-8, Lua opens them in Windows' own
encoding, so the mod may not find the folder. Not tested, nobody has reported it.

## Open questions from the test (not from this branch)

- Hit the Road: the log counted five deaths in the run, and the game still gave "Deaths 3 or Fewer" (its end-of-level
  object and its results screen agree; the check had been sent before). Checked against every older log: the game often
  counts fewer deaths than the log (Stay Frosty 12 in the log, 5 in the save; Shipping Error 18 and 13; Bears Repeating 4
  and 0), so most likely it does not count every death (on a ride?). It is not the received item: No Dillo
  Dallying with the gem received and 6 deaths said no. Not ruled out: that it uses the best run in the save. The test would
  be a level finished before with 3 deaths or fewer, finished again with 4 or more on foot.
- The results screen stood still for 0.3 s, 3-4 s after the finish (282 and 323 ms in the log; 169-364 ms in older ones).
  **Cause:** the "compare" log line, which checks the results screen's gems against the end-of-level object, looked that
  object up by its name for the first time. No check depends on that line (40 of 40 finishes in every log we have: the
  same; the other 5: the results screen could not be read and the object's gems were used).
  **Now:** the object comes from the game's own list of the level's rules, as the lives and Wumpa rules do, which needs no
  name. Not in that list: no comparison. Only when the results screen cannot be read (1 finish in 9) and the list does
  not have it is it still looked up by name, because the gems would be lost otherwise. **Tested**
  (2 Jan, N. Sanity Peak): the list has it (0 ms), and reading the results took 59 ms in all, 58 of them the search for
  the results screen. That finish was also one where the results screen could not be read: the four gems came from the
  object of the list. The 58 ms are left as they are: once per finish, on the results screen.
