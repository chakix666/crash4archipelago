# Roadmap

Based on `DESIGN.md` (v3). Legend: `[x]` done and confirmed, `[ ]` not done,
**TEST** = needs an experiment in the real game before we can build on it,
**BUILD** = implementation once the test passes. Each phase ends with an exit
check so we know when to stop.

Rule for risky game calls: one new risky call per test round, so a crash points
at one thing.

---

## Phase 0: Foundations (done)

- [x] Repo structure, apworld skeleton, client with file bridge, Lua mod skeleton
- [x] UE4SS runs in the game (`HookInitGameState=0`, `HookLoadMap=0`)
- [x] Mod loads and talks to the bridge folder
- [x] Level keys found from real saves (`1-1`, `2-3B`, `10-BOSS`, `9-3B` ...);
      all 43 levels mapped (`GAME_KEYS`)
- [x] Detect level clears, gems and tapes by scanning `GetLevelCompletionData`
- [x] Detect deaths by polling the game's death counter (native death hook never fires)
- [x] Boss levels and levels with no end screen are caught by the periodic scan
- [x] Stub-based apworld test passes (`tests/test_world.py`)

---

## Phase 1: Finish detection

- [ ] **TEST** Read relic fields from the level record: Time Trial relic
      (and its tier), N. Sane relic. Check names and values against a save that
      has relics.
- [ ] **TEST** Read the Wumpa gem flags (40/60/80%) end to end (fields already
      read; confirm with a level that has them).
- [ ] **TEST** N. Verted flags: clear and gems (needs N. Verted unlocked; first
      boss done).
- [ ] **BUILD** Locations for relic tiers (3 time-trial tiers + N. Sane per
      level), YAML toggle for per-tier vs single check.
- [ ] **BUILD** YAML toggles: Wumpa gems (off by default), N. Verted (off).
- [ ] Add the 3 Wumpa gems and relics to `data.py`, regenerate `generated_data.lua`.
- [ ] Update `tests/test_world.py` for the new locations.
- **Exit:** completing a level with a relic and a Wumpa gem produces the right
  location ids in the outbox file.

---

## Phase 2: Game data we are missing

- [ ] **TEST** Mask dispenser logging: when a level loads, log which
      `LavaMaskDispenser` / mask types exist (class and mask type).
- [ ] Play each level once (or load it) to fill `LEVEL_MASK_REQUIREMENTS`
      (43 levels + B levels). Can be done gradually while playing normally.
- [ ] **TEST** Which character plays each of the ten `B` levels (player pawn
      class on level load).
- [ ] Record the data in `data.py` (`LEVEL_MASK_REQUIREMENTS`,
      `LEVEL_CHARACTER`), regenerate Lua data.
- [ ] Confirm which levels have a tape (`TAPE_LEVELS`) against a save.
- [ ] Confirm boss levels have which gems (probably none of the Wumpa/crate ones).
- **Exit:** every level has a known mask set and a known character.

---

## Phase 3: Feasibility spikes for the world map

Do these before designing the generator around them. One risky test per round.

- [ ] **TEST A: Read the level table safely.** Find a way to list level rows
      without crashing (the `GetDataTableRowNames` out-parameter crashed the
      game). Candidates: `ULavaLevelTableFunctions::GetUnlockedLevelsForWorld`,
      reading `RowMap`, or skip it, since we already know the keys.
- [ ] **TEST B: Display lock text.** Can the mod change a level row's
      `UnlockHint` / `UnlockRequirements` at runtime and have the map show it?
      If not, try a message on screen (`PrintString`, a widget, a HUD text).
- [ ] **TEST C: Walk the map while locked.** Which of `IsLevelUnlocked`,
      `AreLevelRequirementsMet`, the save's `bUnlocked` flag actually controls
      map travel? Can we leave travel open and block only entering a level?
- [ ] **TEST D: Block entering a level.** Intercept the "enter level" step and
      show our message instead of loading.
- [ ] **TEST E: Shuffle spike.** Can a map node load a different level (change
      `LevelAsset` on the row, or redirect the open-level call)?
      Check what breaks (cutscenes, mask/character setup, save keys, boss
      arenas).
