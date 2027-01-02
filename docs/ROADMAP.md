# Roadmap

How the project got here, where it is now, and what comes next. `DESIGN.md` says what the randomiser is;
`FINDING_HOOKS.md` says how the mod reads and changes the game. Every branch has a working file in `docs/branches/`
with the full story: its scope, the decisions, the tries and the tests.

Legend: `[x]` done, `[ ]` to do.

## How every branch works

1. **Brainstorm** the scope with the owner (what is in, what is out) and write it into the branch file.
2. **Build and test** one piece at a time. Anything in `mod/` is tested in the game by the owner, one risky change per
   round, with a log line that proves it worked.
   - **Before** each round in the game: `python tools/compare_visit.py` shows what the mod does differently from the
     branch it goes into.
     Every difference must be one the round was meant to make.
   - **After** it: `python tools/read_log.py` on the game's log shows every error and the slowest steps.
3. **Polish**: anything that came up on the way.
4. **Update the documents**: check every one (README, HOW_IT_WORKS, the game page, the setup guide, DESIGN, DEVELOPMENT,
   FINDING_HOOKS, GAME_DATA, CLAUDE, this roadmap) against what the branch changed.
5. **Code review** of the whole branch.
6. **Fix** what the review finds.
7. **Update the documents again** with what the fixes changed.
8. **Merge** into `1.0.4` or `1.1` (below; a pull request, the GitHub checks green).

### Where a branch goes

- **`main`** is what players have. It only changes at a release.
- **`1.0.4`** collects fixes: bugs, speed, tidying. Nothing new for the player.
- **`1.1`** starts from `1.0.4` and collects the new features.

1. A fix goes into `1.0.4` first, then `1.0.4` is merged into `1.1`. Never the other way round: that would bring the new
   features into the fixes.
2. A bug that is only in a new feature is fixed in `1.1`.
3. Whichever is ready first is released and goes into `main`. `1.0.4` is not released for its own sake, only when a bug
   breaks the game. If `1.1` comes first, it has every fix in it already and `1.0.4` is not needed any more.
4. After a release of `1.0.4`, the next fixes go into `1.0.5`, made from `main`.

## Before the branches

The first version was built in phases, straight on `main` and one feature branch:

- [x] **Foundations:** the apworld, the client and its file bridge, the UE4SS Lua mod; the game's 43 level keys
      read from real saves.
- [x] **Detection:** every check read from the level itself (finish line, results screen, tape object, the Time
      Trial hook), not from the save; boss clears through the level watch.
- [x] **Game data:** masks per level from the game's map files, characters per level, tape levels, relic times.
- [x] **The world map:** walking while locked, blocking a locked level, the full shuffle across dimensions, the lock
      text on the level panel, bosses and B levels.
- [x] **The generator:** Dimension Passes, level locks, the shuffle, the difficulty curve, the goal, slot data for
      the mod; tested over many seeds and against real Archipelago.
- [x] **The mod runs from the seed:** locked levels blocked, what they need shown, the save matched to Archipelago
      on every connect.
- [x] **Effects and DeathLink:** the first extras and traps, DeathLink both ways.
- [x] **Real Archipelago:** played with a real server in a multiworld with Crash Team Racing.
- [x] **The in-game client UI:** the message feed, the collected-items panel, the connection status, the game
      starting and closing the client, F1 to connect, F2 to chat, developer mode for the test keys.
- [x] **Four code reviews**, every point checked against the code and fixed: the bridge files (nothing lost or sent
      twice over reconnects and restarts), held checks, safe file writes, the mod split into one file per feature,
      the GitHub checks.

## Release 1.0

