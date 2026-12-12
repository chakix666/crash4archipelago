# Crash Bandicoot 4: It's About Time - Archipelago

## Overview

A randomiser for **Crash Bandicoot 4: It's About Time** (PC / Steam) that plays in an
[Archipelago](https://archipelago.gg) multiworld: your levels, gems and relics are mixed with the items of other
games, played by other people (or by you), and what you find can unlock things in their games, and the other way
round.

- **The map is shuffled.** The 38 normal levels move to different places on the map; the bosses stay put. You start
  on N. Sanity Island; the other nine dimensions open one by one with **Progressive Dimension Passes**.
- **Levels are locked** until you have collected enough of one kind of item (gems, relics, Flashback Tapes ...). The
  map tells you what a locked level needs.
- **The goal:** collect enough **Progressive Final Boss Keys** (4 of 8 by default) and beat the final boss.
- **Everything happens in the game:** a feed shows what you send and receive, the level panel shows which checks are
  left and what is behind them, and F1 / F2 connect and chat without leaving the game. The game starts and closes the
  Archipelago client for you.

## Getting started

1. **Download** the latest release from the [releases page](https://github.com/chakix666/crash4archipelago/releases):
   `crash4.apworld` (the Archipelago world), the mod zip, and an example settings file.
2. **Install** everything by following the [setup guide](worlds/crash4/docs/setup_en.md): UE4SS (the mod loader)
   and its settings for this game, the mod, and the apworld.
3. **Play:** start the game. The first time, a connect box opens on the world map: enter the server, your slot name
   and the password (if the room has one).

How the randomiser works, all the settings, the checks and every item that can be sent are explained in the
[game page](worlds/crash4/docs/en_Crash%20Bandicoot%204.md).

In the game:

| Key | What it does |
|---|---|
| **F1** | Connect box: change the server, slot or password |
| **F2** | Chat box: talk to the other players, `!hint <item>`, `/help` |
| **F3** | Make a bug report (see [Reporting problems](#reporting-problems)) |

## Creating an Archipelago multiworld

1. **Settings:** each player makes a YAML settings file. Start from the example in the release, or let the
   Archipelago Launcher write one ("Generate Template Options"). There are presets: Easy, Normal, Hard and Extreme.
2. **Generate:** whoever makes the multiworld puts every player's YAML into Archipelago's `Players` folder and runs
   "Generate" from the Launcher. Crash 4 is not built into Archipelago, so that person needs `crash4.apworld`
   installed too.
3. **Host:** host the generated game from the Launcher ("Host"), or upload the generated zip to
   [archipelago.gg](https://archipelago.gg) and play there. Each player then connects their own game.

New to Archipelago? Its [setup guides](https://archipelago.gg/tutorial/) explain the Launcher, YAML files and hosting
in more detail.

## Reporting problems

1. In the game, press **F3** (or type `/report what happened` in the F2 chat box). This saves a zip with the logs and
   your seed's files in `%LOCALAPPDATA%\Crash4AP\reports`.
2. Open an [issue](https://github.com/chakix666/crash4archipelago/issues), say what happened and what you expected,
   and attach the zip.

The zip never contains your password, but file paths in it show your Windows user name: look through it before you
post it publicly.

Known issues are listed in the release notes.

## AI usage

This project was made with a lot of help from AI: Anthropic's Claude wrote most of the code, the tests and the
documentation, working from the maintainer's decisions. Every design decision was made by the maintainer, every
change to the game mod was tested in the game by a person before it was merged, and outside code reviews checked
each part of the project.

Working on the project? [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md) explains how it fits together and how to run
the tests.

## License and credits

License: *to be decided* (see below).

- **[Archipelago](https://github.com/ArchipelagoMW/Archipelago)**: the multiworld system this plugs into.
- **[UE4SS](https://github.com/UE4SS-RE/RE-UE4SS)**: the mod loader the game mod runs in.
- Game data: level order and tapes from PowerPyx's guides, gem objectives from Activision's support pages, relic
  times, box counts and masks from the Crash Bandicoot fan wikis (Bandipedia), and the difficulty ratings partly
  from community "hardest levels" lists (WhatCulture, GamingBolt, Game Rant, WatchMojo, Fandom).

Crash Bandicoot 4: It's About Time is © Activision. This is a fan project, not affiliated with or endorsed by
Activision or Toys for Bob. You need your own copy of the game.
