"""What if the bosses were shuffled too? (Branch 2 step 5 research, owner 2026-12-04)

Run from the repo root:
    python -I tools/boss_shuffle.py [seeds]

Today the 38 normal levels are shuffled over the 38 normal nodes and the 5 boss levels stay on their own nodes.
This tool tries the owner's idea WITHOUT changing the generator: for the run only, it swaps in a copy of
generate_early where the shuffle takes every level except the final boss (42 levels over 42 nodes), so a boss can
sit on a normal node and a normal level on a boss node. The final boss (The Past Unmasked) stays where it is.

Same goal as tools/variety.py (any 5 passes + 60 gems + 10 relics) and the same thorough experienced player.
For each difficulty curve it prints variety.py's report twice, bosses fixed and bosses shuffled, plus:
  bosses   how many of the 4 bosses were played before the goal, which nodes they landed on (start nodes, early
           in the walk), and how many checks a dimension lost by getting a boss (a boss has only its Clear check)
  fill     how many seeds the stand-in fill could not finish
"""
import inspect
import os
import statistics
import sys
import textwrap
from collections import Counter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import variety as V  # noqa: E402
from dry_run import D, world_mod  # noqa: E402

World = world_mod.Crash4World
ORIGINAL = World.generate_early
BOSSES = [lv.name for lv in D.LEVELS if lv.is_boss and lv.name != world_mod.FINAL_LEVEL]


def _shuffled_version():
    src = textwrap.dedent(inspect.getsource(ORIGINAL))
    old_keys = "non_boss_keys = [GAME_KEYS[lv.name] for lv in LEVELS if not lv.is_boss]"
    old_fix = "        if lv.is_boss:\n            self.node_to_level"
    assert old_keys in src and old_fix in src, "generate_early changed; update tools/boss_shuffle.py"
    src = src.replace(old_keys, "non_boss_keys = [GAME_KEYS[lv.name] for lv in LEVELS if lv.name != FINAL_LEVEL]")
    src = src.replace(old_fix, "        if lv.name == FINAL_LEVEL:\n            self.node_to_level")
    space = dict(world_mod.__dict__)
    exec(compile(src, "<boss_shuffle generate_early>", "exec"), space)
    return space["generate_early"]


SHUFFLED = _shuffled_version()


def boss_facts(seed, curve):
    """Where the bosses landed in this seed (built again, cheap) and how many were played before the goal."""
    opts = {k: v for k, v in V.GOAL_SET.items() if k != "_goal"}
    opts["difficulty_curve"] = curve
    mw, w = V.build(seed=seed, **opts)
    walk = [w.node_to_level[n] for n in w._walk_order()]
    key = {lv.name: world_mod.GAME_KEYS[lv.name] for lv in D.LEVELS}
    on_start = sum(w.level_to_node[key[b]] in D.START_NODES for b in BOSSES)
    pos = [walk.index(key[b]) / len(walk) for b in BOSSES if key[b] in walk]
    moved = sum(w.level_to_node[key[b]] != key[b] for b in BOSSES)
    return on_start, pos, moved


def run(label, curve, seeds, shuffled):
    World.generate_early = SHUFFLED if shuffled else ORIGINAL
    rows, misses, facts = [], 0, []
    for s in range(seeds):
        r = V.one_seed(s, curve)
        if r is None:
            misses += 1
            continue
        rows.append(r)
        facts.append(boss_facts(s, curve))
    V.report(f"{label}", rows)
    played = [sum(b in r["levels"] for b in BOSSES) for r in rows]
    per_boss = Counter(b for r in rows for b in BOSSES if b in r["levels"])
    pos = [p for f in facts for p in f[1]]
    print(f"  bosses   played before the goal: {statistics.mean(played):.1f} of 4 per seed ("
          + ", ".join(f"{b} {per_boss[b] * 100 // max(1, len(rows))}%" for b in BOSSES) + ")")
    print(f"           on a starting node in {sum(f[0] > 0 for f in facts)} of {len(facts)} seeds; moved off their "
          f"own node: {statistics.mean(f[2] for f in facts):.1f} of 4; place in the walk (0 = first, 1 = last): "
          f"{statistics.mean(pos):.2f} avg" if pos else "")
    print(f"  fill     stand-in fill failed in {misses} of {seeds} seeds")
    World.generate_early = ORIGINAL
    return rows


def main():
    seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 30
    for name, curve in V.CURVES.items():
        run(f"{name}, bosses FIXED", curve, seeds, False)
        run(f"{name}, bosses SHUFFLED", curve, seeds, True)


if __name__ == "__main__":
    main()
