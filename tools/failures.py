"""Why do seeds of the research design fail to generate? (owner, 2026-12-10)

Run from the repo root:
    python -I tools/failures.py [seeds] [case ...]     (default: 200 seeds of S-65 O-notapes O-nverted O-relics)

For every seed whose stand-in fill fails (or gives up after research2.FILL_LIMIT seconds), the fill is run again
without the limit and with a trace: which item could not be placed, how many places were still reachable, how many
of the important (progression) items had been placed, and what was left. Also: the starting levels' checks and the
items the start would have to hold.
"""
import inspect
import os
import signal
import sys
import time
from collections import Counter
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tests"))
import harness  # noqa: E402
import research2 as R  # noqa: E402
from dry_run import D, assumed_fill, state_for  # noqa: E402

W = R.W
TRACE_LIMIT = 180

_src = inspect.getsource(harness.assumed_fill).replace(
    "            if spot is None:\n                return False",
    "            if spot is None:\n"
    "                TRACE.update(item=item.name, left=[i.name for i in prog], reach=len(reach),"
    " reach_empty=sum(1 for l in empty if id(l) in reach), placed=len(placements))\n"
    "                return False")
_ns = dict(harness.__dict__)
_ns["TRACE"] = {}
exec(_src, _ns)
traced_fill = _ns["assumed_fill"]


def quick(args):
    name, seed = args
    mw, w = R.build(seed, R.CASES[name])
    signal.signal(signal.SIGALRM, R._give_up)
    signal.alarm(R.FILL_LIMIT)
    try:
        ok = assumed_fill(mw, seed)
    except TimeoutError:
        ok = False
    finally:
        signal.alarm(0)
    return name, seed, ok


def short(n):
    return n.split(" (")[0]


def trace(args):
    name, seed = args
    mw, w = R.build(seed, R.CASES[name])
    st = state_for(mw, [])
    start_checks = len([l for l in st.reachable_locations(1) if l.address is not None])
    first = next(d for d, r in w.dim_rank.items() if r == 1)
    first_locks = [w.locks.get(k) for n, k in w.node_to_level.items() if D.dimension_number(n) == first]
    progression = sum(i.advancement for i in mw.itempool)
    _ns["TRACE"].clear()
    signal.signal(signal.SIGALRM, R._give_up)
    signal.alarm(TRACE_LIMIT)
    t = time.time()
    try:
        ok = traced_fill(mw, seed)
    except TimeoutError:
        ok = "gave up"
    finally:
        signal.alarm(0)
    tr = dict(_ns["TRACE"])
    return {"case": name, "seed": seed, "ok": ok, "secs": round(time.time() - t), "start_checks": start_checks,
            "first_dim": D.DIMENSIONS[first - 1], "first_locks": first_locks, "progression": progression,
            "item": short(tr.get("item", "?")), "reach": tr.get("reach"), "reach_empty": tr.get("reach_empty"),
            "placed": tr.get("placed"), "left": Counter(short(n) for n in tr.get("left", []))}


def count(seeds, names):
    """Only how many seeds fail per case (one line per case as it finishes)."""
    with Pool(2) as pool:
        for n in names:
            runs = pool.map(quick, [(n, s) for s in range(seeds)])
            bad = [s for _, s, ok in runs if not ok]
            print(f"{n:28} failed {len(bad):3} of {seeds}: {bad}", flush=True)


def main():
    if sys.argv[1:2] == ["count"]:
        return count(int(sys.argv[2]), sys.argv[3:])
    seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 200
    names = sys.argv[2:] or ["S-65", "O-notapes", "O-nverted", "O-relics"]
    with Pool(2) as pool:
        runs = pool.map(quick, [(n, s) for n in names for s in range(seeds)])
        bad = [(n, s) for n, s, ok in runs if not ok]
        print(f"failed: {len(bad)} -> " + ", ".join(f"{n} {sum(b[0] == n for b in bad)}" for n in names), flush=True)
        rows = pool.map(trace, bad)
    for r in rows:
        print(f"{r['case']:10} seed {r['seed']:3}: fill again {r['ok']} ({r['secs']} s) | start {r['start_checks']} "
              f"checks, first {r['first_dim']} {r['first_locks']} | progression {r['progression']} | stuck on "
              f"{r['item']} with {r['reach']} reachable ({r['reach_empty']} empty), {r['placed']} placed | left "
              f"{dict(r['left'])}")


if __name__ == "__main__":
    main()
