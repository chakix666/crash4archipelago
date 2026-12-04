"""Seven one-change-at-a-time tests on the owner's assumed goal (Branch 2 step 5 research, owner 2026-12-04).

Run from the repo root:
    python -I tools/lock_tests.py [seeds] [variant ...]

The generator is NOT changed: each variant swaps in a setting or a function for its run only, then puts the
original back. Every variant uses the same seeds, the same goal (any 5 passes + 60 gems + 10 relics, unless the
variant changes it) and tools/dry_run.py's thorough experienced player, played to the end (every check).

Variants (each changes ONE thing from "baseline", except "all"):
  baseline      today's defaults: gentle curve, medium locks (50% of levels, progressive)
  1-relics30    the goal asks for 30 relics instead of 10
  2-balanced    difficulty curve "balanced" instead of "gentle"
  3-more-locks  a level gets a lock 60% of the time instead of 50%
  4-easy-mix    the easy levels are shuffled among themselves: every level rated 3.5 or less counts as 3.5 for the
                curve, so which easy level comes first is random
  5-new-locks   a new lock algorithm: the kind mix changes along the walk (early mostly gems, later more relics and
                tapes), the size is a random share of what could be collected so far and the range widens later on;
                relics and tapes (the rarer kinds) may ask for twice as much as before
  6-mixed       as 5, and 40% of locks ask for two kinds at once (each part at 70% of its own size)
  all           1 + 2 + 3 + 4 + 6 together

"Useless" lock part (owner asked for 5 and 6): replaying the player's walk, the first moment the level could be
played if it had no lock (its dimension pass and its mask / character owned), the player already had enough of that
kind. Such a part never stopped the player. (The thorough player does everything it can, so a quicker player meets
a few more locks; this is the strict reading.)
"""
import math
import os
import random
import statistics
import sys
from collections import Counter
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import variety as V  # noqa: E402
from dry_run import D, build, assumed_fill, world_mod, Model, EXPERIENCED, play, state_for, _goal, split  # noqa: E402

World = world_mod.Crash4World
ORIG = {"STRICTNESS": dict(world_mod.STRICTNESS), "level_difficulty": world_mod.level_difficulty,
        "locks": World._make_locks_progressive}

EASY_FLOOR = 3.5
# new lock algorithm (5 / 6)
STAGE_WEIGHTS = {1: {"gems": 6, "relics": 1, "tapes": 0.5, "nsane": 0.5},   # multiplies the Lock Weight options
                 2: {"gems": 4, "relics": 2, "tapes": 1, "nsane": 1},
                 3: {"gems": 3, "relics": 3, "tapes": 2, "nsane": 1.5},
                 4: {"gems": 3, "relics": 3, "tapes": 2.5, "nsane": 2}}
STAGE_RANGE = {1: (0.35, 0.65), 2: (0.30, 0.75), 3: (0.25, 0.85), 4: (0.20, 0.95)}  # share of "have"
RARE_CAP_MULT = 2.0      # relics / tapes / N. Sane: the cap is twice today's
MIX_CHANCE, MIX_PART = 0.40, 0.70


