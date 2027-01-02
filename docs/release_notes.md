# Crash Bandicoot 4 Archipelago 1.0.4

A bug-fix release for the Crash Bandicoot 4: It's About Time (PC / Steam) randomiser for
[Archipelago](https://archipelago.gg) multiworlds. Your seeds keep working: a game started with an older 1.0 version can
carry on with 1.0.4.

## Updating

1. Close the game.
2. Unzip `Crash4AP_game_files_v1.0.4.zip` into the game's `Lava\Binaries\Win64\` folder and let it replace the old
   files.
3. Double-click the new `crash4.apworld`. Install both: the game tells you when the two versions differ.

## Fixed

- No more short freeze at the finish line after you restarted a level, and none on the results screen.
- A wrong password is called that; before, the game said a password was needed.
- An item can no longer be given a second time after the mod could not save its notes (a full disk, a virus scanner), and
  a damaged file no longer costs the backup or sends old deaths to the other players again.
- A line typed in the chat box (F2) is no longer lost when its file cannot be read at once.
- Loading a second save in one session skips the map's arrival cutscenes there too.
- Problems inside the mod are written to the log, so a bug report (F3) says what went wrong, also when the mod could not
  start. It also has the version of the mod and of the client.

## Downloads

| File | What it is |
|---|---|
| `crash4.apworld` | The Archipelago world. Double-click it (Archipelago 0.6.7 or newer) to install it. |
| `Crash4AP_game_files_v1.0.4.zip` | The game mod, with UE4SS included. Unzip it into the game's `Lava\Binaries\Win64\` folder. |
| `Crash4_Player.yaml` | Example player settings: rename the `name`, change what you like, put it in `Players`. |

> **Warning: this mod overwrites your Crash 4 save. Back up your main save before you install it, and do not load
> your main save while the mod is installed.**

How to install, back up your save and play, and the in-game keys: the
[setup guide](https://github.com/chakix666/crash4archipelago/blob/main/worlds/crash4/docs/setup_en.md).

## Known issues

- Some seeds cannot be generated ("No more spots to place ... items", "Not enough locations for progression items").
  It happens most with one player, Sapphire relics only and the Easy preset: about 1 seed in 45 in one measurement, a few
  in 1,000 with the default settings. Generate again with another seed. Planned for 1.1.
- Masks and characters as items are hidden options and off: planned for 1.1.
- The first time you start the game after installing (or updating) the game files, it may close by itself after a
  few seconds, with no error. Start it again: it works from then on.

Found a bug? Press F3 in the game (or type `/report what happened` in the chat box) and attach the zip to an
[issue](https://github.com/chakix666/crash4archipelago/issues). The zip never contains your password, but it does
show your Windows user name in file paths.

UE4SS ([github.com/UE4SS-RE/RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS), MIT license) is included in the game
files, with its own Crash Bandicoot 4 config. Thank you to the UE4SS team.
