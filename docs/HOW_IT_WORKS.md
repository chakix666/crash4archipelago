# How the randomiser works

## The map

The 38 normal levels are shuffled around the map; the bosses stay where they are. You start on **N. Sanity Island**
with two levels open, and the other nine dimensions open one at a time with **Progressive Dimension Passes**. Easier
levels tend to come first.

## Locks

Most levels are **locked** until you have enough items of one kind: gems, relics, Flashback Tapes or N. Sane relics.
Later levels need more. Walk onto a locked level and the map tells you what it needs.

## Checks

Doing these in your game sends an item to someone in the multiworld (maybe you):

- clearing a level;
- the six gems of each level;
- Flashback Tapes;
- Time Trial relics (you choose which tiers);
- optionally N. Sanely Perfect relics and N. Verted levels.

## Items

- **Progressive Dimension Passes** open the next dimension.
- **Progressive Final Boss Keys** open the final boss.
- **Gems, relics and tapes** count towards locks.
- **N. Brio's Potion** opens N. Verted, and the **Triple Spin** gives you the faster spin.
- **Extras** help you (Extra Life, Wumpa Bundle, Aku Aku, Invincibility, Shrink); **traps** don't (Wumpa Drain,
  Lose Aku Aku, Nitro Countdown, Lose a Life, Low Gravity, Grow).

## The goal

Collect enough **Progressive Final Boss Keys** (4 of 8 by default) and beat the final boss in The Past Unmasked.

## What you see in the game

- **The level panel** (stand on a level on the map):
  - the top line lists the **checks** still to do in that level, then the **items** behind them;
  - the **gem outlines** are coloured: red = still to do, green = done, purple = not a check in this seed;
  - a locked level says **`Locked:`** and what it still needs, e.g. `Requires: 4/12` gems;
  - a finished level says **`All checks done`**.
- **Level Stats** (in the map's menu and the pause menu) lists your whole seed:
  - each dimension shows the levels that are on its spots **in your seed**, and it opens where you stand;
  - the number after a level's name is how many checks you can do there now, e.g. `STAY FROSTY (16)`;
  - the same colours and lines as on the map: red = still to do, green = done, dark purple = not available now;
  - you can start any **open** level from here. A locked one cannot be started, and a locked dimension does not tell
    you which levels it has.
- **The level preview** (the screen with "Play Level") shows the same checks. N. Verted and the time trials of a level
  open once it is cleared, also when its clear was sent for you (e.g. with `/send_location`).
- **The tracker** (top right of the map) shows the passes, keys and other key items you have; missing ones are faded.
- **The feed** (bottom left) shows what you send and receive, hints and chat.
- **The status line** shows whether you are connected; **F1** connects, **F2** chats, **F3** makes a bug report.
- **Your save** always matches the items you have received.
- **DeathLink** (optional): when you die, other players die too, and the other way round.
