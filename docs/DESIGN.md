# Crash Bandicoot 4 Archipelago: design

What the randomiser is and why it works the way it does. Everything here is built. Ideas for later releases are in
`docs/ROADMAP.md`; how the game was researched and the technical findings are in `docs/FINDING_HOOKS.md`,
`docs/GAME_DATA.md` and the branch files in `docs/branches/`.

## 1. Goal

Beat the final boss, **The Past Unmasked**. It opens once you have enough **Progressive Final Boss Keys**:
- `final_boss_keys`: how many keys are in the seed (1-20, default 8);
- `final_boss_keys_needed`: how many open the final boss (default 4, never more than the keys in the seed).

The keys can be anywhere in the multiworld, and the final boss does not need its dimension to be open. You do not
need every level or every gem.

## 2. Checks

The game has 43 levels in 10 dimensions: 38 normal levels (28 Crash / Coco levels and 10 "B" levels, played partly as
Tawna, Dingodile or Cortex) and 5 bosses.

| Check | Where | Default |
|---|---|---|
| Level clear | every level | always on |
| Three gems: All Crates, Deaths 3 or Fewer, Hidden Gem | every normal level | on |
| Three Wumpa gems: 40% / 60% / 80% Wumpa | every normal level | on (own option, `include_wumpa_gems`) |
| Flashback Tape | the 21 levels that have one | on |
| Time Trial relics | every normal level | Sapphire + Gold (choices: none / Sapphire / + Gold / + Platinum / + Developer) |
| N. Sane Relic (N. Sanely Perfect) | every normal level | off |
| N. Verted clear and N. Verted gems | every level that has N. Verted | off |

With everything on there are 748 checks.

N. Verted checks only count, and only show in the game, once N. Verted is open. It opens with the **N. Brio's
Potion** item, not by beating N. Brio as in the normal game.

## 3. Items

| Item | How many | What it does |
|---|---|---|
| **Progressive Dimension Pass** | 9 (none with open dimensions) | the n-th opens the n-th dimension of the seed's order |
| **Progressive Final Boss Key** | `final_boss_keys` | enough of them open the final boss (the goal) |
| **Tokens**: one per gem, relic, N. Sane Relic and tape check, named after it, e.g. "Gem (Rude Awakening - Hidden)" or "Gold Relic (Stay Frosty)" | one per such check | the game's save shows it as collected; locks count them |
| **N. Brio's Potion** | 1, with N. Verted checks on | opens N. Verted |
| **Triple Spin** | 1 | the faster spin from the final boss. With Platinum / Developer relics on, those relics need it in logic (the game never blocks a trial) |
| **Extras**: Extra Life, Wumpa Bundle, Aku Aku, Invincibility, Shrink | the rest of the pool, by `extra_weights` | help in the running level |
| **Traps**: Wumpa Drain, Lose Aku Aku, Nitro Countdown, Lose a Life, Low Gravity, Grow | `trap_percentage` of the filler (default 10%), by `trap_weights` | hinder in the running level |
| Quantum Masks and Characters | 4 / 3 | hidden options, off: levels that need them would need the item |

How extras and traps behave:
- They are one-off; the timed ones (Invincibility, Shrink, Grow, Low Gravity) last 10 seconds and work for every
  character.
- **Nitro Countdown:** break 10 crates in 30 seconds or Crash dies (in a time trial: freeze the clock for 10 seconds
  instead). It never asks for more crates than the level has left; a level with no crates passes it on to the next.
- **Lose a Life** never takes the last life.
- Received on the map, they wait for your next level. A feed line says when one starts, ends or waits.
- The ones that change Crash himself (Aku Aku, Invincibility, Lose Aku Aku, Shrink, Grow, Low Gravity, Nitro Countdown)
  wait while you ride a vehicle: the game then treats the vehicle as the player. One that runs when you get on is undone
  once you are off; a Nitro Countdown stands still meanwhile (the vehicle part may have no crates), but
  crates broken during the ride count.

Item groups (for hints and `start_inventory`): Tokens, Gems, N. Verted Gems, All Gems, Relics, Sapphire / Gold /
Platinum / Developer Relics, N. Sane Relics, Flashback Tapes, Progression, Extras, Traps.

