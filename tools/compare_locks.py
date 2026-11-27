"""Compare lock styles over many seeds.  Run: python -I tools/compare_locks.py [seeds]

For each setup and strictness it reports:
  locked     average number of locked levels (of 41 that can be locked)
  mix        share of gem / relic / tape locks
  early      average lock size (in items) on the first 10 nodes of the likely play order, and the largest one seen
  late       average lock size on the last 10 nodes
  too big    locks asking for more than the levels before them hold (could not be met by your own game alone)
  generates  seeds the test fill could complete
"""
import os
import sys
from collections import Counter

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tests"))
from harness import assumed_fill, build, world_mod  # noqa: E402

SETUPS = {
    "old (classic, equal weights)": {"lock_scaling": 0, "lock_weight_gems": 1, "lock_weight_relics": 1,
                                     "lock_weight_tapes": 1},
    "weights only (classic, 4/2/1)": {"lock_scaling": 0},
    "new (progressive, 4/2/1)": {"lock_scaling": 1},
}
STRICT = {1: "easy", 2: "medium", 3: "hard"}


def measure(w):
    """Lock sizes along the likely play order, and how much the levels before each lock hold."""
    have = Counter()
    for node in world_mod.START_NODES:
        have.update(w._level_lock_supply(world_mod.KEY_TO_LEVEL[w.node_to_level[node]]))
    rows = []
    for pos, node in enumerate(w._walk_order()):
        key = w.node_to_level[node]
        for kind, need in w.locks.get(key, {}).items():
            rows.append((pos, kind, need, have[kind]))
        have.update(w._level_lock_supply(world_mod.KEY_TO_LEVEL[key]))
    return rows


def main(seeds: int) -> None:
    for strict, sname in STRICT.items():
        print(f"\n=== lock strictness: {sname} ({seeds} seeds) ===")
        print(f"{'setup':32} {'locked':>6}  {'mix gem/relic/tape':>18}  {'early avg/max':>13}  {'late avg':>8}"
              f"  {'too big':>7}  {'generates':>9}")
        for label, ov in SETUPS.items():
            locked = 0
            kinds = Counter()
            early, late = [], []
            too_big = total = ok = 0
            for seed in range(seeds):
                mw, w = build(seed=seed, lock_strictness=strict, **ov)
                rows = measure(w)
                n_nodes = len(w._walk_order())
                locked += len(w.locks)
                for pos, kind, need, have in rows:
                    kinds[kind] += 1
                    total += 1
                    too_big += need > have
                    if pos < 10:
                        early.append(need)
                    if pos >= n_nodes - 10:
                        late.append(need)
                ok += assumed_fill(mw, seed)
            mix = "/".join(f"{100 * kinds[k] / max(1, total):.0f}" for k in ("gems", "relics", "tapes"))
            print(f"{label:32} {locked / seeds:6.1f}  {mix + ' %':>18}  "
                  f"{sum(early) / max(1, len(early)):6.1f}/{max(early, default=0):<6}  "
                  f"{sum(late) / max(1, len(late)):8.1f}  {100 * too_big / max(1, total):6.0f}%  "
                  f"{100 * ok / seeds:8.0f}%")


if __name__ == "__main__":
    main(int(sys.argv[1]) if len(sys.argv) > 1 else 60)
