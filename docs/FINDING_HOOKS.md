# How the mod reads and changes the game

What works for reading and changing Crash Bandicoot 4 from a UE4SS Lua mod, and what does not. Each branch file in
`docs/branches/` has the full story of how a finding was made.

## Rules learnt the hard way

**Hooks**
- Hooks only fire for functions the game calls through Blueprints (ProcessEvent). Many native functions never fire,
  e.g. the save manager's `Set...` functions, which the game calls from C++. Test a new hook with a log line first.
- Never declare more hook parameters than the function has: it corrupts memory. `function(self)` is always safe.
- Never hook a function that a Blueprint menu calls: hooking `LavaSaveManager:SetRewardUnLocked` crashes the skins
  menu (found by switching hooks off one group at a time).
- Never hook functions with FText parameters (e.g. `ScrambleToNewTextIfDifferent`): slow and noisy.
- **When a hook runs:** for the game's own C++ functions (`/Script/...`, `Registered native hook` in the log) it runs
  BEFORE the function; for Blueprint functions (`Registered script hook`) it runs AFTER. So changing what a Blueprint
  function was given, in its hook, is too late (the Journal's `on launch level`, #20).
- A hook that runs before a call cannot cancel it, and changing a Blueprint hook's return value does nothing.
- The pause menu's `LavaGameFlowState_Menu:OnQuitToMapSelected / OnRestartSelected` hook fine but never fire.

**Game objects**
- **Never keep a game object between uses: keep its name and look it up again** (`U.find(path)` in `util.lua`,
  a direct lookup by name). The game deletes a level's objects when you leave it; reading a kept one crashed inside
  UE4SS (`UE4SS+87a0d4` in the crash report). Asking a deleted object `IsValid()` can itself crash, while a lookup by
  name simply returns nothing.
  **One exception:** the shuffle list in `map_shuffle.lua` keeps the map's 43 spots while the map is open, because 43
  first lookups by name would take seconds. It is dropped, without asking the spots anything, the moment a level or a menu
  starts (`Diag.forget_map_objects`). `tests/test_searches.py` deletes the map in the scripted visit and checks this.
- Two copies of one object are never `==`: compare `GetAddress()`. To know later whether the player is still the same
  one, keep his address and name as a text (`Effects.who`): a new object can get a deleted one's address.
- **The first lookup of a new name is slow**: 140-210 ms for a widget the mod has just made on the map screen, about
  57 ms for a widget inside a game panel, 20-170 ms for a level's objects (more after a level restart, up to ~500 ms,
  as the old copies pile up until the game clears them); later lookups of the same name are fast. So ask for as few
  names as possible: **what the game hands out itself needs no name and costs nothing** (from the level's game flow:
  `GetPlayerController`, then `.PlayerState`, `GetGameState`, its `ActiveObjectRules`; a widget's `GetOuter()` is its
  tree). The level's end-of-level object is in that list too (0 ms; by its name 0.2-0.4 s on the results screen). What is
  left is looked up once behind the loading screen (0.3 s after the game flow is made), not when it is
  first needed.
- **A name that is not found costs 35-45 ms every time**, so `U.find` does not repeat a slow miss for 5 s. Seen
  as high as 319 ms (the tape of the try before a restart), so names of a level that is gone are forgotten at once.
- A widget the mod uses again is kept together with the name of the screen part it lives in, its guard
  (`U.keep(widget, guard)`, `U.named(t, guard)`): it is handed out only while the guard is still found, and forgotten
  when the mod takes it off (`U.drop`) or the game flow changes (`U.drop_all`).
- `FindAllOf` / `FindFirstOf` search every object: fine once per map, felt as a hitch on every UI change and in levels.
  Find a screen place once per map or level and keep its name.
- **Several copies of one object can be alive at once** after a level restart (e.g. the Time Trial rules: the current
  run's 96.83 s next to an old 317.02 s). `FindAllOf` returns them all: take the one a hook ran on (`self`, kept by
  name), never the biggest or the first.

**Never**
- Call `DataTableFunctionLibrary:GetDataTableRowNames` (crash).
- Bind F10 (a Windows system key) or Ctrl+R (reloads every UE4SS mod when `EnableHotReloadSystem = 1`).
- Set `bUseUObjectArrayCache = false` in UE4SS's settings: `FindAllOf` then also returns objects being deleted, and the
  game crashed twice on a restart or Quit to Map just after a level had loaded.
