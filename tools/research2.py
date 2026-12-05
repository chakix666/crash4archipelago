"""Research round 2: a fully random baseline and four cases (owner, 2026-12-05).

Run from the repo root:
    python -I tools/research2.py [seeds] [case ...]      (cases: baseline 1-variety 2-length 3-strategy 4-together)

The real generator is NOT changed. This file makes a research copy of the world (ResearchWorld) whose
generate_early is replaced:

BASELINE
  - Levels placed at random on the map, bosses too (the final boss stays on its node). No difficulty curve, no start
    rules. The two starting nodes (N. Sanity Island) hold the first two levels.
  - Every level open from the start: dimension passes, masks and characters are switched off (options), so nothing
    gates a level and none of those items are in the pool (filler instead).
  - No locks, no early plan; items placed fully at random (tests/harness.py's stand-in for Archipelago's fill).
  - Goal: 30 relic tokens (relic items received). Then the final boss.
CASE 1, variety     baseline + the balanced difficulty curve (levels sorted by difficulty + a random 0-20)
CASE 2, length      baseline, goal 10 Gold Relic tokens + 10 Sapphire Relic tokens
CASE 3, strategy    baseline + every level but the first two locked, in groups of 3 along the map order (the
                    leftover joins the last group). Each lock picks one kind, all equally likely: gems, Gold relics,
                    Sapphire relics, any relic, tapes. Size = 65% of the tokens of that kind the earlier levels (start +
                    earlier groups) are expected to hold, from their number of checks (items are random, so a seed can
                    come out tighter or looser). At least 2; if the kind can't reach 2 there, another kind is picked.
CASE 4, together    1 + 2 + 3

Players (tools/strategy.py, level panel on): thorough and chaser; rusher too in cases 3 and 4.
Measures: see the report (and docs/branches/archipelago-updates.md, research round 2).
"""
import math
import os
import random
import signal
import statistics
import sys
from collections import Counter
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dry_run as dr  # noqa: E402
import harness  # noqa: E402
import strategy as S  # noqa: E402
import variety as V  # noqa: E402
from dry_run import D, world_mod, assumed_fill, state_for, split  # noqa: E402

W = world_mod
LOCK_SHARE = 0.65
LOCK_MIN = 2
GROUP = 3
BALANCED_SPREAD = W.CURVE_SPREAD[3]
TOKENS = ("gems", "gold", "sapphire", "relics", "tapes")
W.COUNTER.setdefault("gold", "_crash4_count_gold")
W.COUNTER.setdefault("sapphire", "_crash4_count_sapphire")

CASES = {
    "baseline": {"curve": False, "locks": False, "goal": {"relics": 30}},
    "1-variety": {"curve": True, "locks": False, "goal": {"relics": 30}},
    "2-length": {"curve": False, "locks": False, "goal": {"gold": 10, "sapphire": 10}},
    "3-strategy": {"curve": False, "locks": True, "goal": {"relics": 30}},
    "4-together": {"curve": True, "locks": True, "goal": {"gold": 10, "sapphire": 10}},
    # owner, 2026-12-05: the balanced curve stays on from now on. Passes = dimension passes only (no masks or
    # characters), placed fully at random (no early plan), not part of the goal; locks sized along the map order.
    "5-locks-15-15": {"curve": True, "locks": True, "goal": {"gold": 15, "sapphire": 15}},
    "6-passes-30": {"curve": True, "locks": True, "passes": True, "goal": {"relics": 30}},
    "7-passes-15-15": {"curve": True, "locks": True, "passes": True, "goal": {"gold": 15, "sapphire": 15}},
    # owner, 2026-12-05: progressive passes. 9 copies of one item; the k-th opens the k-th dimension of an order
    # picked at random per seed (N. Sanity Island is always open). The curve and the lock groups follow that order.
    # The final boss opens when the token goal is met, whatever dimensions are open.
    "8-prog-30": {"curve": True, "locks": True, "progressive": True, "goal": {"relics": 30}},
    "9-prog-15-15": {"curve": True, "locks": True, "progressive": True, "goal": {"gold": 15, "sapphire": 15}},
}
PROG = "Progressive Dimension Pass"


def tiers(name):
    """The tier counters a relic item adds to."""
    if name.startswith("Gold Relic ("):
        return ["gold"]
    if name.startswith("Sapphire Relic ("):
        return ["sapphire"]
    return []


def token_kinds(item):
    """Every lock / goal kind this item counts for (a Gold relic counts as "gold" and as "relics")."""
    if item is None or item.name not in W.COLLECTIBLES:
        return []
    kind = W.GROUP_TO_KIND.get(W.COLLECTIBLES[item.name].group)
    return ([kind] if kind else []) + tiers(item.name)