- [ ] Decide from E: full shuffle, shuffle within a hub only, or the fallback
      (fixed positions, shuffled locks and suggested order).
- **Exit:** a written decision for shuffle, lock display and map travel, with
  what each test showed, added to `DESIGN.md`.

---

## Phase 4: Lock system in the generator (apworld)

- [ ] Replace dimension passes with: Gem / Relic / Tape tokens (progression items).
- [ ] Mask items (4) and character items (3), required by levels per Phase 2 data.
- [ ] Level order (shuffle as decided in Phase 3).
- [ ] Random lock per level and boss (token counts), seeded.
- [ ] Hub boss unlocks the next hub; final boss = goal.
- [ ] Guarantee beatability: logic through `set_rule`, plus a generation test
      over many seeds that always finds a path to the goal.
- [ ] Prioritise progression: make sure tokens and masks are placed in reachable
      checks (`progression` item classification, fill order).
- [ ] YAML options: lock difficulty (how high requirements go), token counts,
      shuffle mode, trap percentage, DeathLink, toggles from Phase 1.
- [ ] Slot data: send each level's lock, mask/character need and shuffle to the mod.
- [ ] Tests: many seeds, edge settings, all toggles.
- **Exit:** the stub test and a real Archipelago generation pass for 100+ seeds,
  and every seed is completable.

---

## Phase 5: Mod enforcement

- [ ] Mod receives slot data and the received-item list from the client.
- [ ] Block levels whose lock isn't met, or use the fallback from Phase 3.
- [ ] Show the lock text for every level and boss: requirement, what you have,
      what the level actually is if shuffled.
- [ ] Mask / character gating: don't allow a level without its mask or character.
- [ ] Persist received items across game restarts (state file in the bridge folder).
- [ ] Handle seeds: a different save slot per seed, or a clear warning.
- **Exit:** in a real run, you cannot enter a locked level, and the screen tells
  you why.

---

## Phase 6: Effects and DeathLink

One risky call per round.

- [ ] **TEST** Extra Life (find the lives counter and its setter).
- [ ] **TEST** Wumpa bundle (already `AddWumpa(10)`; confirm in a level).
- [ ] **TEST** Wumpa Drain (set `CollectedWumpa`).
- [ ] **TEST** Nitro Trap / kill player (damage or death call, safely).
- [ ] **BUILD** DeathLink: send our death, kill on received (avoid ping-pong
      loops and the death-count gem being unfairly affected, decide the rule).
- [ ] Don't apply effects outside a level (queue them until you're in one).
- **Exit:** every filler and trap item visibly does its thing in game.

---

## Phase 7: Client and real Archipelago

- [ ] Install a real Archipelago (current release) and run the apworld in it.
- [ ] Fix anything the stub test missed (imports, option classes, `fill_slot_data`,
      item classification, rules).
- [ ] Client runs against a real server: receive items, send checks, DeathLink,
      reconnect after a restart.
- [ ] Two-player test (this game + any simple second game).
- [ ] Packaging: `.apworld`, mod zip, README and setup guide.
- **Exit:** a full multiworld session with two slots works end to end.

---

## Phase 8: Polish

- [ ] Remove or gate the diagnostic hooks (lag, log noise); keep a debug flag.
- [ ] Setup guide for other players (UE4SS install, mod install, client).
- [ ] Tracker support (Universal Tracker or a simple in-client list).
- [ ] Handle game updates breaking keys or hooks (version check at startup).
- [ ] Decide the defaults left open (relic checks per tier or single).

---

## Stretch goals

- [ ] Crate checks (every N crates, or each crate), needs per-crate ids.
- [ ] Flashback levels as extra levels (21).
- [ ] Time Trial and N. Sane runs as their own check types.
- [ ] Colour gems.
- [ ] Skins and cosmetics as items.
- [ ] Co-op / second-player awareness.

---

## Current position

Phase 0 done. Next up: Phase 1 (relic fields) and Phase 3 tests B, C and E in
parallel with Phase 2 data gathering, since the shuffle spike decides the shape
of Phases 4 and 5.
