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

Found in the review of Branches 1 and 2 (2026-12-11; code, today's UE4SS logs, both branch files):
- P13. Quieter log: a third of the mod's log lines in normal play are `[time]` traces (`Diag.timing_on = true`:
  every node move, panel update, title). Keep only real warnings (slow steps) for players; the traces in
  developer mode. Makes players' bug-report logs readable.
- P14. A hitch when coming back to the map: one 2 s step took 106-172 ms right after a level (save scan, putting
  received items into the save and the map work together). Measure the parts, then spread them over steps.
- P15. (Part of P10, wider.) About 12 finished experiments are still in the code behind switches that are always off
  (`probe_results`, `probe_timetrial`, `no_culling`, `reload_after_arrival`, `unlock_node`, `arrive_node`,
  `cull_activate`, `lock_controls_test`, `lock_active_test`, `level_end_hooks`, `log_signal_hook`, `death_probe`),
  plus map_shuffle's test rotation and "strategy" modes (a seed always uses its own map). Remove them with their code.
- P16. (Optional, small.) Each inbox change reads all of it again (about 1,640 lines, 6-13 ms, growing with the
  seed), now on the game thread. Could read only the new lines.

Owner's addition (2026-12-11):
- P17. **Bug report for players** (owner: "easily report it to me and give me data", no real cost in play).
  - `/report [note]` in the in-game chat (F2) and in the client window (owner: both). The note is optional (owner:
    yes).
  - The client builds `Crash4AP_report_<date-time>.zip`, opens its folder; the feed says "Report saved".
  - In the zip: the note, the mod and apworld versions, the UE4SS log and the previous session's copy, the client
    log, the seed's bridge files (slot settings, inbox, outbox, lua_state, status) and which seed / slot.
  - Never in it: the room password or server login. Crash dumps (`crash_*.dmp`) stay out (owner); asked for by hand
    when needed.
  - The client keeps a copy of the UE4SS log when the game closes (the game overwrites it on start).
  - The mod's `loaded.` line names the mod and apworld versions.
  - Cost in play: nothing until asked (the client does the work); one file copy when the game closes.
