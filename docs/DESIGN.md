# Crash Bandicoot 4 Archipelago: design (v5)

Status: living document, updated 2026-12-12 (Branch 3: polish and code review; Branch 2: progressive passes, locks
by dimension, keys).
Each part is marked:

* **[built]**: works in the apworld and/or in the game mod.
* **[planned]**: decided, not built yet.
* **OPEN**: not decided yet. The owner decides.

Technical detail (hooks, widgets, lessons learned) lives in `ROADMAP.md` ("Findings worth keeping" and "Test history").

## 1. Goal

Beat Cortex's final boss on Cortex Island (The Past Unmasked). It opens with enough **Progressive Final Boss Keys**
(YAML `final_boss_keys`, 1-20, default 8 in the seed; `final_boss_keys_needed`, default 4, never more than the keys in
the seed). The keys can be anywhere; the final boss doesn't need Cortex Island to be open. You do not need every level
or every gem. **[built: apworld "Victory" event; mod lock and tracker count, tested 2026-12-11]** Other goal modes:
Branch 5.

## 2. Checks (locations: what you do to send items out)

The game has 43 levels across 10 dimensions: 38 normal levels (28 Crash / Coco levels and 10 "B" levels, the
alternate-timeline levels played partly as Tawna, Dingodile or Cortex) and 5 bosses.

| Check | Where | Default | Status |
|---|---|---|---|
| Level clear | every level | always on | [built] |
| Three gems: All Crates, Deaths 3 or Fewer, Hidden Gem | every non-boss level | on | [built] |
| Three Wumpa gems: 40% / 60% / 80% Wumpa | every non-boss level | on, **own toggle** (`include_wumpa_gems`) | [built] |
| Flashback Tape | the 21 levels that have one | on | [built] |
| Time Trial relics | all 38 normal levels | one choice: none / Sapphire / **Sapphire + Gold** / + Platinum / + Developer | [built, tested] |
| N. Sane relic (N. Sanely Perfect) | all 38 normal levels | off | [built, tested] |
| N. Verted clear and N. Verted gems | every level that has N. Verted | off | [built] |
| Skin unlocks: each skin the game unlocks (e.g. for collecting gems) | game-wide | off | **stretch** (not in the first build) |

* With everything on there are 748 locations (until 2026-11-27 the B levels had no relics: 698).
* N. Verted checks only count (and only show in game) once N. Verted is unlocked. Since Branch 1 (2026-11-30)
  the **N. Brio's Potion** item (called N. Verted Pass until Branch 2) opens it (in the pool only with N. Verted checks
  on; every N. Verted check needs it; an early item: among the first checks you can reach), not beating N. Brio: the mod
  points the game's unlock setting (`BZUnlockLevel`, normally 4-BOSS) at a level that does not exist until the
  potion arrives, then at Rude Awakening (always done in a seed).
* **Stretch, later:** shuffling bosses between boss nodes, crate checks (every N crates, or each crate), colour gems,
  flashback levels as their own levels.

## 3. Items (what you receive)

| Item | Count | Purpose | Status |
|---|---|---|---|
| **Progressive Dimension Pass** | 9 (none with "open" dimensions) | the n-th opens the n-th dimension of the seed's order | [built, tested] |
| **Progressive Final Boss Key** | `final_boss_keys` (default 8) | the goal: `final_boss_keys_needed` open the final boss | [built, tested] |
| **Tokens**: one item per gem / relic / N. Sane relic / tape location, named after it, e.g. "Gem (Rude Awakening - Hidden)", "N. Verted Gem (Level - Hidden)", "Gold Relic (Level)", "N. Sane Relic (Level)", "Flashback Tape (Level)" | one per such location | fills that collectible in the game's save; counted by locks | [built, tested] |
| **N. Brio's Potion** | 1, with N. Verted checks on | opens N. Verted (progression, early item) | [built, tested] |
| **Triple Spin** | 1 | the faster spin from the final boss; the save follows the item. With Platinum / Developer relic checks on: progression and an early item, and those relics need it in logic, and the level panel lists them only once it has arrived ("Requires: Triple Spin"; the game never blocks a trial) | [built, tested] |
| **Quantum Mask** (Lani-Loli, Akano, Kupuna-Wa, Ika-Ika) and **Character** (Tawna, Dingodile, Cortex) | 4 / 3 | levels that need them need the item | code kept, **hidden options, off** (Branch 5) |
| **Skins** (cosmetic) | one per unlockable skin | received skins become wearable | **stretch** (Branch 5) |
| Extras: Extra Life, Wumpa Bundle, Aku Aku (one mask level), Invincibility, Shrink | rest of pool, `extra_weights` | | [built, tested] |
| Traps: Wumpa Drain, Lose Aku Aku, Nitro Countdown, Lose a Life, Low Gravity, Grow | Trap Percentage option (default 10%), `trap_weights` | | [built, tested] |