class ResearchWorld(W.Crash4World):
    case = CASES["baseline"]

    def _keep_key_items_off_start(self):
        """Fully random items: passes may sit on the starting levels too (the real generator keeps key items off
        them unless its early plan put them there; there is no early plan here)."""
    switched = 0  # locks that had to pick another kind (the "at least 2" rule), this world

    def collect(self, state, item):
        changed = super().collect(state, item)
        if changed:
            for t in tiers(item.name):
                state.prog_items[self.player][W.COUNTER[t]] += 1
        return changed

    def remove(self, state, item):
        changed = super().remove(state, item)
        if changed:
            counts = state.prog_items[self.player]
            for t in tiers(item.name):
                counts[W.COUNTER[t]] -= 1
                if counts[W.COUNTER[t]] < 1:
                    del counts[W.COUNTER[t]]
        return changed

    def create_regions(self):
        super().create_regions()
        if not self.dim_rank:
            return
        player = self.player
        menu = next(r for r in self.multiworld.regions if r.name == "Menu")
        for ent in menu.exits:
            d = D.DIMENSIONS.index(ent.connected_region.name) + 1 if ent.connected_region.name in D.DIMENSIONS else 0
            if self.dim_rank.get(d):
                ent.access_rule = lambda state, n=self.dim_rank[d]: state.has(PROG, player, n)
        final = W.FINAL_LEVEL
        menu.connect(self.level_regions[final], "Menu -> final boss (goal met)",
                     self._level_rule(W.LEVEL_BY_NAME[final]))

    def create_items(self):
        super().create_items()
        if not self.dim_rank:
            return
        pool = self.multiworld.itempool
        swapped = 0
        for i, item in enumerate(pool):
            if swapped == len(self.dim_rank):
                break
            if item.player == self.player and not item.advancement and item.name in W.FILLER_ITEMS:
                pool[i] = W.Crash4Item(PROG, W.ItemClassification.progression, 4949000, self.player)
                swapped += 1

    def generate_early(self):
        rnd = self.random
        case = self.case
        self.seed_collectibles = self._collectible_items_in_seed()
        story = [W.GAME_KEYS[lv.name] for lv in D.LEVELS if lv.name != W.FINAL_LEVEL]
        nodes = list(D.START_NODES) + [n for n in story if n not in D.START_NODES]   # the map order
        self.dim_rank = {}   # dimension number -> progressive passes it needs (0 = open)
        if case.get("progressive"):
            order = [d for d in range(1, len(D.DIMENSIONS) + 1) if D.DIMENSIONS[d - 1] != D.STARTING_DIMENSION]
            rnd.shuffle(order)
            self.dim_rank = {d: i for i, d in enumerate(order, start=1)}
            nodes = list(D.START_NODES) + sorted((n for n in story if n not in D.START_NODES),
                                                 key=lambda n: (self.dim_rank.get(D.dimension_number(n), 0),
                                                                story.index(n)))
        levels = list(story)
        if case["curve"]:
            levels.sort(key=lambda k: W.level_difficulty(W.KEY_TO_LEVEL[k].name) + rnd.uniform(0, BALANCED_SPREAD))
        else:
            rnd.shuffle(levels)
        self.node_to_level = dict(zip(nodes, levels))
        final = W.GAME_KEYS[W.FINAL_LEVEL]
        self.node_to_level[final] = final
        self.level_to_node = {v: k for k, v in self.node_to_level.items()}
        self.locks = {}
        self.early_dims, self.early_open_levels, self.early_plan = [], set(), []
        self.map_order = nodes
        if case["locks"]:
            self._group_locks(nodes, rnd.getrandbits(64))
        self.final_needs_passes = False
        self.final_gems = 0
        g = case["goal"]
        self.final_relics = g.get("relics", 0) or (g.get("gold", 0) + g.get("sapphire", 0))

    def _group_locks(self, nodes, seed):
        names = list(self.seed_collectibles)
        pool = {"gems": sum(W.COLLECTIBLES[n].group == "gem" for n in names),
                "relics": sum(W.COLLECTIBLES[n].group == "relic" for n in names),
                "gold": sum(n.startswith("Gold Relic (") for n in names),
                "sapphire": sum(n.startswith("Sapphire Relic (") for n in names),
                "tapes": sum(W.COLLECTIBLES[n].group == "tape" for n in names)}
        total = sum(len(self._level_locations(lv)) for lv in D.LEVELS)
        density = {k: pool[k] / total for k in TOKENS}

        def checks(node):
            return len(self._level_locations(W.KEY_TO_LEVEL[self.node_to_level[node]]))

        earlier = sum(checks(n) for n in D.START_NODES)
        rest = nodes[len(D.START_NODES):]
        groups = [rest[i:i + GROUP] for i in range(0, len(rest), GROUP)]
        if len(groups) > 1 and len(groups[-1]) < GROUP:
            groups[-2] += groups.pop()
        self.lock_group = {}
        for gi, group in enumerate(groups, start=1):
            expected = {k: earlier * density[k] for k in TOKENS}
            need = {k: math.ceil(LOCK_SHARE * expected[k]) for k in TOKENS}
            for node in group:
                key = self.node_to_level[node]
                rnd = random.Random(f"{seed}-{key}")
                kind = rnd.choice(TOKENS)
                if need[kind] < LOCK_MIN:
                    self.switched += 1
                    ok = [k for k in TOKENS if need[k] >= LOCK_MIN]
                    kind = rnd.choice(ok) if ok else max(TOKENS, key=lambda k: expected[k])
                self.locks[key] = {kind: max(LOCK_MIN, need[kind])}
                self.lock_group[key] = gi
            earlier += sum(checks(n) for n in group)


