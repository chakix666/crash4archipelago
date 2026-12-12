# Crash Bandicoot 4 Setup Guide

Status: playable and tested end to end; a full check against a clean install is still to do (see docs/ROADMAP.md).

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

If `EnableHotReloadSystem = 1` is set there, **Ctrl+R reloads every UE4SS mod**, this one included: handy for
testing, but don't press it by accident while playing (the mod picks up where it was, but a running trap effect is
lost).

## Playing

1. Generate a seed and host it (or join a room someone else hosts).
2. Start the game. The mod starts the Crash Bandicoot 4 client for you, without a window, and closes it again when
   you close the game.
3. The first time, a connect box opens on the world map: enter the server (e.g. `archipelago.gg:38281`), your slot
   name and, if the room has one, the password, then press Connect. From then on the client connects by itself with
   the last details that worked. (They are kept in `%LOCALAPPDATA%\Crash4AP\last_connect.txt`, the password in
   plain text: fine for a room password on your own computer, but don't reuse an important password there. To
   forget them, delete that file.)
   A slot link on the Archipelago website (archipelago://...) also works: it opens the Launcher, which offers the
   Crash Bandicoot 4 Client and connects it straight away.

You can still start the client yourself from the Archipelago launcher ("Crash Bandicoot 4 Client"); the game then
uses that one and leaves it open.

## In game

On the world map, under the collected-items panel, the line `Archipelago: Connected` shows the connection (green
connected, yellow connecting / waiting, red refused / not connected / offline); the feed at the bottom left shows
items, hints, chat and what went wrong in plain words. In a level, the same status line is at the bottom right.

| Key | What it does |
|---|---|
| **F1** | Connect box: server, slot name, password, Connect (to switch rooms or fix a wrong slot name) |
| **F2** | Chat box: Enter sends, Esc closes, Up / Down bring back what you sent |
| **F3** | Bug report: a zip with the logs and the seed's bridge files, saved in `%LOCALAPPDATA%\Crash4AP\reports` |

Both work on the map and in levels (in a level the game keeps running while a box is open, but your keys go to the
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
- **Deaths from other players:** Crash dies once, in the level you are playing.
  - **Several at once count as one.** Deaths that arrive within a couple of seconds of each other (often one event
    that killed several players) cost one life, not one each.
  - **On the world map** there is nothing to kill: a death that arrives there is skipped.
  - The death Crash suffers this way is not sent back out.
