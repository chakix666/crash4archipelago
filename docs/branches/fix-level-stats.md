# Branch fix/level-stats: levels started from the Level Stats screen (#20)

## The report (issue #20, ninpalk, 1.0.2)

From the map's Level Stats screen any level can be started, locked or not, and its checks count. The reporter goaled
by starting The Past Unmasked from there with 17 of 20 Final Boss Keys.

## What their bug report shows (31 Dec)

- 07:36 Blast to the Past (7-1) entered from the map (`[enter] node 5-3B -> playing 7-1`).
- Then, with no `[enter]` line (so not from the map): `L082` (07:46), `L074` three times (07:47-07:50), `L096`
  (07:54, the final boss).
- **Checks for the wrong level:** the mod still took the level to be 7-1 (`Diag.entered_level`), so a Time Trial in
  `L074` (Hook, Line, and Sinker, 3-2) sent Blast to the Past's Sapphire and Gold.
- **The goal while locked:** 07:58 the save scan saw the final boss beaten (`10-BOSS`): its check and GOAL were sent.
  Nothing checks a level is open in the seed before sending (`send_location`, `AP.goal` in `main.lua`).

## Why

1. Locked levels are only blocked on the map (the blank-target trick); the Level Stats screen does not use the map.
2. The level being played is taken from the last map spot entered (`Diag.entered_level`, set by the LevelSelect
   hook), not from the game.
3. Sending a check or the goal never asks whether the level is open in the seed.

## Findings

- A level's game flow names its map folder (`LavaSPGameFlow /L074/Maps/...`). From the owner's logs and this report,
  26 folders matched to levels; **the A and B levels share a folder** (2-3 and 2-3B both `L078`, 6-3 and 6-3B
  `L084`, 5-3 and 5-3B `L082`, 7-3 and 7-3B `L088`), so the folder alone does not name the level.

- **The Level Stats screen is the game's Journal** (`UI_SP_Journal_Screen_C`, from the game's C++ header dump in
  `Win64\CXXHeaderDump`). What it has that matters:
  - `on launch level(FUIEvent)`: starts the chosen level; `launchLevelKey` / `tempLevelRowName` (FName: the level's
    row, e.g. `3-2`) and `launchAsBizarro` (N. Verted) say which one. So the exact level, A or B, can be read.
  - `levelProgressionData` (level -> `FLevelCompletionData`, with `bUnlocked`) filled by `GetAllLevelProgression()`
    from the save; the level buttons (`UI_SP_Journal_LevelSelectButton_C`) have a `Disabled` look. The mod unlocks
    every level in the save (a new save, `Core.newsave_to_map`), which is why every level can be started.
  - `unlockAllLevels` (bool).

## Plan (proposed, to agree with the owner)

1. Probe round (read only): hook `on launch level`, log the level key, N. Verted flag and the other names.
2. The screen: a locked level does not start (try the map's trick: point `launchLevelKey` at a missing row, with a
   message saying what it needs); an open level starts and the mod knows it is that level (`Diag.entered_level`).
3. Safety net (any route): a check or the goal for a level that is not open in the seed is kept, not sent, until it
   is open.
4. Fallback if the hook does not fire: a level that loads a different map folder without coming from the map or the
   Journal sends nothing from that run.

## Decisions (owner)

- Open levels can be started from the Journal, and their checks count normally.
- Locked levels look greyed out in the Journal (after steps 1-3 work).
- Also wanted: the Journal's lists in the seed's order (each dimension lists the levels the shuffle put there).
- The wrong-level checks (the mod's level taken from the last map spot) are fixed by step 2 (the Journal tells the
  mod the level) and step 4 (any other route sends nothing from that run).

## Round 1 (probe, read only): to test

`journal.lua`: when the Journal opens (`ui_common.lua`'s new-widget notice), its class path is logged and, once,
`on launch level` and `PopulateLevelList` are hooked. Logged: `[journal] opened: <class>`, `[journal] hooks: ...`,
`[journal] PopulateLevelList <world>: <levels>`, `[journal] on launch level: launchLevelKey=..., launchAsBizarro=...`.

## Round 1 results (owner)

- The Journal's class: `/UserInterfaceSPProduction/Menus/Screens/UI_SP_Journal_Screen.UI_SP_Journal_Screen_C`.
  It is made on the map and in levels (the pause menu) too. Both hooks: ok.
- `on launch level` fires when a level is started from it (then the level's game flow: N. Sanity Peak `L045`,
  Rude Awakening `L134`, `L057` 3-1B).
- But the named fields do not hold the level: `launchLevelKey = Nav.Journal.LaunchLevel` (an event's name, not a
  level), `tempLevelRowName` / `recentLevelRowName = None`, `launchAsBizarro = false`.
- `PopulateLevelList <world>` fires on each dimension change, but `currentLevelNames` read as empty (the read may
  have failed, or the list is filled elsewhere).
- The owner first entered N. Sanity Peak from the map in N. Verted by mistake (not a Journal start).

## Round 2 (probe, read only): to test

A wider look: at `on launch level` every simple value of the Journal (`Journal.dump`: names, numbers, yes/no, text,
list sizes and their first entries); `currentLevelNames` read two ways with its size; a hook on the level buttons'
`OnActivated` logging the button's values and its `item data`'s values.

## Round 2 results (owner)

- The level-button hook failed (`UI_SP_Journal_LevelSelectButton_C:OnActivated`, the class path guessed from the
  Journal's: not that folder, or not loaded). Dropped.
- `currentLevelNames` is empty (`#0`), but `currentLevelData` holds one `TfbListItemData` per listed level (2 in
  dimension 1). `validWorldList = 1..10, FB`.
- `level row name key = journal-levelRowName`: the Journal puts the chosen level's row on a UI blackboard under that
  key (`fillCurrentLevelToBlackboard`). A blackboard entry has `_dataString` (TfbUI.hpp: `FUIBlackboardData`).
- `TfbListItemData` (TfbUI.hpp) holds maps `StringData`, `IntData`, ... and `bDisabled`, read with
  `GetStringValue(name)` etc.; the launch event (`FUIEvent`) has `_key` and `_data._dataString`.

## Round 3 (probe, read only): to test

At `on launch level`: the launch event's key and data, every UI blackboard's `journal-levelRowName`, and each listed
level's item data (its text and number maps, likely keys, `bDisabled`); the same item data at each
`PopulateLevelList`.

## Round 3 results (owner): the level is found

- **The launch event names the level:** `on launch level`'s event (`FUIEvent`) has `_data._dataString = 1-2` (N.
  Sanity Peak, then `L045` loaded) and `1-1` (Rude Awakening, `L134`); `_data._dataObject` is the chosen level's
  `TfbListItemData`. The hook runs before the level loads.
- The blackboards' `journal-levelRowName`: found on `FrontendBlackboard` but empty at that moment. Not needed.
- The item data's maps did not read (`TMap:ForEach` gave nothing, `GetStringValue` returned garbage): left for the
  greying-out step. `bDisabled` reads (`false`).
- The Journal in a level's pause menu can start a level too (`is gameplay level = true`).

## Round 4: the Journal's fix (risky: changes the launch)

`journal.lua` now (the probe lines removed): at `on launch level`, reads the level from the event and checks it with
the map's rules (`Journal.level_open`: the spot the shuffle put it on (`Journal.node_of`), `Diag.is_node_locked`;
what it needs from `Diag.lock_message`, with the map panel's lock lines put back).
- Open: `Diag.entered_level` = that level; `[journal] starting <name> (<row>): open in the seed, its checks count for
  it`.
- Locked: the event's row becomes `Locked` (the map's missing-row trick); `[journal] <name> (<row>) is locked in the
  seed (Requires: ...): start blocked (the launch now names Locked)`, and the screen says `Locked: <name>. Requires:
  ...`. If the level still starts, the fallback is to send the player back to the map.

