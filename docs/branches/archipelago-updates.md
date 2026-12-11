# Branch 2: Archipelago updates (`feature/archipelago-updates`)

The working file for this branch (rule in `CLAUDE.md`): checklist, decisions, tries and findings. Lasting game
facts move to `docs/FINDING_HOOKS.md` at the merge. Started 2026-12-04 from `main` after the Branch 1 merge (PR #7).

## Summary: what this branch changed (for the review and the merge)

**Packaging.**
- An `archipelago.json` manifest in the apworld (world version 0.2.0, minimum Archipelago 0.6.7); it is accepted by
  0.6.8's loader (`tools/check_apworld.py`).
- A bug report page.
- The GitHub test job runs on Python 3.11 and 3.12.

**Generator (`worlds/crash4/`).** The early plan and its options are gone. In their place:
- **Map:** N. Sanity Island is open. Nine Progressive Dimension Passes open the other dimensions in a random order per
  seed, or all are open. Bosses stay on their nodes. The difficulty curve (Off / Balanced / Easy) follows that order.
- **Locks:** on every level except the two starting ones and the final boss. One token kind each, picked from eight.
  65% of what the levels before it hold, at least 2. Sized by dimension, in waves.
- **Goal:** Progressive Final Boss Keys (4 of 8 by default). The final boss needs nothing else.
- **Items:**
  - tokens are named after their check, e.g. "Gem (Rude Awakening - Hidden)";
  - N. Brio's Potion replaces the N. Verted Pass;
  - the Triple Spin is needed in logic for Platinum / Developer relics;
  - the potion and the spin are early items;
  - masks and characters are hidden options, off.
- **Options:** grouped, with presets Easy / Normal / Hard / Extreme. Impossible combinations give a clear error.
- **Player features:** a spoiler log (dimension order, map, locks, early items, goal), location groups and item groups.
- **Classification:** tokens of a kind some lock counts are plain progression and take part in balancing. The "label
  fix" was tried and dropped after the multiworld check.

**Mod (`mod/Crash4AP/`).**
- Progressive passes and keys, with lock texts such as "1/3 Dimension Passes" and "2/4 Final Boss Keys".
- The new lock kinds, with game icons.
- Item names in the log match the generator's.
- The tracker:
  - its Passes row (story order) lights up the open dimensions;
  - its "Progression" row shows Triple Spin, N. Brio's Potion and "x/y" plus the final boss's map icon for the keys.
- Seeds from before this branch are no longer supported (owner, 2026-12-11).

**Client.** The website's slot links (`archipelago://`) open the client through the Launcher. The password is never
shown. No custom Launcher icon (owner).

**Tests and tools.**
- The stand-in Archipelago now counts like the real one.
- New `tests/test_ap_rules.py`: Archipelago's own world checks.
- New `tests/test_real_ap.py`: the real `test/general` plus real seeds.
- New `tools/multiworld_check.py`.
- Results: 360 real seeds, 780 multiworld seeds and Archipelago's general tests, no failures.
- The nine research tools of the old design were removed (owner, 2026-12-11); they are kept under the git tag
  `research-round2`.

**Docs.** The game page, `README.md` and `docs/DESIGN.md` (v5) describe the new design.

**Tested in game by the owner (2026-12-11):**
- B1 (passes, keys, locks);
- B2 (tracker, key picture);
- the slot link;
- the mod without old-seed support.

**Moved to Branch 5:**
- masks and characters back;
- boss lock options;
- a lock share setting;
- other goal modes;
- progressive N. Verted power-ups;
- token counts on the Tab tracker;
- a client icon.

## Checklist

1. [~] **Brainstorm the exact scope** (owner, 2026-12-04). The list from `docs/ROADMAP.md`:
   - Packaging and version:
     - `archipelago.json` manifest in the apworld, with a version number (Archipelago 0.6.7 warns that apworlds
       without one stop working in 0.7.0).
     - A newer Archipelago version: can and should we move past 0.6.7?
     - Submission requirements, technical side (the paperwork side is in Branch 4, Admin).
   - Generation and locks:
     - N. Sane relic locks: maybe a bigger share (only 38 exist: medium locks top out near 5, early ones at 2).
     - Hard locks: late locks are big (~31 items); hard + progressive fails the test fill ~1 seed in 200.
     - Lock ideas: a second lock per level (its N. Verted or relic checks, like CTR's two-stage pads); locks that mix
       kinds.
     - The early-progress plan counts N. Verted checks as playable at the start; leave them out unless the N. Verted
       Pass is early (Branch 1 code review, #12).
     - Triple Spin rule: Platinum / Developer relics need the Triple Spin (then progression; an extra without those
       relics; a key item kept off the starting levels). Needs the hard-lock work: tried 2026-11-30, hard locks +
       Platinum / Developer relics never finished filling.
     - Not planned: Universal Tracker on seeds made before 2026-11-30.
   - Tuning: the difficulty ratings (`tools/difficulty_rating.py`: character levels get few community points, bosses
     come out low, no level rated 6 or 9); the difficulty curve together with the pass order.
   - **Added by the owner (2026-12-04), last: consistent item names** ("tokens"), cosmetic. Worked on after the
     brainstorm. Notes so far: dimension passes follow the game's names (some start with "The"); "N. Verted Pass"
     reads like a dimension pass, "Triple Spin" has no type word; characters have no type word (masks do); gems
     put "N. Verted" in front; "N. Sane Relic" (the game: "N. Sanely Perfect Relic"); items say "X (Level)",
     locations "Level - X"; extras have no type word, traps end in "Trap". Open: which items, what "consistent"
     means, and whether the in-game texts follow.
   - **Decisions (owner, 2026-12-04):**
     - In: the manifest, Archipelago 0.6.8 (the latest release, 2026-10-04; CI uses 0.6.7), the technical
       submission requirements. (Note: `worlds/crash4/archipelago.json` exists since the first commit, with only
       `game` and `world_version`: find out what the warning wants.)
     - **N. Sane relic locks, widened:** look at all the lock weights; dry runs of many seeds to see whether the
       locks are too strict or too lax; a rough formula for the time a seed takes to complete.
     - Hard locks: decided by what the dry runs show.
     - Lock ideas (second lock per level, mixed locks): moved to Branch 5 (New Checks and Locks).
     - The early-progress plan and N. Verted: in. The Triple Spin rule: in.
     - Difficulty ratings and curve: judged from the dry runs.
     - Item names: last, after the brainstorm.
     - Added (owner agreed all): hints that say where a level is on the map; a better spoiler log; location groups;
       option presets and option groups; a dry-run tool; Archipelago-style tests; Universal Tracker on new seeds.
     - A **Polish** step before the code review (owner).
   - [x] Scope agreed (2026-12-04).
2. [ ] **Build and test**, in this order (one piece at a time; mod changes tested in game):
   1. [x] **Archipelago 0.6.8 and the manifest:** move the local checks and the GitHub checks from 0.6.7 to 0.6.8;
          find out what the manifest warning wants and fill `archipelago.json` in; the apworld version number.
          Done 2026-12-04:
          - **The warning's cause:** Archipelago reads the manifest inside the apworld zip and needs
            `compatible_version` (and `version`) there; our build tool copied the folder's `archipelago.json`
            (only `game` and `world_version`) as it was, so reading it failed with KeyError 'compatible_version'.
            Archipelago's own build (setup.py) adds `version` / `compatible_version` 7 when it zips a world.
          - `worlds/crash4/archipelago.json` now has `game`, `world_version` 0.2.0, `minimum_ap_version` 0.6.7 and
            `authors`; `tools/build_apworld.py` writes the zip's manifest like Archipelago does.
          - New `tools/check_apworld.py`: reads a built apworld the way Archipelago's loader does (the old apworld
            fails with "compatible_version", the new one passes); the GitHub checks run it.
          - GitHub checks and local checks on Archipelago **0.6.8** (latest release, 2026-10-04): real generation
            6 option sets x 3 seeds ok; `test/general` 220 passed (its new `test_bounce.py` needs the `websockets`
            package, which the GitHub job installs but this workspace cannot).
   2. [x] **Submission requirements, technical side** (research first, then a list of fixes to agree): what an
          accepted world must have (tests, docs, file layout, rules). Archipelago-style tests inside the world's
          folder are planned in step 9 unless the research says otherwise.
          Research (2026-12-04, Archipelago 0.6.8's `docs/`: contributing, adding games, apworld specification,
          tests, style, world maintainer):
          - **Met:** world folder with `__init__.py`; game page `en_Crash Bandicoot 4.md` and a setup guide, both in
            the WebWorld's tutorials; unique game name; item / location ids; `create_item`; an origin region;
            locations = items; a goal (`completion_condition`); `get_filler_item_name`; an options dataclass; item
            name groups; nothing placed by hand from the item pool (only the Victory event); no `eval`, no PyYAML;
            `itempool +=`; lower-case `crash4.apworld` with a valid manifest (step 1); Python 3.11, the oldest
            supported: all our test scripts pass with 3.11. Client: ws / wss and reconnects (CommonContext), the
            port can change (connect box), the goal is sent, checks made offline are sent later (save scan), any
            item any number of times (fixed for the unlock items in Branch 1), items without a sender (`/send`).
          - **Missing / to do:** Archipelago-style tests in `worlds/crash4/test` (WorldTestBase; "strongly
            recommended"; step 9); a bug report page in the WebWorld; option groups, presets and location groups
            ("encouraged"; step 8); 8 lines over 120 characters; a Python 3.11 run in the GitHub checks.
          - **Optional:** a client icon in the Launcher; `supports_uri` / `game_name` so the website's slot links
            open our client.
          - **For Branch 4 (paperwork):** merging into the main repository makes us world maintainer (Discord,
            reviewing pull requests, testing release candidates); the other way is an unofficial apworld.
          - **Agreed (owner) and done 2026-12-04:** the bug report page (GitHub issues); the 8 long lines wrapped;
            the GitHub test job runs on Python 3.11 and 3.12. The tests, option groups / presets / location groups
            stay in steps 9 and 8; the client icon and the website links go to step 8 (optional).
   3. [x] **Early-progress plan and N. Verted:** leave N. Verted checks out of the plan's counts unless the N. Verted
          Pass is early (small, done before the dry runs so they measure the fixed plan).
          Done 2026-12-04: `_plan_early_progress` counts a level's checks with `playable(lv, have)`, which leaves out
          its N. Verted checks unless the N. Verted Pass is owned or early (the start's room for early items, the
          "playable now" counts while choosing dimensions, and the open-checks target). Effect, hard locks + N.
          Verted checks, 20 seeds: 51 dimensions opened early instead of 40, the same as with N. Verted off. Test
          added (fails on the old code); real generation 6 option sets x 3 seeds ok.
   4. [x] **Dry-run tool:** makes many seeds and measures them: open checks at each stage, lock sizes per kind,
          how often the fill struggles, and a rough completion-time estimate (first formula).
          Done 2026-12-04: `tools/dry_run.py [seeds] [option sets]`.
          - **Time model (owner):** a run = Sapphire time x 1.75; all gems 2 runs; N. Sane 5 tries; relic tries
            Sapphire 1.5 / Gold 3 / Platinum 8 / Developer 25; a failed try = half a run; tries x0.8 (easy) to x1.5
            (hard) from the difficulty rating; N. Verted x1.15; tape: 2 half-runs + its level 3 min x 2; boss 5 min
            x 2; map 1.5 min per visit; +10% thinking. Owner did not want to time himself.
          - **Research for the second profile:** HowLongToBeat (via Deku Deals): main story 10 h, main + extra
            20.5 h, completionist 86.5 h; GamePressure: 10-12 h / 30-40 h; speedrun.com: Any% ~1 h 14 m, All Clear
            Gems ~2 h 57 m, 106% ~9 h 16 m. Sapphire times add up to ~1 h 41 m (38 levels), speedrun pace, so x1.75
            gives ~3 h for the main game vs HLTB's 10 h. Profiles: **experienced** (the owner's numbers) and
            **average** (play time scaled so that clearing every level = 10 h, i.e. Sapphire x4.26, tries x1.5).
          - **Three ways (owner asked for the optimal and a middle way too):** optimal = knows the spoiler, plays a
            smallest set of item checks that still reaches the goal; middle = progress first (clears, then gems /
            tapes, then Sapphire / Gold relics, the expensive checks last); thorough = everything in a level per visit.
          - **First results, 30 seeds per set** (experienced / average, goal median, thorough player):
            default 10.5 / 23.6 h (every check 14.5 / 32.3 h); easy locks 10.8 / 24.4; hard 10.8 / 24.2; everything
            27.5 / 68.7 (every check 42 / 104 h, in HLTB's completionist range); everything hard 27.4 / 68.7; N. Sane
            locks 18.7 / 50.9. Middle player: within ~10% of thorough (default slower, everything faster). Optimal
            floor: 1.2-3.9 h (average 2.1-8.5 h). "Only one level to play": 2-5% of steps in every set.
          - Limits: the stand-in fill (not Archipelago's own), solo seeds, no waiting for other players.
          - **One option at a time** (owner, 2026-12-04; experienced player only, 30 seeds each, thorough player,
            hours to the goal, share of checks done when the goal opens; full output in the tool's run):
            - Goal: passes (default) 10.5 h, 75% done; gems+relics 60/10 **4.3 h, 32%**; both 60/10 10.6 h, 75%;
              gems+relics 30/5 3.8 h, 31%; 120/20 7.1 h, 55%; 200/40 12.0 h, 89%. The goal is the main knob.
            - Checks: change the total (gems off 9.7 h, tapes off 7.2, relics none 7.6, to Platinum 12.7, to
              Developer 17.5, N. Verted 14.6, N. Sane 18.3) but the goal still opens at 74-82% done.
            - Locks: classic sizes 11.6 h (85% done); gems only 10.6, relics heavy 11.0, tapes heavy 10.6, N. Sane
              heavy 17.1 (N. Sane checks on). Kinds and weights hardly change the length.
            - Map: nothing shuffled **5.1 h, 50% done, range 0.9-13.3 h**: there are no dimension passes, so the
              passes goal is only the Final Boss Pass, one item anywhere. Difficulty curve: no effect on time.
            - "Only one level to play": 1-5% of steps everywhere. The stand-in fill missed 1 seed in 30 twice
              (gems+relics 60/10, N. Verted on): to check with real Archipelago.
          - **Hypothetical goals** (owner, 2026-12-04; the tool's `goals` and `goals-any` groups; thorough player,
            hours, share done when the goal opens; default checks):
            - N passes, **Cortex Island Pass always among them** (the final boss is there): 1 / 3 / 5 passes all
              4.6-5.0 h, 38-39% (the Cortex Island Pass alone decides: by then ~5 passes are found anyway); 7 passes
              7.3 h, 57%; 9 passes 9.8 h, 74%. Gems / relics on top only matter when big: +100 / 15 gives 6.5 h,
              49% (1-5 passes); 1 pass + 150 / 25 gives 9.0 h, 68%.
            - **Any N passes** (Cortex Island not special): any 3 passes 1.1 h, 10%; any 5 passes 2.9 h, 24%; any 7
              passes 5.6 h, 46%; + 60 gems / 10 relics: 3.5 / 3.6 / 5.6 h (28 / 29 / 46%).
            - Spread (10%-90% of seeds): passes goals vary most (e.g. 1 pass 0.6-9.8 h); gem / relic counts make the
              length steadier (3 passes + 60 / 10: 3.4-9.8 h; any 3 passes + 60 / 10: 2.8-4.2 h).
            - **Final Boss Pass goals** (`goals-fbp`; Cortex Island not special): Final Boss Pass alone 7.3 h, 56%,
              range 1.5-12.9 h; + 30/5, 60/10 or 100/15 gems / relics 7.6 h, 58%; + 150/25 9.1 h, 70%; + any 3 / 5
              passes 7.3 h; + any 7 passes 7.9 h; + passes + gems / relics 7.6 h. One required item decides again
              (as the Cortex Island Pass did): found on average a bit past half the seed, anywhere from early to
              last, and anything smaller that is usually met by then adds nothing.
          - **Owner (2026-12-04): drop the Final Boss Pass; assume "any 5 passes + 60 gems / 10 relics" as the
            default goal for now (nothing changed yet).**
          - **Variety** (`tools/variety.py 30`; that goal, other options default, thorough player to the goal;
            difficulty curve off / gentle / strict / balanced):
            - Levels played before the goal: 11-12 of 43 (~3.5-3.8 h). Overlap of two seeds' level lists: off 24%,
              gentle 33%, strict 30%, balanced 27%.
            - Always the same few: Booty Calls 66-93%, Rude Awakening 66-90%, N. Sanity Peak 63-83%, Crash
              Compactor 50-70%. Never before the goal: Stage Dive, A Hole in Space, Rush Hour (and the final level).
            - First 5 levels: difficulty 3.2 avg (off) vs 2.0 gentle, 2.2 strict, 2.4 balanced; their overlap 15% /
              36% / 34% / 22%. First level: off spread out (max 13%), strict N. Sanity Peak 53%.
            - Passes at the goal 5.4-5.6; every dimension shows up (40-83%).
            - Locks: ~19 locked levels per seed (gems 54-57%, relics 28-30%, tapes 13-16%), sizes 6 / 12 / 17-18
              (early / middle / late); only ~4 locks opened before the goal, ~10 items each (largest 28).
            - Lani-Loli needed before the goal in 76-83% of seeds; the others 30-70%.
            - The goal's last part: gems 36-53%, passes 46-63%; **relics never** (20-23 owned at the goal vs 10
              asked).
          - **The locks in detail** (owner asked; 30 seeds, gentle curve, same goal, default lock options:
            medium strictness, progressive, weights 4 / 2 / 1):
            - Per seed: gem locks 11 (4-17), relic locks 5 (0-10), tape locks 2 (0-8); 19 in all (9-23).
            - Sizes: gems median 21, 10%-90% 7-28, all 5-28; relics 6 (3-10), all 3-10; tapes 2 (1-3), all 1-3.
              The tops are the medium caps (12% of the pool: 228 gems -> 28, 76 relics -> 10, 21 tapes -> 3), and
              many late locks sit on them.
            - By stage (early / middle / late): gems 59 / 55 / 55% of locks, avg 8.5 / 17.8 / 26.0; relics 27 / 28 /
              29%, avg 3.5 / 5.9 / 9.2; tapes 12 / 15 / 14%, avg 1.1 / 2.0 / 2.6. The kind mix is the same all
              the way; only the sizes grow.
            - Opened before the goal: 2.3 gem locks (avg 13.7, max 28), 0.9 relic (4.2, max 7), 0.6 tape (1.5).
          - **Bosses shuffled too?** (owner asked; `tools/boss_shuffle.py`, 30 seeds per curve, same goal; the
            generator is not changed, the tool swaps in a copy of the shuffle that takes 42 levels over 42 nodes,
            the final boss stays):
            - Almost no change. Hours to the goal 3.4-3.7 (fixed 3.5-3.8); levels before the goal 11-12 either way;
              overlap between seeds 26 / 34 / 36 / 27% (fixed 24 / 33 / 30 / 27%); first-5 difficulty, locks met,
              passes owned, gems / relics at the goal all the same; no fill failures either way.
            - Why: a boss has one check (its Clear), so the thorough player almost never plays one before the goal
              (0.0-0.2 of 4 per seed, fixed or shuffled). Moving bosses only moves 4 one-check nodes around.
            - Side effect: a boss lands on a starting node in 5-9 of 30 seeds, which takes most of that node's
              checks away from the start (the early plan still coped in every seed).
            - Bosses would only matter with more checks on them (for example the boss's own time or a "no hit"
              check, if the game can tell) or a goal that counts bosses beaten.
          - **Seven one-change tests** (owner asked; `tools/lock_tests.py`, 200 seeds each, same seeds, thorough
            experienced player played to every check; generator not changed). Baseline = gentle curve, medium
            locks, goal any 5 passes + 60 gems + 10 relics. Full output in the tool's run; the main numbers:

            | Variant | Goal h | Levels before goal | Seed overlap | First-5 overlap / difficulty | Locks / seed | Useless parts |
            |---|---|---|---|---|---|---|
            | baseline | 3.6 | 11 | 33% | 33% / 2.2 | 18.9 | 95% |
            | 1 relics 30 | 5.1 | 16 | 39% | 33% / 2.2 | 18.9 | 95% |
            | 2 balanced curve | 3.8 | 11 | 29% | 22% / 2.5 | 18.9 | 96% |
            | 3 locks 60% | 3.6 | 11 | 33% | 34% / 2.2 | 22.9 | 96% |
            | 4 easy levels mixed (rating floor 3.5) | 3.7 | 11 | 29% | 22% / 2.4 | 18.9 | 95% |
            | 5 new lock algorithm | 3.6 | 11 | 33% | 34% / 2.2 | 18.9 | 93% |
            | 6 new + two-kind locks (40%) | 3.6 | 11 | 33% | 33% / 2.2 | 18.9 | 92% |
            | all (1+2+3+4+6) | 5.3 | 16 | 36% | 18% / 2.7 | 22.7 | 91% |

            - Every check took 14.5 h in every variant: locks and curve don't change the full length.
            - The big finding: about 95% of lock parts never held the player up. When a locked level's dimension
              opened, the player already had about 5x the gems and 4-5x the relics / tapes it asked for. Progressive
              locks are sized on what the walk order says could be collected, but the thorough player has done much
              more by the time the pass turns up. The new algorithm (5) brings relics / tapes down to about 2.4x /
              2x (useless 90% / 86%), gems stay at 5x. Two-kind locks: both parts useless in 87%.
            - Caveats: the thorough player does everything it can (a goal-rusher meets more locks), and the
              stand-in is a solo seed: in a multiworld your gems come from other games, so you'd own fewer.
            - 1 (relics 30) is the only change that makes the goal longer (+1.5 h, 16 levels) and relics then
              matter (31 owned at the goal). 2 and 4 both spread the first levels (overlap 33% -> 22%); 4 keeps the
              hardest levels late, 2 doesn't. 3 adds 4 locks per seed that do nothing.
            - 6 lost one seed in the stand-in fill (1 of 200).
          - **Vocabulary** (agreed 2026-12-04; the aim is choices that matter, not a longer run): *blocking lock*
            (reached without enough items), *decorative lock* (already met when reached), *decision* (a second
            option scored at least 75% of the best), *wasted checks* (done before the goal but not in the smallest
            set of checks for the goal), *strategy payoff* (thorough hours / this player's hours), *stuck*.
          - **Strategic players** (owner's ideas 1-7; `tools/strategy.py`, 100 seeds per setup, same setups as
            lock_tests.py). Gems come run by run (all 6 take 2.2 runs on average); the player sees the level panel
            ("Show Level Items": what is left in a level, not which check) and keeps playing a level until the
            useful items it saw are found. Players: thorough (same run-by-run model), rusher (goal only), chaser
            (goal + the best lock), balanced (chaser + cheap leftovers), blind (chaser with the panel off).
            Baseline (other setups in brackets):
            - Strategy payoff only 1.1-1.25: thorough 4.7 h, rusher / chaser / balanced 4.1-4.2 h (relics 30: 7.0
              vs 5.5 h, payoff 1.25; all: 6.8 vs 5.7 h). Rusher, chaser and balanced are within 0.1 h of each
              other: chasing locks changes nothing.
            - The panel is what makes strategy possible: blind = thorough in every setup (payoff 1.00).
            - Locks: strategic players reach 8-9 locks before the goal, 1.5-2 blocking (new locks 2.1, two-kind
              2.5, all 3.2). Most locks stay decorative even for a player who only does what it needs.
            - Wasted checks: about 45 of the 100 checks a strategic player does (thorough 49 of 104). The goal's
              60 gems make everyone do most reachable checks: gems come with every run, so there is little room to
              do "just enough". The panel shows the level, not the check, so a player still plays a whole level
              to find one item.
            - Decisions: about 6 of 11 level choices have a close second, so choices exist, but they don't change
              the result much. Never stuck.
            - **Goal shapes and resized locks** (owner picked ideas 1 and 2; 100 seeds each; thorough vs rusher /
              chaser on the run-by-run model; goal = any P passes + G gems + R relics):

              | Goal P/G/R | Thorough h | Smart h | Payoff | Decisions | Blocking locks |
              |---|---|---|---|---|---|
              | 5/60/10 (today) | 4.7 | 4.1 | 1.1 | 6.3 of 11 | 1.5 |
              | 5/30/10 | 3.6 | 2.4 | 1.5 | 3.0 of 8 | 1.4 |
              | 5/0/10 | 3.6 | 1.8 | 2.1 | 1.9 of 7 | 1.9-2.2 |
              | 5/30/20 | 4.6 | 3.5 | 1.35 | 5.2 of 11 | 1.5 |
              | 5/0/20 | 4.6 | 2.9 | 1.6 | 4.4-5.1 of 10 | 2.2-2.4 |
              | 5/0/30 | 7.0 | 4.2 | 1.6 | 7.3-8.0 of 14 | 2.2-2.4 |
              | 5/30/30 | 7.0 | 4.7 | 1.45 | 8.0 of 14 | 1.5 |
              | 7/0/0 | 7.5 | 2.1 | 3.6 | 1.9-2.7 of 10 | 2.7-3.2 |
              | 7/0/20 | 7.5 | 3.3 | 2.3 | 4.1-4.9 of 11 | 2.3-2.5 |
              | 3/30/20 | 4.3 | 3.4 | 1.25 | 5.4 of 10 | 1.5 |

              - Gems flatten strategy: every run gives gems, so a gem goal is met by just playing. Fewer gems =
                a bigger payoff. Relics keep decisions alive (5/0/20 and 5/0/30: about half the choices are close).
                Passes alone (7/0/0) give the biggest payoff but few decisions: the panel shows where passes are,
                so the smart player just follows it.
              - Resized locks (each lock = what the chaser owned when it reached the level, with locks at 0, x a
                random 0.8-1.3 / 1.0-1.5; items placed again; no fill failures): blocking locks rise from 1.5 to
                3.3 / 4.9 of about 8, but hours, payoff (1.1) and decisions don't move. Sizes grow a lot (gems
                median 24 / 29, up to 75 / 87).
              - Why locks don't matter even when they block: the goal is "any 5 of 9 passes", so a player can go
                around a locked level, and what's behind a lock is rarely needed. Locks will only matter if the
                things the player needs are behind them (idea 3) or the goal leaves fewer ways round.
            - **Rare but big gem locks** (owner, 2026-12-04; goal 5 passes + 30 relics; 100 seeds; generator not
              changed: `kinds:` variants in tools/strategy.py, same walk and running count as the progressive
              locks). Lock kind weights gems 1 / relics 4 / tapes 3; each lock asks for a random share of what the
              levels before it hold: "rare-gems" gems 70-100%, relics 60-95%, tapes 60-100%, caps x2.5;
              "strong" gems 100-150%, relics / tapes 90-130%, caps x4. Smart = rusher / chaser.

              | Locks | Locks per seed (gems / relics / tapes) | Sizes, median (max) | Lock parts reached before the goal | Blocking (gems / relics / tapes) | Smart h | Thorough h | Fill failed |
              |---|---|---|---|---|---|---|---|
              | today | 19 (10.8 / 5.5 / 2.9) | 21 (28) / 5 (10) / 2 (3) | 14 | 2.2-2.4 (1.3 / 0.5 / 0.5) | 4.2-4.3 | 6.8 | 0 |
              | rare-gems | 19 (2.3 / 9.5 / 7.4) | 35 (69) / 12 (23) / 4 (7) | 12 | 5.0-5.6 (0.8 / 2.3 / 2.3) | 4.2-4.5 | 6.7 | 3 |
              | strong | 19 (2.2 / 9.6 / 7.5) | 55 (110) / 19 (37) / 6 (11) | 10 | 6.6-7.0 (0.9 / 3.2 / 2.8) | 4.2-4.5 | 6.5 | 8 |

              - More than twice as many blocking locks (strong: about 2 in 3 locks reached block), mostly relic and
                tape locks; the rare gem locks block about 2 times in 3 when met. Even the thorough player is
                blocked now (3.4 / 5.7 per seed, was 1.0).
              - Hours for the smart players don't change; close choices drop a little (8 of 15 -> 6-7 of 15).
              - The stand-in fill failed in 3 / 8 seeds of 100: "strong" is too tight without a safety net in the
                generator.
            - A third tool bug (2026-12-04): a beaten boss still offered an empty fight, repeated up to 39 times when
              a player stayed in the level (thorough / blind, seeds where they visit a boss). Fixed, and the goal and
              resize tests above were run again with the fix: every number moved by 0.1 h or less (payoffs by 0.06 or
              less), so the tables above stand.
            - Two tool bugs found and fixed on the way (rusher looping in a few seeds: it counted items in checks
              it couldn't reach yet, and its lock fallback didn't tell the stop rule which lock it chased).
   5. [ ] **Dry runs and lock tuning:** all lock weights (N. Sane relic share included), strict vs lax, hard locks;
          findings and proposals to the owner, then the changes, then the dry runs again.
   6. [ ] **Triple Spin rule:** Platinum / Developer relics need it (progression; an extra without those relics; kept
          off the start); checked with the dry runs and real generation, hard locks included.
   7. [ ] **Difficulty ratings and curve:** judged from the dry runs; easier levels in the dimensions that open first.
   8. [ ] **Player-facing Archipelago features:** hints that say where a level is on the map; spoiler log (map and
          locks); location groups; option groups and presets (Easy / Normal / Hard, from the tuning). Optional: a
          client icon in the Launcher, and the website's slot links opening our client.
   9. [ ] **Archipelago-style tests** in the world's folder, and Universal Tracker checked on new seeds.
   10. [ ] **Consistent item names** (the owner's naming item; questions in the notes above).
3. [ ] **Polish** (owner, 2026-12-04): anything that came up on the way.
4. [ ] Code review.
5. [ ] Fix.
6. [ ] Merge.

## Research round 2: reset to a fully random baseline (owner, 2026-12-05)

Step back from tuning today's rules: start from a generator with no help at all, then add one thing per case. The
cases are all built first and run together. Measured with the players from tools/strategy.py (thorough, rusher,
chaser, blind).

**Baseline**
- Levels placed at random on the map (bosses too; the final boss stays). No difficulty curve, no start rules.
- Every level open from the start: no passes, masks or characters gate anything; those items are taken out of the
  pool (filler instead). Dimension passes are ignored completely for now.
- No locks, no early plan, items placed fully at random.
- Goal: 30 relic tokens (relic items received), then the final boss.

**Case 1, variety:** baseline + the balanced difficulty curve (owner picked balanced over "easy levels mixed").

**Case 2, length:** baseline with the goal 10 Gold Relic tokens + 10 Sapphire Relic tokens (items received, not time
trials beaten), against the 30-relic reference.

**Case 3, strategy (locks that matter):**
- Order the levels by the curve: the 2 starting levels have no lock, then every other level is locked, in groups of
  3 (13 groups; the leftover level joins the last group).
- Each lock picks one token kind at random, all equally likely: gems, Gold relics, Sapphire relics, any relic,
  tapes.
- Size: 65% of the tokens of that kind the earlier levels (the start + earlier groups) are expected to hold,
  estimated from their checks (items are random, so a seed can come out tighter or looser: that variance is
  wanted). At least 2; the bigger the better.
- Not decided yet: if a kind can't reach 2 from the earlier levels, pick another kind (proposal).
- Later fine tuning, not this round: other shares (50 / 80%), guaranteeing the slack by steering placement.

**Case 4, together:** cases 1 + 2 + 3 at once, to see whether they interact in odd ways.

**Measures:** hours (median and spread, smart and thorough player), levels played and overlap between seeds (whole
run, first 5), difficulty of the first 5 levels, blocking / decorative locks, levels and checks skipped, decisions,
stuck, strategy payoff, generation failures.

### Round 2 results (tools/research2.py, 200 seeds per case, 2026-12-05)

Players read the level panel. Chaser = goal + locks, rusher = goal only, thorough = everything. Generation failed in
0 seeds of 200 in every case (stand-in fill). Nobody was ever stuck.

| Case | Chaser h (8 in 10 seeds) | In 3-5 h | Thorough h | Payoff | Rusher h | Overlap chaser (first 5) | Hardest of first 5 above 7 |
|---|---|---|---|---|---|---|---|
| Baseline (open, 30 relics) | 2.5 (2.1-3.1) | 16% | 5.2 | 2.0 | - | 33% (22%) | 3% |
| 1 variety (balanced curve) | 2.5 (2.1-3.1) | 16% | 5.3 | 2.1 | - | 33% (22%) | 3% |
| 2 length (10 Gold + 10 Sapphire) | 1.6 (1.2-2.0) | 0% | 3.5 | 2.2 | - | 29% (23%) | 3% |
| 3 strategy (locks) | 3.7 (2.9-4.6) | 82% | 6.2 | 1.7 | 3.4 | 27% (10%) | 22% |
| 4 together | 2.5 (1.8-3.2) | 18% | 4.4 | 1.7 | 2.1 | 23% (13%) | 5% |

- Case 1 = baseline: with every level open, where a level sits on the map changes nothing (the players pick by the
  panel). The curve only matters once locks decide what opens when: with locks, a very hard level in the first 5
  went from 22% of seeds (case 3, no curve) to 5% (case 4, curve).
- With everything open the thorough player plays the same efficient levels every seed (overlap 86%); the panel
  players spread out (33%).
- 10 Gold + 10 Sapphire is much shorter than 30 relics (20 tokens): 1.6 h for the chaser.
- Locks (case 3) are the first thing that moved the smart player's time into the 3-5 h window (2.5 -> 3.7 h, 82% of
  seeds inside) and cut the start overlap to 10%. Before the goal the chaser opens 23 of 37 locks, works towards 12,
  skips 14.5 opened levels and never opens 14.
- Locks matter but chasing them doesn't pay: the rusher (goal only) is 21 minutes faster in 3 seeds of 4. The relic
  tokens it collects for the goal open the gold / sapphire / relic locks (3 of 5 kinds) by themselves; the chaser
  spends time on gem and tape locks it didn't need.
- Lock sizes: gems are huge (median 63, up to 143) because most items are gems; they open least often (3.5 of 7.7
  per seed). Group 1 asks for gems 8 / gold 2 / sapphire 2 / relics 3; group 13 for gems 137 / gold 23 / relics 46 /
  tapes 13. The "at least 2" rule switched kind about once per seed.
- "Decisions" saturates on an open map (almost every pick has a close second): a weak measure here.

### Round 2, cases 5-7 (2026-12-05)

Owner: the balanced curve stays on from now on. Passes = dimension passes only, placed fully at random (no early
plan, the "key items off the start" rule off too), not part of the goal; locks sized along the map order (a late
dimension opened early keeps its big locks). Masks and characters stay off. 200 seeds each.

| Case | Failed | Chaser h (8 in 10) | In 3-5 h | Rusher - chaser | Thorough h | Overlap (first 5) | Hard level in first 5 |
|---|---|---|---|---|---|---|---|
| 5 locks, 15 Gold + 15 Sapphire | 0 | 3.8 (3.1-4.7) | 86% | -32 min | 6.7 | 34% (13%) | 5% |
| 6 locks + passes, 30 relics | 80 | 4.1 (2.7-5.5) | 62% | -5 min | 5.6 | 21% (10%) | 20% |
| 7 locks + passes, 15 + 15 | 80 | 4.7 (3.1-6.4) | 53% | -7 min | 6.7 | 24% (10%) | 20% |

- Passes + locks: 2 seeds in 5 cannot be generated (stand-in fill; a seed that hadn't placed its items after 10 s
  counts as failed: seeds that fit take about 1 s, failing ones 15-120 s). The start is 2 levels (11-19 checks)
  that must hold a pass AND the tokens for that dimension's locks; with map-order sizing a late dimension's locks
  are big. The numbers for cases 6 and 7 are for the 3 seeds in 5 that worked.
- Passes come fast in the seeds that work: the placement has to put one in the start (1 pass 64%, 2 passes 30%,
  3 passes 5%), so the first dimension opens after about 6 minutes.
- With passes the chaser and the rusher are almost level (5-7 minutes apart, the chaser faster in a third of the
  seeds): locks are worth chasing a little more when passes limit what is open. Fewer opened levels get skipped
  (5-7, was 15) and more stay closed (20-24).
- Passes bring the most variety (whole-run overlap 21-24%) but undo the curve's protection: a very hard level in the
  first 5 in 20% of seeds, because the first dimension opened is random.
- Case 5 (no passes, 15 + 15) fits the 3-5 h aim best: 86% of seeds inside.

### Round 2, cases 8-9: progressive passes (2026-12-05)

Owner's idea: one item, "Progressive Dimension Pass" x 9; the k-th opens the k-th dimension of an order picked at
random per seed (owner: random order). N. Sanity Island always open. The curve and the lock groups follow that
order. The final boss opens when the token goal is met, whatever is open (owner: for now). New measure: how long
the last 5 goal tokens take. 200 seeds each.

| Case | Failed | Chaser h (8 in 10) | In 3-5 h | Rusher - chaser | Thorough h | Overlap (first 5) | Hard level in first 5 | Last 5 tokens (chaser / thorough) |
|---|---|---|---|---|---|---|---|---|
| 8 progressive, 30 relics | 7 | 4.4 (3.5-5.3) | 74% | -22 min | 6.4 | 30% (11%) | 3% | 45 / 60 min |
| 9 progressive, 15 + 15 | 7 | 4.7 (3.6-5.7) | 64% | -29 min | 7.0 | 33% (11%) | 3% | 58 / 95 min |

- Generation failures drop from 80 to 7 in 200 (random passes, cases 6-7) and the curve's protection is back (a very
  hard level in the first 5: 20% -> 3%).
- Passes matter: about 6 of 9 are owned at the goal; the first dimension opens after about 7 minutes (one pass in
  the start in 83% of seeds).
- Variety sits between "everything open" (34%) and random passes (21-24%): 30-33% whole run, 11% for the first 5.
- 15 + 15 vs 30: same decisions (about 8 close picks of 16-17), about 20 min longer, and its last 5 tokens take
  longer (58 vs 45 min for the chaser; 95 vs 60 for the thorough player): the end is a slower hunt, not more choice.
- Chasing locks still doesn't pay: the rusher is 22-29 minutes faster, faster in about 7 seeds of 10.

### Round 2: why progressive seeds fail (case 8, 7 of 200; 2026-12-05)

- All 7 were the 10-second limit, not a quick "no". Two of the three with a normal start were run without the limit:
  both still failed (after 26 s). So the limit hides no successes here.
- 4 seeds (0, 98, 116, 189): both starting nodes got a boss (Stage Dive with 4th Time's a Charm or Trouble Brewing;
  the balanced curve rates them easy and bosses are in the shuffle now). A boss has one check, so the start is 2
  checks, but it needs at least 3 items: a pass and 2 tokens for the smallest lock in the first dimension.
  Impossible.
- 3 seeds (18, 96, 108; start 10-19 checks): placement runs out of room at the very end. With locks counting gems,
  relics and tapes, 334 of the 368 items are progression (baseline: 76): every gem, relic and tape plus the passes.
  The stand-in fill (like Archipelago's) places progression items one by one where they can be reached; the last
  few find every reachable spot already taken and swapping can't free one.
- Most of those progression items are never needed: the biggest locks in seed 108 ask for gems 71 (of 228),
  relics 46 (of 76), tapes 13 (of 21).

### Round 2: tests T1-T6 (2026-12-05)

Shared: progressive passes (random order), balanced curve, bosses on their own nodes and locked like the levels
around them, final boss opens at the goal, 200 seeds. Each test changes one thing from the one before it.

| Test | Failed | Progression items | Chaser h (8 in 10) | In 3-5 h | Rusher - chaser | Chaser faster in | Thorough h | Last 5 tokens (chaser) |
|---|---|---|---|---|---|---|---|---|
| T1 old locks (groups of 3), 30 relics | 3 | 334 | 4.3 (3.5-5.4) | 82% | -21 min | 23% | 6.2 | 45 min |
| T2 locks by dimension | 0 | 334 | 4.3 (3.4-5.2) | 83% | -22 min | 24% | 6.2 | 47 min |
| T3 (A) + label fix | 0 | 215 | 4.4 (3.5-5.3) | 80% | -20 min | 22% | 6.5 | 43 min |
| T4 (B) 2 random kinds | 0 | 215 | 5.0 (3.3-6.1) | 48% | -16 min | 25% | 6.1 | 36 min |
| T5 (C) all 4 kinds | 1 | 215 | 5.2 (4.7-5.8) | 28% | -1 min | 44% | 5.7 | 26 min |
| T6 (D) skewed | 0 | 215 | 4.6 (3.2-6.0) | 58% | -19 min | 20% | 6.0 | 65 min |

- Variety is the same in all six (chaser overlap 27-31%, first 5 11-13%; a very hard level in the first 5 in 1-4%).
- Locks by dimension: no failures (T1 had 3) and otherwise plays the same as groups of 3.
- The label fix: progression items 334 -> 215, no failures, and play doesn't change (as intended).
- Varied goals by kind (chaser hours): B gems+gold 5.6, gems+relics 5.8, gems+sapphire 5.9, gems+tapes 5.6,
  gold+sapphire 3.9, gold+tapes 3.9, relics+tapes 4.2, sapphire+tapes 3.9. D gems-heavy 5.8, gold-heavy 4.4,
  sapphire-heavy 4.3, tapes-heavy 3.7. Gem goals run about 1.5 h long: the gem amounts (from gems' share of items)
  are too high; tape goals run short. The amounts need calibrating per kind.
- Do locks pay? Only C comes close: with every kind in the goal, chasing a lock is also chasing the goal, so the
  chaser and the rusher tie (44% / 45% of seeds each). Everywhere else the rusher is still about 20 minutes faster.
- C has the smoothest ending (last 5 tokens 26 min); D the roughest (65 min, up to 2 h): hunting the heavy kind.

### Round 2: T1-T6 again with the fixed chaser (2026-12-05)

The chaser used to see what a LOCKED level holds (its level panel); the real game shows only "Locked: <name>" and
"Requires: x/y ..." on a locked node. Fixed (tools/research2.py, see_locked = False): the chaser now values a locked
level as its number of checks x what an average remaining check is worth. Re-run, 200 seeds each:

| Test | Chaser h (8 in 10) | In 3-5 h | Rusher - chaser | Chaser faster in |
|---|---|---|---|---|
| T1 old | 4.3 (3.4-5.2) | 84% | -18 min | 26% |
| T2 by dimension | 4.2 (3.4-5.1) | 86% | -20 min | 21% |
| T3 (A) label fix | 4.4 (3.5-5.2) | 82% | -19 min | 21% |
| T4 (B) two kinds | 5.0 (3.3-6.1) | 48% | -14 min | 24% |
| T5 (C) all four | 5.2 (4.7-5.8) | 29% | -2 min | 44% |
| T6 (D) skewed | 4.5 (3.2-6.1) | 58% | -20 min | 25% |

Within a few minutes of the first run in every test: knowing what was behind a lock made no difference to the
chaser. The conclusions stand.

### Round 2: cascading locks inside each dimension (2026-12-05)

Owner's idea: inside a dimension the levels are cut into waves; wave 1 is sized on everything before the dimension,
each later wave also counts the earlier waves of the same dimension. Patterns (leftover levels join the last wave):
1>2>3; 1>1>2; by size (3-4 levels 1>1>2, 5 levels 1>2>2, 6 levels 1>2>3). Each on T3 (30 relics) and T5 (all four
kinds); everything else as T3 / T5. 200 seeds each.

| Test | Failed | Chaser h (8 in 10) | In 3-5 h | Rusher - chaser | Chaser faster in | Gem / relic lock median |
|---|---|---|---|---|---|---|
| T3 (flat) | 0 | 4.4 (3.5-5.2) | 82% | -19 min | 21% | 70 / 23 |
| 1>2>3, 30 relics | 3 | 4.4 (3.5-5.3) | 76% | -25 min | 20% | 77 / 25 |
| 1>1>2, 30 relics | 0 | 4.4 (3.6-5.3) | 80% | -19 min | 21% | 75 / 25 |
| by size, 30 relics | 0 | 4.4 (3.5-5.2) | 80% | -24 min | 21% | 77 / 25 |
| T5 (flat) | 1 | 5.2 (4.7-5.8) | 29% | -2 min | 44% | 70 / 23 |
| 1>2>3, all four | 4 | 5.3 (4.8-6.0) | 22% | -3 min | 42% | 77 / 25 |
| 1>1>2, all four | 0 | 5.3 (4.7-6.0) | 27% | -3 min | 39% | 75 / 25 |
| by size, all four | 0 | 5.3 (4.7-5.9) | 27% | +1 min | 45% | 77 / 25 |

- Waves make locks about 10% bigger on average and step them up inside a dimension, but play doesn't change: same
  hours, same variety (overlap 30%, first 5 12%), same locks opened (about 22 of 40) and skipped (about 9).
- 1>2>3 is the only pattern with failures (3-4 in 200): its big last wave asks the most of a dimension's first
  levels. 1>1>2 and "by size" place every seed.
- Locks still don't pay with 30 relics (the rusher about 20-25 min faster); with all four kinds it's still a tie.

### Round 2: final boss keys (2026-12-05)

Owner: "waves by size" stays. Goal = N Final Boss Keys; the seed holds TOTAL keys, placed fully at random like any
other item (owner chose "anywhere"). The level panel shows keys. Tokens now only matter for locks. Everything else
as before. 200 seeds each.

| Test | Failed | Chaser h (8 in 10) | In 3-5 h | Thorough h | Payoff | Rusher - chaser | Locks opened / worked towards | Passes at goal | Last key | Overlap |
|---|---|---|---|---|---|---|---|---|---|---|
| 4 of 4 | 1 | 7.1 (4.5-9.5) | 14% | 14.8 | 2.0 | -15 min | 32 / 22 | 9 | 100 min | 50% |
| 6 of 6 | 0 | 7.9 (5.6-9.8) | 4% | 16.5 | 2.0 | -10 min | 36 / 24 | 9 | 80 min | 58% |
| 8 of 8 | 2 | 8.3 (6.3-10.1) | 1% | 17.3 | 2.0 | -12 min | 37 / 24 | 9 | 55 min | 61% |
| 4 of 8 | 2 | 4.0 (1.8-5.8) | 48% | 7.4 | 1.9 | -4 min | 19 / 13 | 6 | 41 min | 27% |
| 6 of 8 | 2 | 6.2 (3.9-7.9) | 22% | 11.9 | 1.9 | -9 min | 28 / 19 | 8 | 51 min | 43% |

- Locks finally matter: the chaser works towards 13-24 locks per run (about 10 before) and opens most of them; the
  rusher, with no tokens in its goal, has to go through locks too, so the two play almost alike (4-15 min apart).
- Strategy pays the most of any goal so far: the thorough player takes about twice as long (payoff 1.9-2.0).
- Needing every key (4/4, 6/6, 8/8) means the whole map: all 9 passes, 7-8 h for the chaser, 15-17 h thorough.
  A key can sit in the last dimension, behind every pass.
- Spare keys work: 4 of 8 is 4.0 h with only 6 passes needed, but the spread is wide (1.8-5.8 h; 48% inside 3-5 h):
  where the keys land decides the run.
- Variety drops when the goal needs most of the map (overlap 50-61%); 4 of 8 keeps it (27%).

### Round 2 outcome (owner, 2026-12-05)

Chosen goal: **4 of 8 Final Boss Keys** (a few lucky short seeds are fine). The design the research arrived at:
- Map: 9 progressive dimension passes, dimension order random per seed; N. Sanity Island's 2 starting levels open.
- Levels: balanced difficulty curve along that order; bosses on their own nodes; final boss on its node.
- Locks: every level but the 2 starting ones and the final boss, bosses included. Sized by dimension (everything
  before it in the pass order), in waves by dimension size (3-4 levels 1>1>2, 5 levels 1>2>2, 6 levels 1>2>3). Each
  lock: a random kind (gems, Gold, Sapphire, any relic, tapes, all equally likely), 65% of what the earlier levels
  are expected to hold, at least 2 (another kind if it can't reach 2).
- Items: fully random (no early plan); masks and characters off for now; label fix (only the copies locks and the
  goal can use are progression, +10%; every copy counts in the game and the tracker).
- Goal: 8 keys placed anywhere; the final boss opens with 4.
- Its numbers (K 4 of 8): chaser 4.0 h (1.8-5.8), thorough 7.4 h, payoff 1.9, 13 locks worked towards, 6 passes
  needed, overlap 27% (first 5: 11%), a very hard level in the first 5 in 3%, 2 seeds of 200 failed.

Parked: what boss locks should look like; masks and characters; lock share fine tuning (50 / 80%) and steering the
slack; "progression, skip balancing" and a real-generator multiworld check of the label fix. (Untried ideas dropped by the
owner, 2026-12-10: goals that count time trials beaten, locks that use up tokens, hints as a reward, showing what's
behind a lock.) All of this lives in tools/research2.py only: the real generator, client and mod are unchanged.

Bosses (owner, 2026-12-05): keep them as they are (on their own nodes, locked like any level in the last wave).
Other boss locks moved to Branch 5, to look at again when more checks / items come (docs/ROADMAP.md).

Label fix and "progression, skip balancing" (owner, 2026-12-05): parked until the multiworld tests (check both with
the real generator on a multiworld then). The goal from now on: 4 of 8 Final Boss Keys.

### Round 2: masks and characters back (2026-12-05)

Goal 4 of 8 keys; otherwise as K 4 of 8. Mask / character items placed fully at random; the 2 starting levels
together may need at most one of them (a starting level is swapped with the next fitting level otherwise), and that
one is given at the start (owner). 200 seeds each.

| Test | Failed | Chaser h (8 in 10) | In 3-5 h | Thorough h | Payoff | Rusher - chaser | Overlap (first 5) | Given at the start |
|---|---|---|---|---|---|---|---|---|
| K 4 of 8 (none) | 2 | 4.0 (1.8-5.8) | 48% | 7.4 | 1.9 | -4 min | 27% (11%) | - |
| a) characters | 8 | 4.2 (2.2-6.3) | 46% | 7.5 | 1.7 | -5 min | 26% (12%) | one item in 64% |
| b) masks | 22 | 4.4 (2.3-6.8) | 44% | 7.2 | 1.5 | -2 min | 30% (13%) | one item in 68% |
| c) both | 70 | 4.9 (2.4-7.5) | 33% | 7.6 | 1.6 | -2 min | 29% (13%) | one item in 96% |

- Masks and characters add a little time (up to 0.9 h with both) and cut the payoff of planning a little; variety
  stays the same.
- Failures are the problem, worst with both (35%). They are real: 6 failed seeds re-run without the 10 s limit all
  failed (8-53 s). In 16 of 19 failed seeds every level of the first dimension needs a mask or character (24 of 41 in
  seeds that worked): the start (about 19 checks) must then hold a pass, that mask / character AND the tokens for the
  first locks. The same narrow-start problem as random passes.

Masks and characters (owner, 2026-12-05): out of the new design, moved to Branch 5. Keep every bit of code for
them; when the design is built, switch them off and keep them out of the tracker UI (docs/ROADMAP.md, Branch 5).

### Round 2: lock share sweep (2026-12-05)

4 of 8 keys setup; only the lock share changes. 200 seeds each.

| Share | Failed | Chaser h (8 in 10) | In 3-5 h | Thorough h | Payoff | Locks worked towards | Opened but skipped | Last key | Gem / relic lock median (max) |
|---|---|---|---|---|---|---|---|---|---|
| 40% | 0 | 2.4 (1.2-3.6) | 27% | 6.6 | 2.8 | 8.8 | 9.9 | 31 min | 46 (89) / 15 (30) |
| 50% | 0 | 2.8 (1.4-4.2) | 36% | 6.9 | 2.4 | 10.0 | 8.2 | 35 min | 57 (111) / 18 (37) |
| 65% | 2 | 4.0 (1.8-5.8) | 48% | 7.4 | 1.9 | 12.7 | 6.1 | 41 min | 77 (145) / 25 (49) |
| 80% | 9 | 4.6 (2.8-7.4) | 46% | 7.6 | 1.6 | 13.5 | 3.9 | 65 min | 95 (178) / 31 (60) |
| 95% | 18 | 5.8 (2.6-10.5) | 28% | 7.6 | 1.3 | 14.2 | 2.3 | 70 min | 113 (211) / 38 (71) |

- The share moves the smart player a lot (2.4 -> 5.8 h) and the thorough player hardly (6.6 -> 7.6 h): small locks let
  the smart player go straight for keys, big locks make it do nearly everything too (payoff 2.8 -> 1.3).
- Room to skip shrinks as the share grows (10 opened-but-skipped levels at 40%, 2 at 95%); locks worked towards grow
  (9 -> 14). Failures grow from 80% (9, then 18 of 200).
- 65% has the most seeds in 3-5 h, few failures, and still leaves room to skip. 80% is about as often in the window
  but fails more and skips little.

Lock share (owner, 2026-12-08): 65% stays. Its 2 failed seeds of 200 (70, 179) are the end-of-placement crunch (the
last 2 / 9 important items find every reachable spot taken; 214-231 items still important). Check them with the
real generator in the multiworld tests, with the label fix / skip balancing (sizing the label fix on what reaching
the keys needs, or placing keys and passes first, if they still fail).

### Round 2: other option settings and a multiworld (2026-12-09)

The 4-of-8 keys design (65%) with: N. Verted on; every relic tier + N. Sane relics on; tapes off; and Crash 4 in a
two-game multiworld (a stand-in second game: 250 locations in 6 areas behind 20 "Other Key"s, its player doing a
reachable check every 1.5 min; both games' items placed together by a two-player version of the stand-in fill, no
swaps or balancing). 200 seeds each. Tool fixes on the way: the thorough player now does Platinum / Developer / N.
Sane trials last instead of never (it could wait forever for a key in one).

| Test | Failed | Chaser h (8 in 10) | In 3-5 h | Thorough h | Payoff | Locks worked towards | Last key | Gem / relic lock median |
|---|---|---|---|---|---|---|---|---|
| Default (K 4 of 8) | 2 | 4.0 (1.8-5.8) | 48% | 7.4 | 1.9 | 12.7 | 41 min | 77 / 25 |
| Tapes off | 2 | 3.2 (1.7-5.0) | 47% | 5.6 | 1.7 | 11.8 | 38 min | 75 / 25 |
| Multiworld | 0 | 3.8 (1.9-7.0) | 40% | 5.7 | 1.4 | 6.9 | 42 min | 77 / 25 |
| N. Verted on | 38 | 6.6 (3.3-9.9) | 25% | 11.6 | 1.7 | 14.8 | 53 min | 148 / 26 |
| All relic tiers + N. Sane | 1 | 7.1 (4.0-10.9) | 19% | 16.1 | 2.2 | 12.3 | 101 min | 77 / 50 |

- Tapes off: works; no tape locks are ever made (the "at least 2" rule picks another kind).
- Multiworld: works, no failures. 2-4 of the 8 keys usually sit in the other game; about 70 items arrive from it;
  the waiting is short (median 0, up to about 50 min in 1 seed of 10) but the slow end is longer (7.0 h). Locks
  matter less (6.9 worked towards, rusher = chaser): tokens also arrive from the other game.
- N. Verted on: 19% of seeds fail and runs are long. N. Verted almost doubles the checks (gem locks double to a median
  of 148), so 8 keys hide among many more checks.
- All relic tiers: long (7.1 h) and the last key can take hours: a key in a Platinum / Developer / N. Sane trial.
- So the design holds for tapes off and in a multiworld; options that add many checks need the key count (or where
  keys may go) to follow the number of checks, and N. Verted's failures need a look.

### Round 2: every failure, and the fixes (2026-12-10)

`tools/failures.py` finds every failed seed and traces the stand-in fill without a time limit. All 43 failures of the
last tests (default 2, tapes off 2, N. Verted 38, all relic tiers 1) are the same thing: the end-of-placement squeeze.
Placement gets almost every important item in (229 of 231, 382 of 388 ...), then the last few find every reachable
spot full (0 empty in every trace). 4 of the 38 N. Verted ones only needed more than 10 s (they placed in 20-53 s):
34 real. N. Verted has far more important items (335-402: mirror gems count as gems, gem locks double) and one item,
the N. Verted Pass, gates half the map; several traces stuck on the pass itself.

Fixes tried (200 seeds, 60 s limit):

| Setup | Failed |
|---|---|
| Default / + cap 35% / + cap 50% (no lock above that share of its kind) | 2 / 1 / 1 |
| Tapes off + cap 35% | 1 |
| All relic tiers + cap 35% | 0 |
| N. Verted / + cap 35% | 34 / 25 |
| N. Verted, Pass given at the start / + cap 35% | 1 / 3 |
| N. Verted, Pass placed in the starting levels (an Archipelago "early item") | 2 |

- The N. Verted Pass is the N. Verted problem: placing it in the starting levels (you still find it, early) takes
  failures from 34 to 2, as good as giving it outright.
- Capping lock sizes barely helps anywhere: not worth it.
- What's left is about 1 seed in 100-200 in every setup: the same squeeze, in the stand-in fill, which swaps far less
  than Archipelago's. To check with the real generator; ideas if it stays: place passes and keys first, or a bigger
  start.

N. Verted (owner, 2026-12-10): the N. Verted Pass is an early item (placed in the starting levels) in the design.

Longer runs with N. Verted / extra relic tiers on (owner, 2026-12-10): by design, no fix (no key scaling, keys may sit in any
check). The early N. Verted Pass stays for now; progressive N. Verted power-ups noted for Branch 5 (docs/ROADMAP.md).

## Pre-A: decisions before building (owner, 2026-12-10)

Pre-A settles everything that touches the generator, so Stage A builds it in one go: 1 options, 2 item names, 3 the
Triple Spin rule, 4 difficulty ratings, 5 player features (hints, spoiler log, location groups, option groups and
presets). Then Stage A (generator), Stage B (client / mod, in game), Stage C (icon / slot links, polish, review, merge).

### 1. Options
- Checks: Gem Checks + Wumpa Gem Checks (on), N. Verted Checks (off), Flashback Tape Checks (on), Time Trial Relic
  Checks (Sapphire + Gold), N. Sane Relic Checks (off): all kept.
- Dimensions: a choice of "progressive, random order" (default) or "all open".
- Difficulty Curve: three settings, Off / Balanced (default) / Easy. "Easy" is today's "strict"; "gentle" is dropped
  (the earlier data: gentle and strict nearly the same, first 5 levels difficulty 2.0 / 2.2 and overlap 36% / 34%;
  off 3.2 / 15%, balanced 2.4 / 22%; no curve changes the time).
- Masks / characters: hidden from players, forced off, code kept.
- Locks: an on/off option. No lock share setting (fixed 65%; a setting to look at again in Branch 5). No setting for
  which kinds locks use (1:1, kinds missing from the seed skipped). N. Sane relics become a lock kind when they are on.
  Lock Strictness, Lock Scaling and the four Lock Weights are removed.
- Goal: Keys in the Seed (default 8) and Keys Needed (default 4, never more than the keys in the seed), both
  settable. Final Boss Requirement, Final Boss Gems / Relics and the Final Boss Pass are removed (other goal modes:
  Branch 5).
- Show Level Items (on), Trap Percentage, Extra Weights, Trap Weights, Death Link: kept.
- Impossible combinations (too few checks for the keys, passes and locks): a clear error that says what to change.

### 2. Item names (in progress)
- N. Verted gems are their own token kind ("N. Verted Gem"). Lock kinds become: gems, N. Verted gems, any gem (both),
  Gold, Sapphire, any relic, tapes, N. Sane relics; a kind is only used when the seed has it (owner, 2026-12-10).
- New items: Progressive Dimension Pass, Progressive Final Boss Key.
- Fix the mod's log text "N. Sanely Perfect Relic" (the item is "N. Sane Relic"). Characters keep their bare names
  (Tawna); masks lose "Mask" (Akano, not Akano Mask).
- Tokens keep one item per check (so the mod can still tick that exact gem / relic / tape in the game's save), but
  the name starts with the token kind: "Gem (Rude Awakening - Hidden)", "Gem (Rude Awakening - 40% Fruit)",
  "N. Verted Gem (Rude Awakening - Hidden)", "Sapphire Relic (Rude Awakening)", "Flashback Tape (Rude Awakening)",
  "N. Sane Relic (Rude Awakening)" (owner: "Token (Location - type of check, if any)").
- "Tokens" is the shared word for gems, relics, tapes and N. Sane relics (docs, option descriptions, game page). The
  level panel's lock text stays specific ("Requires: 13 Gold Relics"). No token list on the tracker yet (Branch 5).
- The N. Verted Pass becomes "N. Brio's Potion".
- Item groups (owner, 2026-12-10): Tokens (every token), Gems, N. Verted Gems, All Gems (both), Relics (every tier),
  Sapphire Relics, Gold Relics, Platinum Relics, Developer Relics, N. Sane Relics, Flashback Tapes, Progression
  (Triple Spin, N. Brio's Potion, Progressive Dimension Pass, Progressive Final Boss Key; was "Unlocks"), Extras,
  Traps; Masks, Characters and Dimension Passes (the nine named passes) stay, hidden with their code. No per-level
  item groups (a token's level name isn't where it is).

### 3. Triple Spin (owner, 2026-12-10)
- With Platinum / Developer relic checks on: those checks need Triple Spin; it is progression and, like N. Brio's
  Potion, an early item (placed in the starting levels) so seeds don't fail.
- With those tiers off: Triple Spin is an extra (not progression), still in the pool.
- Logic only (owner): players may attempt Platinum / Developer trials without Triple Spin and a beaten time counts;
  the generator just never relies on those checks before Triple Spin. (The mod already works this way: it only
  switches the move on or off, it never blocks a time trial.)

### 4. Difficulty ratings (owner, 2026-12-10)
No changes (masks ingredient kept, numbers as they are).

### 5. Player features (owner, 2026-12-10)
- Hints: no extra notes.
- Spoiler log: the map (level on each node), the pass order, every lock (level, kind, amount), the early items.
- Location groups: one per level (its checks), one per check type (Clears, Gems, N. Verted Gems, each gem type,
  each relic tier, Flashback Tapes, N. Sane Relics), Bosses.
- Option groups: Checks (gems, N. Verted, tapes, relic tiers, N. Sane); Map and Locks (dimensions, difficulty curve,
  locks on / off); Goal (keys in the seed, keys needed); Extras and Traps (trap percentage, extra / trap weights);
  Display (Show Level Items). Death Link stays in Archipelago's common section.
- Presets (anything not listed: default):

| | Easy | Normal | Hard | Extreme |
|---|---|---|---|---|
| Difficulty curve | Easy | Balanced | Off | Off |
| Keys needed / in the seed | 3 of 8 | 4 of 8 | 5 of 8 | 6 of 8 |
| Relic checks | Sapphire | Sapphire + Gold | up to Platinum | all (up to Developer) |
| N. Sane relics | off | off | on | on |
| N. Verted | off | off | off | on |
| Trap percentage | 5% | 10% | 15% | 20% |

## Stage A: generator built (2026-12-10)

Steps A1–A6 are in `worlds/crash4/` (commit "Build the new generator"). Checks so far:

- `tests/test_world.py` was rewritten for the new design and passes, along with every other `tests/test_*.py`.
- Real Archipelago 0.6.8 (`tools/real_generate.py`, updated to the new options): **360 seeds, 0 failures**.
  - 9 option sets × 20 seeds, each with two Crash 4 players: defaults, the Easy, Hard and Extreme presets, open
    dimensions with tapes off, clears only with no locks, 20 of 20 keys with 100% traps.
  - Two of the sets also add an APQuest player: defaults, and N. Verted on.
  - The rare failures from the stand-in fill (about 1 in 100–200) did not show up with the real generator.
- Archipelago's own `test/general`: 220 passed. `test_bounce` was skipped because it needs `websockets`, which this
  copy of Archipelago lacks; that test is not about our world.
- **Found by Archipelago's tests, and fixed:** Archipelago's rule is that items which aren't progression never change
  the logic.
  - Our token counts counted the spare (useful) copies too.
  - Now, while generating, only progression copies count. That is safe: the fill only uses progression items, and
    the label fix keeps enough of them for every lock.
  - In the Universal Tracker (rebuilt from slot data) every copy counts, like in the game, so the tracker still
    matches what the mod allows.
- The example YAML now uses the new options.

Still to do in Stage A (A7): check the label fix and skip balancing in multiworlds with the real generator (parked
until now).

### A7: multiworld check, label fix and skip balancing (2026-12-10)

Tool: `tools/multiworld_check.py`, using real Archipelago 0.6.8.
- **Four versions:**
  - the design (label fix on, tokens skip balancing);
  - no label fix (every token progression);
  - tokens balanced;
  - both changes together.
- **Three multiworlds:**
  - 2 Crash (defaults) + 2 APQuest;
  - Crash Extreme + Crash + APQuest;
  - 1 Crash + 4 APQuest.
- **Two views of each seed, from Archipelago's logic spheres:**
  - generator's view: only progression copies count;
  - game's view: every token counts, as in the mod and the tracker.

15 seeds per cell; generator's view / game's view:

| 2 Crash + 2 APQuest | Crash early % (3 spheres) | Crash goal sphere | APQuest goal sphere | Crash keys in first 3 spheres |
|---|---|---|---|---|
| design | 12.5 / 16.2 | 10.5 / 6.6 | 19.2 / 9.9 | 2.7 |
| no label fix | 15.4 / 15.4 | 7.5 / 7.5 | 10.1 / 10.1 | 0.8 |
| tokens balanced | 20.5 / 21.4 | 9.1 / 6.8 | 15.7 / 9.2 | 2.6 |
| both | 17.5 / 17.5 | 7.4 / 7.4 | 9.9 / 9.9 | 0.6 |

The other two multiworlds show the same pattern. With Crash Extreme, APQuest's goal sphere is 24.7 / 10.9 with the
label fix and 11.5 without it.

Findings:
- **Generation:** no failures in any version. Without the label fix, 600 more seeds (100 per multiworld, both
  balancing choices) also had **no failures**. The failures the label fix was meant to prevent came from our stand-in
  fill and don't happen with Archipelago's real fill.
- **Game's view (what players feel):** the label fix changes little, within about one sphere.
- **Generator's view:** with the label fix, Archipelago thinks the seed is about twice as deep as it really is (APQuest
  goal at sphere 19–25 instead of about 10). That misleads progression balancing and the spoiler playthrough. Balancing
  then sees Crash as "behind" and pulls Crash's keys early: 2.7 in the first 3 spheres, against 0.8 without the label
  fix.
- **Tokens balanced:** slightly more to do early for Crash (game's view about +1–5 points), no cost in time.

**Decision (owner, 2026-12-10): drop the label fix, let tokens be balanced.** Every token of a kind some lock asks
for is now a plain progression item (kinds no lock asks for stay useful); only progression items change the logic, so
the tracker's every-copy counting mode is gone too.

After the change: our tests pass; Archipelago's `test/general` 220 passed; `real_generate.py` 180/180 seeds;
`multiworld_check.py` 90/90 seeds. Generation for 2 Crash players now takes about 3.5 s, up from 0.1 s, because
balancing handles more items. Balanced tokens against skipping balancing, 15 seeds each: Crash has slightly more to do
early (+0.5 to +2.4 points). APQuest has a bit less in two setups (40.0 vs 42.2%, 48.9 vs 56.7%), and the goal
spheres are within half a sphere. A small trade either way; we're keeping the owner's choice.

### Tests follow Archipelago's rules (owner, 2026-12-10)

Our tests missed the spare-token mistake because the stand-in Archipelago counted every item. Changes:

- `tests/ap_stubs.py` now counts like Archipelago:
  - everything a player has is in `prog_items`;
  - the base `World.collect`/`remove` only add progression items;
  - the state has `collect`, `remove` and `copy`;
  - the stand-in `DeathLink` has the real one's description.
- `tests/harness.py`: the test fill's sweep now only picks up progression items, like `sweep_for_advancements`.
- `tests/test_ap_rules.py` (new): Archipelago's own world checks, copied from `test/general`. They run over 6 option
  sets and cover:
  - item create/collect/remove;
  - item and location groups;
  - name formats;
  - ids;
  - item count equal to locations;
  - the datapackage;
  - duplicate locations;
  - option doc strings and defaults;
  - duplicate options.
- `tests/test_real_ap.py` (new): with an Archipelago folder, it runs the real `test/general` plus 2 real seeds per
  option set. Without a folder it skips.
- **Proof:** with the old bug put back for a moment, `test_ap_rules.py` fails on the same item real Archipelago named
  (`N. Verted Gem (Rude Awakening - 40% Fruit)`), and `test_real_ap.py` reports 267 failed. Without the bug,
  everything passes.

## Stage B: client and mod

The client passes the seed's slot data to the mod as-is (`slot_data.lua`), so Stage B is all in the mod. Two rounds,
one risky change each:

- **B1, locks and items:**
  - progressive passes open dimensions in the seed's order (`dimension_order`); with "open" dimensions nothing is
    locked;
  - the final boss opens with Progressive Final Boss Keys alone, so its node never takes Cortex Island's dimension
    lock;
  - the new lock kinds: N. Verted gems, any gem, Sapphire, Gold (normal gems no longer include N. Verted ones; older
    seeds keep the old counting);
  - item names in the log match the generator's;
  - the level panel shows N. Verted gems, passes and keys behind checks;
  - "N. Brio's Potion" in the texts;
  - named-pass rows are hidden for new seeds;
  - log line `[progress] passes N (open: ...), keys x/y (final boss locked/OPEN)` whenever passes or keys change.
- **B2, tracker panel:** the "Unlocks" row becomes "Progression": Triple Spin, N. Brio's Potion, Dimension Passes x/9,
  Final Boss Keys x/y.

B1 was tested in game by the owner (2026-12-11): working.

B2, changed by the owner (2026-12-11):
- The Passes row stays as it is, in STORY order. A portrait lights up when its dimension opens, so the seed's random
  opening order shows as a "random" pattern. The Final Boss portrait is dropped for new seeds.
- The row "Unlocks" becomes "Progression": Triple Spin, N. Brio's Potion, and the keys as ONE picture plus a count,
  e.g. "2/4".
- The game has no key picture. A trial row shows five candidates from the FModel export to choose from:
  - A: the final boss's map icon;
  - B: the padlock on locked levels;
  - C: the boss forcefield;
  - D: N. Tropy's boss portrait;
  - E: Uka Uka's mask skin. There is no flat Uka Uka picture in the UI files, only his 3D mask model.
- Leftover texts: "N. Sanely Perfect relic" in the logs is now "N. Sane Relic".
- Log line: `[items] Progression: ..., keys x/y; Passes: n of 9 open` each time the panel redraws.

B2 tested in game by the owner (2026-12-11): everything works. Key picture: **A**, the final boss's world-map icon
`UI_Map_Icon_Boss_Neo2`. The count comes first ("4/4 [key]"). The trial row and the other candidates are removed.

## Stage C

### 1. Client icon and slot links (2026-12-11)

- **Slot links: done.**
  - The client Component says `supports_uri=True` and `game_name="Crash Bandicoot 4"`, so the website's
    `archipelago://` links open it through the Launcher.
  - The client reads the link and keeps only `host:port` as the server, so the password is never shown.
  - Checked with the real 0.6.8 Launcher's `handle_uri`; the link reading has tests.
  - Tested by the owner on his PC (2026-12-11): the link opens the Launcher, which offers our client and connects.
- **Client icon: none for now (owner).** The Launcher shows Archipelago's default icon.
  - AI-made art is out (owner).
  - The game's art isn't shipped inside the apworld.
  - Later options: an icon the owner makes, or a human-made icon with a free licence (game-icons.net, CC BY 3.0
    with credit; OpenGameArt CC0). Adding one is a PNG in the apworld plus `icon_paths` and the Component's `icon=`.

## Code review (2026-12-11): two external reports, verified

Report A: "Crash4AP code review — handoff for a fixing agent". Report B: "Crash4Archipelago — Code Review and
Engineering Handoff" (CR4-xxx). Each finding was checked against the code.

### Verdicts

| Finding | Verdict |
|---|---|
| A 1.1 effects queue stuck after an error | **confirmed**: `step()` has no `pcall`, and nothing else resets `Diag.flushing` |
| A 1.2 kind numbers typed by hand | **confirmed**: `gen_lua_data.py` writes `D.kind` / `nv_gem_offset` as fixed text; literals in `items.py`, `__init__.py` |
| A 1.3 untracked asyncio tasks | **confirmed** (client.py: death link and LocationScouts) |
| A 1.4 `save_state` on two threads | **uncertain**: depends on how UE4SS runs Lua; worth a log-only check |
| A 2.1 `Diag` table is huge | **confirmed**; plan only, no code now |
| A 2.2 misleading names | **confirmed** (`diagnostics.lua` is the core, `lock_invalid_test` / `lock_text_test` are live) |
| A 2.3 / B 4.3 / B 4.4 debug code ships | **partly right**: the switches are off, but `debug_probes.lua` cannot just be skipped, because `island_probe` (every map load) and `outline_probe` (level panel, no `pcall`) run in normal play |
| A 2.4 compatibility flags | **partly right**: `nverted_item` / `triple_spin_item` are always true now and can go; the `relics_*` count names are still used by the debug panel and developer mode, so keep them and fix the comment |
| A 2.5 dated notes in code | confirmed; lowest priority, opportunistic |
| A 2.6 / B 4.5 wrong comments | **confirmed**, all four (main.lua header, hooks.lua double line, locks.lua "B levels have no N. Sane relic", main.lua "final boss pass") |
| A 3.1 unused imports / functions | **confirmed** (also `time` in real_generate.py) |
| A 3.2 meaning read from location names | confirmed; optional tidy-up |
| A 3.3 `fill_slot_data` repeats `SLOT_OPTIONS` | confirmed; `as_dict(..., toggles_as_bools=True)` exists in 0.6.7 and 0.6.8 |
| A 3.4 `hasattr` for the stand-ins | confirmed |
| A 3.5 client tidy-ups (`room_seed`, `colorama`) | confirmed |
| A 3.6 hard-coded final level name in hooks.lua | confirmed |
| A 3.7 repeated compare loop in sync.lua | confirmed (also 4,300 `by_id` entries for ~20 kinds); do it together with CR4-001 |
| A 4.1 `check()` stops at the first failure | confirmed |
| A 4.2 WorldTestBase tests in the apworld | owner's decision |
| B CR4-001 save re-sync marks failures as synced | **confirmed**, and it matters: a failed CLEAR could later be sent as a check. Needs retries with a limit (endless retries would stop checks forever) |
| B CR4-002 effect lost between cursor and queue | **confirmed, narrow window** (milliseconds); the fix depends on A 1.4 |
| B CR4-003 DeathLink burst gives one death | **code accurate; design question**: several DeathLinks within 2 s become one death. Many games do that on purpose |
| B CR4-004 alternate save key (The Crate Escape) | **partly right**: the inconsistency is real; whether the game ever uses `9-3` is unknown (a log will tell) |
| B CR4-005 bad link port / IPv6 | **confirmed** (new code from Stage C): a bad port gives a traceback, `[::1]` loses its brackets |
| B CR4-006 password stored in plain text | confirmed, deliberate feature; owner's decision |
| B CR4-007 outgoing DeathLink at most once | confirmed, deliberate; document only |
| B 4.1 build scripts run on import | confirmed; small |
| B 4.2 reproducible builds | confirmed; low value |
| B 4.6 Ruff lint in CI | suggestion; owner's decision |
| B "test_world.py did not finish in 5 min" | not a failure: about 1 minute here (the slowest test) |

### Plan

1. **Python round (no game test):** A 1.3, A 3.1, A 3.4, A 3.5, B CR4-005, A 1.2 (generated data stays identical),
   A 3.2, A 3.3, B 4.1, A 4.1.
2. **Mod round 1, text and dead branches:** A 2.6 / B 4.5 comments, A 3.6 `D.final_level`, A 2.4 flags.
3. **Mod round 2:** A 1.1 effects queue reset, with a log line.
4. **Mod round 3, logs only, while the owner plays:** A 1.4 (do two saves overlap?) and B CR4-004 (is `9-3` ever
   used?).
5. **Mod round 4:** B CR4-001 re-sync with retries and a limit, plus A 3.7's shared helper.
6. **Mod round 5:** B CR4-002 safe effect queue, shaped by round 3's answer.
7. **Later mod rounds:** debug-code clean-up (A 2.3, B 4.3, B 4.4; move `island_probe` / `outline_probe` first) and
   renames (A 2.2).
8. **Owner decides:** B CR4-003, B CR4-006, A 4.2, B 4.6, B 4.2, A 2.1, A 2.5.

### Python round and the owner's extras (2026-12-11)

Owner's decisions:
- B CR4-003: deaths arriving together stay ONE death. Documented in the guide, DESIGN.md, a code comment and a test.
- B CR4-006: the remembered password stays; the guide says how to forget it.
- A 4.2, B 4.6, B 4.2, A 2.5: do them now.
- A 2.1: in Branch 3 (Polish), on the ROADMAP.

Done, all tests passing:
- Python fixes: A 1.2, A 1.3, A 3.1–3.5, A 4.1 (shared `tests/checks.py`), B CR4-005, B 4.1.
- World tests in `worlds/crash4/test/` (A 4.2): 24 tests, run by GitHub and `test_real_ap.py`.
- Ruff on GitHub (B 4.6; `ruff.toml`: F, E9, E501). It found 2 real problems; 20 long lines were wrapped.
- Identical builds (B 4.2).
- Dated notes removed from comments (A 2.5). The compiled Lua and the Python programs are proven unchanged.
- A flaky timing check in `test_client_bridge.py` was fixed.

Still to do: the mod rounds in the plan above (comments and dead branches; effects queue; logs for A 1.4 and
CR4-004; re-sync retries; safe effects queue).

### Mod round 1 (2026-12-11): comments, final level, two flags

Done:
- A 2.6 / B 4.5: comments fixed.
- A 3.6: `D.final_level` comes from data.py.
- A 2.4: `nverted_item` / `triple_spin_item` removed.

Installed on the owner's PC: the mod files and the apworld. Proof: the `loaded.` log line ends with
`; goal: The Past Unmasked (10-BOSS)`. In-game check: OK (owner, 2026-12-11; the log showed the goal line, Triple Spin
and N. Brio's Potion arriving and switching on, and no errors).

### Platinum / Developer hidden until the Triple Spin (2026-12-11, owner's design note)

The owner saw Platinum and Developer listed as checks on the level panel before the Triple Spin arrived. The generator
already counted on them only after the Triple Spin (`set_rules`), so only the mod's display changed:
- `Diag.check_state` answers "off" for r3 / r4 with a seed and no Triple Spin (like N. Verted before its potion).
  Earning one anyway still sends the check.
- `Diag.level_requires` builds the "Requires:" text: "N. Brio's Potion", "Triple Spin" or both.
- Lua test in `test_load.lua`. Proof: the level panel shows `Requires: Triple Spin` and no Platinum / Developer
  pictures until the item arrives; the `[mapready] level panel redrawn` log line shows the same text.

### Mod round 2 (2026-12-11): the effects queue can't get stuck (review A 1.1)

Before: `Diag.flush_effects` set `Diag.flushing = true` and ran its steps unprotected. One error inside a step (or a
delayed step the game never ran) left `flushing` on, so Extra Lives, masks and traps waited until the game restarted.
Now:
- Every step runs in `pcall`. An error logs `[effect] queue error, reset: <error>` and turns `flushing` off; the
  effect stays on the list and runs at the next try.
- A new level (`LavaSPGameFlow`) calls `Diag.reset_effect_queue()`: a run number (`Diag.effect_gen`) goes up, so a
  delayed step left over from the last level stops by itself and two runs never go at once.
- Lua tests in `test_load.lua`. Proof: normally nothing new in the log; effects still arrive one every 4 s.

### Mod round 3 (2026-12-11): two checks in the log only (review A 1.4 and CR4-004)

Nothing changes in play; two log lines answer open questions while the owner plays:
- A 1.4: `save_state` notes who is saving. A second call while one is running logs
  `[state] save overlap #N: <file:line> while <file:line> was saving` (the first 5). No line = no overlap seen.
- CR4-004: when The Crate Escape is read from the spare key 9-3 (9-3B empty), `[altkey] ...` is logged once.
- Lua test for the overlap line in `test_main.lua`.
Results decide round 5 (a safe effects queue) and whether the spare key can go.

Results (owner's session 2026-12-11, 13:58 to 14:16; The Crate Escape played and finished from node 3-2):
- No `[state] save overlap` line: no two saves at once were seen in about 17 minutes of play, items arriving, and
  levels entered and left. (Not proof it can never happen; the check stays in.)
- No `[altkey]` line: The Crate Escape was read from 9-3B (`[scan] CHANGE 9-3B`), and its checks were sent. The spare
  key 9-3 was never used, which matches the save research in `data.py`.

### Mod round 4 (2026-12-11): re-sync retries (CR4-001), A 3.7, spare key removed

- CR4-001: the save re-sync used to switch check sending back on even when a level's save row could not be read or
  a change failed, so an old clear left in the save could later be sent as a check. Now it logs
  `[sync] N level(s) not read (...), M change(s) failed: trying again in 2 s (try k of 5)` and compares again on the
  next 2 s tick. After 5 tries it logs `... after 5 tries: carrying on so checks are not stopped` and goes on.
- A 3.7: one helper (`level_data`) reads a level's save row for both the re-sync and `Sync.enforce`; `by_id` holds
  the 20 real check kinds per level (860 entries instead of 4,300).
- The spare key 9-3 for The Crate Escape is gone (`GAME_KEYS_ALT`, `D.game_keys_alt`, the scan's fallback and the
  round 3 `[altkey]` line): round 3 showed the game only uses 9-3B.
- Lua tests in `test_main.lua`. Proof in normal play: the usual `[sync] RE-SYNC ...` and `save is in sync` lines;
  a `trying again` line only shows if the game fails to answer for a level.

Owner's check of round 4 (2026-12-11, 14:51 to 14:56): re-sync normal (`0 failed`, `save is in sync`), checks sent
for Rude Awakening, no `trying again` line. But round 3's check fired: `[state] save overlap #1: main.lua:496 while
[C]:-1 was saving` and `#2` at 14:55:48, the second six items (one Extra Life) arrived at the level end. So A 1.4 is
real: main.lua's `LoopAsync` ran the inbox read on its own thread while the game thread ran the effects queue.

### Mod round 5 (2026-12-11): one thread for the mod's data (A 1.4 / B CR4-002)

- main.lua's 2 s loop now only calls `ExecuteInGameThread(tick)`, like every other loop in the mod (diagnostics,
  feed, connect box). The inbox read, held checks, DeathLink window and the effects queue all run on the game thread,
  so `lua_state.txt` and `AP.pending_effects` are never changed twice at once.
- A received extra or trap goes on the effects list in the same step (no second hop), so the state file saved after
  that inbox read already holds it: a crash in between can no longer lose it.
- New log line `[time] item check took N ms (game thread)` when one 2 s step takes 15 ms or more (to spot hitches).
- The overlap check stays in, and now names the Lua caller instead of `[C]` (pcall).
- Lua test in `test_main.lua` (fails on the old code). Proof: no more `[state] save overlap` lines when items
  arrive at a level end.

Owner's check of round 5 (2026-12-11, 15:13 to 15:18): no `[state] save overlap` line, with items arriving at the
end of N. Verted Rude Awakening (four Extra Lives sent from the server). Two were applied in the level 4 s apart
(11 -> 12 -> 13); the level ended before the other two, so they wait for the next level (as designed). One
`[time] item check took 156 ms` line: the step that started the first Extra Life (the effect itself 28 ms; the rest
is finding the level's lives rules). Not new: round 4's log had `effect Extra Life took 172 ms` on the game thread
too. Put on the Branch 3 Polish list.