* **Item groups** (for hints and `start_inventory`): Tokens, Gems, N. Verted Gems, All Gems, Relics, Sapphire / Gold
  / Platinum / Developer Relics, N. Sane Relics, Flashback Tapes, Progression (Triple Spin, N. Brio's Potion,
  Progressive Dimension Pass, Progressive Final Boss Key), Extras, Traps.
* **Progression or not:** a token is progression when some lock in the seed counts its kind, else useful. Every copy
  of a counted kind is progression and takes part in progression balancing (Branch 2 multiworld check: the "label
  fix", keeping only some copies progression, was not needed with the real generator and misled balancing).
* **Dimension passes.** A locked dimension locks its map nodes **by map position**
  (for example 6-1, 6-2, 6-3, 6-BOSS), whatever levels the shuffle has put on
  those nodes. Option `dimension_passes`: `progressive` (default; nine passes, random order per seed) or `open`
  (every dimension open, no passes). The final boss node is never dimension-locked (keys only).
* **Masks and characters are Archipelago-only items** (hidden options, off since Branch 2). The game does not store
  them, so the mod keeps track of what you have received.
* **Gems, relics and tapes are items (decided 2026-11-25).** The game only shows a gem, relic or tape as
  collected when its ITEM has been received, from any player. Collecting one yourself sends the check; the mod
  then removes it from the save again unless its item was received (kept as brief as possible so it does not
  confuse). Tapes unlock their flashback level natively. Stretch: a check for beating a flashback level.
* **Progress tokens (Decision A).** A lock counts the tokens you have *received*,
  not what you picked up in your own game, so the generator can always guarantee
  a path. The mod counts the received items too (the seed's items, not the save).
* **Level Clear is a location, not a token.** Clearing a level is a check (it can
  give you any item, including a token), but there is no "Level Clear" item and
  locks do not count clears (the mod's early test "clears" lock kind was removed).
  Later the mod also fills the game's own gem display from received gems.
* **Skins (stretch goal, not in the first build; option default off).** One option turns on both halves: unlocking a skin in
  game becomes a location, and the skins themselves go into the item pool. When off,
  skins work as in the normal game. Technical warning: hooking
  `LavaSaveManager:SetRewardUnLocked` crashes the skins menu (ROADMAP, TEST G, I), so the mod
  must detect skin unlocks by reading the save, and give skins by *calling* that function, not hooking it.
* **Skin locks (stretch, separate option, default off).** Lets level locks also require
  specific skins (e.g. "needs the Tawna skin X") or a number of skins ("needs 3 skins").
  Only makes sense when skins are items.
* DeathLink is an option [built, tested]. Delivery rules (owner, 2026-12-11; player guide `setup_en.md`):
  * outgoing deaths at most once (the client saves its outbox position before sending);
  * incoming deaths that arrive together (between two 2 s polls of the inbox) are ONE death, on purpose, not one
    per death;
  * an incoming death on the world map is skipped;
  * the death it causes is not echoed back.
* **Extras and traps (built in Branch 1, 2026-11-30; how each one works: `docs/branches/traps-and-extras.md`).**
  One-off; timed ones last 10 s; Shrink / Grow / Low Gravity work for every character. Nitro Countdown: break 10
  crates in 30 s (in a time trial: freeze the clock for 10 s), never more than the level still has; a level with
  no crates passes it on to the next level. Lose a Life never takes the last life. A feed line says when an effect
  ends, does nothing or waits. The original idea list below is kept for later rounds.
* **Fun traps and power-ups (stretch, requested 2026-11-26).** More interesting filler: traps that make a level
  harder for a while, and useful power-ups that make the game easier or more fun, ideally adding up over a run
  (the more you get, the easier it feels). Start with power-ups the game already has (e.g. the triple spin),
  then invent new ones. Each idea first needs a quick test that the mod can actually trigger it. Ideas to try:
  * **Power-ups (useful):** triple spin; Aku Aku mask(s) at level start; a short invincibility; extra lives; a
    "Wumpa magnet" (pull nearby fruit); a checkpoint shield (next death doesn't count towards the Deaths gem);
    a slow-motion burst (borrow Kupuna-Wa's time slow); permanent upgrades such as one free Aku Aku per level.
  * **Traps:** Nitro rain / a Nitro next to you; Wumpa drain; lose your Aku Aku masks; brief reversed or slippery
    controls; low gravity / heavy gravity (borrow Ika-Ika); a "Tropy clock" (screen shows a timer and you lose
    a life when it runs out); camera shake; a short blackout of the HUD.
  * Options to decide later: trap percentage already exists; add a "power-up strength" or per-item on/off list,
    and trap durations. Traps should never make a seed impossible, only harder.

## 4. Progression

* **Dimensions**: N. Sanity Island (two levels) is open from the start. The other nine open one by one with
  Progressive Dimension Passes, in an order picked per seed (spoiler log: "Dimension order"), or all at once
  (`dimension_passes: open`).
* **Levels are shuffled** over the nodes, always on: the 38 non-boss levels (incl. the 10 B levels) over the 38
  non-boss nodes; **bosses stay on their own nodes**. With a **difficulty curve** (Off / **Balanced** / Easy) levels are
  sorted by rating plus a random spread (balanced 20, easy 2 rating points) and laid over the nodes in **map order**
  (N. Sanity Island, then the dimensions in the seed's order), so the first dimensions to open get easier levels.
  [built: apworld + mod]
* **Bosses are just checks.** Beating a boss sends its location checks; it does not open anything.
* **Locks (Branch 2):** every level except the two starting ones and the final boss has one lock, bosses included.
  * A lock asks for a number of **tokens of one kind**, picked at random 1:1 among the kinds this seed has: gems,
    N. Verted gems, any gem, Sapphire relics, Gold relics, any relic, Flashback Tapes, N. Sane relics ("any gem" only
    with both gem kinds, "any relic" only with two or more relic tiers).
  * **Size:** 65% of the tokens of that kind the levels before it are expected to hold (worked out from their number
    of checks and how common the kind is in the seed), at least 2; a kind that can't reach 2 there gives way to
    another.
  * **By dimension, in waves:** dimensions are taken in the seed's order; inside a dimension the levels (map order) are
    cut into waves by size (3-4 levels 1>1>2, 5 levels 1>2>2, 6 levels 1>2>3); wave 1 is sized on everything before
    the dimension, each later wave also counts the waves before it. Each level draws from its own random generator.
  * Option `level_locks`: on / off. The spoiler log lists every lock.
* **Early items:** N. Brio's Potion (with N. Verted checks) and the Triple Spin (with Platinum / Developer relics) are
  Archipelago "early items": placed among the first checks you can reach (with locks on, the two starting levels),
  so one item gating many checks can't squeeze the fill (Branch 2 research).
* **Presets:** Easy / Normal / Hard / Extreme (curve, keys needed, relic tiers, N. Sane relics, N. Verted, traps
  5 / 10 / 15 / 20%).
* Inside a dimension the game opens paths node by node; the mod opens them. [built]

## 5. In-game behaviour (mod)

**Level info panel [built, see ROADMAP TEST F, H, J].** Standing on a node shows the
Archipelago state of the level that node really loads:

* Gem outlines: red = check still to do, green = done, purple = not a check in this seed.
  (Purple will mean "not in logic yet" once the mod has the logic data.)
* Top line on an open level: `Checks:` plus game icons for every check still to do
  (Crash = level clear, Berry = N. Verted clear, tape, N. Sane relic, relic tiers, TFB = Developer), then
  `Items:` with what is behind those checks, summed up and short: game icons where they exist (gems, relic tiers,
  N. Sane relic, tape, N. Verted gem, Tawna/Dingodile/Cortex, Wumpa = any filler item, Death = trap), else short
  words ("Pass", "2 Keys", "Triple Spin"); items for other games counted ("3 for others"). No separator between the
  two parts. The client scouts the locations once on connect (no hints created). YAML option `show_level_items`,
  default on (decided 2026-11-27).
* On a locked node: the title becomes `Locked: <level name>` and the top line
  `Requires:` lists what is missing: counts like `4/12 <gem icon>`, `0/5 <Gold relic icon>`, `1/3 Dimension Passes`
  (this dimension opens with the 3rd pass) or `2/4 Final Boss Keys`; masks as names, characters as game icons.
* The text appears within a few milliseconds of arriving and clears when you leave.

**Locks [built].** A locked node is given a blank level row, so pressing Enter does nothing.
Works on normal levels, bosses and B levels.

**Detection [built].** Clears, gems, tapes and relics come from the level itself (the finish line, the results
screen, the Time Trial hook), with the save read as a backup (re-synced with Archipelago on every connect).
Deaths are seen as they happen (DeathLink).

**Built since:** every setting and lock is read from the seed's slot data; the client
bridge (checks out, items in); dimension pass locks in game; extras and trap effects;
DeathLink. What is left is in `docs/ROADMAP.md` (the release plan).

**In-game client UI [built: planned 2026-11-28, tested 2026-11-29, merged 2026-11-30].** Less switching to the
Python client window. The Lua mod cannot open network connections, so the Python client keeps doing all the
networking and the game shows (and later sends) what goes through the bridge folder.

Order (decided 2026-11-28): 1. message feed, 2. collected-items panel, 3. connection status, 4. connect screen,
5. sending chat. 1 and 2 need no typing; typing in game (4, 5) is the big unknown and comes last.

1. **Message feed** (bottom left, just above the game's "Enter PLAY LEVEL" prompt; in levels too). DONE 2026-11-28
   (`ui_feed.lua`), tested in game on the map and in levels.
   * Shows only what involves this slot: items we send or receive (also our own items), hints about our items or
     locations, plus chat and server messages. Other players' swaps with each other are left out.
   * Colours as in Archipelago's own client: our slot magenta `EE00EE`, other players yellow `FAFAD2`,
     progression items plum `AF99EF`, useful slate blue `6D8BE8`, filler cyan `00EEEE`, traps salmon `FA8072`,
     locations green `00FF7F`, entrances blue `6495ED`, plain text white.
   * A few lines at most, newest at the bottom; each line fades after a few seconds.
   * Bridge: the client turns each server message (PrintJSON) into one line of `feed.txt`:
     `<number>\t<colour>\t<text>\t<colour>\t<text>...` (colour names as above, empty = white). The number only grows,
     so the mod shows each line once, also after the file was shortened or the game restarted (it starts at the end).
2. **Collected-items panel** (world map only; top right, below the lives counter and the Tab prompt). DONE
   2026-11-28 (`ui_items.lua`), tested in game.
   * Rows "Masks:", "Characters:", "Passes:" (only the kinds shuffled in this seed), all as pictures: owned ones in
     full colour, missing ones faded (30% opacity). Built from the items the mod already tracks (no new bridge data).
   * Pictures: masks `UI_OptionsMasks_001..004` (Lani-Loli, Kupuna-Wa, Akano, Ika-Ika); characters the rich-text
     icons `RichIcons_Tawna / _Dingo / _NeoCortex`; passes a skin portrait per dimension (owner's picks):
     Hazardous Wastes Rawkit Hed, Salty Wharf Booty Seeker, Tranquility Falls Papercut (Coco), Mosquito Marsh Party
     Gras, 11th Dimension Shreddin' the Gnar, Eggipus Marsupus Erectus (Coco), Bermugula's Orbit Interstellar
     Buccaneer, Sn@xx Future Past, Cortex Island The Classic, Final Boss Through the Wringer (Crash unless noted).
     Passes go 5 per row. If a picture cannot be found the name is shown instead (2 passes per row).
   * Tried and dropped: bigger pictures and labels, an outline around pictures, a white round badge behind them.
3. **Connection status.** DONE 2026-11-29 (`worlds/crash4/status.py`, `ui_status.lua`), tested in game.
   * The client rewrites `<bridge root>/status.txt` every 2 s and at once on a change: `STATE` (connected /
     connecting / waiting / reconnecting / refused / not_connected / closed), `SERVER`, `SLOT`, `REASON` (plain
     words), `TIME`. In the bridge root, as the game needs it before any seed is known.
   * The game shows "client not running" when `TIME` is 10 s old or the file is missing; a short line under the items
     panel on the map and in levels (green / amber / red, with "[F1] Connect [F2] Chat") and a feed line whenever the status changes.
   * "Option 1" (chosen 2026-11-29): the Python client keeps the networking, the game starts it. DONE: at game
     start, if no client runs, the mod starts it through the Archipelago launcher (`--from-game`); such a client
     closes within ~2 s of the game closing. A C++ client inside the game (UE4SS C++ mod with `apclientpp`) stays a
     stretch goal.
4. **Connecting** (split 2026-11-29):
   * **4a. Remember and reconnect:** the client saves the last details that worked (server, slot, password) in the
     bridge root; a client the game starts connects with them at once. Day to day: start the game, connected.
   * **4b. Connect box on a hotkey (owner, 2026-11-29).** DONE 2026-11-29 (`ui_connectbox.lua`), tested in game.
     **F1** (on the map, and since the polish in levels too) opens Server / Slot name / Password (filled in from the last details that worked) with a
     Connect button; Enter / Tab / the mouse move between fields; the mod writes `<bridge root>/connect.txt` (same
     lines as `last_connect.txt`), the client reads and deletes it and reconnects; with no client running the mod
     starts one, which takes the request. While it is open the game is in "UI only" input mode (no key reaches the
     game) and the mod's test keys pause.
5. **Chat from the game.** DONE 2026-11-29 (`ui_chat.lua`, `worlds/crash4/chat.py`), tested in game. **F2** on the
   world map (owner's choices: F2, map only; later also in levels) opens a one-line box just above the PLAY LEVEL
   prompt (the feed moves up meanwhile). `/show`, `/hide` and `/restart` handle the hidden client. Enter appends the line to `<bridge root>/chat.txt`; the client takes the file and handles each line
   like typing in its own window: chat, `!` commands (their replies, PrintJSON "CommandResult", show in the feed,
   one feed line per line), `/` commands. Not connected: the box keeps the text.

How to draw our own text (UI experiment 1, 2026-11-28, summary in `ui_common.lua`; the tries are in the git history): new text blocks
(one per colour, side by side), colour and the game's font (UI_Body_Font) written into their own structs. They are
only drawn when added to an Overlay panel: on the map the map screen's `Overlay_Button_Bottom_Left` (feed) and
`Overlay_Button_Bottom_Right` (a still spot for the items panel), in levels the HUD's root Overlay. Widgets added
to a CanvasPanel never show, and a layer of our own (a copied screen in the viewport) never showed either.

**Known limits:** masks have no inline icon in the game's own rich text (its icon table cannot be
extended from Lua; our own pictures next to text work, see the items panel); with the shuffle switched off, mask/character/count locks
are not applied yet.

## 6. Mask and character data (Decision E)

Filled in on 2026-11-26 (`LEVEL_MASK_REQUIREMENTS` and `LEVEL_CHARACTER_REQUIREMENTS` in `data.py`).

* **Characters** come from the crashbandicootwiki.com level table. Rush Hour needs both Dingodile and
  Tawna. Hook, Line, and Sinker; Home Cookin'; Fossil Fueled and Rush Hour are played only as other
  characters, so they need no masks (and their save keys have no "B").
* **Masks:** read from the game's level maps (mask pickup objects), see `docs/GAME_DATA.md`. Where one map
  folder holds a Crash level and its B level, only the wiki-confirmed level of the pair gets the masks; the other
  (Truck Stopped, Potion Commotion, Dino Dash, Rock Blocked, Shipping Error, Seeing Double) is left out for now.
* The requirements go to the mod in slot data (`requirements`: level key -> masks, characters), so the
  lock panel uses the same data as the generator.

**Difficulty curve (YAML `difficulty_curve`, default balanced):** every level has a difficulty rating from 1 to 10
(`LEVEL_DIFFICULTY` in `data.py`, worked out by `tools/difficulty_rating.py`; decided 2026-11-27). The rating mixes
community opinion ("hardest levels" lists) 35%, level length (Gold relic time) 20%, story position 15%, masks
needed 15%, tightness (developer time vs Gold/Platinum) 10% and box count 5% (box count not used for Dingodile
levels). With a curve, the shuffle sorts levels by rating plus a random spread and lays them over the nodes in map
order (see 4. Progression). Settings since Branch 2: Off, Balanced (spread 20, default) and Easy (spread 2; the old
"strict"); "gentle" was dropped (its numbers were close to strict's). Measured (Branch 2 tests, 8 seeds): average
rating of the first 8 levels to open: off 4.2, balanced 3.1, easy 1.8.

**Starting items (decided 2026-11-27):** when a start node gets a level that needs a mask or character (hidden
options), that item is given at the start.

**Before Branch 2** the generator had an "early plan" (which dimensions open first, a lean start), lock strictness,
lock scaling and lock kind weights, the Final Boss Pass and gem / relic goals. All of that was replaced by the design
in 4. Progression; the research behind the change is in `docs/branches/archipelago-updates.md`.

## 7. To revisit later

* **Difficulty ratings:** re-tune after more play-testing (weights in `tools/difficulty_rating.py`, or hand
  corrections per level). Known weak spots: character levels get few community points (lists mostly skip them);
  bosses have no relic times or boxes (The Past Unmasked comes out at only 3); no level is rated 6 or 9 (scores
  cluster; could switch to rank-based spreading).
* **Difficulty curve vs. pass order:** solved in Branch 2: the curve follows the seed's dimension order.
* **Mask data for six pair-map levels** (Truck Stopped, Potion Commotion, Dino Dash, Rock Blocked, Shipping Error,
  Seeing Double): need no mask in logic until checked.
* **Show starting items to the player** (see Starting items above).
* **Locks (Branch 5 ideas):** a lock share setting (fixed at 65% now), a second lock per level, locks that mix kinds,
  boss lock options; token counts on the Tab tracker.

## 8. Open questions

None right now. Decided on 2026-11-24: skins as locations and items, and skins as lock conditions (both stretch goals, options default off); separate Wumpa gem toggle (default on);
bosses are just checks; shuffle moves all non-boss levels incl. B levels, bosses
stay put; mask/character data was filled in on 2026-11-26 (section 6); Level Clear is a
location, not a token.

Decided on 2026-12-12 (Branch 3 code review), trade-offs kept on purpose:
- **DeathLink goes out at most once.** The client saves its place in outbox.txt before it sends a death, so a death
  is never sent twice (that would kill everyone twice), and a send that fails or a client stopped at that moment
  loses that one death. (Checks are different: they are sent again until the server has them; repeats are ignored.)
- **The save re-sync carries on after five failed tries.** A level the game never lets the mod read or fix cannot
  stop every check for good. The cost: old progress left in that one level could later be sent as a check. It needs
  a level that fails five times in a row, never seen in testing; blocking only such levels is on the roadmap.