## Round 4 results (owner)

- Changing the launch event's row works as a write (`the launch now names Locked`), but **Rude Awakening (1-1) still
  started** (`L134` loaded 4 s later). So the Journal does not (only) take the level from the event's text.
- Hit the Road (2-3): blocked the same way, and no level loaded after it (to ask the owner what the screen did).
- An open level, Hook, Line, and Sinker (3-2): `starting ... open in the seed`, `L074` loaded: the open path works.
- The owner wants to keep trying to lock it in the Journal, not send the player back to the map.
- The owner: choosing a level in the Journal opens a second choice (Play, and N. Verted when it is open), like the
  map; the level starts from there. He backed out of that choice for Hit the Road. The red message showed.
  So `on launch level` only opens that choice; the level it starts is held somewhere else.

## Round 5 (experiment + probe)

- Kept: the event's row becomes `Locked` for a locked level.
- New: 150 ms after the launch step (the Journal looked up by name), log the Journal's `tempLevelRowName`,
  `recentLevelRowName`, `launchAsBizarro`; for a locked level, a name field that names it is set to `Locked` too.
- Probe hooks on the Journal's `on installing confirmation screen closed`, `Deactivate`,
  `fillCurrentLevelToBlackboard`: which run after the Play choice, and the names then.

## Round 5 results (owner)

Both the open level (N. Sanity Peak) and the locked one (Rude Awakening) started. The order of the Journal's steps:
choosing a level runs `fillCurrentLevelToBlackboard`; pressing Play runs `Deactivate` (the Journal closes), then
`on launch level` (the event names the level), then the level loads about 3 s later. `tempLevelRowName` and
`recentLevelRowName` stay `None` throughout ("nothing named it"). So the level is started from something we do not
see (the blackboard, or the choice screen itself).

## Round 6 (experiment): locked in the save while the Journal is open

The game refuses to load a level whose save entry is locked (found for the map: `map_shuffle.lua`), and the mod
opens every level in the save for the map. So: on the Journal's `Activate`, each level locked in the seed is locked
in the save (`SetLevelUnocked(key, false)`, in memory; `Journal.relocked` remembers which); on `Deactivate`, they are
opened again 4 s later (called off if the Journal opens again first; the map's start-up pass opens every level
anyway). Expected: the Journal shows them locked, and a start does not happen. Probe: when
`GetAllLevelProgression` (the Journal reading the save) runs, against `Activate`. The round 5 name-field experiment
and its probe hooks are removed.

## Round 6 results (owner): the save lock works

- `opened: 41 levels locked in the seed are locked in the save while it is open (2 ms)`: every locked level
  **disappears from the Journal's lists** (the game's own look for a locked level), so it cannot be chosen.
  `closed 4.0 s ago: 41 levels opened in the save again`. Only 2 ms.
- `GetAllLevelProgression` runs when the map loads (before the Journal opens), yet the locked levels were hidden: the
  lists follow the save's `bUnlocked` when the Journal opens. `Activate` also runs again for the Play choice
  (`opened: 0 levels ...`: nothing left to lock, harmless).
- **Rude Awakening (1-1) is the exception:** locked in the seed and in the save, but still listed, and it started
  (`L134`) with its save entry locked. The game always lists and starts the two N. Sanity Island levels (they are
  completed: the intro). N. Sanity Peak is open in this seed.

## Round 7 (experiment): the intro levels

A locked Rude Awakening / N. Sanity Peak is also marked NOT completed while the Journal is open
(`SetLevelComplete(key, false)`), and completed again the moment it closes (`Journal.complete_again` on
`Deactivate`). Safe to flip: the save scan and the re-sync never count these two clears (`AP.intro_levels`), and if
the game ever loaded Rude Awakening with the intro not done, the mod's new-save skip marks both completed and goes to
the map. Expected: the Journal no longer lists it.

## Round 7 results (owner)

Rude Awakening is still listed with its save entry locked AND not completed (`marked not completed while it is
open`), and it started (`L134`, after `completed again (the Journal closed)`). So the Journal lists it whatever its
save entry says: probably the first level of the game is always listed. Back on the map 14 s later, normal.

## Round 8 (test only): is only the first level always listed?

`Journal.test_force = { ["1-2"] = true }`: N. Sanity Peak (open in the owner's seed) is also locked and marked not
completed while the Journal is open. If it disappears, only Rude Awakening is always listed. To be removed after.

## Round 8 results (owner)

Both intro levels stay listed with their save entries locked and not completed: the Journal always lists Rude
Awakening and N. Sanity Peak. The test switch is removed (`Journal.test_force` is empty, for the tests).

## Round 9 (experiment): disable the intro levels' buttons

Dimension 1's list holds exactly those two, in order. On `PopulateLevelList` for world `1`, 60 ms later (the Journal
looked up by name), a locked one's list item (`currentLevelData[i]`) gets `bDisabled = true` and
`SignalDataChanged("bDisabled")`; logged: `... its button disabled: set, told, now, (N levels listed)`.
Owner's idea for later: the seed-order lists might put these two in an unopened dimension's list (hidden there).

## Round 9 results (owner): the game crashed when the Journal opened

The last lines: the save lock (`opened: 41 levels ...`), then nothing: the crash came in the new dimension-1 step
(60 ms after `PopulateLevelList`) before it logged. The crash report has only the ntdll frames. Suspects: reading the
list while the game rebuilds it, setting `bDisabled`, or `SignalDataChanged` running the button's code at once.

## Round 10: which step crashes

Each step of `Journal.disable_intro` is logged before it runs (looking up the Journal, reading its items, reading the
flag, setting it, telling the item), so the last line names the step. `Journal.DISABLE_STEPS = 3` (all steps).

## Round 10 results (owner): no crash, but nothing was read

`dimension 1 list: 0 items` each time (3 times: the list is filled again for the Play choice), so no flag was set
and Rude Awakening started. The read used `el:get()` alone, which failed for this array (the whole read stopped).
Round 3 read 2 items, where a failing `get()` was caught per element. So round 9's crash was not the flag code (it
never ran); with the same read, likely the start-up-style crash seen before (same ntdll-only report).

## Round 11: read the items like round 3

Each element: `el:get()`, else the element itself. Then the flag steps, each logged first.

## Round 11 results (owner): crashed while reading the list

Last line: `dimension 1 list: reading its items`. Reading the list's item objects (`currentLevelData`) 60 ms after
`PopulateLevelList` starts crashes: the game is swapping the old items for new ones (the crash rule). Round 9 was the
same crash. Round 3 read them safely only because it read before the swap.

## Round 12: the list widget's own function

No item objects touched. On `ActivateLevelListAndSelectCurrentLevel` (the list is built, the Journal is about to
select in it), in dimension 1 (`worldSelectedIndex = 0`) with exactly 2 buttons, the list widget
(`UI_SP_Journal_LevelList.levelList`, a `TfbUIListEx`) is asked `DisableItemAtIndex(0 or 1)` for a locked intro
level. Each step logged before it runs.

## Round 12 results (owner): no crash, not disabled

`ActivateLevelListAndSelectCurrentLevel` runs when the Journal opens, BEFORE `Activate` (the save lock), and the list
widget counted **7 buttons**, not 2 (spare buttons kept), so the "exactly 2" guard skipped it. Rude Awakening
started.