### Branch 1: Traps and Extras ([`traps-and-extras.md`](branches/traps-and-extras.md))
- [x] The counters on screen update at once (issue #1).
- [x] New extras and traps: Aku Aku, Invincibility, Shrink, Lose Aku Aku, Nitro Countdown, Lose a Life, Low
      Gravity, Grow; weights for each in the YAML.
- [x] The Triple Spin and the N. Verted unlock as items.
- [x] Polish, two code reviews, merged.

### Branch 2: Archipelago updates ([`archipelago-updates.md`](branches/archipelago-updates.md))
- [x] Progressive Dimension Passes in a random order per seed, and Progressive Final Boss Keys as the goal.
- [x] Locks by dimension, in waves, sized on the tokens the earlier levels hold.
- [x] Presets, option groups, the `archipelago.json` manifest, Archipelago 0.6.8.
- [x] Universal Tracker support and the website's slot links.
- [x] Difficulty curve against the pass order, consistent item names.
- [x] Polish, two code reviews, merged.

### Branch 3: Polish ([`polish.md`](branches/polish.md))
- [x] No freeze on the first extra in a level; no hitch on coming back to the map, opening F1 / F2 or walking.
- [x] The right map spot after a level; the routes and islands even when the map starts late (issue #2).
- [x] Cutscenes skipped when entering a level from the map; a new save goes straight to the dimension map.
- [x] F3 / `/report` bug reports; the starting items shown; a game build check at start-up.
- [x] Clean-up: the finished research code removed, the crash rule everywhere (game objects kept by name), every
      file keeps its own names.
- [x] Two code reviews fixed in seven rounds (the GitHub checks now also run on Windows and Archipelago 0.6.7),
      merged.

### Branch 4: Admin ([`admin.md`](branches/admin.md))
- [x] Release packaging: `tools/package_release.py` builds the apworld, the game files zip (UE4SS included), the
      example YAML and the release notes. Version 1.0.0.
- [x] License: MIT.
- [x] Every document reviewed with the owner (README, How it works, the game page, the setup guide, DESIGN,
      ROADMAP, FINDING_HOOKS, GAME_DATA, DEVELOPMENT, CLAUDE).
- [x] The setup guide checked against a clean install, with UE4SS included in the release.
- [x] Delete the merged branches (all seven on GitHub, every one already in `main`).
- [x] Code tidy: comments say what the code does now (the history is in the branch files and git), and
      `diagnostics.lua` is renamed `core.lua` (checked in game by the owner).
- [x] Polish: the GitHub checks use `actions/checkout@v6` and `actions/setup-python@v6` (Node.js 24; the old ones
      used Node.js 20, which GitHub is retiring).
- [x] Polish: a description and topics in the GitHub page's About box (set by the owner).
- [x] Polish: forms for new GitHub issues (a bug report asking for the F3 zip, an idea form).
- [x] Release 1.1 sorted by type with the owner: New Checks, New Items, Locks and Goals.

### The release
- [x] Tag `v1.0.0` on `main` and publish the GitHub release. (No release candidate, owner: the clean-install test
      was done in Branch 4, and fixes come as patch releases, 1.0.1 and on.)
- [x] The Archipelago Wiki page, live: https://archipelago.miraheze.org/wiki/Crash_Bandicoot_4:_It%27s_About_Time
      (linked as the website in the GitHub About box; added to the wiki's Crash series page and games bar).

### Patch 1.0.1: fixes from the first playthrough ([`fix-level-checks.md`](branches/fix-level-checks.md))
- [x] Gems not sent when the results screen cannot be read: the end-of-level object is the backup (#12).
- [x] Time Trial relics read from the wrong copy of the Time Trial object after restarts (#13).
- [x] Lag spike when an extra or trap arrives: the slow first lookups moved to the level's intro (#14).
- [x] Slow loading: UE4SS's hidden debug window; the release's settings switch it off (#15).
- [x] After a map cutscene, a spot showed and started its real level, not the shuffled one (#16).
- [x] Polish, release notes and version 1.0.1.
- [x] Code review (two reviewers): Time Trial relics hardened, map hold and warm-up order fixed, clearer log lines.
- [x] In-game test of the review fixes (rounds 6 and 7).
- [x] Merge, release (v1.0.1, 14 Dec).

### Patch 1.0.2: Aku Aku lost in a vehicle ([`fix-aku-aku.md`](branches/fix-aku-aku.md))
- [x] A mask the game does not give stays on the waiting list and is tried again (#18).
- [x] In-game test (the mask came as soon as the owner got off the vehicle).
- [x] The same protection for every effect on Crash (Shrink, Grow, Low Gravity, Lose Aku Aku, Nitro Countdown).
- [x] In-game test of that (Shrink waited for the end of the ride, a Wumpa Bundle did not).
- [x] Version 1.0.2, merge, release (v1.0.2, 19 Dec).

### Patch 1.0.3: levels started from Level Stats ([`fix-level-stats.md`](branches/fix-level-stats.md))
- [x] A level locked in the seed cannot be started from Level Stats (the map's menu and the pause menu) (#20).
- [x] A level started from there sends its checks for the right level.
- [x] Safety net: checks and the goal of a level that is not open in the seed are kept until it is, whatever the way in.
- [x] A received tape or N. Sane Relic is prepared for a level started from Level Stats too, as on the map.
- [x] The lists in Level Stats in the seed's order, with the details and the picture of the right level.
- [x] Level Stats names a locked level as the map does ("Dimension Locked", "Locked: ..."); a locked dimension also
      hides the pictures and details of its levels.
- [x] Level Stats shows the gems with the map's outlines (red = check to do, green = done, purple = not now).
- [x] Level Stats shows the map's line: "Requires: ..." of a locked level (instead of the chat message, which is not
      seen while the menu is open), "Checks: ..." of an open one; tape, relic and star show their checks too.
- [x] The level preview (where you choose the normal level or N. Verted, from the map and from Level Stats) shows the
      same: outlines, checks left, what is missing (owner's idea).
- [x] Level Stats opens at the spot you stand on in the seed.
- [x] Polish: a level's N. Verted version and time trials open when its clear was sent by hand (`/send_location`), not
      only when it was beaten in the game; a clear of the final boss that only the server has never sends the goal.
- [x] Polish: a received tape stays hidden until the run started from Level Stats; locks open at once when an item
      arrives (Level Stats; a map spot you stand on says to step off and back on); the tape looks the same from both
      ways in.
- [x] Polish: the number of checks left after each level's name, "All checks done", clearer outline colours in Level
      Stats and the preview, the line in the middle, Level Stats in the README and the guides.
- [x] Polish: the outline colours on the map, on a dark edge so they show on bright ground (owner's idea).
- [x] Polish: no gems on the map's panel for bosses.
- [x] Test in the game: an N. Sane Relic prepared for a level started from Level Stats.
- [x] Polish: the N. Sane Relic with an outline in Level Stats and the preview (owner's idea).
- [x] Level Stats is called "Tracker" in the map's menu, the pause menu and the map's prompt (owner's idea).
- [x] Tracker and preview: the line does not name the tape and the N. Sane Relic, which have a picture there (owner's
      idea).
- [x] One spelling everywhere: "N. Sane Relic" (docs, option texts, log).
- [x] Every document checked against this branch and the patches before it.
- [x] Code review (two reports): six rounds of fixes, listed in the branch file. Among them: no password in logs and bug
      reports, DeathLink follows the seed, one failing item does not stop the rest, no second client, crash safety,
      effects that end on a vehicle, "tapes only" seeds.
- [x] From the tests of those: less stutter when a level starts, received gems shown on locked levels, the right name on
      the map after a walk, no gems for a boss of a locked dimension in the Tracker.
- [x] **After the code review: every document checked again** (owner's reminder).
- [x] Version 1.0.3, release notes, merge, release (v1.0.3, 1 Jan), the reply on #20.

### Patch 1.0.4: clean-up ([`clean-up.md`](branches/clean-up.md)) - current
Released only if a bug breaks the game before 1.1 is ready. No new features: what the code reviews of the patches before left for later.
- [x] The Lua tests split by feature, a test for the crash rule, a linter for Lua.
- [x] Errors inside the mod are written to the log; the mod and the client compare their versions.
- [x] Dead code and copies out, the longest functions in named parts.
- [x] House rules with a test, a limit on searches of the whole game, and two tools: what does the mod do differently
      (`compare_visit.py`), what went wrong or was slow in the game (`read_log.py`).
- [x] Found with them: up to 0.3 s freeze at the finish line for every restart of a level.
- [x] The client: no new `tasklist` program every 2 seconds, no waiting for a file the game holds.
- [x] The code review, rounds 1 to 3: a save that fails is tried again (no item twice), the backup cannot be lost, "wrong
      password" is said, no chat line lost, no old deaths sent again.
- [x] The code review, round 4: `effects.lua` and `map_shuffle.lua` split, one entry per extra and trap, the last copies
      out.
- [x] Three in-game tests, polish, documents, code review.
- [ ] The GitHub checks, merge into `1.0.4`, start `1.1` from it.

## Release 1.1

Every branch below goes into `1.1` ("Where a branch goes", above). They are listed in the order they are built.
After New Checks: decide whether those are released on their own first.

### Testing Tools
Tools for developer mode that make testing in the game faster; players never see them. The scope is brainstormed when the
branch starts.
- [ ] **A test seed** with every kind of level close to the start, and a list of what is where.
- [ ] **Ready-made situations** with one button (one gem short, an item that arrives while you stand on a spot...), in the
      debug panel.
- [ ] **Start any level directly.**
- [ ] **Jump to the finish line, or to a part of a level** (research: can the mod move Crash?).
- [ ] The last test of every branch is still played the normal way: a shortcut can hide a bug.

### Client inside the game
The mod talks to the Archipelago server itself, without the separate client program.
- [ ] **First a small test, before anything else:** can the game load
      [lua-apclientpp](https://github.com/black-sliver/lua-apclientpp) (the Lua version of the C++ client library
      `apclientpp`) inside UE4SS, connect to a local server and to archipelago.gg (a secure connection: it brings no
      certificates), and stay stable? It must be the right build for UE4SS's own Lua 5.4; a wrong one is likely to crash.
      The Archipelago mods for Spyro Reignited Trilogy (also UE4SS 3.0.1) and Palworld work this way. If it does not
      work here, the branch stops.
- [ ] Then everything the Python client does: reconnecting, items, checks, scouting, DeathLink, chat and commands, the
      feed, the status, bug reports. The Python client stays until the new one has done all of it in real games.
- Gains: nothing extra to start, items and checks at once, no Archipelago needed to join a game, one program less on other
  systems.

### New Checks
New things in the game that send a check when you do them.
- [ ] **First step: one comparison in `sync.lua`** (code review ST-8): `Sync.tick` and `Sync.enforce` both compare the save
      with what Archipelago wants. New checks would have to be added to both. It writes the save: its own round in the game.
- [ ] **Skin unlocks** as checks (option, off by default). Read them from the save and never hook
      `SetRewardUnLocked` (it crashes the skins menu). The game's skin list (`SPSkinDataTable_PC`) gives each skin's
      name, character, the level that unlocks it and its portrait.
- [ ] **Colour gems** as checks.
- [ ] **Crates** as checks (every N crates, or each one).
- [ ] **Flashback levels** as checks.
- [ ] **The save re-sync:** a level it could not read or fix after five tries keeps its save-based checks back until
      it is fixed, with a feed line (today the re-sync carries on; see DESIGN.md).

### New Items
New things you can receive from the multiworld.
- [ ] **Skins as items:** a skin is only usable once you receive it.
- [ ] **Progressive power-ups** that make your character easier or give new skills (design and research first):
  - Progressive Speed Running: makes Time Trial relics easier.
  - Progressive Crates: makes finding and breaking crates easier.
  - Progressive Side Character.
  - Progressive N. Verted: the first opens N. Verted, later ones make it easier (fewer mirror or visual effects,
    extra checkpoints or lives). One item gating half the map made many seeds fail; today N. Brio's Potion is an
    early item.
  - Permanent upgrades, such as one free Aku Aku per level.
  - Other ideas from the brainstorm.
- [ ] **More extras and traps** (each idea first needs a quick test that the mod can trigger it; traps make a seed
      harder, never impossible). Extras: Aku Aku at level start, a "Wumpa magnet", a checkpoint shield (the next
      death does not count for the Deaths gem), a slow-motion burst (Kupuna-Wa's time slow). Traps: Nitro rain or a
      Nitro next to you, reversed or slippery controls, heavy gravity, a camera shake, a short HUD blackout. Options:
      strength, a per-item on / off list, trap durations.
- [ ] **Masks and characters back** as items (the code and options exist, switched off): they made too many seeds
      fail. Idea: the first dimension always has a level that needs nothing new.
- [ ] **Mask data for the six shared-map levels** (Truck Stopped, Potion Commotion, Dino Dash, Rock Blocked,
      Shipping Error, Seeing Double): checked in the game with mask logging, no guessed data. Needed only once masks
      unlock things again.
- [ ] **Token counts on the items panel:** gems, N. Verted gems, each relic tier, tapes, N. Sane Relics.

### Locks and Goals
What opens a level, and what wins the game.
- [ ] **Skins and colour gems** as lock conditions.
- [ ] **Lock ideas:** a second lock per level (e.g. for its N. Verted or relic checks, like Crash Team Racing's
      two-stage pads), locks that mix kinds, the lock share (65% now) as a player setting.
- [ ] **Boss locks:** bosses are locked like any level in their dimension's last wave. Ideas once bosses hold more
      checks: "clear the dimension first", a two-kind lock, or the boss holding the next pass.
- [ ] **Other goal modes** besides the Final Boss Keys.
- [ ] **The game's own Triple Spin unlock:** beating the final boss still turns it on (the mod takes it away again at
      the next level without the item). Fine while the final boss is the goal; look again for other goals.
- [ ] **Shuffle the bosses** between the boss spots.
- [ ] **Seeds that cannot be filled:** measured in the review of the clean-up (solo seeds, Archipelago 0.6.8): preset
      Easy 22 of 1,000, only the relics set to Sapphire 10 of 600, defaults 7 of 1,800, preset Hard 0 of 150. Only N. Sanity Island's 18 checks are open
      at the start, and almost every item is progression; making the first pass an early item made it worse. Idea:
      only as many tokens of a kind are progression as the biggest lock of that kind needs, plus a margin; measure on
      hundreds of seeds before and after, per preset and with one player. (Keeping only some copies as progression was
      tried once and dropped, `items.py`: find out why first. Not tried yet: placing the passes and keys first.)

### N.Hanced
Seeds for the mod [Crash Bandicoot 4 N.Hanced](https://www.nexusmods.com/crashbandicoot4itsabouttime/mods/194) by
Rayrobi, which reworks the levels. May also wait for a release after 1.1. Not compatible today: a seed asks for checks
that this mod does not have.
- [ ] **First: play with both installed** and make a bug report. Do they run together, and which levels, gems and keys
      does the game have then?
- [ ] **An option "played with N.Hanced"** with its own data, as far as its page tells: no N. Verted, two gems per
      level (crates, hidden), other relic times and a Master Relic, tapes in Time Trials, Rush Hour as two levels
      (Traffic Jammed and Railing It).
- [ ] Our own numbers for it: difficulty, masks and characters per level, locks, the Tracker.
- [ ] Ask its author. We link to the mod and never ship its files.

## Ideas for later

- [ ] **Mask pictures on the "Requires:" line.** The game's icon table for its text cannot be changed from Lua.
      Options: picture widgets next to the line, or a patch with extra icons (breaks on game updates).

## Looking into it

- **Steam Deck and Linux** (#22): not supported and not tested; no promise and no version.

## Dropped

Co-op / second-player awareness. An outline or badge behind the items panel's pictures, a pause while F1 / F2 is open
(it did not stop the relic timer), a Disconnect button. A client icon in the Launcher (optional for Archipelago;
skipped). Converting the tests to pytest (they already run under it) and smaller Archipelago stand-ins in
the tests: little gain for the work.