- Ship UE4SS's debug window switched on but hidden (`GuiConsoleEnabled = 1`, `GuiConsoleVisible = 0`, UE4SS's
  default): every level load and restart took ~40 s instead of ~10 s. Off (`GuiConsoleEnabled = 0`) or shown is fast.
- Write the results screen's values (`TfbUIBlackboard:UpdateData`): it never works from Lua.

**Testing**
- One risky change per test round, with a log line that proves it worked, then play-test.
- `UE4SS.log` is wiped when the game starts again: read it before restarting after a crash.
- The game's crash reports are in `%LOCALAPPDATA%\CrashBandicoot4\Saved\Crashes\*\CrashContext.runtime-xml`
  (`ErrorMessage`, `PCallStack`): frames in `UE4SS` mean the mod touched something; only game frames usually mean a
  widget the game had already freed.

## The world map

- All 53 map spots are `BP_MapLocation_C`: 28 normal levels, 5 bosses, the B levels and 10 flashback spots
  (`FBNode_01..10`, which open the tape menu and are left alone).
- **Walking while locked:** set `bUnlocked = true` on every `LavaOverlandMapPath`. The game has no lock check on Enter.
- **Blocking a locked level (the blank-target trick):** the map reads the spot's `TargetLevel` once on arrival.
  Pointing it at a missing row (`"Locked"`) makes Enter do nothing; walking is unaffected. Works on bosses and B
  levels too. Did not work: `bUnlocked = false` or `bActive = false` on the spot, the save's `bUnlocked`,
  `SetPlayerControlsEnabled(false)`, cancelling `LevelSelect` from a hook.
- **The shuffle:** writing `node.TargetLevel.RowName` changes the level shown and loaded, but only if written before
  you arrive (at the arrival the game notes the level on a UI blackboard, key `map-levelRowName`; the panel and Enter
  use that note). Did not renew the note while you stand there: `OnLocationHovered`, `PathToLocation` to the same
  spot, the spot's `Depart()` + `Arrive()` (moves the camera). Spots rest on their real levels; on
  `BP_L111_CameraInfluencer_C:ArrivedAtLocation` the spot gets its shuffled level and about 600 ms later its real one
  back, so the panel and the loader see the shuffled level and the camera the real one. **A map cutscene**
  (`Arrive...`, `Forward_...`, class `OLMap_CinematicController_C`) makes the game read the spot when the cutscene
  ends, after that window: so when one ends, the spot you stand on holds its shuffled level until you leave and is
  asked to fill the panel again (`OnLocationHovered`). Did not work: hooking `LavaGameFlow:LoadLevel` (never called;
  calling it crashes), the engine's `OpenLevel` / `LoadStreamLevel` (crash).
- **The map can open late ("slow start"):** after some levels and on a loaded save, the game opens the map's spots and
  paths seconds after the map object exists. If the mod opens them first, the game finds them already open and draws
  no routes. The mod waits until the game has opened most spots itself (`open_when_game_ready` in
  `map_setup.lua`), and holds the shuffled levels until the game has placed the player.
- **The camera:** after a map load the mod tells the camera which spot you stand on; it must search all spots (bosses
  are not shuffled). The paths' "unlocked" event moves the camera.
- `PreArrive(false)` reveals the island of a spot being arrived at; `SetLevelUnocked(level, true)` (sic) marks a level
  unlocked in the save (about 28 ms).

## The level panel

- The live panel is `UI_SP_Map_Level_Info_C` with `Crash_C_` in its path; other characters' levels use another panel,
  so draw on the panel the game's `DataUpdate` hands over.
- Big title: the `levelName` wrapper; top line: the `WorldName` wrapper (rich text, can draw icons); both through
  `SetTextAndRebuild(FText(..))`. Always pass an FText: a plain Lua string crashed the game.
- Icons in rich text: `<img id="Gem"/>`. Known ids: Gem, GemNverted, RelicT1/T2/T3, TFB, VHS, Nsane, WUMPA, Crash,
  Coco, Cortex, Dingo, Tawna, BERRY, Crate, TimeTrials, Death. Masks have none, and the icon table cannot be changed
  from Lua.
