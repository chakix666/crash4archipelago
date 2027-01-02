# Branch chore/clean-up: easier to read, easier to check (1.0.4)

Nothing here should change what a player sees, except two things that help with bug reports (see "Seeing problems").
It comes from the points the code reviews of 1.0.2 and 1.0.3 left for later (S-, T-, CR- and R numbers below).

## Scope

**Tests** (first: they protect everything after them)
- [x] T-04: the 3,527-line `tests/lua/test_load.lua` split by feature, each part in its own Lua.
- [x] S-05: a stand-in for an object the game deleted, which fails the test when the mod asks it anything.
- [x] T-05: luacheck, a linter for Lua (unused and shadowed names), also in the GitHub checks.
- [ ] T-03: the Lua tests run on Windows too (in the GitHub checks; shows at the next pull request).

**Seeing problems**
- [ ] S-01 / R10: an error inside a whole step of the mod is logged (once per kind), not swallowed.
- [ ] CR-20: the mod and the client know each other's version; a bug report has both, and the game says it when they
      differ.

**Tidying**
- [ ] S-07: dead code out.
- [ ] S-04: the same code written several times becomes one.
- [ ] S-02 / CR-18.5: the lock message gives its two lines back instead of leaving them in shared variables.
- [ ] S-03: the longest functions cut into named parts.

**Small, in the client**
- [ ] CR-19: no `tasklist` started every 2 seconds.
- [ ] CR-18.4: writing a file the game holds open no longer makes the client wait.

Left out: S-06 (switches that are always on: they are useful for testing) and `start_inventory_from_pool` (a new
feature, 1.1).

## Findings

- The split showed two tests that only passed because of what an earlier test had left behind: the level watch and the
  Nitro Countdown (the set-up calls every hook once, in a random order, so it sometimes ended inside a Time Trial). The
  set-up now uses a fixed order and leaves no Time Trial.
- The 599 checks of the old file are all still there.
- The deleted-object test was tried on a copy of the mod that keeps the tape object on purpose: it fails there.
