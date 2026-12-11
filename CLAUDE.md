# Crash 4 Archipelago

An Archipelago multiworld randomiser for Crash Bandicoot 4 (PC): an **apworld** (`worlds/crash4/`, Python, the
generation logic), a **client** (`worlds/crash4/client.py`, talks to the Archipelago server) and a **UE4SS Lua mod**
(`mod/Crash4AP/scripts/`, runs inside the game). Client and mod talk through files in `%LOCALAPPDATA%\Crash4AP\`
(see the top of `client.py`). Start with `README.md`; `docs/DESIGN.md` (what and why) and `docs/ROADMAP.md`
(progress, test history, how each game part works) are the source of truth; `docs/FINDING_HOOKS.md` sums up what
works for reading and changing the game.

## Rules

- Run the tests after every change: `python -I tests/<name>.py` for each `tests/test_*.py` (no Archipelago install
  needed; `test_mod_main.py` and the Lua round trip need `texlua`). Add a test for each bug fixed where Python or
  plain Lua can reach it.
- The stand-in Archipelago (`tests/ap_stubs.py`) must count and sweep like the real one: only progression items change
  the state. `tests/test_ap_rules.py` copies Archipelago's own world checks (`test/general`); when the apworld changes,
  also run the real ones with `python -I tests/test_real_ap.py <archipelago folder>` (skips without a folder; it also
  runs the world's own Archipelago-style tests in `worlds/crash4/test/`).
- Run `ruff check` before committing Python (rules in `ruff.toml`: real mistakes and 120-character lines).
- Never edit `mod/Crash4AP/scripts/generated_data.lua` by hand: change `worlds/crash4/data.py`, run
  `python tools/gen_lua_data.py`, commit both (`test_world.py` checks they match).
- Agents cannot run the game or UE4SS. Anything in `mod/` is tested by the owner in game: make one risky change per
  round, add a log line that proves it worked, and say exactly what to do in game and what to look for. Check Lua
  syntax with `texluac -p`.
- Build the apworld with `python tools/build_apworld.py` (writes `dist/crash4.apworld`).
- The owner is learning: explain changes in plain, step-by-step language (commit messages too).
- Commits end with the attribution lines the session gives; push only when asked.
- Every branch has its own working file `docs/branches/<branch name>.md`: its checklist, decisions, tries and
  findings (owner, 2026-11-30). Keep it up to date as the work goes; `docs/ROADMAP.md` only links to it.
- Every branch runs: brainstorm the scope, build and test, **polish**, code review, fix, merge (owner, 2026-11-30;
  polish added 2026-12-04).
- Never redirect to `nul` (`> nul`): outside Windows' own shell it makes a real file named `nul`, which Windows cannot
  check out. Use `> /dev/null` in bash, `> $null` in PowerShell.

## Agent skills

(`GLOSSARY.md` and `docs/adr/` below do not exist yet.)

### Issue tracker

Issues live in GitHub Issues for chakix666/crash4archipelago, managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: needs-triage, needs-info, ready-for-agent, ready-for-human, wontfix. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.