- **Outlines:** all of the game's outline pictures are one material (`UI_MC_Gradient_C6_C5_Container`) with a picture
  for its shape (texture parameter `Alpha`), ADDED to what is behind (nothing shows on white). Its colour is
  multiplied with the picture's own, so on a colourful picture only full colours come out even (a purple: a blue far
  above full and a little red). Tried for the N. Sane Relic and looked worse: `UI_TFB_Blue` (the same one, but
  paints) and `UI_MC_Number_Depth_C10_C10_0` (the back of the counters' digits). Any picture can be a shape:
  `Image:SetBrushFromMaterial(<an outline material>)`, then `GetDynamicMaterial():SetTextureParameterValue("Alpha",
  ...)`.
- An image's colour: write `ColorAndOpacity.R/G/B`, then `SetOpacity(a)`, which hands the whole colour on.
- Useful panel hooks: `DataUpdate`, `SetRichTextNames`, `PlayIntro`, `PlayIntroSubtitle`, `PlayOutro`.
- Compare with the widget's real text before writing (the game overwrites it); delayed callbacks check
  `Diag.node_gen`, so old text does not come back after you moved on. With nothing to say the top line is written empty
  (otherwise the game's placeholder "Island Name" shows).
- A panel that is open is not refilled by the spot: the game's own `SetRichTextNames` and `FillGemInfo`, once each, show
  another level in it.
- **It is not refilled either when it is at the level already.** While the panel fades out, the game goes to the
  level of the spot's own name; arriving at a spot the seed gave that very level, nothing changes for the game (no
  `DataUpdate`), and an old name put back for the fade-out stays. So the mod calls `SetRichTextNames` itself then
  (`Panel.fix_kept_title`).

## Level Stats (the Tracker) and the level preview

- **The screens:** Level Stats is the Journal, `UI_SP_Journal_Screen_C` (made with the map and in levels); the preview
  is `UI_SP_LevelEntry_Layout_002_C`. Blueprint classes are only known once loaded: the new-widget notice gives the
  first one, and the hooks are set 200 ms later by the class's own path.
- **The list:** `PopulateLevelList` has run = the buttons are filled. A button's level is its place in the list
  (`GetUIListItemFromIndex(i)`, `GetItemFromIndex(i)`); asking the button for its level does not work, and reading the
  items in other ways crashed.
- **A button's data** (`TfbListItemData`): `levelRowName` = the level it starts, `buttonAction` = the event it sends,
  `label` = its text, `label string` = the name of a text of the game instead. Setting them with `SetStringValue`
  changes the button, before it is pressed. So a locked level's button gets an event nobody listens to. Too late: the
  hook on `on launch level` (it runs after). The shown text is written on top (`RichText`, `RichText_HL`).
- **The menus** (`UI_SP_Map_Menu_Screen_C`, `UI_SP_Pause_Screen_C`) have the same kind of list; their buttons
  (`UI_GEM_Button_Small_C`) show `LabelBase` and `LabelHL`. Find a button by that text: reading its data
  (`GetStringValue`) gives garbage, without an error.
- **The prompts** at the bottom of a screen are `UI_SP_Footer_Item_C` (`TextBlock`); `LabelUpdated` runs each time the
  text was set.
- **The details** of another level: `Update Level Inventory Widget(level)`. Going to a dimension (counted from 0):
  `SetWorldSelectorToWorld`, `SetLevelListToWorld`, and for the dots `UI_SP_Journal_WorldLine:selectWorld`.
- **The progress** is read from the save when the screen is made: `GetAllLevelProgression()` reads it again.
- **The preview** shows or hides its skull with an animation that runs for 5 seconds and sets it again in every frame:
  `StopAnimation` once. Its `Intro` fades the lower row in between 0.27 and 0.4 s.
- **Which level is being played:** the game flow names the map folder (`docs/GAME_DATA.md`), but an A and a B level
  share one, so the choice made in the screen is remembered as well. Playing a level again from the results screen
  makes a new game flow too, without the map in between.

## Reading the game (checks)

| What | How |
|---|---|
| Level finished | the finish-line actor (`LavaLevelEnd`, seen with `NotifyOnNewObject`): `LevelEnded` turns true; plus the hook `ObjectRules_SPEndOfLevel:OnEndTriggered` (fires at every finish) |
| Gems of this run | the results blackboard `FrontendBlackboard`, keys `hasWumpaGem1..3`, `hasCratesGem`, `hasDeathsGem`, `hasAllCollectibles` (0/1), read only after `OnEndTriggered` ran in this level (there is no reset at level start). Sometimes it cannot be read at all; then the end-of-level object's getters (`ObjectRules_SPEndOfLevel:GetHas...Gem`, the object the hook ran on), which agreed every time both were read. Not after a Time Trial run. Not yet checked: N. Verted runs, and gems already received as items |
| Flashback tape | the level's `LavaFlashbackCollectible` (its name noted with `NotifyOnNewObject`, no search): `GetCurrentFlashbackCollectibleState()` (0 collectable, 1 not, 2 collected) at start and end |
| Time Trial relic | hook `ObjectRules_TimeAttack:CompletedTimeAttack` (start / restart: `SetTimeTrialStartTime`), then `GetTimeTrialSaveTime()` on the object that hook ran on = the run's time, compared with the goal times (`D.relic_times`). A Gold run sends Sapphire and Gold. Picking up the clock and dying cancels the trial, so there is no level-end fallback |
| N. Sane Relic | the save flag `bHasNSaneSkull`: off at the level's start (Enter, or played again from the results screen), on after the finish = earned now |
| Boss clears | bosses have no finish line: the level watch sees the save's completed flag switch on during the visit |
| Level clears, save state | `LavaSaveManager:GetLevelCompletionData(key)` (one record per save key, e.g. `2-1`, `3-1B`, `4-BOSS`). The save's `TimeTrialRelic` is -1 none, 0 Sapphire, 1 Gold, 2 Platinum, 3 Developer; `TimeTrialTime` the best time |
| Death | hook `ObjectRules_PlayerDeaths:OnPlayerDied` (once per death). `LavaGameMode:GameEvent_PlayerDied` never fires. The server sends a DeathLink back to its sender too: the client ignores its own slot's deaths |
| N. Verted unlocked | `LavaLevelTableFunctions:IsAnyBZModeUnlocked()` |
| Crates broken | `LavaGameState:GetScoredCrateCount()` / `GetTotalCrateCount()`; stays 0 in a time trial |
| Time frozen in a time trial | the level's `ObjectRules_TimeAttack:GetTotalTimeTrialPauseTime()` (each time crate adds 1-3 s) |

A tape or N. Sane Relic already received, whose check is still to do, is hidden in the save for the run and put back
on the map.

## Changing the game (items)

| What | How |
|---|---|
| Collectibles in the save | `SetHasGem`, `SetHasVHSFlashbackCollectible`, `SetHasNSaneSkull`, `SetTimeTrialRelic(key, tier)`, `SetLevelComplete` |
| Lives (Extra Life, Lose a Life) | the level's own `ObjectRules_SPPlayerLives` (pick it by Crash's level path: leftover copies sit in `/Engine/Transient`): `UpdatePlayerLives(pc, n, false)` then `UpdateUI(pc, false)` redraws at once. Retro mode only (Modern mode has no lives). `SetPlayerLivesToDefault` changes the value but never the counter |
| Wumpa | `LavaPlayerState:AddWumpa(n)`, then `ObjectRules_Wumpa:UpdateUI(pc, pawn, pawn, 0)` redraws |
| Aku Aku | `LavaMaskManagerFunctionLibrary:GrantAkuAkuMask(char, level, show)` (0-3; 3 = invincible, the game ends it), `RemoveAllAkuMasks`, `GetAkuMaskPowerLevel`. Read the level back: while riding a vehicle the controller's pawn is the mount (`BP_CL13389_BallMount_C`), the call "works" and nothing changes (#18). So every effect on Crash waits while the pawn's class names a vehicle (`Effects.VEHICLE_CLASSES`), and one that ends during the ride is undone after it |
| Size, speed, gravity | `pawn:SetActorScale3D`, `CharacterMovement.MaxWalkSpeed` (250 normal), `CharacterMovement.GravityScale`: every character |
| On-screen timer | `LavaUIFunctionLibrary:HudTimerShow(world, secs, format)` (format 4 = seconds.tenths, 0 = M:SS), `HudTimerUpdateTime` (does not count by itself), `HudTimerHide`; in a time trial it is the trial's clock |
| Triple spin | `LavaSaveManager:SetTripleSpinUnlockStatus(on, false)` works at once (reading it back right after still gives the old value) |
| N. Verted on / off | `Default__LavaGameSettings.BZUnlockLevel.RowName`: a missing row blocks it, "1-1" opens it at once |
| Kill Crash (DeathLink, Nitro Countdown) | `TfbCombatFunctionLibrary.KillPlayer(pc, pawn, pawn, DT_NitroDamage_C)` (`/CharacterCommon/Data/DT_NitroDamage.DT_NitroDamage_C`). Did not work: the console's `KillMe` (not in the release build), `ApplyMaxDamage` / `SetActorHealth(0)` (Crash has no health), `DT_FallToDeath` |

