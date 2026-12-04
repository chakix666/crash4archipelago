# Crash Bandicoot 4 Archipelago: design (v4)

Status: living document, updated 2026-11-24. Each part is marked:

* **[built]**: works in the apworld and/or in the game mod.
* **[planned]**: decided, not built yet.
* **OPEN**: not decided yet. The owner decides.

Technical detail (hooks, widgets, lessons learned) lives in `ROADMAP.md` ("Findings worth keeping" and "Test history").

## 1. Goal

Beat Cortex's final boss on Cortex Island (The Past Unmasked). You do not need
every level or every gem. Which levels you actually need depends on the seed.
**[built in the apworld as the "Victory" event]**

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
  the **N. Verted Pass** item opens it (in the pool only with N. Verted checks on; every N. Verted check needs it),
  not beating N. Brio: the mod points the game's unlock setting (`BZUnlockLevel`, normally 4-BOSS) at a level that
  does not exist until the pass arrives, then at Rude Awakening (always done in a seed). Older seeds (no
  `nverted_item` in the slot data) keep the game's own unlock.
* **Stretch, later:** shuffling bosses between boss nodes, crate checks (every N crates, or each crate), colour gems,
  flashback levels as their own levels.

## 3. Items (what you receive)

| Item | Count | Purpose | Status |
|---|---|---|---|
| **Dimension Pass** | one per dimension except N. Sanity Island (9) | opens that dimension | [built in apworld], mod side [planned] |
| **Quantum Mask**: Lani-Loli, Akano, Kupuna-Wa, Ika-Ika | 4 | levels that need a mask need the item | [built in apworld], lock display in mod [built] |
| **Character**: Tawna, Dingodile, Cortex | 3 | levels played as that character need the item | lock display in mod [built], apworld item [planned] |
| **Gem items**, one per gem location, tied to its level and gem type (e.g. "Rude Awakening – Deaths 3 or Fewer Gem") | 3, 6 or 12 per level, matching the gem options | fills that gem in the game; counted by gem locks | [planned] |
| **Relic items**, one per relic location, per level and tier (e.g. "Rude Awakening – Gold Relic"); N. Sane relics the same | matching the relic options | fills that relic in the game; counted by relic locks | [planned] |
| **Flashback Tape items**, one per tape (e.g. "Flashback Tape 7") | 21 | unlocks that flashback level in the game; counted by tape locks | [planned] |
| **Skins** (cosmetic) | one per unlockable skin | received skins become wearable | **stretch**, option default off |
| **N. Verted Pass** | 1, with N. Verted checks on | opens N. Verted (progression; kept off the starting levels) | [built, tested] |
| **Triple Spin** | 1 | the faster spin you normally get from the final boss; the save's triple spin follows the item | [built, tested]; "Platinum / Developer relics need it" planned for Branch 2 |
| Extras: Extra Life, Wumpa Bundle, Aku Aku (one mask level), Invincibility, Shrink | rest of pool, `extra_weights` | | [built, tested] |
| Traps: Wumpa Drain, Lose Aku Aku, Nitro Countdown, Lose a Life, Low Gravity, Grow | Trap Percentage option (default 10%), `trap_weights` | | [built, tested] |

* **Dimension passes.** A locked dimension locks its map nodes **by map position**
  (for example 6-1, 6-2, 6-3, 6-BOSS), whatever levels the shuffle has put on
  those nodes. Option "Dimension Passes" (default on). If it is off, dimensions
  open in story order and no passes are added.
* **Masks and characters are Archipelago-only items.** The game does not store
  them, so the mod keeps track of what you have received.
* **Gems, relics and tapes are items (decided 2026-11-25).** The game only shows a gem, relic or tape as
  collected when its ITEM has been received, from any player. Collecting one yourself sends the check; the mod
  then removes it from the save again unless its item was received (kept as brief as possible so it does not
  confuse). Tapes unlock their flashback level natively. Stretch: a check for beating a flashback level.
* **Progress tokens (Decision A).** A lock counts the tokens you have *received*,
  not what you picked up in your own game, so the generator can always guarantee
  a path. While testing, the mod counts from the save file instead (placeholder).
* **Level Clear is a location, not a token.** Clearing a level is a check (it can
  give you any item, including a token), but there is no "Level Clear" item and
  locks do not count clears. The mod's test "clears" lock kind will be removed.
  Later the mod also fills the game's own gem display from received gems.
* **Skins (stretch goal, not in the first build; option default off).** One option turns on both halves: unlocking a skin in
  game becomes a location, and the skins themselves go into the item pool. When off,
  skins work as in the normal game. Technical warning: hooking
  `LavaSaveManager:SetRewardUnLocked` crashes the skins menu (ROADMAP, TEST G, I), so the mod
  must detect skin unlocks by reading the save, and give skins by *calling* that function, not hooking it.
* **Skin locks (stretch, separate option, default off).** Lets level locks also require
  specific skins (e.g. "needs the Tawna skin X") or a number of skins ("needs 3 skins").
  Only makes sense when skins are items.
* DeathLink is an option [built in apworld]; the death effects are left for later.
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

