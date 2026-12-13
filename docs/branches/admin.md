# Branch 4: Admin (`feature/admin`)

Release 1.0's last branch before the release candidate: packaging, the docs, a clean-install check and
housekeeping. Started 2026-12-12 from `main` after Branch 3 (pull request #9).

## Scope (owner, 2026-12-12)

In:
- **Packaging and the release page:** one script builds everything a player downloads (the apworld, the mod zip, the
  example YAML) plus the text for a GitHub release page.
- **Docs refresh:** ROADMAP.md up to date, DESIGN.md's "[planned]" marks, CLAUDE.md's mention of `GLOSSARY.md` and
  `docs/adr/` (they do not exist), then every document reviewed one by one with the owner (keep, change, remove).
- **Clean-install check:** Claude walks the setup guide against the owner's install through the bridge and lists what
  is wrong or unclear; the owner only tests the steps that change.
- **Housekeeping:** delete merged and unused branches (each one confirmed first), the submission paperwork (docs,
  guide, descriptions), and a review of Branches 5 and 6 (one branch or two).

Out:
- The README graphic (owner: no graphic; dropped from the roadmap).

Decisions:
- Version: **1.0.0**. The apworld's `world_version` goes from 0.2.0 to 1.0.0; release candidates are tagged
  `v1.0.0-rc1`, `rc2`, ... on `release/1.0` (the roadmap's "Release candidate" step).

## Plan

1. [x] Packaging script and release notes (no game test).
2. [ ] Docs refresh: ROADMAP.md, DESIGN.md, CLAUDE.md.
3. [ ] Clean-install check against the setup guide.
4. [ ] Housekeeping: branches, submission paperwork, Branches 5/6 review.
5. [ ] Document review with the owner, one by one.
6. [ ] Polish, code review, fixes, merge (as every branch).

## Work log

### 1. Packaging (2026-12-12)

- `tools/package_release.py` builds `dist/release/`: `crash4.apworld`, `Crash4AP_mod_v<version>.zip` (a `Crash4AP`
  folder with `enabled.txt`, the Lua scripts and a `VERSION.txt`; no developer files), `Crash4_Player.yaml` and
  `RELEASE_NOTES.md`. The version is the apworld's `world_version`, now **1.0.0**; the build stops if
  `docs/release_notes.md` does not start with it. Fixed zip dates and order: the same commit gives the same files.
- `tools/build_apworld.py` can build into another folder (`main(out)`).
- `docs/release_notes.md`: the text for the GitHub release page (downloads, what you get, known issues, bug reports).
- The example YAML's header is for players now (was "first real test seed").
- Test: `tests/test_package.py` (what is in each file, nothing else, same bytes twice).

### 2. Docs refresh, first pass (2026-12-12)

- ROADMAP.md: "Where we are" (Branch 3 merged, Branch 4 now), Branch 3 marked merged, Branch 4 links this file,
  packaging ticked, the README graphic dropped (owner).
- DESIGN.md: date, the "Detection" paragraph (checks come from the level, the save is the backup; DeathLink built),
  the in-game UI marked built.
- Left for the owner: CLAUDE.md's `GLOSSARY.md` / `docs/adr/` (create or drop), Branch 2's open items on the roadmap
  (close, keep, or move to Branch 5), and the one-by-one document review (step 5).

### Owner's answers (2026-12-12, 19:27)

- CLAUDE.md: the `GLOSSARY.md` / `docs/adr/` mention is removed (`docs/agents/domain.md` stays for the skills: it
  says to carry on silently when they are missing).
- Branch 2's open items: generation and locks, tuning and item names are done; closed on the roadmap.
- Submission requirements (technical side), checked against Archipelago's "adding games" document: every hard
  requirement for the world and the client is met (folder and `__init__.py` files, game info and setup docs, a
  `WebWorld`, id tables, `create_item`, regions, as many items as locations, a goal; the client handles both kinds of
  websocket, reconnects, a changed port, the goal, checks made offline, item copies and the item index). Nothing
  discouraged is used (`eval`, `yaml.load`, replacing `multiworld.regions` / `itempool`). Optional and missing: a
  48x48 launcher icon. Merging into Archipelago's own repository needs the "world maintainer" responsibilities;
  shipping the apworld ourselves needs none of that.
- Before the clean-install test, the owner wants more doc clean-up first (step 5 brought forward).

### 5. Document review: README (2026-12-12)

- README is for players, with the owner's headers (Overview, Getting started, Creating an Archipelago multiworld,
  Reporting problems, AI usage, License and credits). Developer parts moved to the new `docs/DEVELOPMENT.md`.
- Owner's changes (19:39): a default game takes about 4.5 hours on average; a new `docs/HOW_IT_WORKS.md` explains
  the mechanics (draft, next to review); the AI usage text is shorter (AI for the implementation; decisions and
  tests by the maintainer); credits without the game-data sources.
- Decision: **UE4SS ships inside our release** (players do not install it themselves; UE4SS is MIT, so its license
  notice goes with it and it is credited). The packaging and the setup guide change with the install check.
- License: **MIT** (owner, 2026-12-12), "Copyright (c) 2026 Chaki": `LICENSE`, the README, and a copy inside the
  apworld and the mod zip.

### The Archipelago Wiki page (owner, 2026-12-12)

The community wiki (https://archipelago.miraheze.org, not run by the Archipelago project) has a page per game
("implementation"). Found on the wiki (2026-12-12):
- **When:** a custom game is notable once it is **publicly released** and its apworld and mod can be downloaded
  **without an account** (GitHub release: yes). So: after the `v1.0.0` GitHub release, not before.
- **How:** make a wiki account (editing anonymously shows your IP address), then type the page name
  `Crash Bandicoot 4: It's About Time` into the "Create Implementation Page" box on the main page. It starts from
  `Template:Game Scaffold` (an infobox) and the page is then laid out as Resources, Features, Guides and tips.
- **Rules worth knowing:** the infobox should include the AI disclosure (`ap-aidisclosure`) when the developer has
  given one; the Features text must be written fresh, not copied from the info pages or the developer docs.
- **After it is live:** link it from the README (Overview or Getting started).

Draft (to adjust when the release exists; the IGDB id is still to look up on igdb.com):

```
{{Infobox game
|series = {{series|Crash Bandicoot}}
|platform = {{platform|Personal computer|PC}}
|genre = {{genre|Platformer}}
|developer = {{wp|Toys for Bob}}
|publisher = {{wp|Activision}}
|ap-maintainer = Chaki
|ap-status = Custom
|ap-infolink = [https://github.com/chakix666/crash4archipelago/blob/main/docs/HOW_IT_WORKS.md GitHub]
|ap-setuplink = [https://github.com/chakix666/crash4archipelago/blob/main/worlds/crash4/docs/setup_en.md GitHub]
|ap-download = [https://github.com/chakix666/crash4archipelago/releases GitHub]
|ap-aidisclosure = [https://github.com/chakix666/crash4archipelago#ai-usage Read here]
|igdbid =
}}

'''{{PAGENAME}}''' is a [[custom]] implementation.

== Resources ==
* Bug reports: F3 in the game makes a zip to attach to a GitHub issue.

== Features ==
(Written fresh for the wiki: the shuffled map and the dimension passes, the locks, which checks and items there
are, the goal with the final boss keys, the in-game panel, feed and tracker, Death Link.)

== Guides and tips ==

{{Navbox Crash Bandicoot}}
[[Category:Implementations with Death Link]]
```

### 3. Clean-install check: what UE4SS needs (owner's tests)

- Test 1: UE4SS v3.0.1's default `UE4SS-settings.ini` with only `HookInitGameState = 0`, no `VTableLayout.ini`:
  the game **crashed** right after UE4SS's "Event loop start", inside UE4SS (reading address 0). UE4SS found engine
  version 4.24 by itself, so the engine-version override is not needed.
- Test 2: the same, plus `VTableLayout.ini` back: **works** (map, islands, tracker, level panel; no errors).
- So a player needs: UE4SS v3.0.1 (`dwmapi.dll`, `UE4SS.dll`), the default settings with `HookInitGameState = 0`,
  `VTableLayout.ini`, and the mod. Not needed: the engine-version override, `GraphicsAPI = dx11`, the 120 s scan.
- Where `VTableLayout.ini` comes from: UE4SS's own repository,
  `assets/CustomGameConfigs/Crash Bandicoot 4/VTableLayout.ini` (added by GhostyPool, "Add config for Crash
  Bandicoot 4"). The owner's copy is the same file byte for byte (SHA-256 4d6b7d68...). UE4SS is MIT-licensed, so it
  can ship in our release with UE4SS's license and a credit.

### 4. UE4SS in the release, and the save warning

- **One game files zip** (`Crash4AP_game_files_v<version>.zip`) replaces the mod zip. It is unzipped into
  `Lava\Binaries\Win64` and holds UE4SS v3.0.1 (`dwmapi.dll`, `UE4SS.dll`, taken from the owner's game folder: the
  v3.0.1 release from 2024-02-14), the tested `UE4SS-settings.ini` (default plus `HookInitGameState = 0`),
  UE4SS's Crash 4 `VTableLayout.ini`, `UE4SS-LICENSE.txt` and `Mods/Crash4AP/` (scripts, `enabled.txt`, our
  license, `VERSION.txt`). The files live in `vendor/ue4ss/` (README there: where each comes from and why);
  `test_package.py` checks their SHA-256. `.gitattributes` keeps their bytes exact.
- **No `Mods/mods.txt`:** the mod starts through its `enabled.txt`, and a player's own mod list stays untouched.
  The clean-install test confirms UE4SS starts without one.
- The shipped settings have `EnableHotReloadSystem = 0`, so the Ctrl+R note left the setup guide.
- **Save warning (owner's request):** in bold in the README, the setup guide and the release notes: the mod
  overwrites the save; back up the main save and never load it with the mod installed. The setup guide now walks
  through: back up `SaveGames`, install the apworld, unzip the game files, uninstall, play.
- **Clean-install test (owner):** old UE4SS files moved aside, the game files zip unzipped into `Win64`. First
  start: the game closed by itself (no crash report). Second start: works (UE4SS finds engine 4.24 on scan attempt
  17, "No mods.txt file found" then Crash4AP starts from `enabled.txt`, connected, levels and deaths logged). The
  first start's `UE4SS.log` was overwritten by the second, so the cause is unknown (a first-run-only step by Windows
  or UE4SS is likely). The setup guide now says: if the game closes the first time, start it again (owner).
- Owner agreed the guide's save step: start Archipelago on a new game in an empty save slot.
- README AI usage: added that no assets were generated with AI (owner).

### 5. Housekeeping
- Branches: every old branch had 0 commits not on `main`. Deleted here, and the owner deleted the seven on GitHub
  (`ci/github-checks`, `docs/release-plan`, `feature/archipelago-updates`, `feature/ingame-ui`, `feature/polish`,
  `feature/traps-and-extras`, `spike/map-probe`); the agent proxy may not delete GitHub branches. Left: `main`,
  `feature/admin`.
- `feature/admin` pushed; all GitHub checks green. They warn that `actions/checkout@v4` and `actions/setup-python@v5`
  run on Node.js 20, which GitHub is retiring: owner agreed to update them in the polish step.
- Release 1.1 sorted by type (owner's split): Branch 5 New Checks (skin unlocks, colour gems, crates, flashback
  levels), Branch 6 New Items (skins as items, progressive power-ups incl. Speed Running / Crates / Side Character /
  N. Verted, extras and traps, masks and characters back), Branch 7 Locks and Goals (skin / colour gem locks, lock
  ideas, boss locks, goal modes, the Triple Spin note). The in-game C++ client (Release 2.0) is now Branch 8.
  Left unplaced, to decide with the owner: boss shuffle, tracker token counts, the client icon, the rare unfillable
  seed, the save re-sync, code tidying.
- Owner placed the leftovers: boss shuffle and the rare unfillable seed to Branch 7, tracker token counts to
  Branch 6, the save re-sync to Branch 5; the client icon skipped (Dropped). Code tidying: discussed next.

### 6. Code tidy (owner: do a and b, drop c and d)
- **a) History out of the comments:** about 300 comment lines in the mod, apworld, tools and tests told how a line
  came to be (branch / round / review ids, dates, "owner's test", "used to"). Each now says only what the code does
  and why. Proof that no code changed: Lua compared with comments and spacing stripped (strings kept), Python by
  syntax tree without docstrings; only `tools/gen_lua_data.py` differs (the comment it writes into
  `generated_data.lua`). All tests, ruff, `lua_check.py` and the real Archipelago 0.6.8 check pass.
- **b) `diagnostics.lua` renamed `core.lua`** (it is the core: set-up, the 2 s watcher, it loads every feature file).
  `hooks.lua` loads `require("core")`; every mention updated; new header. Proof line in `UE4SS.log`:
  `[core] core.lua loaded`; `test_load.lua` checks the name. Owner tests in game (mod change).