def goal_reached(st, goal=None):
    """Research goals: {"relics": 30} or {"gold": 10, "sapphire": 10} (token counts)."""
    if goal is None:
        return any(l.name == "Beat the Game" for l in st.reachable_locations(1))
    return all(st.count(W.COUNTER[k], 1) >= n for k, n in goal.items())


dr.goal_reached = goal_reached


class Seed(S.Seed):
    def otherwise_open(self, name, st):
        rank = getattr(self.w, "dim_rank", {})
        node = self.w.level_to_node[self.key[name]]
        need = rank.get(D.dimension_number(node), 0)
        if name == W.FINAL_LEVEL:
            need = 0
        return (need == 0 or st.has(PROG, 1, need)) and super().otherwise_open(name, st)


def kind_of(item):
    if item is not None and item.name == PROG:
        return "pass"
    return S.item_kind(item)


class Player(S.Player):
    """tools/strategy.py's player, reading the research tokens (a Gold relic counts for "gold" and "relics")."""

    def panel(self, name, todo=None):
        todo = self.todo(name) if todo is None else todo
        out = Counter()
        for l in todo:
            out.update(token_kinds(l.item) or [kind_of(l.item)])
        return out

    def do_action(self, action):
        got = super().do_action(action)
        if self.first_pass is None and any(kind_of(l.item) == "pass" for l in got):
            self.first_pass = self.minutes
        if self.last5_from is None:
            have = Counter(k for it in self.owned for k in token_kinds(it))
            progress = sum(min(have[k], n) for k, n in self.s.goal.items())
            if progress >= sum(self.s.goal.values()) - 5:
                self.last5_from = self.minutes
        return got

    def values(self, st, target=None):
        if target:
            self.chased.add(target[0])
        return self._values(st, target)

    def goal_gaps(self, st):
        return {k: max(0, n - st.count(W.COUNTER[k], 1)) for k, n in self.s.goal.items()}

    def _values(self, st, target=None):
        gaps = self.goal_gaps(st)
        v = {k: 0.0 for k in TOKENS + ("filler", "pass", "gate", "nvpass", "other", "nsane")}
        v["pass"] = 4.0   # opens a dimension (passes are not part of the goal)
        caps = {}
        for k, g in gaps.items():
            if g > 0:
                v[k] = 1.2
            caps[k] = g
        if target:
            key, gap, worth = target
            per = worth / max(1, sum(gap.values()))
            for k, g in gap.items():
                v[k] += per
                caps[k] = max(caps.get(k, 0), g)
        return v, caps


def build(seed, case):
    mw = harness.ap_stubs.MultiWorld()
    ResearchWorld.case = case
    w = ResearchWorld(mw, 1)
    w.random = random.Random(seed)
    w.switched = 0
    opts = {"shuffle_dimensions": bool(case.get("passes")), "shuffle_masks": False, "shuffle_characters": False,
            "final_boss_requirement": 1, "final_boss_gems": 0,
            "final_boss_relics": case["goal"].get("relics", 0) or 20, "difficulty_curve": 0, "lock_strictness": 0}
    for k, val in opts.items():
        getattr(w.options, k).value = val
    w.generate_early()
    w.create_regions()
    w.set_rules()
    w.create_items()
    return mw, w


FILL_LIMIT = 10


