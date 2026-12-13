# Crash Bandicoot 4 Archipelago 1.0.0

The first release of the Crash Bandicoot 4: It's About Time (PC / Steam) randomiser for
[Archipelago](https://archipelago.gg) multiworlds.

## Downloads

| File | What it is |
|---|---|
| `crash4.apworld` | The Archipelago world. Double-click it (Archipelago 0.6.7 or newer) to install it. |
| `Crash4AP_game_files_v1.0.0.zip` | The game mod, with UE4SS included. Unzip it into the game's `Lava\Binaries\Win64\` folder. |
| `Crash4_Player.yaml` | Example player settings: rename the `name`, change what you like, put it in `Players`. |

> **Warning: this mod overwrites your Crash 4 save. Back up your main save before you install it, and do not load
> your main save while the mod is installed.**

How to install, back up your save and play, and the in-game keys: the
[setup guide](https://github.com/chakix666/crash4archipelago/blob/main/worlds/crash4/docs/setup_en.md).

## What you get

- **The map shuffled:** the 38 non-boss levels move between map nodes (bosses stay), easier levels first if you
  like. N. Sanity Island is open; the other nine dimensions open one by one with Progressive Dimension Passes, in a
  random order per seed (or all at once).
- **Locks:** every level after the start asks for some tokens of one kind (gems, relics, tapes ...), growing
  dimension by dimension. Locked nodes say what they need.
- **Checks:** level clears, gems, Flashback Tapes, Time Trial relics (the tiers you choose), N. Sanely Perfect
  relics, N. Verted clears and gems: up to 748.
- **Items:** passes, Progressive Final Boss Keys (the goal), every gem / relic / tape as a token, N. Brio's Potion
  (N. Verted), the Triple Spin, extras (Extra Life, Wumpa Bundle, Aku Aku, Invincibility, Shrink) and traps (Wumpa
  Drain, Lose Aku Aku, Nitro Countdown, Lose a Life, Low Gravity, Grow).
- **In the game:** the level panel shows the checks left and what is behind them, a message feed, a collected-items
  panel, the connection status, F1 to connect, F2 to chat, F3 for a bug report. The game starts and closes the
  client for you. DeathLink both ways, Universal Tracker support, presets (Easy, Normal, Hard, Extreme).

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