- **c) tests as pytest, d) smaller stand-ins:** dropped (they already run under pytest through `tests/conftest.py`;
  little gain for the work).
- **In-game check (owner):** first start after the new files: the mod loaded fully (`[core] core.lua loaded`, every
  part set up, no error), then the game closed ~2 s into its main loop with no crash report: the same as the first
  start after the clean install (both runs' client logs match: the client starts, then finds the game gone). Then
  two starts in a row worked. The old `diagnostics.lua` was deleted first. So: a first-start-after-install close,
  cause unknown (outside the mod: it happened with unchanged code too). Release notes list it as a known issue;
  the setup guide already says to start again.

### 7. Polish
- GitHub checks: `actions/checkout@v4` -> `@v6`, `actions/setup-python@v5` -> `@v6` (both run on Node.js 24).
- **About box (owner's idea).** The repository has no description, website or topics yet. The agent cannot change
  repository settings (its GitHub access is read-only for settings), so the owner sets them: on the repository's
  page, the gear icon next to "About". Draft:
  - Description: "A randomiser for Crash Bandicoot 4: It's About Time (PC) that plays in an Archipelago
    multiworld: a shuffled map, locked levels, gems and relics as items, and an in-game tracker and chat."
  - Website: empty for now (the Archipelago Wiki page once it is live).
  - Topics: archipelago, randomizer, crash-bandicoot, crash-bandicoot-4, multiworld, ue4ss, lua, game-mod.
- DEVELOPMENT.md reviewed: the folder map now lists every file (vendor/, examples/, LICENSE, the workflow,
  report.py, safefile.lua, requirements.lua, each tool); new "Trying a change in the game" section (install the
  release's game files once, then copy the scripts over); tests section says how to read the output and when to test
  against real Archipelago; "Making a release" as numbered steps; history removed (Branch 2 seed counts, "UI
  experiment 1").
- CLAUDE.md reviewed: UE4SS ships from `vendor/ue4ss/`; the release build; new rules: the crash rule (written down
  for the first time here, it was only in FINDING_HOOKS.md), never change `vendor/ue4ss/` without a play-test,
  comments say what the code does now (the history goes in branch files and commits); `lua_check.py` named.
- About box set by the owner.
- **Issue forms** (`.github/ISSUE_TEMPLATE/`): "Bug report" (where it happened, what happened, what was expected,
  how to repeat it, the Crash4AP version from `VERSION.txt`, the Archipelago version, the F3 zip; labels `bug` and
  `needs-triage`), "Idea or suggestion" (labels `enhancement` and `needs-triage`, points to the roadmap), and links
  to the setup guide and How it works. Blank issues stay allowed. The labels already exist on GitHub, matching
  `docs/agents/triage-labels.md`. GitHub shows the forms once they are on `main`.
- **Code review skipped (owner):** the branch changed little code. The code that did change is covered by tests:
  the release build (`package_release.py`, `build_apworld.py`: `test_package.py`, byte checks of every UE4SS file),
  the `core.lua` rename (`test_load.lua`, played in game), and the comment clean-up (proved code-identical).
- **No release candidate (owner):** after the merge, `v1.0.0` is tagged on `main` and released straight away, so
  people can play and the wiki page can go up; fixes come as patch releases (1.0.1 ...).

### 8. The wiki page
- Checked on the wiki: the "Create Implementation Page" box fills in `Template:Game Scaffold` (the infobox fields
  below, `{{game stub}}` and the "custom implementation" line). The other Crash pages (e.g. N. Sane Trilogy) add
  `{{Navbox Crash Bandicoot}}` and the Death Link category. The AI disclosure field is one link to the developer's
  own statement (the README's "AI usage"), shown without comment (the wiki's Manual of style, AI disclosure).
- IGDB id: 135254 (read from igdb.com's game page; the same way gives 26196 for the N. Sane Trilogy, which matches
  that wiki page).
- No page for Crash 4 exists yet. After it exists: add it to "Crash Bandicoot (series)" (6 implementations) and to
  `Template:Navbox Crash Bandicoot`.
- The page (Features written fresh, not copied from our docs):

```
{{Infobox game
|series = {{series|Crash Bandicoot}}
|platform = {{platform|Personal computer|PC}}
|genre = {{genre|Platformer}}
|developer = {{wp|Toys for Bob}}
|publisher = {{wp|Activision}}
|ap-maintainer = Chaki
|ap-status = Custom
|ap-infolink = [https://github.com/chakix666/crash4archipelago/blob/main/docs/HOW_IT_WORKS.md GitHub]
|ap-setuplink = [https://github.com/chakix666/crash4archipelago/blob/main/worlds/crash4/docs/setup_en.md GitHub]
|ap-download = [https://github.com/chakix666/crash4archipelago/releases GitHub]
|ap-aidisclosure = [https://github.com/chakix666/crash4archipelago#ai-usage Read here]
|igdbid = 135254
}}

'''{{PAGENAME}}''' is a [[custom]] implementation for the Steam (PC) version of the game. It needs a mod, which the release ships ready to unzip into the game folder.

== Features ==
* The 38 regular levels are shuffled between the world map's level spots; the bosses keep their places.
* Only N. Sanity Island is open at the start. Each Progressive Dimension Pass opens one more dimension, in an order chosen per seed.
* Most levels are locked behind a number of collectibles of one type (gems, relics, Flashback Tapes, N. Sane relics and so on). The map shows what a locked level asks for.
* Locations: clearing a level, each gem, Flashback Tapes, Time Trial relics (you pick which tiers count), N. Sane relics, and N. Verted clears and gems.
* Items: Progressive Dimension Passes, Progressive Final Boss Keys, every gem, relic and tape, N. Brio's Potion (opens N. Verted), the Triple Spin, helpful extras and traps.
* Goal: gather enough Progressive Final Boss Keys and defeat the final boss.
* Everything is shown in the game: a panel of what you have collected, a message feed, the connection status, and a level panel listing the locations left in each level. The game starts and closes the client by itself; F1 connects and F2 opens a chat box.
* Supports Death Link and the Universal Tracker. Presets from Easy to Extreme; a game with the default settings takes about four and a half hours.

== Guides and tips ==
* The mod writes over the game's save. Back up your save folder before installing and play Archipelago on a new save slot.
* Pressing F3 in the game saves a bug report you can attach to a GitHub issue.

{{Navbox Crash Bandicoot}}
[[Category:Implementations with Death Link]]
```
- **Live** (made by the owner): https://archipelago.miraheze.org/wiki/Crash_Bandicoot_4:_It%27s_About_Time. Checked:
  the infobox, the headings and the categories (Crash Bandicoot, PC, Platformer, AI disclosures, Custom, Death Link)
  are right. The series page says 6 implementations and lists it; the games bar shows "Crash 4". The owner put the
  link in the GitHub About box as the website instead of the README.