* **Dimensions** open with their Dimension Pass. N. Sanity Island is open from the start.
* **Levels are shuffled across dimensions** (Decision B), **always on (no option), decided by the seed**
  (the generator picks the node -> level list, the client passes it in slot data, the mod applies it).
  Every non-boss level, **including the 10 B levels**, can end up on any non-boss node, fully mixed (normal
  and B nodes alike), also the two starting nodes on N. Sanity Island. **Bosses and the 10 flashback-tape
  nodes stay where they are.** N. Verted needs nothing extra (same node, N. Verted version of its level).
  A B level on a starting node is allowed but weighted to be rare, and the generator must then give its
  character early, so nobody is soft-locked. [built: apworld + mod]
* **Bosses are just checks.** Beating a boss sends its location checks; it does
  not open anything. Dimension Passes alone decide which dimensions are open.
* **Final boss requirement (only The Past Unmasked; decided 2026-11-25), YAML choice:**
  (1) all Dimension Passes + a new **Final Boss Pass** item; (2) X gem items + Y relic items received (numbers
  chosen by us as defaults, changeable in the YAML); (3) both. **Default: (1).** Other bosses get normal random locks like any level.
* **Locks are randomised per seed**, with YAML options for how strict they are, how they scale and which kinds are
  used (see "Lock scaling" below).
* **Every level can have a lock** on top of its dimension pass [lock display built in the mod;
  generator rules planned]. A lock is any mix of:
  * a mask and/or a character item,
  * counts of received tokens: gems, relics (any tier, or one specific tier, e.g. "3 Gold"), tapes.
* Bosses and B levels can be locked the same way. [built in the mod]
* The first reachable level has no lock.
* The generator must keep the final boss always reachable, never need 100% of
  anything, and place progression items in reachable checks first (Decision F). [planned]
* Inside a dimension the game opens paths node by node. Today the mod opens them
  with a test key (F6); this becomes automatic. [planned]

## 5. In-game behaviour (mod)

**Level info panel [built, see ROADMAP TEST F, H, J].** Standing on a node shows the
Archipelago state of the level that node really loads:

* Gem outlines: red = check still to do, green = done, purple = not a check in this seed.
  (Purple will mean "not in logic yet" once the mod has the logic data.)
* Top line on an open level: `Checks:` plus game icons for every check still to do
  (Crash = level clear, Berry = N. Verted clear, tape, N. Sane relic, relic tiers, TFB = Developer), then
  `Items:` with what is behind those checks, summed up and short: game icons where they exist (gems, relic tiers,
  N. Sane relic, tape, Tawna/Dingodile/Cortex, Wumpa = any filler item, Death = trap), else short words ("Pass", "2 Masks",
  "Boss Pass"); items for other games counted ("3 for others"). No separator between the two parts. The client scouts the
  locations once on connect (no hints created). YAML option `show_level_items`, default on (decided 2026-11-27).
* On a locked node: the title becomes `Locked: <level name>` and the top line
  `Requires:` lists what is missing: masks as names, characters as game icons,
  counts like `4/12 <gem icon>` or `0/5 <relic icons>`.
* The text appears within a few milliseconds of arriving and clears when you leave.

**Locks [built].** A locked node is given a blank level row, so pressing Enter does nothing.
Works on normal levels, bosses and B levels.

**Detection [built].** Clears, gems, tapes and relics are read from the save.
Deaths are left for later (Phase 6).

**Still to build [planned]:** read every setting and lock from the seed's slot data
instead of the test switches; the client bridge (send checks, receive items);
dimension pass locks in game; filler and trap effects; DeathLink.

**In-game client UI [done on branch `feature/ingame-ui`, planned 2026-11-28, all tested 2026-11-29; merge after the test-key tidy-up].** Less switching to the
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

**Difficulty curve (YAML `difficulty_curve`, default gentle):** every level has a difficulty rating from 1 to 10
(`LEVEL_DIFFICULTY` in `data.py`, worked out by `tools/difficulty_rating.py`; decided 2026-11-27). The rating mixes
community opinion ("hardest levels" lists) 35%, level length (Gold relic time) 20%, story position 15%, masks
needed 15%, tightness (developer time vs Gold/Platinum) 10% and box count 5% (box count not used for Dingodile
levels). With a curve, the shuffle sorts levels by rating plus a random spread and lays them over the nodes in
story order, so early nodes tend to get easier levels. Ratings have one decimal (2026-11-27: whole numbers threw away
differences inside a step). Spreads: balanced 20, gentle 5, strict 2 rating points. Measured over 200 seeds, average
rating of the first 8 map nodes: off 4.27, balanced 3.17, gentle 2.29, strict 1.85; a hard level (7+) on one of those
nodes: off 76% of seeds, balanced 19%, gentle and strict never.

**Starting items (decided 2026-11-27):** when a start node gets a level that needs a mask or character, that item is
given at the start (e.g. Off Beat on node 1-2 -> Lani-Loli Mask from the start). Kept as is. Later: make this visible
to the player (e.g. a message on the first map load: "You start with: Lani-Loli Mask").