## 4. Progression and locks

**Dimensions.** N. Sanity Island (two levels) is open from the start. The other nine open one by one with
Progressive Dimension Passes, in an order picked for each seed, or all at once (`dimension_passes: open`). A closed
dimension closes its map spots by position, whatever levels the shuffle put there. The final boss's spot is never
closed by a dimension (keys only).

**The shuffle.** The 38 normal levels are shuffled over the 38 normal map spots; the bosses stay on their own spots
and are checks like any level (beating one opens nothing). The **difficulty curve** (`difficulty_curve`: Off /
Balanced / Easy) sorts levels by their difficulty rating plus a random spread and lays them over the map in the order
it opens, so the first dimensions get easier levels.

**Locks** (`level_locks`, on by default). Every level except the two starting ones and the final boss has one lock:
- it asks for a number of **tokens of one kind**, picked at random among the kinds this seed has: gems, N. Verted gems,
  any gem, Sapphire relics, Gold relics, any relic, Flashback Tapes or N. Sane Relics;
- **size:** 65% of the tokens of that kind that the levels before it are expected to hold, at least 2. With few kinds
  of tokens in the seed (e.g. only tapes) the first levels can be without a lock: 2 would be too many there;
- **in waves:** dimensions are taken in the seed's order, and inside a dimension the levels are cut into small waves,
  so each later wave asks for a bit more.

**Early items.** N. Brio's Potion (with N. Verted on) and the Triple Spin (with Platinum / Developer relics on) are
placed among the first checks you can reach, so one item that opens many checks cannot block the fill.

**Presets:** Easy, Normal, Hard and Extreme set the curve, the keys needed, the relic tiers, N. Sane Relics,
N. Verted and the trap share (5 / 10 / 15 / 20%).

The spoiler log lists the dimension order, the map, every lock and the early items.

## 5. In the game

**The level panel.** Standing on a map spot shows the Archipelago state of the level that spot loads:
- **gem outlines:** red = still to do, green = done, purple = not a check now (the level or N. Verted is locked, or
  it is not in this seed); a boss has no gems, so its row is hidden;
- **a filled gem:** its item was received, also on a locked level (not in a locked dimension: it would tell which
  level it is);
