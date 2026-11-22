# Crash Bandicoot 4 Setup Guide

Status: early development. Check sending/receiving works end to end only once the hooks in
`mod/Crash4AP/scripts/hooks.lua` are filled in.

## Requirements

- Crash Bandicoot 4: It's About Time (Steam)
- Archipelago (latest) with `crash4.apworld` in its `custom_worlds` folder
- UE4SS, with the Crash4AP mod folder inside its `Mods` directory

## UE4SS settings for this game

Crash 4 crashes at the main menu with default UE4SS settings. In `UE4SS-settings.ini` set:

```
HookInitGameState = 0
HookLoadMap = 0
```

## Playing

1. Generate a seed and host it.
2. Start the "Crash Bandicoot 4 Client" from the Archipelago launcher and connect.
3. Start the game. The mod finds the active seed through the bridge folder
   (`%LOCALAPPDATA%\Crash4AP`).