## Drawing on screen (in-game UI)

| What | How |
|---|---|
| Where widgets show | only inside an **Overlay** panel: the map's `UI_SP_Map_Screen_C` `Overlay_Button_Bottom_Left` / `_Right`, in levels the root Overlay of `UI_SP_HUD_Screen_PC_C`. A CanvasPanel or a screen of our own never draws them |
| Text | `UMG.TextBlock`; colour written in place (`tb.ColorAndOpacity.SpecifiedColor.R = ...`; a new table arrives as zeros), font `UI_Body_Font` via `tb.Font.FontObject` / `tb.Font.Size` |
| Pictures | `UMG.Image`, `SetBrushFromTexture(tex, false)`, size `img.Brush.ImageSize.X/Y`, faded `SetRenderOpacity(0.3)` |
| A texture the screen has not loaded | look it up by name, else UE4SS `LoadAsset(path)` (on the game thread) |
| Typing in game | `UMG.EditableTextBox` in an Overlay; `SetKeyboardFocus()`, `SetUserFocus(pc)`, then `Default__WidgetBlueprintLibrary:SetInputMode_UIOnlyEx(pc, box, 0)` so the game ignores the keys; back with `SetInputMode_GameOnly(pc)`. Enter keeps the text and drops the focus. Read with `box:GetText():ToString()` |
| Buttons | Lua cannot receive a Button's OnClicked event; watch it every 50 ms instead: `IsPressed()` going from true to false, or the button taking the keyboard focus. Count a click once (500 ms), as Enter on a focused button also triggers it |
| Text with the game's icons | make one of the game's own widgets that holds such a text: `Default__WidgetBlueprintLibrary:Create(screen, class, player controller)`, e.g. the gem hint `UI_SP_Journal_Gem_Hint_002_C` (`HintText`), and put it into an Overlay |
| The game's animations | never start one from the mod again and again (a widget's own `SetValue`, `setStar`, `PlayAnimation`): Level Stats crashed in `PlayAnimation` ("Pure virtual function being called") after two minutes. Most of them only change the `Visibility` of one picture (the exported widget says which): change that, or hide a whole part with `SetRenderOpacity(0)` |
| Limits | colours only darken (no white tint); too many widgets (about 150 extra) hid the map's paths |

