"""How varied are playthroughs? (Branch 2 step 5 research, owner 2026-12-04)

Run from the repo root:
    python -I tools/variety.py [seeds]

Uses the owner's assumed goal: any 5 dimension passes + 60 gems + 10 relics (no Final Boss Pass, Cortex Island not
special; judged with tools/dry_run.py's hypothetical goals) with the other options at their defaults, and compares
the difficulty curve: off, gentle, strict, balanced. Each seed is played by dry_run.py's thorough player up to the
goal. Reported per curve:
  levels      how many different levels were played before the goal; how alike two seeds' level lists are
              (overlap: 0% = nothing in common, 100% = the same levels); the levels most and least often played
  start       the first 5 levels played: their average difficulty rating (1-10), how alike they are between seeds,
              the most common first levels
  dimensions  how often each dimension's pass was among the passes owned at the goal
  locks       locked levels per seed, the kinds, lock sizes early / middle / late in the walk, how many locks the
              player opened before the goal and how big they were
  items       how often each mask / character was needed for a level played before the goal
  goal        which part of the goal came last (passes, gems or relics) and how much was owned at the goal
"""
import itertools
import os
import statistics
import sys
from collections import Counter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dry_run as dr  # noqa: E402
from dry_run import D, build, assumed_fill, world_mod, Model, EXPERIENCED, play, state_for, _goal  # noqa: E402

CURVES = {"off": 0, "gentle": 1, "strict": 2, "balanced": 3}
GOAL_SET = _goal(5, 60, 10, cortex=False)
DIMS = [d for d in world_mod.DIMENSIONS if d != world_mod.STARTING_DIMENSION]


def overlap(sets):
    """Average overlap of two seeds' sets (Jaccard): shared / all, over every pair of seeds."""
    vals = [len(a & b) / max(1, len(a | b)) for a, b in itertools.combinations(sets, 2)]
    return statistics.mean(vals) if vals else 0.0


