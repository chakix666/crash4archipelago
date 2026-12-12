# How the mod reads and changes the game

(Rewritten 2026-11-28. The original plan here, hooking the save manager's `Set...` functions, did not work: the game
calls them from C++, so UE4SS hooks on them never fire. This page says what does work. Details and test history:
`docs/ROADMAP.md`.)

## Rules learnt the hard way

- **Hooks only fire for functions the game calls through Blueprints / ProcessEvent.** Many native functions never
  fire. Always test a new hook with a log line first.
- **Never declare more hook parameters than the function has**: it corrupts memory (crashed the skins / flashback
  menus). `function(self)` is always safe.
- `LavaSaveManager:SetRewardUnLocked` must not be hooked (crashes the skins menu).
- Writing results-screen values (`TfbUIBlackboard:UpdateData`) never works from Lua.
- `FindAllOf` / `FindFirstOf` search every object: fine on the map, avoid every 2 s inside levels (stutter).
- UE4SS keys: **Ctrl+J** dumps every object to `UE4SS_ObjectDump.txt` (~130 MB): the way to find asset paths.
  F10 is the console key of the ConsoleEnabler mod (`KillMe` and other cheats are not in the release build).
- One risky change per test round, then play-test.
- **Never keep a game object between uses: keep its name and look it up again** (`Diag.obj_path` / `Diag.by_path`
  = `StaticFindObject(path)`, a direct lookup). The game deletes level objects when you leave a level; reading a
  kept one crashed inside UE4SS (crash reports 2026-11-30 / 12-01, `UE4SS+87a0d4`). Copies of one object are never
  `==`: compare `GetAddress()`. Asking a deleted object `IsValid()` can itself crash: look it up by name instead
  (`U.find`, util.lua), which returns nil once the game has deleted it.
- **The FIRST lookup of a new name can be slow** (owner's tests 2026-12-12): 140-210 ms for a widget the mod has just
  made on the map screen, ~57 ms for a widget inside a game panel; later lookups of the same name are fast. So a
  widget the mod uses again is kept together with the name of a screen part it lives in, its guard
  (`U.keep(widget, guard)`, `U.named(t, guard)`): it is handed out only while the guard is still found, and forgotten
  when the mod takes it off (`U.drop`) or the game flow changes (`U.drop_all`). This took F1 from ~850 ms to ~20 ms.
- **The map can open late ("slow start")**: after some levels and on a loaded save, the game opens the map's nodes
  and paths seconds after the map object exists. If the mod opens them first, the game finds them already open and
  draws no routes. The mod waits until the game has opened most nodes itself (`Diag.open_when_game_ready`), and the
  start-up hold keeps the shuffled levels until the game has placed the player (findings in
  `docs/branches/polish.md`).
- The game's crash reports are in `%LOCALAPPDATA%\CrashBandicoot4\Saved\Crashes\*\CrashContext.runtime-xml`
  (`ErrorMessage`, `PCallStack`): frames in `UE4SS` mean the mod touched something, only game frames a freed widget.
- **Ctrl+R reloads every UE4SS mod** when `EnableHotReloadSystem = 1`: never use it as a mod key.
- The pause menu's `LavaGameFlowState_Menu:OnQuitToMapSelected / OnRestartSelected` hook fine but never fire.

## Reading the game (checks)

| What | How |
|---|---|
| Level finished | the finish-line actor (`LavaLevelEnd`, seen with `NotifyOnNewObject`): `LevelEnded` turns true; plus the hook `ObjectRules_SPEndOfLevel:OnEndTriggered` (fires at every finish) |
| Gems of this run | results blackboard `FrontendBlackboard` keys `hasWumpaGem1..3`, `hasCratesGem`, `hasDeathsGem`, `hasAllCollectibles` (0/1), read only after `OnEndTriggered` ran in this level; the end-of-level object's getters agree |
| Flashback tape | the level's `LavaFlashbackCollectible:GetCurrentFlashbackCollectibleState()` (0 collectable, 1 not, 2 collected) at start and end; a received tape is hidden from the save for the run |
| Time Trial relic | hook `ObjectRules_TimeAttack:CompletedTimeAttack` (start/restart: `SetTimeTrialStartTime`), then `GetTimeTrialSaveTime()` = the run's time, compared with the goal times (`D.relic_times`) |
| N. Sanely Perfect relic | the save flag `bHasNSaneSkull` switches on at the finish (off at the start = earned now) |
| Level clears, save state | `LavaSaveManager:GetLevelCompletionData(key)` (one record per save key, e.g. `2-1`, `3-1B`, `4-BOSS`) |
| Death | hook `ObjectRules_PlayerDeaths:OnPlayerDied` (once per death). `LavaGameMode:GameEvent_PlayerDied` never fires |
| N. Verted unlocked | `LavaLevelTableFunctions:IsAnyBZModeUnlocked()` |
| Crates broken | `LavaGameState:GetScoredCrateCount()` / `GetTotalCrateCount()`; stays 0 in a time trial |
| Time frozen in a time trial | the level's `ObjectRules_TimeAttack:GetTotalTimeTrialPauseTime()` (each time crate adds 1-3 s); a time trial is running from the `SetTimeTrialStartTime` hook until the next death or level |

## Changing the game (items)

| What | How |
|---|---|
| Collectibles in the save | `SetHasGem`, `SetHasVHSFlashbackCollectible`, `SetHasNSaneSkull`, `SetTimeTrialRelic(key, tier)` (-1 none, 0 Sapphire .. 3 Developer), `SetLevelComplete` |
| Map shuffle and locks | the map nodes' `TargetLevel` rows, swapped around the game's own arrival / panel code (see `diagnostics.lua`) |
| Lives (Extra Life, Lose a Life) | the level's own `ObjectRules_SPPlayerLives` (pick it by Crash's level path: leftover copies sit in `/Engine/Transient`): `UpdatePlayerLives(pc, n, false)` then `UpdateUI(pc, false)` redraws at once. Retro mode only |
| Wumpa | `LavaPlayerState:AddWumpa(n)`, then `ObjectRules_Wumpa:UpdateUI(pc, pawn, pawn, 0)` redraws |
| Aku Aku | `LavaMaskManagerFunctionLibrary:GrantAkuAkuMask(char, level, show)` (0-3; 3 = invincible, the game ends it), `RemoveAllAkuMasks`, `GetAkuMaskPowerLevel` |
| Size, speed, gravity | `pawn:SetActorScale3D`, `CharacterMovement.MaxWalkSpeed` (250 normal), `CharacterMovement.GravityScale`: every character |
| On-screen timer | `LavaUIFunctionLibrary:HudTimerShow(world, secs, format)` (format 4 = seconds.tenths, 0 = M:SS), `HudTimerUpdateTime` (does not count by itself), `HudTimerHide`; in a time trial it is the trial's clock |
| Triple spin | `LavaSaveManager:SetTripleSpinUnlockStatus(on, false)` works at once (reading it back right after still gives the old value) |
| N. Verted on / off | `Default__LavaGameSettings.BZUnlockLevel.RowName`: a missing row blocks it, "1-1" opens it at once |
| Kill Crash (DeathLink, Nitro Countdown) | `TfbCombatFunctionLibrary.KillPlayer(pc, pawn, pawn, DT_NitroDamage_C)` (`/CharacterCommon/Data/DT_NitroDamage.DT_NitroDamage_C`); Crash has no health, so damage / health functions do nothing |

