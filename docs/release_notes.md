# Crash Bandicoot 4 Archipelago 1.0.1

A bug-fix release for the Crash Bandicoot 4: It's About Time (PC / Steam) randomiser for
[Archipelago](https://archipelago.gg) multiworlds. Your seeds keep working: the generation did not change, so a game
started with 1.0.0 can carry on with 1.0.1.

## Updating from 1.0.0

1. Close the game.
2. Unzip `Crash4AP_game_files_v1.0.1.zip` into the game's `Lava\Binaries\Win64\` folder and let it replace the old
   files (the mod and `UE4SS-settings.ini` changed).
3. Optional: install the new `crash4.apworld` (only its version number changed).

## Fixed

- **Gems not sent on some levels** (#12): when the results screen could not be read, only the level's Clear was
  sent. The gems now come from the level's own end-of-level record in that case.
- **Time Trial relics not sent** (#13): after restarting a level a few times, the mod could read an old run's time
  and send no relic. It now reads the time of the run you just finished.
- **A short freeze when an extra or trap arrives in a level** (#14): the mod now gets ready for them during the
  level's intro.
- **Slow loading** (#15): loading a level, going back to the map and restarting a level took about four times as
  long as it should. A setting in UE4SS's settings file (its hidden debug window) caused it; restarting a level now
  takes about 10 s instead of 40 s.
- **The wrong level after a map cutscene** (#16): after a cutscene on the map, the node could show and start the
  level that originally belongs there instead of the shuffled one.

## Downloads

| File | What it is |
|---|---|
| `crash4.apworld` | The Archipelago world. Double-click it (Archipelago 0.6.7 or newer) to install it. |
| `Crash4AP_game_files_v1.0.1.zip` | The game mod, with UE4SS included. Unzip it into the game's `Lava\Binaries\Win64\` folder. |
| `Crash4_Player.yaml` | Example player settings: rename the `name`, change what you like, put it in `Players`. |

> **Warning: this mod overwrites your Crash 4 save. Back up your main save before you install it, and do not load
> your main save while the mod is installed.**

How to install, back up your save and play, and the in-game keys: the
[setup guide](https://github.com/chakix666/crash4archipelago/blob/main/worlds/crash4/docs/setup_en.md).

## Known issues

- About 1 seed in 700 with the default settings fails to generate ("No more spots to place ... items"). Generate
  again with another seed.
- Masks and characters as items are hidden options and off: planned for 1.1.
- The first time you start the game after installing (or updating) the game files, it may close by itself after a
  few seconds, with no error. Start it again: it works from then on.

Found a bug? Press F3 in the game (or type `/report what happened` in the chat box) and attach the zip to an
[issue](https://github.com/chakix666/crash4archipelago/issues). The zip never contains your password, but it does
show your Windows user name in file paths.

UE4SS ([github.com/UE4SS-RE/RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS), MIT license) is included in the game
files, with its own Crash Bandicoot 4 config. Thank you to the UE4SS team.