def _give_up(*_):
    raise TimeoutError


def one(args):
    name, seed = args
    case = CASES[name]
    mw, w = build(seed, case)
    # A seed that fits places its items in about a second; one that doesn't can grind through swaps for minutes
    # (seen 15-120 s) before the stand-in fill gives up. Give up after FILL_LIMIT seconds and count it as failed.
    signal.signal(signal.SIGALRM, _give_up)
    signal.alarm(FILL_LIMIT)
    try:
        placed = assumed_fill(mw, seed)
    except TimeoutError:
        placed = False
    finally:
        signal.alarm(0)
    if not placed:
        return {"failed": True}
    s = Seed(mw, w, case["goal"])
    out = {"switched": w.switched, "locks": {k: dict(x) for k, x in w.locks.items()},
           "lock_group": dict(getattr(w, "lock_group", {}))}
    needed = dr.needed_checks(mw, s.model, s.gem_counts, case["goal"])
    styles = ("thorough", "chaser") + (("rusher",) if case["locks"] else ())
    for style in styles:
        p = Player(s, style, random.Random(f"{seed}-{style}"))
        p.chased = set()
        p.first_pass = None
        p.last5_from = None
        mins = p.play()
        if mins is None:
            out[style] = None
            continue
        st = state_for(mw, p.owned)
        visited = {t[0] for t in p.trace}
        open_left = {split(l.name)[0] for l in st.reachable_locations(1)
                     if l.address is not None and id(l) not in p.done}
        all_levels = {lv.name for lv in D.LEVELS if lv.name != W.FINAL_LEVEL}
        levels = list(dict.fromkeys(t[0] for t in p.trace))
        out[style] = {
            "h": mins / 60, "checks": len(p.done), "wasted": len(p.done - needed),
            "levels": levels,
            "first5_diff": statistics.mean(D.LEVEL_DIFFICULTY.get(l, 5) for l in levels[:5]) if levels else 0,
            "first5_max": max((D.LEVEL_DIFFICULTY.get(l, 5) for l in levels[:5]), default=0),
            "opened": Counter(k for key, lock in w.locks.items() for k, n in lock.items()
                              if st.count(W.COUNTER[k], 1) >= n),
            "chased": len(p.chased),
            "skipped": len((open_left & all_levels) - visited),
            "never_opened": len(all_levels - visited - open_left),
            "decisions": p.decisions, "choices": p.choices, "stuck": p.stuck,
            "first_pass": None if p.first_pass is None else p.first_pass / 60,
            "last5": None if p.last5_from is None else (mins - p.last5_from) / 60,
            "passes_at_goal": sum(it.name == PROG for it in p.owned),
            "start_passes": sum(kind_of(l.item) == "pass" for n in D.START_NODES
                                for l in s.by_level[W.KEY_TO_LEVEL[w.node_to_level[n]].name])}
    return out


def q(xs, f):
    xs = sorted(xs)
    return xs[int(f * (len(xs) - 1))] if xs else float("nan")