## Drawing on screen (in-game UI)

| What | How |
|---|---|
| Where widgets show | only inside an **Overlay** panel: map `UI_SP_Map_Screen_C`'s `Overlay_Button_Bottom_Left` / `_Right`, levels the root Overlay of `UI_SP_HUD_Screen_PC_C`. A CanvasPanel or our own screen never draws them |
| Text | `UMG.TextBlock`; colour written in place (`tb.ColorAndOpacity.SpecifiedColor.R = ...`), font `UI_Body_Font` via `tb.Font.FontObject` / `tb.Font.Size` |
| Pictures | `UMG.Image`, `SetBrushFromTexture(tex, false)`, size `img.Brush.ImageSize.X/Y`, faded `SetRenderOpacity(0.3)` |
| A texture the screen has not loaded | `StaticFindObject(path)`, else UE4SS `LoadAsset(path)` (game thread) |
| Typing in game | `UMG.EditableTextBox` in an Overlay; `SetKeyboardFocus()`, `SetUserFocus(pc)`, then `Default__WidgetBlueprintLibrary:SetInputMode_UIOnlyEx(pc, box, 0)` so the game ignores the keys; back with `SetInputMode_GameOnly(pc)`. Enter keeps the text and drops the focus. Read with `box:GetText():ToString()` |
| Limits | colours only darken (no white tint); too many widgets (~150 extra) hid the map's paths; never keep textures or widgets over a level visit (freed by the game: a later crash with only game frames in the report) |

## Finding something new

1. Search the header dump (`...\Win64\CXXHeaderDump\`, made by UE4SS) for the class or function name.
2. For asset paths (damage types, Blueprints), press Ctrl+J in game and search `UE4SS_ObjectDump.txt`. For
   textures that are not loaded yet, look in the FModel export instead (see ROADMAP "Finding game pictures").
3. Add a read-only probe that logs what it finds (see the `*_probe` functions in `diagnostics.lua`), play, read
   `UE4SS.log`, then build the real thing.