## Round 13: disable a moment after it opens, and after dimension 1's list is filled

`Journal.disable_later`: 200 ms after `Activate` and after `PopulateLevelList("1")` (the Journal looked up by name),
`DisableItemAtIndex(0 / 1)` for a locked intro level; the guard is now "at least 2 buttons".

## Round 13 results (owner): it works, except the first selection

`DisableItemAtIndex(0)` runs 200 ms after the Journal opens and after dimension 1's list is filled (the game answers
`false`). Moving off Rude Awakening and back is refused (so the button IS disabled), but the list selects its first
button when it is built, and the selected one can still be pressed.

## Round 14: move the selection first

Before disabling: `SelectItemAtIndex(i, 0)` on an open intro level; if both are locked, `ClearAllSelected()`. Each
logged.

## Round 14 results (owner): works, but hacky. A step back

The owner wants the Journal to behave like the map: choosing a locked level must not even open the Play choice.

**What was wrong in the rounds before:**
- Hooks on Blueprint functions run AFTER the function (UE4SS's docs; the log says `script hook`, the map's
  `LevelSelect` is a `native hook`, which runs before). So round 4 changed the launch event after it had been used.
- `on launch level` runs when a level is CHOSEN (it opens the Play / N. Verted choice), not when Play is pressed.
- `Diag.entered_level` was set when a level was chosen: choosing one from a level's pause menu and backing out would
  have sent that level's checks to the wrong level.

**What the game's files say** (the owner's FModel export, and `pakchunk0_s6`, not encrypted):
- Rude Awakening and N. Sanity Peak are the only levels with `bUnlockedByDefault` in `SP_GameLevels`: that is why the
  Journal always lists them (rounds 7 and 8). The same table gives each level's map folder.
- The list keeps 7 buttons and fills them again for each dimension (`BuildList`); the unused ones are disabled.
- The couch-play level list uses the same button (`UI_SP_Journal_LevelSelectButton_C`) and fills its data object with
  named texts: `label`, `levelRowName` (the level) and `buttonAction` (the event a press sends).
- `currentLevelData` (rounds 9 to 11) is the Journal's own copy, not the buttons' data.

## Round 15: the trap is set before the press, as on the map

The save flags, the "not completed" flag, disabling buttons and moving the selection (rounds 6 to 14) are removed.
- After `BuildList`, each button's level is read from the button itself (`Get level Row Name From Data`). A locked
  level's button gets `buttonAction = Crash4AP.LevelLocked` (`SetStringValue`), which nobody listens to; a button that
  stands for an open level again gets `Nav.Journal.LaunchLevel` back.
- After a press (`Send Activated Signal`) on a locked one, the screen says what it needs. Locked levels are listed
  (owner's choice: visible but refused, as on the map).
- The chosen level becomes the level played only when its map folder loads (`Journal.level_loaded`).
- `NOT BLOCKED although locked in the seed` in the log = the trap did not work.

To do later: the map's preparation for a level with a received tape or N. Sane relic (`prepare_level_tape`,
`prepare_level_nsane`) is not done for a level started from the Journal.

## Round 15 results (owner): Rude Awakening still opened, the trap was never set

`list: button 0: level not read (nil), button 1: level not read (nil), spare, ...`: the button's own
`Get level Row Name From Data` gives nothing when called from the mod, so every button was left alone. What works: no
crash, all 5 hooks, the 7 buttons and which are spare (2 in use in dimension 1, 5 in dimension 2, as the game's table
says), and `playing Rude Awakening (1-1), started from the Journal`.

## Round 16: the level from the button's place in the list

`Journal.WORLD`: each dimension's levels in the order of `SP_GameLevels`. The dimension comes from
`PopulateLevelList`'s argument; the trap is set after it and after `BuildList` (whichever is last is right). Only when
the number of buttons in use is the dimension's number of levels. At a choice the log compares the level with the one
the mod takes that button for: `chosen: <name> (<row>, its button is known as <row>)`.

## Round 16 results (owner): works, on the map and in the pause menu

- Every dimension (1 to 10): locked levels are listed, pressing one opens nothing and says what it needs. The order of
  the lists is the game table's. Open levels (N. Sanity Peak, Hook, Line, and Sinker) open their Play choice.
- N. Sanity Peak chosen, then played from the Journal: `playing N. Sanity Peak (1-2), started from the Journal`, and its
  clear and 4 gems were sent for it. In its pause menu, locked levels were refused too.
- Not tried in the game: choosing an OPEN level in the pause menu and backing out (an automatic test covers it).
- `BuildList` always runs inside `PopulateLevelList`, so its hook (still on the dimension before) is not needed.
- The comparison in `chosen: ... (its button is known as nil)` cannot be read; to be removed.

Still to do: keep checks and the goal for levels not open in the seed (any route); the tape / N. Sane preparation for a
level started from the Journal; the lists in the seed's order; polish (the message says `RelicT2` for a Gold Relic, and
repeats at each press).

## Added by the owner (after round 16)

- **Text:** the chat is not visible while the menu is open. Level Stats should say what the map says for a locked level.
- **Checks:** Level Stats should show which checks a level has left, as the map's panel does.
- **N. Verted after a clear sent by hand:** the owner saw that `/send_location` of a level's clear does not open its
  N. Verted version. From the code: N. Verted as a whole opens with N. Brio's Potion (`BZUnlockLevel`,
  `Locks.nverted_wanted_row`), and nothing of ours opens it per level, so that is the game's own rule, most likely the
  save's clear flag. The mod writes the server's clears into the save only at the re-sync after connecting
  (`sync.lua`), so a clear sent by hand should count after a reconnect. To check; the fix would be to write it when it
  arrives.

Order: the safety net and the tape / N. Sane preparation; the list (seed's order and locked text, both change what a
button shows); the checks left; polish.

## Round 17: the safety net, and the tape / N. Sane preparation

- **Checks of a locked level are kept, not sent** (`main.lua`, `send_location`). The level follows from the check's
  number; whether it is locked comes from the map's own rules (`Diag.level_locked` in `locks.lua`). A kept check waits
  with the other held ones (saved as `HELD` in `lua_state.txt`), is tried again every 2 s, and goes out by itself when
  the level opens. Log: `[locked] <level> is still locked in the seed: its checks are kept until it opens`.
- **The goal too:** the final boss beaten without enough Final Boss Keys sends no `GOAL`. The save scan asks again every
  10 s, so it goes out once the keys are there.
- If the lock rules cannot answer (an error), the check is sent as before: a check is never lost to the safety net.
- **Tape:** hidden when the level is CHOSEN (it must be done before the level loads), shown again when the player backs
  out. **N. Sane Relic:** prepared when the level has LOADED, because choosing a level in the pause menu must not
  overwrite what was remembered for the level being played.
- **Unknown way into a level:** when the map folder that loads is not the one of the level last entered, the mod forgets
  that level, so its checks cannot go to a wrong one. Compared with the logs at hand: no difference in any of the
  owner's (about 100 level starts), 14 in the reporter's log of #20, all levels started from Level Stats.
- Removed: the `BuildList` hook and the "its button is known as" comparison.

How to test the safety net (every normal way in is closed now): developer mode, F7 (locks off), enter a locked level, F7
again (locks on) inside it, then finish it. F7 off later lets the kept checks out.

## Round 17 results (owner): all three tests work, one wrong name found

- Safety net: Give It a Spin (locked) entered with F7. Its clear, tape and 3 gems were held, and went out once it was
  open (F7 again).
