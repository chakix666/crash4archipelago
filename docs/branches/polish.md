# Branch 3: Polish (`feature/polish`)

The working file for this branch (rule in `CLAUDE.md`): checklist, decisions, tries and findings. Lasting game
facts move to `docs/FINDING_HOOKS.md` at the merge. Started 2026-12-11 from `main` after the Branch 2 merge (PR #8).

## Checklist

1. [ ] **Brainstorm** the scope with the owner (what is in, what is out).
2. [ ] Build and test one piece at a time (anything in `mod/` tested in game by the owner, one risky change per
       round, a proof log line and exact test steps each time).
3. [ ] Polish: anything that came up on the way.
4. [ ] Code review of the whole branch.
5. [ ] Fix what the review finds.
6. [ ] Merge into `main` (pull request, owner reviews, GitHub checks green).

## Candidates (from the roadmap, for the brainstorm)

Player-facing:
- P1. Skip the story cutscene when an alternate-character level is entered from the map (owner, 2026-12-11).
- P2. The ~150 ms freeze on the first extra or trap in a level (looking up the lives rules).
- P3. Move the F11 test key (F11 also leaves fullscreen).
- P4. Show the starting items to the player on the first map load.
- P5. Mask pictures on the "Requires:" line (masks are plain names now).
- P6. N. Verted gem outlines on the level panel look dimmer than the normal six.
- P7. Time trial: does a time exactly equal to a goal time earn the relic?

Needs the owner to play:
- P8. Mask data for the six shared-map levels (Truck Stopped, Potion Commotion, Dino Dash, Rock Blocked, Shipping
  Error, Seeing Double), recorded from the game, no guessing.

Safety:
- P9. Game update safety: check the game build and the classes the mod needs at start-up, and say so clearly if not.

Code clean-up (no change in play):
- P10. Trim `debug_probes.lua` (move `island_probe` / `outline_probe` out first: they run in normal play).
- P11. Rename the "..._test" switches that are real features (`lock_invalid_test`, `lock_text_test`).
- P12. Split the shared `Diag` table gradually (one file per round).
