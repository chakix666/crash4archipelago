# Finding the game hooks (next milestone)

`mod/Crash4AP/scripts/hooks.lua` has empty `TARGETS`. Each one needs a real Unreal function path from
Crash 4. This is the part that needs the game running, so it can't be done from the apworld side.

## 0. Get UE4SS loading without crashing

Crash 4 is Unreal 4.24.2 with SteamStub DRM, and UE4SS has been reported to crash at the main menu.
Reported fix: in `UE4SS-settings.ini` set `HookInitGameState = 0` and `HookLoadMap = 0`
(RE-UE4SS issue #720). Another write-up found UE4SS loads and dumps when injected late with
`HookLoadMap = 0`. If the first one doesn't work for you, try late injection. Put UE4SS next to the game exe,
inside `Crash Bandicoot 4\Lava\Binaries\Win64\`.

## 1. Dump what the game has

With the UE4SS GUI console open: *Dumpers* tab -> "Dump Objects and Properties" and "Generate C++ headers".
Search the dumps for words like `Gem`, `Crate`, `LevelComplete`, `Checkpoint`, `Tape`, `Death`, `Lives`,
`Wumpa`, `Results`, `SaveGame`.

## 2. For each target, in this order

1. **level_complete**: find a function that runs once when the results screen appears. Log it with a
   throwaway hook that just prints, play a level, confirm it fires once.
2. **current_level_name()**: find the current level/map name at that moment and map it to the names in
   `data.py`. Print it and check it for each of a few levels.
3. **tape_collected**, **player_died**, **gem_awarded**, **boss_final**: same loop.
4. **effects**: find the player/lives/wumpa properties for `apply_effect`.

Tip: a gem objective is probably a flag or counter on the level result or save object. If there's no
"gem awarded" function, compare that object before and after a level and fire checks from the diff.

## 3. Then enforcement

Right now passes and masks are only *tracked*. Making the game actually respect them means overriding level
unlock state and (for masks) blocking the mask pickup. Do this last.

## Hook functions
`RegisterHook(path, pre, post)`, `ExecuteInGameThread`, `FindAllOf`, `LoopAsync` are UE4SS Lua APIs; check the
UE4SS docs for the exact version you install, as signatures have changed between releases.
