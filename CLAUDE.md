# Crash 4 Archipelago

An Archipelago multiworld randomiser for Crash Bandicoot 4 (PC): an **apworld** (`worlds/crash4/`, Python, the
generation logic), a **client** (`worlds/crash4/client.py`, talks to the Archipelago server) and a **UE4SS Lua mod**
(`mod/Crash4AP/scripts/`, runs inside the game). Client and mod talk through files in `%LOCALAPPDATA%\Crash4AP\`
(see the top of `client.py`). Players get UE4SS from our release: `vendor/ue4ss/` holds it, with its Crash 4
settings.

Start with `docs/DEVELOPMENT.md` (how it fits together, where everything is, trying a change in the game, the tests,
making a release; `README.md` is for players). `docs/DESIGN.md` (what and why) and `docs/ROADMAP.md` (what is done
and what comes next) are the source of truth; `docs/FINDING_HOOKS.md` says how the mod reads and changes the game,
with the findings and dead ends; `docs/branches/` holds each branch's full story.

## Rules

- Run the tests after every change: `python -I tests/<name>.py` for each `tests/test_*.py` (no Archipelago install
  needed; `test_mod_main.py` and the Lua round trip need `texlua`). Add a test for each bug fixed where Python or
  plain Lua can reach it.
- The stand-in Archipelago (`tests/ap_stubs.py`) must count and sweep like the real one: only progression items change
  the state. `tests/test_ap_rules.py` copies Archipelago's own world checks (`test/general`); when the apworld changes,
  also run the real ones with `python -I tests/test_real_ap.py <archipelago folder>` (skips without a folder; it also
  runs the world's own Archipelago-style tests in `worlds/crash4/test/`).
- Run `ruff check` before committing Python (rules in `ruff.toml`: real mistakes and 120-character lines), `luacheck mod`
  before committing Lua (rules in `.luacheckrc`).
- Follow the "House rules" in `docs/DEVELOPMENT.md` (`tests/test_house_rules.py` checks part of them). Quality comes
  first, size is only a sign: split where two things meet, never only to get under a number. Ask the owner before adding
  to `ALLOWED`. A new feature gets its own file when it is its own thing.
- A pull request's text ends with the list in `.github/pull_request_template.md`, each line answered (`gh api` does not
  add it by itself). The code review goes through the same list.
- In the mod, run a whole step under `U.guard` (`util.lua`), not `pcall`: it logs the error. `pcall` is for what may fail
  in normal play (reading a game object that may be going).
- Never edit `mod/Crash4AP/scripts/generated_data.lua` by hand: change `worlds/crash4/data.py`, run
  `python tools/gen_lua_data.py`, commit both (`test_world.py` checks they match).
- Agents cannot run the game or UE4SS. Anything in `mod/` is tested by the owner in game: make one risky change per
  round, add a log line that proves it worked, and say exactly what to do in game and what to look for. Check Lua
  syntax with `texluac -p` (`python tools/lua_check.py` checks syntax, undefined names and loads the whole mod).
- Before each round in the game run `python tools/compare_visit.py <the branch this one goes into>` and explain
  every difference; after it, run `python tools/read_log.py` on the owner's log (errors, slow steps). Both are described
  in `docs/DEVELOPMENT.md`.
- The crash rule: the mod never keeps a game object between uses. Keep its name (path) and look it up again each
  time (`util.lua`: `find`, `named`, `keep`); asking a deleted object anything, even `IsValid()`, can crash
  the game (`docs/FINDING_HOOKS.md`, with the one exception: the shuffle list while the map is open).
- Build the apworld with `python tools/build_apworld.py` (writes `dist/crash4.apworld`); the release files with
  `python tools/package_release.py` (writes `dist/release/`, see `docs/DEVELOPMENT.md`).
- Never change the files in `vendor/ue4ss/` without the owner play-testing the result; `tests/test_package.py` checks
  their SHA-256 (update it and `vendor/ue4ss/README.md` together).
- The owner is learning: explain changes in plain, step-by-step language (commit messages too).
- Code comments say what the code does now and why. The story of a change (branch, round, review ids, dates, who
  tested what) goes in the branch file and the commit message, not in the code.
- Commits end with the `Co-Authored-By` line the session gives; push only when asked.
- Never put a link to the chat or session (claude.ai/code/session_...) anywhere: not in commit messages (no
  `Claude-Session:` line), GitHub issues, pull requests or comments (owner's rule).
- Every branch has its own working file `docs/branches/<branch name>.md`: its checklist, decisions, tries and
  findings. Keep it up to date as the work goes; `docs/ROADMAP.md` only links to it.
- Fixes go into the branch `1.0.4`, which is then merged into `1.1`; new features go into `1.1` only; `main` changes only
  at a release (`docs/ROADMAP.md`, "Where a branch goes"). If a change is both, say so before building it.
- Every branch runs: brainstorm the scope, build and test, **polish**, update the documents, code review, fix, update the
  documents again, merge. "The documents" = every one the roadmap's "How every branch works" lists.
- Never redirect to `nul` (`> nul`): outside Windows' own shell it makes a real file named `nul`, which Windows cannot
  check out. Use `> /dev/null` in bash, `> $null` in PowerShell.

## Agent skills

### Issue tracker

Issues live in GitHub Issues for chakix666/crash4archipelago, managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: needs-triage, needs-info, ready-for-agent, ready-for-human, wontfix. See `docs/agents/triage-labels.md`.
