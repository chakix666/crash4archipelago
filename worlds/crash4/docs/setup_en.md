# Crash Bandicoot 4 Setup Guide

> **Warning: this mod overwrites your Crash 4 save. Back up your main save before you install it, and do not load
> your main save while the mod is installed.**

## Requirements

- Crash Bandicoot 4: It's About Time (PC, Steam)
- [Archipelago](https://github.com/ArchipelagoMW/Archipelago/releases) 0.6.7 or newer
- From the [latest release](https://github.com/chakix666/crash4archipelago/releases): `crash4.apworld` and
  `Crash4AP_game_files_v<version>.zip`

## 1. Back up your save

1. Close the game.
2. Press **Windows + R**, type `%LOCALAPPDATA%\CrashBandicoot4\Saved` and press Enter.
3. Copy the `SaveGames` folder somewhere safe (for example your Desktop).
4. When you play Archipelago, **start a new game in an empty save slot**. Never load your main save while the mod is
   installed: the mod changes the save to match your Archipelago items.

To play your main save again later, uninstall the mod (below) and copy your `SaveGames` folder back.

## 2. Install the Archipelago world

Double-click `crash4.apworld`. Archipelago installs it into its `custom_worlds` folder. (Or copy it there yourself.)

## 3. Install the game files

1. In Steam, right-click Crash Bandicoot 4 > **Manage** > **Browse local files**.
2. Open `Lava\Binaries\Win64` (the folder with `CrashBandicoot4.exe`).
3. Unzip `Crash4AP_game_files_v<version>.zip` into that folder, so that `dwmapi.dll` sits next to
   `CrashBandicoot4.exe` and the mod is in `Mods\Crash4AP`.

If the game closes by itself the first time you start it after installing, start it again.

The zip includes [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) (the tool that lets the mod run inside the game),
already set up for Crash 4, so there is nothing else to install. If you already use UE4SS for other mods, this
replaces your UE4SS files and `UE4SS-settings.ini`; your other mods stay.

### Updating to a newer version

1. Close the game.
2. Unzip the new `Crash4AP_game_files_v<version>.zip` into the same folder and let it replace the old files.
3. Double-click the new `crash4.apworld`.

Do both, 2 and 3: when only one of them is new, the game tells you that the versions differ.

Your seed and your connection details stay. The [release page](https://github.com/chakix666/crash4archipelago/releases)
says whether a seed you have already started can carry on.

### Uninstalling

Delete these from `Lava\Binaries\Win64`: `dwmapi.dll`, `UE4SS.dll`, `UE4SS-settings.ini`, `VTableLayout.ini`,
`UE4SS-LICENSE.txt`, `UE4SS.log` and the `Mods\Crash4AP` folder (or the whole `Mods` folder if you have no other
UE4SS mods). The game is then back to normal.

## 4. Playing

1. Generate a seed and host it (or join a room someone else hosts).
2. Start the game. The mod starts the Crash Bandicoot 4 client for you, without a window, and closes it again when
   you close the game.
3. The first time, a connect box opens on the world map: enter the server (e.g. `archipelago.gg:38281`), your slot
   name and, if the room has one, the password, then press Connect. From then on the client connects by itself with
   the last details that worked. (They are kept in `%LOCALAPPDATA%\Crash4AP\last_connect.txt`, the password in
   plain text: fine for a room password on your own computer, but don't reuse an important password there. To
   forget them, delete that file.)
   A slot link on the Archipelago website (archipelago://...) also works: it opens the Launcher, which offers the
   Crash Bandicoot 4 Client and connects it straight away. If the game is running already, the link goes to the client
   the game uses.

You can still start the client yourself from the Archipelago launcher ("Crash Bandicoot 4 Client"); the game then
uses that one and leaves it open. Only one client runs at a time: a second one says so and closes.

## In game

On the world map, under the collected-items panel, the line `Archipelago: Connected` shows the connection (green
connected, yellow starting / connecting / waiting, red refused / not connected / offline); the feed at the bottom
left shows items, hints, chat and what went wrong in plain words. In a level, the same status line is at the bottom
right.

| Key | What it does |
|---|---|
| **F1** | Connect box: server, slot name, password, Connect (to switch rooms or fix a wrong slot name) |
| **F2** | Chat box: Enter sends, Esc closes, Up / Down bring back what you sent |
| **F3** | Bug report: a zip with the logs and the seed's bridge files, saved in `%LOCALAPPDATA%\Crash4AP\reports` |

F1 and F2 work on the map and in levels (in a level the game keeps running while a box is open, but your keys go to the
box). In the chat box:

| Type | What it does |
|---|---|
| any text | chat with the other players |
| `!hint <item>`, `!help` | Archipelago's server commands (the answers show in the feed) |
| `/show`, `/hide` | show or hide the client's window (it keeps running when hidden) |
| `/restart` | start the client again (e.g. after it was closed); works even when it is not running |
| `/report <what happened>` | a bug report, like F3, with your note in it |
| `/help` | the client's own commands |

A bug report never contains your password, but it does contain your game and log folders, which show your Windows
user name. Look through it before you post it publicly.

## DeathLink

With DeathLink on (YAML `death_link`):

- **Your deaths go out once.** If the client stops at the exact moment it is sending a death, that death may not go
  out; it is never sent twice.
- **Deaths while you are not connected** are sent as one when you connect again, however many there were.
- **Deaths from other players:** Crash dies once, in the level you are playing.
  - **Several at once count as one.** Deaths that arrive within a couple of seconds of each other (often one event
    that killed several players) cost one life, not one each.
  - **On the world map** there is nothing to kill: a death that arrives there is skipped.
  - The death Crash suffers this way is not sent back out.