def report(name, rows, seeds):
    ok = [r for r in rows if not r.get("failed")]
    n = len(ok)
    case = CASES[name]
    print(f"\n== {name}: goal {case['goal']}; curve {'balanced' if case['curve'] else 'none'}; "
          f"locks {'groups of 3 at 65%' if case['locks'] else 'none'}; passes "
          f"{'progressive' if case.get('progressive') else 'on' if case.get('passes') else 'off'}")
    print(f"  generation failed in {seeds - n} of {seeds} seeds")
    styles = [s for s in ("thorough", "chaser", "rusher") if any(r.get(s) for r in ok)]
    for style in styles:
        x = [r[style] for r in ok if r.get(style)]
        h = [y["h"] for y in x]
        inside = sum(3 <= v <= 5 for v in h) * 100 / len(h)
        sets = [set(y["levels"]) for y in x]
        f5 = [set(y["levels"][:5]) for y in x]
        print(f"  {style}")
        print(f"    length    goal {statistics.median(h):.1f} h (8 in 10 seeds {q(h, .1):.1f}-{q(h, .9):.1f}); "
              f"{inside:.0f}% of seeds within 3-5 h; checks {statistics.median(y['checks'] for y in x):.0f}, "
              f"wasted {statistics.median(y['wasted'] for y in x):.0f}")
        top = Counter(l for s_ in sets for l in s_).most_common(4)
        print(f"    variety   levels played {statistics.median(len(s_) for s_ in sets):.0f}; overlap "
              f"{V.overlap(sets) * 100:.0f}% (first 5: {V.overlap(f5) * 100:.0f}%); first 5 difficulty "
              f"{statistics.mean(y['first5_diff'] for y in x):.1f}, hardest of the first 5 "
              f"{statistics.median(y['first5_max'] for y in x):.1f} (above 7 in "
              f"{sum(y['first5_max'] > 7 for y in x) * 100 // len(x)}% of seeds); most played: "
              + ", ".join(f"{l} {c * 100 // len(x)}%" for l, c in top))
        if case["locks"]:
            opened = Counter()
            for y in x:
                opened.update(y["opened"])
            total = Counter(k for r in ok if r.get(style) for lock in r["locks"].values() for k in lock)
            print(f"    locks     opened before the goal {sum(opened.values()) / len(x):.1f} of "
                  f"{sum(total.values()) / len(x):.0f} ("
                  + ", ".join(f"{k} {opened[k] / len(x):.1f}/{total[k] / len(x):.1f}" for k in TOKENS if total[k])
                  + f"); worked towards {statistics.mean(y['chased'] for y in x):.1f}; opened but skipped "
                  f"{statistics.mean(y['skipped'] for y in x):.1f}; never opened "
                  f"{statistics.mean(y['never_opened'] for y in x):.1f}")
        l5 = [y["last5"] * 60 for y in x if y.get("last5") is not None]
        if l5:
            print(f"    last 5    the last 5 goal tokens took {statistics.median(l5):.0f} min (8 in 10 seeds "
                  f"{q(l5, .1):.0f}-{q(l5, .9):.0f} min)")
        if case.get("progressive"):
            pg = [y["passes_at_goal"] for y in x]
            print(f"    passes    progressive passes owned at the goal {statistics.median(pg):.0f} of 9 "
                  f"(8 in 10 seeds {q(pg, .1)}-{q(pg, .9)})")
        if case.get("passes") or case.get("progressive"):
            fp = [y["first_pass"] * 60 for y in x if y["first_pass"] is not None]
            print(f"    passes    first dimension opened after {statistics.median(fp):.0f} min (8 in 10 seeds "
                  f"{q(fp, .1):.0f}-{q(fp, .9):.0f} min); passes in the 2 starting levels: "
                  + ", ".join(f"{k}: {c * 100 // len(x)}%" for k, c in
                              sorted(Counter(y["start_passes"] for y in x).items())))
        print(f"    choices   decisions {statistics.mean(y['decisions'] for y in x):.1f} of "
              f"{statistics.mean(y['choices'] for y in x):.1f}; stuck {statistics.mean(y['stuck'] for y in x):.2f}")
    pay = [r["thorough"]["h"] / r["chaser"]["h"] for r in ok if r.get("thorough") and r.get("chaser")]
    line = f"  payoff    thorough / chaser {statistics.median(pay):.2f}"
    gap = [r["rusher"]["h"] - r["chaser"]["h"] for r in ok if r.get("rusher") and r.get("chaser")]
    if gap:
        line += (f"; rusher minus chaser {statistics.median(gap) * 60:+.0f} min (median), chaser faster in "
                 f"{sum(g > 0.05 for g in gap) * 100 // len(gap)}% of seeds, slower in "
                 f"{sum(g < -0.05 for g in gap) * 100 // len(gap)}%")
    print(line)
    if case["locks"]:
        sizes = {k: [lock[k] for r in ok for lock in r["locks"].values() if k in lock] for k in TOKENS}
        print("  lock kinds per seed: " + ", ".join(f"{k} {len(v) / n:.1f}" for k, v in sizes.items())
              + f"; switched kind (min 2) {statistics.mean(r['switched'] for r in ok):.1f} per seed")
        print("  lock sizes, median (max): " + ", ".join(
            f"{k} {statistics.median(v):.0f} ({max(v)})" for k, v in sizes.items() if v))
        by_group = {}
        for r in ok:
            for key, lock in r["locks"].items():
                for k, v in lock.items():
                    by_group.setdefault(r["lock_group"][key], {}).setdefault(k, []).append(v)
        for gi in sorted(by_group):
            if gi in (1, 2, 4, 7, 10, max(by_group)):
                print(f"    group {gi:2}: " + ", ".join(f"{k} {statistics.median(v):.0f}"
                                                        for k, v in sorted(by_group[gi].items())))


def main():
    seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 200
    names = sys.argv[2:] or list(CASES)[:5]
    with Pool(2) as pool:
        for name in names:
            rows = pool.map(one, [(name, s) for s in range(seeds)])
            report(name, rows, seeds)
            sys.stdout.flush()


if __name__ == "__main__":
    main()
