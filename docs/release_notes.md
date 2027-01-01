# Crash Bandicoot 4 Archipelago 1.0.3

A bug-fix release for the Crash Bandicoot 4: It's About Time (PC / Steam) randomiser for
[Archipelago](https://archipelago.gg) multiworlds, with a new **Tracker**. Your seeds keep working: a game started with
1.0.0, 1.0.1 or 1.0.2 can carry on with 1.0.3.

## Updating

1. Close the game.
2. Unzip `Crash4AP_game_files_v1.0.3.zip` into the game's `Lava\Binaries\Win64\` folder and let it replace the old
   files.
3. Double-click the new `crash4.apworld`. This time it has fixes too, so install both.

## Fixed: the Level Stats screen ignored the locks (#20)

Any level could be started from the game's "Level Stats" screen, even a locked one or the final boss, and its checks
could count for the wrong level. Now a locked level cannot be started there, and checks always go to the level you are
playing. As a safety net, checks made in a level that is not open yet are kept and sent once it is.

## New: the Tracker

The "Level Stats" screen (on the map, in its menu and in the pause menu) now shows your whole seed:

- every dimension lists the levels **your seed** put there, and it opens where you stand;
- each level shows the checks left, what is behind them, and what a locked one still needs;
- gems, tape, relic and N. Sane Relic have coloured outlines: red = to do, green = done, purple = not now. A filled gem
  is one you have received;
- the screen with "Play Level" shows the same.

It is called "Tracker" when the game is in English. In other languages it keeps the game's own name; everything in it
works the same.

On the map, the outline colours are clearer on bright ground, a finished level says "All checks done", and a level that
opens while you stand on it says so.

## Also fixed

- **Your room password could end up in the logs and in a bug report zip** if you had typed or pasted a slot link
  (`archipelago://slot:password@...`) as the server. It is taken out everywhere now. If you posted such a zip publicly,
  delete it there.
- **DeathLink** stayed on when you went from a seed with it to one without it. Several deaths while you were not
  connected now count as one.
- **Two clients could run at once** (after `/restart` or Connect while one was still starting) and get in each other's
  way. Now only one runs, and the game says "Starting..." meanwhile.
- **Changing the server** no longer hangs for up to 20 seconds when the old one does not answer.
- **Shrink, Grow and Low Gravity** that ended while you were on a vehicle were never undone. A Nitro Countdown now waits
  while you ride.
- **Less stutter** at the start of a level, above all after restarts.
- **One item that went wrong** could hold back all others and your checks.
- **The N. Sane Relic** was not noticed when you played a level again straight from the results screen.
- **The map** could show the name of the level you had just left.
- **Crashes:** several places where a quick restart or Quit to Map could crash the game.
- **Seeds with only Flashback Tapes** as tokens (gems and relics off) failed to generate about 1 time in 3.

For older fixes see the [1.0.2](https://github.com/chakix666/crash4archipelago/releases/tag/v1.0.2) and
[1.0.1](https://github.com/chakix666/crash4archipelago/releases/tag/v1.0.1) releases.

## Downloads

| File | What it is |
|---|---|
| `crash4.apworld` | The Archipelago world. Double-click it (Archipelago 0.6.7 or newer) to install it. |
| `Crash4AP_game_files_v1.0.3.zip` | The game mod, with UE4SS included. Unzip it into the game's `Lava\Binaries\Win64\` folder. |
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