def new_locks(self, pools, seed, keep_open, mixed=False):
    """5 / 6: the experiment's progressive locks (same walk and running count as today's)."""
    strictness = int(self.options.lock_strictness.value)
    chance, share = world_mod.STRICTNESS[strictness]
    if chance <= 0:
        return
    o = self.options
    base_w = {"gems": int(o.lock_weight_gems.value), "relics": int(o.lock_weight_relics.value),
              "tapes": int(o.lock_weight_tapes.value), "nsane": int(o.lock_weight_nsane.value)}
    have = {k: 0 for k in world_mod.LOCK_KINDS}
    for node in D.START_NODES:
        for k, n in self._level_lock_supply(world_mod.KEY_TO_LEVEL[self.node_to_level[node]]).items():
            have[k] += n
    order = self._walk_order()
    for pos, node in enumerate(order):
        key = self.node_to_level[node]
        lv = world_mod.KEY_TO_LEVEL[key]
        rnd = random.Random(f"{seed}-{key}")
        if lv.name != world_mod.FINAL_LEVEL and key not in keep_open and rnd.random() < chance:
            stage = 1 + pos * world_mod.LOCK_STAGES // len(order)
            caps = {}
            for k in world_mod.LOCK_KINDS:
                mult = 1.0 if k == "gems" else RARE_CAP_MULT
                caps[k] = math.ceil(pools[k] * share * mult * stage / world_mod.LOCK_STAGES)
            cands = [k for k in world_mod.LOCK_KINDS if have[k] > 0 and caps[k] >= 1 and base_w[k] > 0]

            def size(kind, part=1.0):
                lo, hi = STAGE_RANGE[stage]
                return max(1, min(math.ceil(have[kind] * rnd.uniform(lo, hi) * part), caps[kind], have[kind]))

            if cands:
                w = [base_w[k] * STAGE_WEIGHTS[stage][k] for k in cands]
                kind = rnd.choices(cands, weights=w)[0]
                others = [k for k in cands if k != kind]
                if mixed and others and rnd.random() < MIX_CHANCE:
                    second = rnd.choices(others, weights=[base_w[k] * STAGE_WEIGHTS[stage][k] for k in others])[0]
                    self.locks[key] = {kind: size(kind, MIX_PART), second: size(second, MIX_PART)}
                else:
                    self.locks[key] = {kind: size(kind)}
        for k, n in self._level_lock_supply(lv).items():
            have[k] += n


def floored(name):
    return max(EASY_FLOOR, ORIG["level_difficulty"](name))


GOAL_DEFAULT = _goal(5, 60, 10, cortex=False)
VARIANTS = {
    "baseline": {},
    "1-relics30": {"goal": _goal(5, 60, 30, cortex=False)},
    "2-balanced": {"opts": {"difficulty_curve": 3}},
    "3-more-locks": {"chance": 0.60},
    "4-easy-mix": {"easy": True},
    "5-new-locks": {"locks": "new"},
    "6-mixed": {"locks": "mixed"},
    "all": {"goal": _goal(5, 60, 30, cortex=False), "opts": {"difficulty_curve": 3}, "chance": 0.60,
            "easy": True, "locks": "mixed"},
}


def apply(v):
    world_mod.STRICTNESS.clear()
    world_mod.STRICTNESS.update(ORIG["STRICTNESS"])
    if "chance" in v:
        world_mod.STRICTNESS[2] = (v["chance"], ORIG["STRICTNESS"][2][1])
    world_mod.level_difficulty = floored if v.get("easy") else ORIG["level_difficulty"]
    if v.get("locks") == "new":
        World._make_locks_progressive = lambda self, p, s, k: new_locks(self, p, s, k, False)
    elif v.get("locks") == "mixed":
        World._make_locks_progressive = lambda self, p, s, k: new_locks(self, p, s, k, True)
    else:
        World._make_locks_progressive = ORIG["locks"]