def one_seed(seed, curve):
    opts = {k: v for k, v in GOAL_SET.items() if k != "_goal"}
    opts["difficulty_curve"] = curve
    mw, w = build(seed=seed, **opts)
    if not assumed_fill(mw, seed):
        return None
    trace = []
    play(mw, Model(EXPERIENCED), "thorough", GOAL_SET["_goal"], trace)
    before = [t for t in trace if not t[4]]
    levels = []
    for lvl, nv, _, _, _ in before:
        if lvl not in levels:
            levels.append(lvl)
    # what was owned at the goal: replay the items found before the goal
    owned = [l.item for l in mw.get_locations(1) if l.address is not None and l.item is not None
             and l.item.advancement and any(l.name in t[2] for t in before)]
    st = state_for(mw, owned)
    passes = [n for n in DIMS if st.has(world_mod.dimension_pass_name(n), 1)]
    gems = st.count(world_mod.COUNTER["gems"], 1)
    relics = st.count(world_mod.COUNTER["relics"], 1)
    # which part of the goal came last: the one met by the last item before the goal
    last_part = None
    if before:
        last_names = {l.item.name for l in mw.get_locations(1) if l.address is not None and l.item is not None
                      and l.name in before[-1][2]}
        if any(n.endswith("Pass") for n in last_names):
            last_part = "passes"
        elif any("Gem" in n for n in last_names):
            last_part = "gems"
        elif any("Relic" in n for n in last_names):
            last_part = "relics"
        else:
            last_part = "other"
    # locks along the walk order (early / middle / late thirds), and the ones met on the way
    walk = [w.node_to_level[n] for n in w._walk_order()]
    thirds = {0: [], 1: [], 2: []}
    for pos, key in enumerate(walk):
        for kind, need in w.locks.get(key, {}).items():
            thirds[min(2, pos * 3 // max(1, len(walk)))].append((kind, need))
    key_of = {lv.name: world_mod.GAME_KEYS[lv.name] for lv in D.LEVELS}
    met = [w.locks[key_of[l]] for l in levels if key_of.get(l) in w.locks]
    needs = Counter(n for l in levels for n in w._items_needed_for(l))
    return {
        "levels": levels, "first5": levels[:5],
        "first5_diff": statistics.mean(D.LEVEL_DIFFICULTY.get(l, 5) for l in levels[:5]) if levels else 0,
        "passes": passes, "gems": gems, "relics": relics, "last": last_part,
        "locks": w.locks, "thirds": thirds, "met": met, "needs": needs, "hours": before[-1][3] / 60 if before else 0,
    }


def report(curve_name, rows):
    n = len(rows)
    print(f"\n== difficulty curve: {curve_name} ({n} seeds)")
    sets = [set(r["levels"]) for r in rows]
    counts = Counter(l for s in sets for l in s)
    print(f"  levels   played before the goal: {statistics.median(len(s) for s in sets):.0f} of 43 (median); "
          f"overlap between two seeds: {overlap(sets) * 100:.0f}%")
    most = ", ".join(f"{l} {c * 100 // n}%" for l, c in counts.most_common(5))
    never = [lv.name for lv in D.LEVELS if lv.name not in counts]
    rare = sorted(counts.items(), key=lambda x: x[1])[:5]
    print(f"           most often: {most}")
    print(f"           least often: " + ", ".join(f"{l} {c * 100 // n}%" for l, c in rare)
          + (f"; never: {', '.join(never)}" if never else ""))
    f5 = [set(r["first5"]) for r in rows]
    first = Counter(r["first5"][0] for r in rows if r["first5"])
    print(f"  start    first 5 levels: difficulty {statistics.mean(r['first5_diff'] for r in rows):.1f} avg "
          f"(range {min(r['first5_diff'] for r in rows):.1f}-{max(r['first5_diff'] for r in rows):.1f}); overlap "
          f"{overlap(f5) * 100:.0f}%; first level: " + ", ".join(f"{l} {c * 100 // n}%" for l, c in first.most_common(4)))
    dims = Counter(d for r in rows for d in r["passes"])
    print(f"  dims     passes at the goal: {statistics.mean(len(r['passes']) for r in rows):.1f} avg; "
          + ", ".join(f"{d.replace('The ', '')} {dims[d] * 100 // n}%" for d in DIMS))
    lock_n = [len(r["locks"]) for r in rows]
    kinds = Counter(k for r in rows for v in r["locks"].values() for k in v)
    tot = sum(kinds.values()) or 1
    size = {t: [need for r in rows for _, need in r["thirds"][t]] for t in range(3)}
    print(f"  locks    {statistics.mean(lock_n):.1f} locked levels per seed; kinds "
          + ", ".join(f"{k} {c * 100 // tot}%" for k, c in kinds.most_common())
          + "; size early / middle / late: "
          + " / ".join(f"{statistics.mean(size[t]):.1f}" if size[t] else "-" for t in range(3)))
    met_n = [len(r["met"]) for r in rows]
    met_sizes = [need for r in rows for lock in r["met"] for need in lock.values()]
    print(f"           opened before the goal: {statistics.mean(met_n):.1f} per seed, size {statistics.mean(met_sizes) if met_sizes else 0:.1f} "
          f"avg (largest {max(met_sizes) if met_sizes else 0})")
    needs = Counter()
    for r in rows:
        needs.update(set(r["needs"]))
    print("  items    needed before the goal: " + ", ".join(f"{k.replace(' Mask', '')} {c * 100 // n}%"
                                                         for k, c in needs.most_common()))
    last = Counter(r["last"] for r in rows)
    print(f"  goal     came last: " + ", ".join(f"{k} {c * 100 // n}%" for k, c in last.most_common())
          + f"; at the goal: gems {statistics.median(r['gems'] for r in rows):.0f}, relics "
          f"{statistics.median(r['relics'] for r in rows):.0f} (median); hours {statistics.median(r['hours'] for r in rows):.1f}")


def main():
    seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 30
    for name, curve in CURVES.items():
        rows = [r for r in (one_seed(s, curve) for s in range(seeds)) if r]
        report(name, rows)


if __name__ == "__main__":
    main()