**Screens that go away**
- **Never draw on a finished level's screen.** From the finish line on, the level's screen is on its way out; feed
  lines drawn on it as the game freed it crashed the game. The finish line marks the level as over: the feed, the
  status marker and the F1 / F2 boxes let go of that screen untouched, and the lines wait for the map.
- **Level restarts** make a new game flow first and a new level screen (`UI_SP_HUD_Screen_PC_C`) seconds later, with
  no "game flow created" event for the screen, and free what was drawn on the old one. The old screen is forgotten the
  moment any game flow is made, and the mod watches new widgets (`NotifyOnNewObject("/Script/UMG.UserWidget")`) to
  draw on the new screen. Level-style screens exist on the title screen too: only a level's game flow
  (`LavaSPGameFlow`) counts.

## Speed

The costs to avoid: log lines, `FindAllOf`, `GetFullName` in loops, `SetLevelUnocked` (about 28 ms), the first lookup
of a new name and any lookup of a name that is gone (above, "Game objects"). In developer mode every lookup of 20 ms
or more is logged (`[time] slow lookup by name`). The inbox is only read again when it changed. The mod's own work is
about 1-2 ms per map move. UI work over 15 ms is logged as `[time] ...`.

## Finding something new

1. Search the header dump (`...\Win64\CXXHeaderDump\`, made by UE4SS) for the class or function name.
2. For asset paths (damage types, Blueprints): press **Ctrl+J** in the game (UE4SS dumps every object to
   `UE4SS_ObjectDump.txt`, about 130 MB) and search it.
3. For textures that are not loaded yet: the FModel export has every texture as a `.json` file; the asset path is
   `/<Plugin>/<folder under Content>/<name>.<name>` (e.g. `Plugins/UserInterfaceArtProduction/Content/Textures/ICONS/
   UI_OptionsMasks_001` -> `/UserInterfaceArtProduction/Textures/ICONS/UI_OptionsMasks_001.UI_OptionsMasks_001`); its
   size is in the `.json` (`SizeX`, `SizeY`). Windows search does not index the export: list the folders.
4. Add a read-only probe that logs what it finds, play, read `UE4SS.log`, then build the real thing.

Also good to know: clicking inside the Archipelago server's Windows console pauses the server until Esc.
