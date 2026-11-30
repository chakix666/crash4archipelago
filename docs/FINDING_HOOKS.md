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

## Changing the game (items)

| What | How |
|---|---|
| Collectibles in the save | `SetHasGem`, `SetHasVHSFlashbackCollectible`, `SetHasNSaneSkull`, `SetTimeTrialRelic(key, tier)` (-1 none, 0 Sapphire .. 3 Developer), `SetLevelComplete` |
| Map shuffle and locks | the map nodes' `TargetLevel` rows, swapped around the game's own arrival / panel code (see `diagnostics.lua`) |
| Extra Life | `ObjectRules_PlayerLives:UpdatePlayerLives(pc, n, false)` (Retro mode; Modern has no lives). The life is real, but the counter on screen only catches up at the next life gained or lost (confirmed 2026-11-28) |
| Wumpa | `LavaPlayerState:AddWumpa(n)` (the counter catches up at the next fruit) |
| Kill Crash (DeathLink, Nitro Trap) | `TfbCombatFunctionLibrary.KillPlayer(pc, pawn, pawn, DT_NitroDamage_C)` (`/CharacterCommon/Data/DT_NitroDamage.DT_NitroDamage_C`); Crash has no health, so damage / health functions do nothing |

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