**Lean start (decided 2026-11-27):** the two start levels may only hold the key items the early plan puts there
(passes, masks, characters, Final Boss Pass); all other key items must be found further out. The early plan opens
2 dimensions (target 30 playable checks; 40 with hard locks, which need more room). Measured over 200 seeds (gentle):
passes on the start nodes always 2 (before: 3 or more in 82% of seeds); masks there incl. start items 0/1/2 in
26/62/12% (before up to 3). Among equally cheap dimensions the early plan prefers the one opening the most checks.

**Early progress:** at least two dimensions are opened early (their passes go in the start checks), and
more until about 40 checks are playable. Each opened dimension gets a level that can really be played:
its missing masks/characters go early too, or are given at the start if the start checks are full.

**Lock scaling (decided 2026-11-27, idea from the Crash Team Racing world).** Option `lock_scaling`:
* `progressive` (default): the generator walks the map in the likely play order (start nodes, then the dimensions the
  early plan opens first, then the rest in story order). It keeps a running count of the gems / relics / tapes whose
  checks could be done so far. A level that gets a lock (chance per strictness: 30 / 50 / 75%) asks for part of that
  count (40 / 60 / 80% for easy / medium / hard), and 66% of locks are cut further to 60%. A stage cap applies: the
  walk is split in 4 stages and stage n may ask for at most n/4 of the strictness maximum (6 / 12 / 20% of the
  pool). So no lock asks for more than the levels before it hold, and locks grow through the game.
  Order of work: a first early plan (no locks) gives the first dimensions; locks are sized; the real early plan runs
  with the locks (same first dimensions, may add one more if the start is too tight); if it added one, locks are
  sized again along the final order. Each level draws from its own random generator, so only moved levels change.
* `classic`: any lock up to the strictness maximum, anywhere (the old behaviour).
* Lock kind weights (`lock_weight_gems / relics / tapes / nsane`, 0-10, default 4 / 2 / 1 / 1; 0 = never), used by
  both styles. N. Sane relic locks (owner, 2026-11-29) only happen with N. Sane Relic Checks on.
* A gem / relic / tape / N. Sane item is progression only when this seed counts its kind (a lock, or the final
  boss); otherwise it is filler (code review 2026-11-29, owner agreed). The counts are kept as running totals in
  Archipelago's CollectionState (`collect` / `remove`), not added up on every rule check.
* Measured with `tools/compare_locks.py`, 100 seeds per row. "Early" is the first 10 nodes of the play order;
  "too big" means a lock asks for more than the levels before it hold:

  | strictness | setup | locked | mix gem/relic/tape | early avg / max | late avg | too big | generates |
  |---|---|---|---|---|---|---|---|
  | easy | old (classic, equal) | 11.5 | 36/34/31 | 3.3 / 13 | 3.3 | 1% | 100% |
  | easy | new (progressive) | 11.7 | 57/29/15 | 2.6 / 4 | 9.7 | 0% | 100% |
  | medium | old (classic, equal) | 20.4 | 34/33/33 | 6.4 / 27 | 6.5 | 2% | 100% |
  | medium | new (progressive) | 19.2 | 56/29/15 | 4.6 / 7 | 19.0 | 0% | 100% |
  | hard | old (classic, equal) | 29.9 | 35/33/32 | 11.0 / 45 | 11.2 | 5% | 100% |
  | hard | new (progressive) | 28.6 | 57/29/14 | 7.5 / 12 | 31.3 | 0% | 100% |

  Hard + progressive over 200 seeds: 199 generate (seed 120 fails in the test fill: early dimensions full of
  mask/character levels). Classic hard: 200/200.

## 7. To revisit later

* **Difficulty ratings:** re-tune after more play-testing (weights in `tools/difficulty_rating.py`, or hand
  corrections per level). Known weak spots: character levels get few community points (lists mostly skip them);
  bosses have no relic times or boxes (The Past Unmasked comes out at only 3); no level is rated 6 or 9 (scores
  cluster; could switch to rank-based spreading).
* **Difficulty curve vs. pass order:** the curve makes early *map* nodes easy, but Dimension Passes arrive in random
  order. Could favour easy levels in the dimensions that open first.
* **Mask data for six pair-map levels** (Truck Stopped, Potion Commotion, Dino Dash, Rock Blocked, Shipping Error,
  Seeing Double): need no mask in logic until checked.
* **Show starting items to the player** (see Starting items above).
* **Lock scaling:** late locks on hard are big (avg ~31 items); check in play-testing. Hard + progressive fails the
  test fill about 1 seed in 200. Possible additions: N. Sane relics as a lock kind; a second lock per level (e.g. for
  its N. Verted or relic checks, like CTR's two-stage pads); combined-kind locks.

## 8. Open questions

None right now. Decided on 2026-11-24: skins as locations and items, and skins as lock conditions (both stretch goals, options default off); separate Wumpa gem toggle (default on);
bosses are just checks; shuffle moves all non-boss levels incl. B levels, bosses
stay put; mask/character data stays placeholder for now; Level Clear is a
location, not a token.