def lock_usefulness(mw, w, trace):
    """For each lock part: 'useless' (already met when the level first opened otherwise), 'blocked' (it held the
    player up) or 'never' (the level never opened otherwise in the walk). Also when the level opened: before the
    goal or after."""
    item_at = {l.name: l.item for l in mw.get_locations(1) if l.address is not None and l.item is not None}
    shuffle = bool(w.options.shuffle_dimensions)
    parts = {}
    for key, lock in w.locks.items():
        lv = world_mod.KEY_TO_LEVEL[key]
        dim = D.DIMENSIONS[D.dimension_number(w.level_to_node[key]) - 1]
        need_items = list(w._items_needed_for(lv.name))
        if shuffle and dim != D.STARTING_DIMENSION:
            need_items.append(world_mod.dimension_pass_name(dim))
        for kind, n in lock.items():
            parts[(key, kind)] = {"kind": kind, "n": n, "items": need_items, "result": "never", "before_goal": False,
                                  "mixed": len(lock) > 1}
    owned = []
    steps = [(None, False)] + [(t[2], t[4]) for t in trace]
    for checks, after_goal in steps:
        if checks:
            owned += [item_at[c] for c in checks if c in item_at and item_at[c].advancement]
        pending = [p for p in parts.values() if p["result"] == "never"]
        if not pending:
            break
        st = state_for(mw, owned)
        for p in pending:
            if all(st.has(i, 1) for i in p["items"]):
                p["had"] = st.count(world_mod.COUNTER[p["kind"]], 1)
                p["result"] = "useless" if p["had"] >= p["n"] else "blocked"
                p["before_goal"] = not after_goal
    return {k: v for k, v in parts.items()}


