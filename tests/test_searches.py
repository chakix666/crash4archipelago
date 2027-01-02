"""Run with: python -I tests/test_searches.py   (needs texlua or lua; skipped without one)

Performance, as far as it can be tested without the game: how often does the mod search the WHOLE game for an object
(FindAllOf, FindFirstOf)? In the game one search takes 35-95 ms, which is felt as a stutter. So: never while a level is
played or the player stands on the map, and not more than now while a screen loads. Counted in the scripted visit of
tests/lua/visit.lua. Real times come from the game's log: tools/read_log.py."""
import importlib.util
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)

spec = importlib.util.spec_from_file_location("compare_visit", os.path.join(ROOT, "tools", "compare_visit.py"))
visit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(visit)

# chapter of the visit -> how many searches it may make. A chapter that is not here may make none.
MAY_SEARCH = {
    "the map opens": 24,     # (behind the loading screen and the first seconds of the map)
    "walking": 4,            # (the repeat pass and the message feed, once)
    "back on the map": 28,
    "a new save": 15,        # (looking for the intro film, to skip it)
}

lua = visit.find_lua()
if not lua:
    print("skipped: no texlua / lua found")
    sys.exit(1 if os.environ.get("C4_REQUIRE_LUA") else 0)  # the GitHub checks set C4_REQUIRE_LUA: no skipping there
steps, searches = visit.play(lua, os.path.join(ROOT, "mod", "Crash4AP", "scripts"), "old save")
chapters = [step[3:] for step in steps if step.startswith("== ")]
check(len(steps) > 2000 and not [s for s in steps if s.startswith("ERROR")],
      f"the visit runs to its end without an error ({len(steps)} steps)")
check(any("opened while you stand on it" in s for s in steps) and any("Enter on locked node" in s for s in steps)
      and any("row blanked until the player leaves" in s for s in steps),
      "...and meets locked spots: one that opens, Enter on one, a boss")
for save in ("old save", "new save"):
    touched = [line for line in visit.output(lua, os.path.join(ROOT, "mod", "Crash4AP", "scripts"), save).splitlines()
               if line.startswith("TOUCHED")]
    check(not touched, f"the crash rule, {save}: nothing of a map that is gone is asked anything {touched[:3]}")
check(set(MAY_SEARCH) <= set(chapters), "every chapter with a limit is in the visit")
for chapter in chapters:
    found = {key.split("|")[1]: n for key, n in searches.items() if key.startswith(chapter + "|")}
    limit = MAY_SEARCH.get(chapter, 0)
    check(sum(found.values()) <= limit, f"searches, {chapter}: {sum(found.values())} (at most {limit})")
    if sum(found.values()) > limit:
        print("       ", ", ".join(f"{what}: {n}" for what, n in sorted(found.items())))
before, now = ["== a", "x", "== b", "y", "z"], ["== a", "x", "== b", "Y", "z"]
check(visit.differences(before, now) == ["== b", "  - y", "  + Y"] and not visit.differences(now, now),
      "compare_visit.py shows what differs, under its chapter")

done()