- Tape: Hit the Road started from Level Stats with its tape received: hidden for the run, picked up, its check sent.
- Backing out of an open level in the pause menu: fine.
- The goal: The Past Unmasked beaten with 0/4 keys (F7 to get in): its clear was held and no goal was sent; 8 s after
  the 4 keys arrived the goal went out.
- Not tried in the game: an N. Sane Relic (not a check in the test seed).
- **Found:** back on the map after Hit the Road, the panel said "Locked: Truck Stopped", the locked spot the owner had
  stood on when opening Level Stats.

## Round 18: the panel forgets the spot you left (works, owner)

The lock text was only forgotten when walking off a spot. From the map no level starts on a locked spot, so that was
enough; from Level Stats it can. Now the text is also forgotten when a level starts (`Map.forget_panel_text`, called by
`Diag.forget_map_objects`). Log: `[panel] level started from a locked spot: '...' forgotten`.

## Round 19: the seed's order, and the map's names for locked levels

From the exported Journal files (their functions' inner variables): `PopulateLevelList` makes new data objects each time
a dimension is shown, and a label is `{1}{0}{2}` = picture, name, picture, with the level table's `CharacterName1/2`
(`{Tawna}`, `{Crash}`). The button's `OnDataChanged` / `Set Label` take a new `label` from its data, in capitals.

- Each used button stands for a map spot (`Journal.WORLD`, in the game's order). It gets the level on that spot in this
  seed: `levelRowName`, and `label` with its pictures (`Journal.PICTURES`).
- A locked level's label is the map's: "Locked: <name>", or "Dimension Locked" for every level of a locked dimension.
- All three texts are written at each fill, so nothing has to be remembered about a button (`Journal.trapped` is gone).
- If `levelRowName` cannot be written, the button keeps the name and lock of the level it still starts.
- Log: `[journal] dimension 4: 4-1 holds 6-2 locked, ...`. New, only logged: `[journal] highlighted: '...'`
  (`ChangeLevelInventory`), to see which level the details beside the list belong to.

To look at in the game: do the details and the picture beside the list belong to the level named on the button (the
Journal also has its own copy of the list, `currentLevelData`, in the game's order); do long names fit; the tick of a
100% level (still the one of the game's level on that spot).
Not done yet: what a locked level needs ("Requires: ..."), still only in the chat.

## Round 19 results (owner, screenshot): the level changes, its name and its details do not

- Works: the picture, the Play choice (`chosen: Potion Commotion (4-1B)` from Rude Awakening's button) and the locks are
  those of the seed's level, so `levelRowName` is the right text to change.
- The name on the button stays the game's: a new `label` in the data is not drawn by itself.
- The details beside the list are the game's level: `ChangeLevelInventory` only gets the button's number (`_dataInt`),
  and looks it up in the Journal's own list.
- All six gems looked collected in a new seed. Most likely cause: the Journal is made together with the map and keeps
  every level's progress from that moment (`levelProgressionData`, `GetAllLevelProgression`); the re-sync took the old
  seed's gems out of the save a second later (16:04:56 / 16:04:57).
- Owner: the gems should have the map's outlines (red = check to do, green = done, purple = not now).

## Round 20: names, details and gem outlines

- The name is also written on the button's two texts (`RichText`, `RichText_HL`), and again when a level is highlighted
  if the game drew its own in the meantime (log: `name 0 again`).
- When a list is filled, the Journal reads the save again (`GetAllLevelProgression`).
- When a level is highlighted, `Update Level Inventory Widget` is called with the seed's level, then the gems are drawn:
  filled = in the save (its item was received), outline = its check, by the map panel's own code
  (`Panel.draw_outline`; Level Stats uses the same gem widgets, `UI_SP_Journal_Gem_C`). Drawn again after 250 and 700 ms,
  when the details' animation is over. A locked level: all gems empty and purple, as on the map.
- Log: `[journal] highlighted 0: showing the details of 4-1B`, then `[journal] details of 4-1B: 12 gems drawn (x ms)`.

Still to do: what a locked level needs; outlines for the relic and the tape, and the clears (the map shows those as
icons in its "Checks: ..." line).

Added to round 20 (owner: hide the picture too): a level of a **locked dimension** is shown as the game's own "random
level" (`RandomLevel` in `SP_GameLevels`: its own picture, no tape, skin or relics), written as the button's
`levelRowName` after its dead action is set. The chat line of a press says "Dimension Locked", not the level's name. Log:
`2-1 holds 6-3 hidden`. To look at: whether that picture shows (it is made for couch play).

## Round 20 results (owner, four screenshots): works

Names (with the character pictures), pictures, details, gem outlines, "LOCKED: ..." names (long ones fit), and a locked
dimension with the "random level" picture. No errors; showing a level's details takes about 3 ms. Two leftovers:
- the gold star on the picture belongs to the level that sits there without the shuffle (gold on Potion Commotion, not
  beaten, on Rude Awakening's place);
- a hidden level keeps the time trial and skin texts of the level shown before.

## Round 21: the map's line, and the other checks

- **The line** under the details: "Checks: ...   Requires: ...   Items: ..." of an open level, "Requires: ..." of a locked
  one, the same text as the map's top line (`Panel.level_line`, split off from `apply_level_overlay`). A text with the
  game's icons only comes inside one of its own widgets, so the mod makes one more gem hint
  (`WidgetBlueprintLibrary:Create`, class `UI_SP_Journal_Gem_Hint_002_C`), hides its gems and puts it into the panel's
  `Overlay_Master` (the boss panel: `Overlay_MASTER`). First time the mod makes one of the game's own widgets. If it
  fails: logged once, `[journal] the text line could not be made: ...`, the rest works on.
- The chat message after pressing a locked level is gone (the owner does not see the chat there).
- The star: gold = the level clear check is done (`UI_SP_Level_Image:setStar`).
- Tape and relic: outlined like the gems (their `OutlineColor` uses the same kind of material); the relic is red while
  any of its tiers is a check to do.
- A hidden level shows no time trial text, skin or star.

## Next, owner's idea (after Level Stats)

The level preview, where you choose the normal level or N. Verted, both from the map and from Level Stats, should show
the same: outlines, checks left, what is missing. Probably `UI_SP_Map_Menu_Screen` / `UI_SP_Map_Menu_Info_002`.

## Round 21 results (owner, two screenshots): the line works, then a crash

- The line shows for open levels and locked dimensions, in the right place; a long one reaches almost the edge of the
  screen. The star, the hidden parts of a locked dimension: right.
- **Crash** at 16:32:22, 105 s after the start, while stepping quickly through the dimensions (66 highlights):
  `Pure virtual function being called`. The call list (addresses matched with the function tables in the game's .exe):
  a button is highlighted -> the blackboard's `UpdateData` -> the details panel's `updateInfo` -> fill ... ->
  a part's own `SetValue` / `SetRank` -> `PlayAnimation` -> the crash. No mod code was running at that moment.
- **Most likely cause (not proven):** too many animations started by the mod. At each highlight it called `SetValue` on
  12 gems three times (two of them delayed, so possibly in the middle of the game's own animation step), `setStar` three
  times, and asked for the details once more. Round 20 did most of this already.

## Round 22: the mod starts no animations

- The exported widgets show that those animations only switch the `Visibility` of one picture (`Overlay_Icon` of a gem,
  `Star` of the star). The mod now switches that picture itself (`Panel.fill_gem`, `Journal.draw_star`). The same on the
  map's panel, where a locked spot used `SetValue(false)` too.
- Parts of a hidden level are hidden with their opacity instead of `SetVisibility` (an invisible widget does not go on
  with its animations). Now also the tape, N. Sane Relic and colour gem.
- The details are asked for once per highlight, and only when they are those of another level: not for a level on its own
  spot, nor in a locked dimension (except on a boss's spot).
- A long line gets a smaller font (`Journal.line_font`).
- If it crashes again: the next suspect is the details call itself (`Update Level Inventory Widget`).

## Round 22 results (owner, two screenshots): no crash, two things to fix

- **No crash** in 3.5 minutes of quick switching: 715 highlights (the crash of round 21 came after 66). Gems, star and
  tape outline right.
- No line for a boss: `the text line could not be made: ... no overlay found`. The name `Overlay_MASTER` under the boss
  panel's widget tree is not found by a lookup.
- In the 11th Dimension (six levels) a long line runs over the sixth button.

## Round 23: the boss's line, and long lines beside the list (works, owner: also from the pause menu)

- The panel's Overlay is found by walking up (`GetParent`) from its skin part, which both panels have.
- A short line stays in the middle under the details. A long one is smaller and sits further right, so it starts beside
  the buttons (`Journal.line_fit`; measured: one letter is about 0.78 x the font size in pixels at 1440p).

Level Stats is done with this (rounds 1 to 23).

## Round 24: the level preview (works, owner)

- It is `UI_SP_LevelEntry_Layout_002_C` (owner's screenshots: the same screen from the map and from Level Stats), with
  the game widgets Level Stats has: gems (`Normal_001` to `006`, `Nverted_001` to `006` on each of its one or two
  buttons), tape, relic, a star on each picture. `LevelRowName` holds the level.
- `preview.lua`: gem, tape and relic outlines; star = the level clear (N. Verted button: the N. Verted clear).
- The line above the name (`IslandNameDate`, "SALTY WHARF, 1717") becomes the map's "Checks: ..." line: the map's panel
  does the same with its own, and with the shuffle that dimension is not where the level sits. So no new widget.
- Drawn after `Activate` and `List Item Selected`, and again after 250, 700 and 1300 ms (the intro takes half a second).
- The drawing shared with Level Stats is now in `details.lua`.
- Log: `[preview] 3-1: 1 button(s), 12 gems`.

## Round 25: Level Stats opens where the level is in the seed (works, owner)

Owner: it opens at the dimension a level belongs to in the game, not where the seed put it. The game takes the
dimension from the level's own key (`Get Current World Index` splits "3-1"), which it reads from a UI blackboard, and
those cannot be written from Lua. So right after `Activate` (only a fresh opening, not when backing out of the Play
choice) the mod goes to the spot you stand on, or in a level to the spot of the level being played:
`worldSelectedIndex`, `SetWorldSelectorToWorld`, `SetLevelListToWorld`, then `ActivateLevelListAndSelectCurrentLevel`
for the right button. The index counts from 0 (dimension 1 = 0).
Log: `[journal] opened at dimension 3: going to 1 (spot 1-2)`, `[journal] highlighting spot 1-2 (button 1): ok`.

Owner, later: the row of dots under the dimension's name still lit the game's own dimension (the fourth dot for
N. Sanity Island) until you moved. The dots are their own widget (`UI_SP_Journal_WorldLine`): the mod now calls its
`selectWorld(index)` too, once per opening. Log: `[journal] dot of dimension 1: ok` (works, owner).

## Round 26 (polish): a clear sent by hand opens N. Verted and the time trials (works, owner)

- The preview of a level not beaten says "Beat the NORMAL level to unlock!" and "Beat Level to Unlock Time Trials"
  (owner's screenshot): both are the game's own rule on the save's beaten flag (`bCompleted`).
- The mod wrote the server's clears into the save only at the re-sync after connecting. `Sync.enforce` (on the map, when
  something changed) now puts them in too, clears and N. Verted clears. It never takes one out. Log: `[sync] beaten on the
  server, put into the save: Booty Calls (clear)`.
- Rude Awakening and N. Sanity Peak always count as beaten in the save (the game needs it to open the map), so their
  N. Verted and time trials are open from the start. Left as it is.
- **Found on the way:** the re-sync also wrote "beaten" for the final boss when only the server said so (sent by hand,
  or another player's `!collect`), and the save scan sends the goal for a beaten final boss. Now only a clear this game
  sent itself counts for the final boss.
- **Owner's test:** it works, but the first look at the preview still said "beat the normal level", with the star already
  there. Log: the clear came at 17:13:36, the preview was opened at 17:13:41, the save was written at 17:13:42 (the mod
  looked every 10 s; the star comes straight from the server). Now a new clear or item is handled in the next 2 s step
  (`Diag.save_check` in `core.lua`; scan and write took about 5 ms together in the log).

## Polish brainstorm (owner): what to do

1. A received tape could be put back while the level preview is open (the check then missed). 2. Locks follow items that
arrive while you stand on the spot or have Level Stats open. 3. A level chosen in Level Stats but never started must not
be taken for its twin (5-3 / 5-3B share a map folder). 4. The tape looks the same in the preview from both ways in.
5. "All checks done" instead of an empty line. 8. Red and purple outlines easier to tell apart on the blue screens.
9. The line in Level Stats in the middle when there is room. 10. Level Stats in the README and the game guide.
Not done: 7, coloured dots (owner: not needed). Open: 6, the number of checks left on each button of Level Stats.

## Round 27 (polish): the logic, 1 to 4 (works, owner, except the map spot that opens: round 28)

- **1:** choosing a level in Level Stats hides its received tape for the run; an item arriving before the level loaded
  made `Sync.enforce` put it back. Round 26 made that likelier (every 2 s). Now `Diag.tape_hidden_for` names that level,
  and the save sync leaves its tape alone until the run is over or the player backed out. (From the map it was safe: from
  Enter on, the mod counts as off the map.)
- **2, map:** `Diag.lock_refresh` looks at a locked spot again every 2 s: new numbers in "Requires: ...", or, when it
  opened, the hold that is also used after a map cutscene (issue #16). Log: `[lock] node 6-3: 5-3 opened while you stand
  on it`. Not while Level Stats is over the map.
- **2, Level Stats:** `Journal.refresh` (every 2 s while open): a lock changed = the list is filled again with the
  game's own steps of round 25; anything else = the highlighted level is drawn again. Nothing new = nothing is done.
  Log: `[journal] a lock changed while open: filling the list again (...)`.
- **3:** a level started from the map forgets the one chosen in Level Stats.
- **4:** the tape picture is filled when its item was received (`Details.tape_received`), not by the save.

## Round 27 results (owner) and round 28: the open panel shows the level

- Level Stats: two passes sent while it was open, the locks followed within 2 s. Map: "1/4" became 2/4 and 3/4 in place.
- **The spot that opened kept its "Locked: Run It Bayou"** until the owner walked off and back. Log 17:38:50: the spot
  was held on its level and asked to refill (`OnLocationHovered` ok), but no `DataUpdate` followed: the panel was up
  already. (After a map cutscene the panel comes up anew, so there it works.)
- **Round 28:** `Diag.refill_panel` calls the panel's own `SetRichTextNames` and `FillGemInfo` once, then draws ours.
  Calling `DataUpdate` would not help: it reads the level from a UI blackboard. Log: `[panel] showing 5-3 on the open
  panel`.
- **The tape:** hidden at the choice (17:39:58), the level started with the tape not collected (`state 0`), and it came
  back on the map (17:40:42). The gem had arrived 4 s before the level was chosen, so "an item arrives on the preview"
  itself is covered by the automatic test only.

## Round 28 results (owner) and round 29 (experiment): Enter on the spot that opened

- The panel changes in place now (Off-Balance, 17:46:08). **Enter did nothing until the owner moved.**
- Why: Enter does not read the spot. At the arrival the game writes the spot's level on a UI blackboard
  (`map-levelRowName`; the Map screen's `get level row name from blackboard`), and that still said "Locked". The mod can
  read a blackboard, not write one. The same explains round 27: `OnLocationHovered` does not write it either.
- **Round 29:** two of the game's own steps, one after the other with 1.5 s between, and after each the blackboard is
  read: `PathToLocation(the spot you are on)`, then the spot's `Depart()` and `Arrive()`. When neither works, the panel
  says "Now open! Step off and back on to play it". Log: `[lock] Enter would start Locked, not ...: trying ...`, then
  `[lock] Enter starts ... now (after N steps)`.
- The tape (second try): hidden at the choice, `state 0` at the level start, back on the map. Good.

## Round 29 results (owner): Enter cannot be helped, a message instead

Crash Landed opened in place (17:54:59). `PathToLocation`: nothing happened. `Depart` + `Arrive`: the arrival ran again
and the camera went to the level's real spot, but Enter still did nothing. Both steps are out again. The panel shows the
level with "Now open! Step off and back on to play it" from the start (`Diag.step_off_key`, until the player walks on).
Level Stats does start the level at once. (`[lock]` lines are not in the player log, so the note's value was not seen.)

## Round 30 (polish): 5, 6, 8, 9 and 10 (works, owner)

- **5:** "All checks done" on the map, in Level Stats and on the preview, once every check the seed has there is done
  (`Panel.all_done`, gems included). Before, the line was empty.
- **8:** Level Stats and the preview have their own outline colours (`Details.colors`). The outline is added to the
  background: measured on the owner's screenshots, "to do" was (251, 104, 154), "not now" (227, 160, 251). Now pure red,
  pure green and a dark purple. The map keeps its colours.
- **9:** in a dimension with five levels or fewer the line sits in the middle of the screen, with room for a bigger
  font; The 11th Dimension (six) keeps it beside the list.
- **10:** Level Stats in the README, `HOW_IT_WORKS.md` and the game guide.
- **6** (owner: yes, please): the number of checks that can be done now stands after an open level's name in Level Stats,
  "STAY FROSTY (16)"; none left = no number. It follows while the screen is open (`Panel.checks_left`, every 2 s).
- **Enter on the spot that opened, looked at again:** every function that writes a UI blackboard takes the data as a
  struct, and our UE4SS hands a struct made in Lua over as zeros (tried on 27 Nov for the results screen, also with a
  struct the game had filled). Left, not tried: letting the game walk Crash to the next spot and back
  (`PathToLocation`, twice), or catching Enter on the map screen and opening the level through a Level Stats button.

Owner: all tests passed, and the message for Enter stays.

## Round 31 (polish, owner's idea): the colours on the map too (works, owner)

- On bright ground (The 11th Dimension's ice, owner's screenshot) the outlines of the map's panel were white: the game
  adds their colour to what is behind, and anything added to white stays white. So another colour alone cannot help.
- The map now has the pure red and green of Level Stats and a stronger purple, and the black half see-through shape the
  game draws behind every gem (`Base`) is a little larger than the outline and darker (`Panel.draw_back`).
- Level Stats and the preview keep their look.

Owner: the new colours look great. **Bosses showed a row of gems too** (The Past Unmasked): the mod drew the twelve gems
for every spot. Now the row is hidden on a boss's spot, locked or open (`no_gems` in `Diag.apply_level_overlay`), and the
next level shows it again. Works (owner).

## The N. Sane Relic test (owner, 1 Jan, a new seed): works

Hook, Line, and Sinker: received 18:41:54 and put into the save; started from Level Stats, hidden for the run at 18:42:17;
back in the save on the map at 18:42:52. Nothing was sent by mistake.

## Round 32 (polish, owner's idea): the N. Sane Relic with an outline (rounds 32 to 38: works)

- The skull in Level Stats and on the preview showed only once the relic was in the save, without an outline (the game has
  no outline picture for it). In a seed where it is a check it now always shows: in its colours when received, else dark,
  with a red / green / purple outline (`Details.nsane`).
- The outline: the skull's shadow picture gets the game's outline material with the skull as its shape, slightly larger.
- In a seed without N. Sane Relics nothing changes. Should it fail: `N. Sane relic FAILED: ...` in the `[journal]` or
  `[preview]` line.

Owner (screenshot): the outline works but looks weird: one larger skull behind the skull gives a line that is thick in
some places and missing in others. Wanted: exactly the style of the tape, or none. **Round 33:** eight skull shapes, each
moved 4 units in another direction, give a thin even line; a relic not received is only its dark shape, like the empty
tape. Tried first as a mock-up on the owner's screenshot.

Owner (three screenshots): looks great, but the line could be thicker, the purple one cannot be seen (Bears Repeating),
and the skull appears with a weird animation on the preview. **Round 34:** the eight are moved 7.5 instead of 4.3, and the
purple is twice as strong. The preview hides the skull of a relic that is not in the save with an animation (`NsaneOFF`,
about 5 s long) that hides it again in every frame, while the mod showed it at 0, 250, 700 and 1300 ms: it is stopped now
(`StopAnimation`, only while it plays).

Owner: much better, the red one looks great; the purple still looks off (it fades from pink at the skull to nothing), and
the skull bounces a little. **Round 35:**
- The outlines' materials add their colour, so eight layers of a colour that is not full get brighter where they overlap.
  `UI_TFB_Blue` is the same material but paints (`BLEND_Translucent`): with it all three colours are even. It may not be
  loaded: then `LoadAsset`, else the old one. Log: `[details] N. Sane relic: its outline paints`.
- The skull's own endless up and down (`Loop`) is stopped: an empty tape stands still too. The preview is also drawn at
  16, 33, 66 and 120 ms, in case the game hides the skull a few frames after the first drawing (the row then jumps).

Owner (screenshot): the lines look much worse, and on the preview the skull comes up before the rest. **Why:** the outlines'
material (and so `UI_TFB_Blue`) multiplies its colour with the colours of the picture. The skull's picture is colourful
with a black border: purple horns, an orange lower half. Painted, the border even covers the line. Pure red and green
survive that, a mixed colour cannot. **Round 36:**
- The eight shapes use `UI_MC_Number_Depth_C10_C10_0` (the back of the counters' digits): it paints, its colour does not go
  through the picture, which only gives the shape. Same colours as the gems on the screen; moved 4.5 instead of 7.5, as the
  black border now counts as shape. Log: `[details] N. Sane relic: its outline paints`.
- The preview fades its lower row in 0.27 to 0.4 s after it opens (`Intro`), but the mod showed the skull at once. It is now
  hidden with its place kept until 0.3 s, and hidden again when the preview closes.

Owner: terrible, for all three colours; go back to the look of round 34 and fix only the purple. **Round 37:**
- Red and green are again as in round 34 (the outlines' material, moved 7.5). The timing on the preview stays.
- Worked out from the round 34 screenshots: with that material no mixed purple can come out even (the skull's picture has
  almost no blue in its lower half). So the purple needs something else. Three to compare, for one round
  (`Details.nsane_try`), on the locked levels of Mosquito Marsh in the owner's seed: Bears Repeating = the digits' material,
  now also moved 7.5 (at 4.5 the black border may have covered most of the line: a guess, there is no screenshot of it);
  Rock Blocked = full red and blue with the outlines' material (a bright pink, about as even as the red); A Real Grind = no line.

Owner: the preview is fine now; Rock Blocked (pink) looks best, can it be a bit darker? **Round 38:** less of both colours
would make the line patchy again. Worked out from the screenshots: with the blue left far above full and only the red turned
down, the pink becomes a purple and the line stays nearly even. The digits' material is gone again. Three strengths of red
to compare (`Details.nsane_try`): Bears Repeating 0.3, Rock Blocked 0.12, A Real Grind 0.06.

Owner: Rock Blocked (0.12) is the best. It is now the purple of every locked level; the other two are gone.

## Round 39 (owner, before the code review): four things (all work, 1 since round 40)

1. **"Level Stats" becomes "Tracker"** on the button of the map's menu and of the pause menu. Both are lists of the same
   buttons; the button with the action `...Journal` gets its text in its data (`label`, with `label string` emptied) and
   on screen. Written when the menu is made and each time it opens, only in a seed. Log: `[menu] ...: the Level Stats
   button says TRACKER`. In the docs the panel at the top right of the map, called "the tracker" until now, is "the items
   panel".
2. **The line in the Tracker and the preview** does not name the tape and the N. Sane Relic under "Checks:" any more: both
   have a picture there. The map's line stays as it was. Kept: the level clear (its picture is the star, which has no
   red / green), the N. Verted clear (no picture in the Tracker) and the relics (one outline for all tiers, the line says
   which). "Items:" can still name them: that is what lies behind the checks, not the checks.
3. **"N. Sane Relic"** is spelled as the item is everywhere (docs, option texts, log); "N. Sane relic" and "N. Sanely
   Perfect relic" are gone. The items, checks and option names already had it.
4. **The documents** checked against the code, this branch and the patches before it. Missing until now: the Tracker and
   the preview in DESIGN and FINDING_HOOKS, checks kept until the level is open, effects that wait in a vehicle (1.0.2),
   the gem backup (1.0.1), what purple means on a locked level, how to update (setup guide).

**After the code review: check every document again** (owner's reminder; also on the roadmap).

## Round 39 results (owner) and round 40: the name

The line (map, Tracker, preview) works. The button still said LEVEL STATS in both menus: no error, no log line. The mod
looked for the button by reading its data, and round 3 already found that `GetStringValue` gives garbage. Also missed: the
prompt at the bottom right of the map says LEVEL STATS too. **Round 40:**
- The button is found by the text it shows. Should it not be found: `[menu] ... no Level Stats button: <all texts>`.
- The map's prompt (`UI_SP_Footer_Item_C`) is renamed when the game sets its text (`LabelUpdated`).
- Log: `[menu] UI_SP_Map_Menu_Screen_C: LEVEL STATS is now TRACKER` and `[menu] the prompt says TRACKER`.
- "Update the documents" is now a step of every branch, before and after the code review (owner; roadmap and CLAUDE.md).

Owner: all works, in both menus and on the map's prompt. Everything planned for this branch is built and tested; next is
the code review.

The log (19:47 to 19:48) shows all three renamed. Its line `no Level Stats button: Rich Text Example, ...` is harmless: the
game makes the pause menu with the level, before its buttons have their texts; the name is written when it opens.

## The code review (owner, 1 Jan): two reports, checked against the code

Report A (R1 to R11) and report B (CR-01 to CR-20, T-, S-, D-). Neither found a fault in the fix of #20; most findings are
older code. Checked before planning: ninpalk's zip on #20 holds no password; "tapes only" seeds failed 22 of 60 (defaults 0
of 60).

**Owner's answers:** a level can be replayed from the results screen without the map (so CR-11 is real); a Nitro Countdown
waits while Crash is on a vehicle; deaths made while not connected count as one; a second client closes itself; all six
rounds go into 1.0.3.

1. [x] **The client:** no password in logs and zips (CR-01), DeathLink off again (CR-02), no freeze when changing the server
   (CR-04), failed writes tried again (CR-09 = R2, CR-17, CR-18.3), offline deaths as one (CR-13), tests on Archipelago's
   own client (T-02).
2. [x] **The mod's logic:** one failing item does not stop the rest (CR-08), failed save writes logged and tried again (CR-10
   = R11), Enter on a locked spot without side effects (CR-15), "Items:" after connecting (CR-16), the preview stays up to
   date while open (R3), small ones (CR-18.1, CR-18.2, R4, R5, R6, R8).
3. [x] **Crash safety:** the five places that keep a game object across a delay (CR-05), the tape by name (CR-14).
4. [x] **Two clients at once** (CR-03).
5. [x] **Vehicles and replays:** effects that never end (CR-06), the Nitro timer (CR-07), the N. Sane Relic on a replay
   (CR-11).
6. [x] **No game test:** "tapes only" (CR-12), `real_generate.py` (T-01), comments (D-01 to D-06), the GitHub checks twice
   (T-06), a test for the Tracker's tables (R9).

**Later, a clean-up branch of its own:** S-01 to S-07 and R10, T-03 to T-05, CR-18.4, CR-18.5, CR-19, CR-20,
`start_inventory_from_pool`. **Not done:** R7 (never seen, a second try could hook twice). R1 was no bug
(looked at in the game, round 2).

## Review round 1: the client (works, owner)

- **Password:** a slot link (`archipelago://slot:password@host`) pasted into F1 or `/connect` is split at once
  (`split_login`), so Archipelago's own log line has no login either; the mod's log and feed leave it out; and the zip
  cleans every log and the feed again, also of the password itself (not "None" and not shorter than 4 letters).
- **DeathLink** is switched on or off at every connect, and a death that arrives in a seed without it is ignored.
- **Changing the server** runs beside the client's loop, so `status.txt` goes on and says "connecting". An attempt without an
  answer is given up at once instead of waited for. Of several requests only the newest connects.
- **inbox.txt** is written again every 0.5 s until it works; the error is logged once. A reconnect whose files cannot be
  written forgets all the same what the last connection had sent. A connect request that cannot be read is kept.
- **Deaths** made while not connected go out as one.
- New: `worlds/crash4/test/test_client.py` runs the client on Archipelago's real `CommonClient` (also on GitHub).

Owner: all works. Checked: no `testpass` in either zip or the game's log; from a server that never answers back to the
right one took a second; the status said "Connecting...", then "the server didn't answer in time".

## Review round 2: the mod's logic (works, owner)

- **The inbox** is read whole first (`AP.received`, `AP.server`), then the new items and the DeathLink run, each on its own:
  one that fails is logged (`item ... FAILED`) and the rest still counts. A new seed also forgets the old one's settings.
- **The save** (`Sync.enforce`) says what could not be read or written; `Diag.save_check` tries again in the next steps, 5
  times (`[sync] could not be put into the save, try 1 of 5: ...`). Not possible yet (the re-sync comes first) is looked at
  again without counting.
- **Enter on a locked spot** the arrival missed: the lock is looked at before anything else, so no tape is hidden and the
  level is not taken for the one played.
- **The map's panel** is drawn again when its line changes (the items behind the checks can arrive after the panel).
- **The preview** is looked at every 2 s while open, like the Tracker (`[preview] ... changed while open: drawn again`).
- **The Tracker:** delayed drawing stops when another button is highlighted or the list is filled again; a line that could not
  be made is given up for its own panel only; a gap in the list leaves it alone.
- **Which level is played:** a level whose folder cannot be read is not known (all ~150 level loads in our logs had one). A
  finish line that says "None" counts as without a name.

Owner's test, and what the log said:

- **A received gem of a locked level was drawn empty** (Tracker and map). It was in the save; locked levels were drawn empty
  on purpose. Now filled = its item was received, locked or not. Only a level of a locked dimension stays empty: a filled
  gem would tell which level it is.
- **A gem that arrived during a level was not filled in the pause menu's Tracker:** the gems were read from the save, which
  gets items on the map only. Now they are read from the received items (`Details.has_gem`), as the tape already was.
  A limit: of an N. Verted gem only the picture inside the game's own filling can be reached, so one that arrives during
  a level can stay empty until the map.
- **The map's panel kept the old name** ("Hook, Line, and Sinker" on N. Sanity Peak; Enter was right). Old, not from this
  round. N. Sanity Peak's own spot is 1-2, and the seed put it on 1-1. Leaving 1-2, the game goes to the name of that spot's
  own level while the panel fades out (the mod puts the old one back, `Panel.keep_outro_title`). On arriving at 1-1 it is at
  that level already, so it does not fill the panel again (no `DataUpdate` after the arrival in the log). Now the mod
  notices that the old name is still there and calls the panel's own name step once (`Panel.fix_kept_title`; log
  `[name] the panel still says ...: writing the name of ...`).
- **A boss in a locked dimension** had the right text in the right place (so R1 is no bug), but a level's gems. Now none, as
  on the map.
- The preview followed what arrived (`[preview] 3-2 changed while open: drawn again`).

All four fixes tested by the owner: they work.

## Review round 3: crash safety (works, owner)

The rule: never keep a game object between uses, keep its name and look it up again. These places still kept one across a
delay, where a quick restart or Quit to Map can delete it:

- **The level's tape** (`core.lua`, 4 s): noted by name in `Diag.tapes`, and read by that name at the end of the level. No
  more search through all tapes, which could also hand out those of a level being taken down (CR-14). Log:
  `[results] tape at level start: state 0 (<name of the tape>)`.
- **The game flow** (`core.lua`, 300 ms): its name is read at once.
- **The level screen** (`ui_common.lua`, 1 s): found again by name; one that is gone is left alone
  (`[ui] level screen #n is gone before it was taken`).
- **Crash** (`effects.lua`: Shrink, Grow, Low Gravity 10 s; Invincibility 60 s; Nitro 30 s): what is kept is a text, his
  place in memory and his name (`Effects.who`). When an effect ends, the player of that moment is used, if he is still the
  same one.
- **The save manager** (`map_shuffle.lua`, unlocking all levels of a new save): asked for at each step.
- The log line of the name fix had a tag the log always leaves out; now `[name] ...`.

Owner: all works, no crash. The log: each effect on and over, Grow cut off by two restarts and a Quit to Map, Off Beat's tape
found by name and sent (`state 2 (at level start 0)`).

### Stutter at each level start (owner's remark; better, owner)

"A lot of dropped frames" on entering levels and back on the map while entering and quitting quickly. From the log: each level
start looked up about seven names, each a freeze of 0.1 to 0.2 s (1.3 to 1.8 s in all), more after every restart. Old: the
logs of 18 December have the same, up to 1.3 s. Round 3 had added one (the level screen's name). Now:

- **The player's controller, his state, the lives and Wumpa rules, the game state:** asked from the game on every use
  (`Effects.cached`, its third parameter), no name needed: four lookups less. Also safer: nothing is remembered.
- **The level screen:** one name instead of three (`U.host_of_screen`).
- **The map's widget tree:** from the overlay (`GetOuter`), one lookup less at each map load.
- **Names that are gone:** a miss costs 40 ms each time, and the message feed asked up to 16 times a second while a level
  restarted. A slow miss is now not repeated for 5 s.
- Developer log: 200 slow lookups instead of 40 (the 40 were used up before the part that stuttered).

Proof in the log: `names looked up once (none needed)` and one slow lookup of the level screen per level.

Owner: better. The log: 0.35 to 0.8 s per level start, before 1.3 s and more. What was left: the level's game flow (0.2 to
0.34 s) and the tape (0.13 to 0.34 s, added by round 3) at the 4 s. Both are now looked up once 0.3 s after the level's game
flow is made, behind the loading screen. Also: after Quit to Map the feed asked for a line on the old level screen (0.2 s).

## Review round 4: two clients at once (works, owner)

Two clients send every check twice, overwrite each other's status and take each other's messages. It happened with `/restart`
or Connect in the ~12 s in which the launcher is still starting the client (the status said "Offline: ... type /restart").

- **The client** (`one_client.py`): holds a lock on `client.lock` while it runs (Windows lets go of it by itself, also after a
  crash). A second one waits a little, as the first may just be closing (5 s, 15 s when the game started it), then closes
  itself. Opened by the player it shows a message; opened with a slot link it passes the link on to the running client
  first (as the connect box does), so clicking a link on the website still works while the game runs.
- **The game** (`ui_status.lua`): a client it started counts as starting until it reports, 45 s at most. The status says
  "Starting..."; `/restart` answers "The client is still starting, one moment..."; Connect hands its details to the client that is
  starting.

Owner: a second client opened from the launcher says so and closes; `/restart` works. "Starting..." was over before he was on
the map; the log has it twice (game start, `/restart`). `/restart` while starting: only in the tests.

## Review round 5: vehicles and replays (works, owner)

- **Shrink, Grow, Low Gravity ending on a vehicle (CR-06):** the player is the vehicle then, so the mod took it for another
  level, undid nothing and forgot it: Crash stayed small (or slow to fall) for the rest of the level. Now it looks again every
  second and undoes it once he is off. Log: `over, but Crash is riding: undone once he is off`.
- **The Nitro Countdown on a vehicle (CR-07, owner: it waits):** it used to stop ("new screen in the same level?"). Now the
  time stands still and the timer is hidden; off the vehicle it goes on. Crates broken while riding count, otherwise
  fewer could be left than it needs. Log: `Crash is riding: it waits (n s left)`, `Crash is off it: it goes on (n s left)`.
- **A level played again from the results screen (CR-11):** the N. Sane Relic is found by comparing the save before and after
  the run; the "before" was noted on Enter on the map only, and used up by the first finish. Now noted again. Log: an
  `[nsane]` line after the second finish too.

Owner, in Hit the Road: works. The log: Grow over while riding, undone once off; the Nitro waited at 30 s and was defused during
the ride by 11 crates; after playing the level again from the results screen, an `[nsane]` line for the second finish.

## Review round 6: no game test

- **"Tapes only" seeds (CR-12):** when no kind of token can reach 2 at that point of the map, the level now has no lock (it got
  one of 2, more than the checks so far can hold). Failed seeds: 22 of 60 before, 1 of 60 now. The locks of 180 seeds with
  default, easy and extreme settings are the same as before, one by one.
- **`tools/real_generate.py` (T-01):** the APQuest player was only in the first seed of a set; now in all. "Tapes only" added.
- **GitHub checks (T-06):** on pull requests and on `main` only, so no longer twice, and allowed to read only.
- **The Tracker's own tables (R9):** `tests/test_tracker_tables.py` compares them with `data.py` and `docs/GAME_DATA.md`. They
  agreed.
- **Comments (D-01 to D-04):** broken sentences, wrong key names, headings that no longer exist, review numbers.

Owner: the Nitro Countdown keeps waiting on a vehicle (easy to defuse in Hit the Road, but fair where there are no crates).

## The documents, after the code review

All checked against the six rounds. Changed: HOW_IT_WORKS, the setup guide, DESIGN, DEVELOPMENT, FINDING_HOOKS, the
roadmap (with a clean-up branch), the release notes for 1.0.3, the version. Nothing to change: README, the game page,
GAME_DATA, CLAUDE.