- **top line:** `Checks:` with game icons for every check left (Crash = clear, berry = N. Verted clear, tape, N. Sane
  relic, relic tiers), then `Items:` with what is behind them, short (icons where the game has them; "Pass",
  "2 Keys", "Triple Spin"; "3 for others" for other games' items). The client asks the server once per connection,
  without creating hints. Option `show_level_items` (on) turns this part off for a blind run. `All checks done` when
  nothing is left;
- **a locked spot:** the title becomes `Locked: <level>` and the top line `Requires:` lists what is missing, e.g.
  `4/12 <gem icon>`, `1/3 Dimension Passes` or `2/4 Final Boss Keys`. Entering it does nothing. When an item opens the
  spot you stand on, the panel shows the level at once, but Enter only works after stepping off and back on.

**The Tracker** is the game's "Level Stats" screen (in the map's menu and the pause menu), renamed on its button and
on the map's own prompt (only when the game is in English: both are found by their text). It lists the levels as the
seed has them on the map and opens at the spot you stand on (in a level: that level's spot):
- an open level has the number of checks that can be done there now after its name, and can be started;
- a locked level is named as on the map, says what it needs and cannot be started. A locked dimension also hides which
  levels it has;
- gems, tape, relic (one outline for all its tiers) and N. Sane Relic have the map's outline colours; the star is the
  level clear. The line at the bottom is the map's top line without the tape and the N. Sane Relic, which have a picture
  here.

**The level preview** (the screen with "Play Level" and "N. Verted") shows the same outlines, stars and line. N. Verted
and the time trials of a level open once the server has its clear, also when that was sent by hand.

**How checks are found.** From the level itself: the finish line, the results screen (when it cannot be read, the
end-of-level object) and the Time Trial hook. The save is read as a backup. A check or the goal of a level that is
not open in the seed, however it was entered, is kept and only sent once the level is open. The save always shows
exactly the items received (items that arrive during a level are put in on the map): on every connect it is brought
in line with Archipelago, and progress in it that this seed does not know (another seed, or normal play) is taken
out, so only what you do in this seed is sent.

**The items panel** (top right of the map): a **Passes** row in story order and a **Progression** row (Triple Spin,
N. Brio's Potion, the keys as "count, then picture"), owned items in full colour, missing ones faded.

**The feed** (bottom left, on the map and in levels): what this slot sends and receives, hints about its items, chat
and server messages; other players' trades with each other are left out. Colours as in Archipelago's own client (this
slot magenta, other players yellow, progression items plum, useful blue, filler cyan, traps salmon, locations green).
A few lines at a time, each fading after a few seconds.

**The status line** (under the items panel on the map, bottom right in levels): connected (green), starting, connecting
or waiting (amber), refused / not connected / client not running (red), with the keys `[F1] Connect [F2] Chat`.

**Keys:**
- **F1** opens the connect box (server, slot, password), filled in with the last details that worked;
- **F2** opens the chat box: chat, `!` server commands, `/` client commands (`/show`, `/hide`, `/restart`,
  `/report`); Up / Down bring back what you sent;
- **F3** makes a bug report zip (logs and the seed's files, never the password).

While a box is open the keys go to the box, not the game.

**The client.** The game starts the Archipelago client by itself (without a window) and closes it when the game
closes. It connects with the last details that worked; the first time, the connect box opens on its own. Only one client
runs at a time: a second one closes itself and says so (opened with a slot link, it passes the link on first).
The mod and the client come from one release; when their versions differ, the game's feed says so once.

**DeathLink** (option). Your deaths go out once, and several made while not connected go out as one; deaths from others
that arrive together count as one; a death that arrives on the map is skipped; the death it causes is not sent back out.

**The bridge.** The game mod cannot open network connections, so the client and the mod share files in
`%LOCALAPPDATA%\Crash4AP\`: the seed's settings, the items received, the checks done, the feed, the status, the
connect and chat requests. Details: the top of `worlds/crash4/client.py`.

## 6. Game data

**Masks and characters** (for the hidden options): which levels need which Quantum Mask or character, in `data.py`
(`LEVEL_MASK_REQUIREMENTS`, `LEVEL_CHARACTER_REQUIREMENTS`). Characters come from the fan wiki's level table; masks
were read from the game's level maps (`docs/GAME_DATA.md`). Six levels share a map with another level (Truck Stopped,
Potion Commotion, Dino Dash, Rock Blocked, Shipping Error, Seeing Double) and are not checked yet, so they need no
mask in logic. A starting level that needs a mask or character gives that item at the start.

**Difficulty ratings** (1-10, `LEVEL_DIFFICULTY` in `data.py`, worked out by `tools/difficulty_rating.py`): community
"hardest levels" lists 35%, level length (Gold relic time) 20%, story position 15%, masks needed 15%, tightness
(developer time against Gold / Platinum) 10% and box count 5%. Known weak spots: character levels get few community
points, bosses have no relic times or boxes, and no level is rated 6 or 9.

## 7. Decisions and trade-offs

- **Locks count received items**, not what you picked up in your own game, so the generator can always guarantee a
  way through.
- **Gems, relics and tapes are items.** The game shows one as collected only when its item has been received (from
  anyone). Collecting one yourself sends the check; the mod then takes it out of the save again until its item
  arrives. Tapes open their flashback level as in the normal game.
- **Level clears are checks, not tokens:** there is no "Level Clear" item and locks never count clears.
- **Progression:** a token is progression when some lock in the seed counts its kind, otherwise useful. Every copy of
  a counted kind is progression.
- **DeathLink goes out at most once.** The client saves its place before it sends a death: a death is never sent
  twice (that would kill everyone twice), but a send that fails at that moment loses that one death. Checks are
  different: they are sent again until the server has them, and repeats are ignored.
- **The save re-sync carries on after five failed tries.** A level the game never lets the mod read or fix cannot
  stop every check for good. The cost: old progress left in that one level could later be sent as a check. It needs a
  level that fails five times in a row, never seen in testing.
- **Known limit:** masks have no small inline icon in the game's own text (its icon table cannot be extended from
  the mod), so the lock text names them in words.
