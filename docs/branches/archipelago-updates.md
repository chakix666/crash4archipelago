# Branch 2: Archipelago updates (`feature/archipelago-updates`)

The working file for this branch (rule in `CLAUDE.md`): checklist, decisions, tries and findings. Lasting game
facts move to `docs/FINDING_HOOKS.md` at the merge. Started 2026-12-04 from `main` after the Branch 1 merge (PR #7).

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
2. [ ] Build and test.
3. [ ] Code review.
4. [ ] Fix.
5. [ ] Merge.