def one(args):
    name, seed = args
    v = VARIANTS[name]
    apply(v)
    goal = v.get("goal", GOAL_DEFAULT)
    opts = {k: val for k, val in goal.items() if k != "_goal"}
    opts["difficulty_curve"] = 1
    opts.update(v.get("opts", {}))
    mw, w = build(seed=seed, **opts)
    if not assumed_fill(mw, seed):
        return None
    trace = []
    goal_at, all_done, _, _ = play(mw, Model(EXPERIENCED), "thorough", goal["_goal"], trace)
    before = [t for t in trace if not t[4]]
    levels = []
    for t in before:
        if t[0] not in levels:
            levels.append(t[0])
    walk = [w.node_to_level[n] for n in w._walk_order()]
    stage_locks = {0: [], 1: [], 2: []}
    for pos, key in enumerate(walk):
        if key in w.locks:
            stage_locks[min(2, pos * 3 // max(1, len(walk)))].append(dict(w.locks[key]))
    key_of = {lv.name: world_mod.GAME_KEYS[lv.name] for lv in D.LEVELS}
    met = [w.locks[key_of[l]] for l in levels if key_of.get(l) in w.locks]
    item_at = {l.name: l.item for l in mw.get_locations(1) if l.address is not None and l.item is not None}
    owned = [item_at[c] for t in before for c in t[2] if c in item_at]
    st = state_for(mw, [i for i in owned if i.advancement])
    return {"seed": seed, "goal_h": goal_at / 60 if goal_at else None, "all_h": all_done / 60 if all_done else None,
            "levels": levels, "first5": levels[:5],
            "first5_diff": statistics.mean(D.LEVEL_DIFFICULTY.get(l, 5) for l in levels[:5]) if levels else 0,
            "locks": {k: dict(x) for k, x in w.locks.items()}, "stages": stage_locks, "met": met,
            "useful": lock_usefulness(mw, w, trace),
            "gems": st.count(world_mod.COUNTER["gems"], 1), "relics": st.count(world_mod.COUNTER["relics"], 1)}


def pct(a, b):
    return f"{a * 100 / b:.0f}%" if b else "-"


def report(name, rows, seeds):
    n = len(rows)
    print(f"\n== {name}: {n} seeds (stand-in fill failed in {seeds - n})")
    g = sorted(r["goal_h"] for r in rows if r["goal_h"])
    a = sorted(r["all_h"] for r in rows if r["all_h"])
    q = lambda xs, f: xs[int(f * (len(xs) - 1))] if xs else 0  # noqa: E731
    print(f"  time     to the goal {statistics.median(g):.1f} h (middle half {q(g, .25):.1f}-{q(g, .75):.1f}, "
          f"range {g[0]:.1f}-{g[-1]:.1f}); every check {statistics.median(a):.1f} h")
    sets = [set(r["levels"]) for r in rows]
    counts = Counter(l for s in sets for l in s)
    print(f"  levels   before the goal {statistics.median(len(s) for s in sets):.0f} (median); overlap between two "
          f"seeds {V.overlap(sets) * 100:.0f}%; most often: "
          + ", ".join(f"{l} {c * 100 // n}%" for l, c in counts.most_common(4)))
    f5 = [set(r["first5"]) for r in rows]
    first = Counter(l for r in rows for l in r["first5"])
    print(f"  start    first 5 levels: difficulty {statistics.mean(r['first5_diff'] for r in rows):.1f}; overlap "
          f"{V.overlap(f5) * 100:.0f}%; {len(first)} different levels seen in a first 5; most often: "
          + ", ".join(f"{l} {c * 100 // n}%" for l, c in first.most_common(4)))
    kinds = Counter(k for r in rows for lock in r["locks"].values() for k in lock)
    tot = sum(kinds.values()) or 1
    mixed = sum(len(lock) > 1 for r in rows for lock in r["locks"].values())
    nlocks = sum(len(r["locks"]) for r in rows)
    print(f"  locks    {nlocks / n:.1f} locked levels per seed ({pct(mixed, nlocks)} ask for two kinds); parts: "
          + ", ".join(f"{k} {pct(c, tot)}" for k, c in kinds.most_common()))
    for t, label in enumerate(("early", "middle", "late")):
        locks = [lock for r in rows for lock in r["stages"][t]]
        kc = Counter(k for lock in locks for k in lock)
        kt = sum(kc.values()) or 1
        sizes = {k: [lock[k] for lock in locks if k in lock] for k in ("gems", "relics", "tapes")}
        print(f"           {label:6} " + ", ".join(
            f"{k} {pct(kc[k], kt)} size {statistics.mean(s):.1f} ({min(s)}-{max(s)})" if s else f"{k} -"
            for k, s in sizes.items()))
    met = [len(r["met"]) for r in rows]
    print(f"           locked levels played before the goal: {statistics.mean(met):.1f} per seed")
    parts = [p for r in rows for p in r["useful"].values()]
    res = Counter(p["result"] for p in parts)
    print(f"  useless  {pct(res['useless'], len(parts))} of lock parts never held the player up "
          f"(blocked {pct(res['blocked'], len(parts))}, level never reached {pct(res['never'], len(parts))})")
    for k in ("gems", "relics", "tapes"):
        kp = [p for p in parts if p["kind"] == k]
        if kp:
            ratio = [p["had"] / p["n"] for p in kp if "had" in p]
            print(f"           {k}: {pct(sum(p['result'] == 'useless' for p in kp), len(kp))} useless of {len(kp)}; "
                  f"when the level opened the player had {statistics.median(ratio):.1f}x what it asked (median)")
    bg = [p for p in parts if p["before_goal"]]
    print(f"           reached before the goal: {pct(sum(p['result'] == 'useless' for p in bg), len(bg))} useless "
          f"of {len(bg)} ({len(bg) / n:.1f} per seed)")
    mp = [p for p in parts if p["mixed"]]
    if mp:
        both = Counter()
        for r in rows:
            for key, lock in r["locks"].items():
                if len(lock) > 1:
                    rs = [r["useful"][(key, k)]["result"] for k in lock]
                    if "never" not in rs:
                        both[sum(x == "useless" for x in rs)] += 1
        tb = sum(both.values())
        print(f"           two-kind locks: both parts useful {pct(both[0], tb)}, one useless {pct(both[1], tb)}, "
              f"both useless {pct(both[2], tb)}")
    print(f"  goal     at the goal: gems {statistics.median(r['gems'] for r in rows):.0f}, relics "
          f"{statistics.median(r['relics'] for r in rows):.0f} (median)")


def main():
    seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 100
    names = sys.argv[2:] or list(VARIANTS)
    with Pool(2) as pool:
        for name in names:
            rows = [r for r in pool.map(one, [(name, s) for s in range(seeds)]) if r]
            report(name, rows, seeds)
            sys.stdout.flush()


if __name__ == "__main__":
    main()
