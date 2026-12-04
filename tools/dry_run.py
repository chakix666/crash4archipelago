"""Dry runs: make many seeds and play each one in simulation, to see how long a seed takes and how strict the locks
are (Branch 2 step 4, 2026-12-04).

Run from the repo root:
    python -I tools/dry_run.py [seeds] [option set ...]
    python -I tools/dry_run.py 40                 every option set, 40 seeds each
    python -I tools/dry_run.py 100 default hard   only those option sets

Each seed is made on the test stand-ins (tests/harness.py: the real generator, a small copy of Archipelago's fill)
as a solo game, so every item comes from your own checks. Then it is "played" three ways:
  optimal    knows where every item is (the spoiler log): only plays checks that hold items it needs, cheapest
             first, until the goal. Nobody plays like this; it is the floor.
  middle     does not know where items are, plays for progress: clears every level it can first; when nothing new
             is open, gems and tapes; then Sapphire / Gold relics; the expensive checks (N. Sane, Platinum,
             Developer relics) only when nothing else is left.
  thorough   plays every check it can in a level before moving on, choosing the level with the most checks for
             the time.
Each check costs time from the table below (two player profiles). Waiting for other players' items is not modelled.

Reported per option set (median, and 10% / 90% of seeds): hours to the goal for each way and profile, hours to
every check (thorough), and "one choice": the share of the thorough player's steps where only one level had
something to do (often 1 = the locks are tight).
"""
import os
import statistics
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tests"))
from harness import assumed_fill, build, world_mod  # noqa: E402
import ap_stubs  # noqa: E402

from worlds.crash4 import data as D  # noqa: E402

# ---------------------------------------------------------------------------------------------------------------
# TIME MODEL (owner, 2026-12-04). Minutes. "run" = one normal playthrough of a level = its Sapphire relic time x
# PLAY. A try that fails costs FAIL of a run (you die somewhere in the middle). Tries scale with the level's
# difficulty rating (data.LEVEL_DIFFICULTY): rating 2 or less x0.8, rating 9 or more x1.5, in between linear.
EXPERIENCED = {
    "play": 1.75,          # normal play vs the Sapphire time (owner: 1.5 - 2.0)
    "gem_tries": 2,        # all of a level's gems take this many full runs in total (the clear is the first)
    "nsane_tries": 5,      # N. Sanely Perfect relic (owner: 4 - 6)
    "relic_tries": {"Sapphire": 1.5, "Gold": 3, "Platinum": 8, "Developer": 25},
    "nverted": 1.15,       # N. Verted runs take this much longer (mirrored, unfamiliar)
    "fail": 0.5,           # a failed try costs half a run
    "tape_reach_tries": 2, # reaching the tape without dying (half a run each)
    "tape_level": (3.0, 2),  # the flashback tape level: minutes, tries
    "boss": (5.0, 2),      # a boss level: minutes, tries
    "map": 1.5,            # per level visit: moving on the map, choosing what to do
    "thinking": 0.10,      # on top of everything: working out what to do next, menus
    "reset": 0.25,         # per time-trial try: restarting the level
}
# AVERAGE: an ordinary player. HowLongToBeat: main story 10 hours; this profile is scaled so that clearing every
# level (bosses included) comes out at 10 hours, with every try count x TRIES_SCALE.
HLTB_MAIN_MINUTES = 600
TRIES_SCALE = 1.5
EXPENSIVE = ("N. Sane Relic", "Platinum Relic", "Developer Relic")


def tier(loc_name):
    """The middle player's order: 0 clears (and bosses), 1 gems and tapes, 2 Sapphire / Gold relics, 3 expensive."""
    level, _, check = split(loc_name)
    if check == "Clear" or level in BOSSES:
        return 0
    if check in EXPENSIVE:
        return 3
    if check.endswith(" Relic"):
        return 2
    return 1
RELIC_TIERS = ("Sapphire", "Gold", "Platinum", "Developer")


def difficulty_factor(level):
    r = D.LEVEL_DIFFICULTY.get(level, 5)
    return max(0.8, min(1.5, 0.8 + (r - 2) / 7 * 0.7))


def split(loc_name):
    """'Rude Awakening (N. Verted) - 40% Fruit' -> ('Rude Awakening', True, '40% Fruit')"""
    level, _, check = loc_name.partition(" - ")
    nverted = level.endswith(" (N. Verted)")
    return level.replace(" (N. Verted)", ""), nverted, check


BOSSES = {lv.name for lv in D.LEVELS if lv.is_boss} | {world_mod.FINAL_LEVEL}


class Model:
    def __init__(self, p):
        self.p = p

    def run(self, level, nverted=False):
        sap = D.RELIC_GOAL_TIMES.get(level, (180,))[0] / 60
        return sap * self.p["play"] * (self.p["nverted"] if nverted else 1)

    def tries_cost(self, one, tries, level):
        n = max(1.0, tries * difficulty_factor(level))
        return one + (n - 1) * self.p["fail"] * one

    def batch(self, locs, gem_counts):
        """Minutes for doing these checks in one visit (all in one level). gem_counts: (level, nverted) -> how
        many gem checks that level has in the seed (the extra gem runs are shared out between them)."""
        p = self.p
        total = 0.0
        relic_best = {}
        for name in locs:
            level, nv, check = split(name)
            if level in BOSSES:
                total += self.tries_cost(p["boss"][0], p["boss"][1], level)
            elif check == "Clear":
                total += self.run(level, nv)
            elif check == "N. Sane Relic":
                total += self.tries_cost(self.run(level), p["nsane_tries"], level)
            elif check.endswith(" Relic") and check.split()[0] in RELIC_TIERS:
                tier = RELIC_TIERS.index(check.split()[0])
                relic_best[level] = max(relic_best.get(level, -1), tier)
            elif check == "Flashback Tape":
                total += self.run(level) * 0.5 * p["tape_reach_tries"] + p["tape_level"][0] * p["tape_level"][1]
            else:  # a gem
                extra = self.tries_cost(self.run(level, nv), p["gem_tries"], level) - self.run(level, nv)
                total += extra / max(1, gem_counts.get((level, nv), 1))
        for level, tier in relic_best.items():
            one = D.RELIC_GOAL_TIMES[level][tier] / 60 + p["reset"]
            total += self.tries_cost(one, p["relic_tries"][RELIC_TIERS[tier]], level)
        return (total + p["map"]) * (1 + p["thinking"])


def average_profile():
    """The experienced profile, with play time scaled so that clearing every level is HLTB_MAIN_MINUTES."""
    p = dict(EXPERIENCED)
    p["relic_tries"] = {k: v * TRIES_SCALE for k, v in EXPERIENCED["relic_tries"].items()}
    for k in ("gem_tries", "nsane_tries", "tape_reach_tries"):
        p[k] = EXPERIENCED[k] * TRIES_SCALE
    p["boss"] = (EXPERIENCED["boss"][0], EXPERIENCED["boss"][1] * TRIES_SCALE)
    clears = [f"{lv.name} - Clear" for lv in D.LEVELS]

    def total(play):
        p["play"] = play
        m = Model(p)
        return sum(m.batch([c], {}) for c in clears)
    lo, hi = 0.5, 20.0
    for _ in range(40):
        mid = (lo + hi) / 2
        lo, hi = (mid, hi) if total(mid) < HLTB_MAIN_MINUTES else (lo, mid)
    p["play"] = round(lo, 2)
    return p


# (owner, 2026-12-04: report only the experienced player; the average profile stays here for later)
PROFILES = {"experienced": EXPERIENCED}

# ---------------------------------------------------------------------------------------------------------------
# SIMULATION


def state_for(mw, owned):
    return ap_stubs.CollectionState(mw, owned)


def goal_reached(st, goal=None):
    """The seed's own goal, or a hypothetical one (owner, 2026-12-04): goal = {"passes": N, "gems": G, "relics": R}
    = N dimension passes (the Cortex Island Pass, where the final boss is, always among them) + G gems + R relics."""
    if goal is None:
        return any(l.name == "Beat the Game" for l in st.reachable_locations(1))
    passes = [world_mod.dimension_pass_name(d) for d in world_mod.DIMENSIONS if d != world_mod.STARTING_DIMENSION]
    if goal.get("cortex", True) and not st.has(passes[-1], 1):
        return False
    if goal.get("fbp") and not st.has(world_mod.FINAL_BOSS_PASS, 1):
        return False
    if sum(st.has(n, 1) for n in passes) < goal.get("passes", 0):
        return False
    return (st.count(world_mod.COUNTER["gems"], 1) >= goal.get("gems", 0)
            and st.count(world_mod.COUNTER["relics"], 1) >= goal.get("relics", 0))


def reaches_goal(mw, keep, goal=None):
    """Can the goal be reached when only the items at the locations in `keep` (ids) are picked up?"""
    owned, got = [], set()
    while True:
        st = state_for(mw, owned)
        if goal_reached(st, goal):
            return True
        new = [l for l in st.reachable_locations(1) if id(l) in keep and id(l) not in got]
        if not new:
            return False
        for l in new:
            got.add(id(l))
            owned.append(l.item)


def needed_checks(mw, model, gem_counts, goal=None):
    """The optimal player's list: a smallest set of item-holding checks that still reaches the goal. Starts from
    every check holding a progression item and drops checks, the most expensive first, while the goal can still be
    reached (in blocks, split in half when a block cannot go: fast enough for hundreds of seeds)."""
    prog = [l for l in mw.get_locations(1) if l.address is not None and l.item is not None and l.item.advancement]
    keep = {id(l) for l in prog}
    order = sorted(prog, key=lambda l: -model.batch([l.name], gem_counts))

    def try_drop(block):
        if not block:
            return
        ids = {id(l) for l in block}
        if reaches_goal(mw, keep - ids, goal):
            keep.difference_update(ids)
        elif len(block) > 1:
            half = len(block) // 2
            try_drop(block[:half])
            try_drop(block[half:])
    for i in range(0, len(order), 32):
        try_drop(order[i:i + 32])
    return keep


def play(mw, model, way, goal=None, trace=None):
    """Play one seed one way. Returns (minutes to goal, minutes to every check or None, one-choice share)."""
    locs = [l for l in mw.get_locations(1) if l.address is not None]
    gem_counts = {}
    for l in locs:
        level, nv, check = split(l.name)
        if check not in ("Clear", "Flashback Tape") and not check.endswith("Relic"):
            gem_counts[(level, nv)] = gem_counts.get((level, nv), 0) + 1
    needed = needed_checks(mw, model, gem_counts, goal) if way == "optimal" else None
    done, owned, minutes, goal_at, share_at_goal = set(), [], 0.0, None, None
    steps = one_choice = 0
    while True:
        st = state_for(mw, owned)
        if goal_at is None and goal_reached(st, goal):
            share_at_goal = len(done) / max(1, len(locs))
            goal_at = minutes + model.batch([f"{world_mod.FINAL_LEVEL} - Clear"], gem_counts)  # the final boss fight
            if way != "thorough":
                break
        open_ = [l for l in st.reachable_locations(1) if l.address is not None and id(l) not in done]
        if not open_:
            break
        by_level = {}
        for l in open_:
            by_level.setdefault(split(l.name)[:2], []).append(l)
        steps += 1
        one_choice += len(by_level) == 1
        if way == "optimal":
            # only the checks on its list (needed_checks), a whole level's worth per visit (one map trip)
            useful = {}
            for l in open_:
                if id(l) in needed:
                    useful.setdefault(split(l.name)[:2], []).append(l)
            if not useful:
                break
            pick = max(useful.values(), key=lambda g: len(g) / model.batch([l.name for l in g], gem_counts))
        else:
            groups = by_level
            if way == "middle":
                low = min(tier(l.name) for l in open_)
                groups = {k: [l for l in v if tier(l.name) == low] for k, v in by_level.items()}
                groups = {k: v for k, v in groups.items() if v}
            pick = max(groups.values(), key=lambda g: len(g) / model.batch([l.name for l in g], gem_counts))
        minutes += model.batch([l.name for l in pick], gem_counts)
        if trace is not None:  # (tools/variety.py) each visit: level, N. Verted, checks, minutes so far, goal reached
            trace.append((split(pick[0].name)[0], split(pick[0].name)[1], [l.name for l in pick], minutes,
                          goal_at is not None))
        for l in pick:
            done.add(id(l))
            if l.item is not None and l.item.advancement:
                owned.append(l.item)
    all_done = minutes if way == "thorough" and len(done) == len(locs) else None
    return goal_at, all_done, one_choice / max(1, steps), share_at_goal


# ---------------------------------------------------------------------------------------------------------------
# OPTION SETS (the same idea as tools/real_generate.py)
SETS = {
    "default": {},
    "easy locks": {"lock_strictness": 1},
    "hard": {"lock_strictness": 3},
    "everything": {"include_nverted": 1, "include_nsane": 1, "relic_checks": 4, "include_tapes": 1},
    "everything hard": {"include_nverted": 1, "include_nsane": 1, "relic_checks": 4, "include_tapes": 1,
                        "lock_strictness": 3},
    "nsane locks": {"include_nsane": 1, "lock_weight_nsane": 3},
}


# Owner, 2026-12-04: what else changes how long a seed takes? One option at a time from the defaults, in four groups.
# Run a group with: python -I tools/dry_run.py 30 goal   (or checks / locks / map / all-groups)
GROUPS = {
    "goal": {
        "goal: passes (default)": {},
        "goal: gems+relics 60/10": {"final_boss_requirement": 1},
        "goal: both 60/10": {"final_boss_requirement": 2},
        "goal: gems+relics 30/5": {"final_boss_requirement": 1, "final_boss_gems": 30, "final_boss_relics": 5},
        "goal: gems+relics 120/20": {"final_boss_requirement": 1, "final_boss_gems": 120, "final_boss_relics": 20},
        "goal: gems+relics 200/40": {"final_boss_requirement": 1, "final_boss_gems": 200, "final_boss_relics": 40},
    },
    "checks": {
        "checks: gems off": {"include_gems": 0},
        "checks: fruit gems off": {"include_wumpa_gems": 0},
        "checks: tapes off": {"include_tapes": 0},
        "checks: relics none": {"relic_checks": 0},
        "checks: relics Sapphire": {"relic_checks": 1},
        "checks: relics to Platinum": {"relic_checks": 3},
        "checks: relics to Developer": {"relic_checks": 4},
        "checks: N. Verted on": {"include_nverted": 1},
        "checks: N. Sane on": {"include_nsane": 1},
    },
    "locks": {
        "locks: classic sizes": {"lock_scaling": 0},
        "locks: gems only (10/0/0/0)": {"lock_weight_gems": 10, "lock_weight_relics": 0, "lock_weight_tapes": 0,
                                        "lock_weight_nsane": 0},
        "locks: relics heavy (1/10/1/1)": {"lock_weight_gems": 1, "lock_weight_relics": 10},
        "locks: tapes heavy (1/1/10/1)": {"lock_weight_gems": 1, "lock_weight_relics": 1, "lock_weight_tapes": 10},
        "locks: N. Sane heavy (1/1/1/10, N. Sane on)": {"include_nsane": 1, "lock_weight_gems": 1,
                                                       "lock_weight_relics": 1, "lock_weight_nsane": 10},
    },
    "map": {
        "map: nothing shuffled": {"shuffle_dimensions": 0, "shuffle_masks": 0, "shuffle_characters": 0},
        "map: curve off": {"difficulty_curve": 0},
        "map: curve strict": {"difficulty_curve": 2},
        "map: curve balanced": {"difficulty_curve": 3},
    },
}
# Hypothetical goals (owner, 2026-12-04): fewer passes, or some passes plus gems / relics. The seed is made with the
# strictest real goal (all passes + those gems / relics) so the gems and relics count and every variant can be met.


def _goal(passes, gems=0, relics=0, cortex=True, fbp=False):
    real = {"final_boss_requirement": 2 if (gems or relics) else 0}
    if gems or relics:
        real.update(final_boss_gems=gems, final_boss_relics=relics)
    return {**real, "_goal": {"passes": passes, "gems": gems, "relics": relics, "cortex": cortex, "fbp": fbp}}


GROUPS["goals"] = {f"goal: {p} passes" + (f" + {g} gems / {r} relics" if g or r else ""): _goal(p, g, r)
                   for p in (1, 3, 5, 7, 9) for g, r in ((0, 0), (30, 5), (60, 10), (100, 15))}
GROUPS["goals"]["goal: 1 pass + 150 gems / 25 relics"] = _goal(1, 150, 25)
# the Final Boss Pass (one item) + any N passes + G gems / R relics; Cortex Island not special (owner, 2026-12-04)
GROUPS["goals-fbp"] = {}
for _p, _g, _r in [(0, 0, 0), (0, 30, 5), (0, 60, 10), (0, 100, 15), (0, 150, 25), (3, 0, 0), (5, 0, 0), (7, 0, 0),
                   (3, 60, 10), (3, 100, 15), (5, 60, 10), (5, 100, 15)]:
    _name = ("goal: Final Boss Pass" + (f" + any {_p} passes" if _p else "")
             + (f" + {_g} gems / {_r} relics" if _g else ""))
    GROUPS["goals-fbp"][_name] = _goal(_p, _g, _r, False, True)
# any N passes: the Cortex Island Pass not required (the final boss would have to be reachable another way)
GROUPS["goals-any"] = {f"goal: any {p} passes" + (f" + {g} gems / {r} relics" if g or r else ""): _goal(p, g, r, False)
                       for p in (3, 5, 7) for g, r in ((0, 0), (60, 10))}
for _g in list(GROUPS.values()):
    SETS.update(_g)
GROUPS = {k: list(v) for k, v in GROUPS.items()}
GROUPS["all-groups"] = [n for g in ("goal", "checks", "locks", "map") for n in GROUPS[g]]


def pct(values, q):
    v = sorted(values)
    return v[min(len(v) - 1, int(q * len(v)))]


def fmt(values):
    if not values:
        return "-"
    return f"{statistics.median(values) / 60:5.1f} h ({pct(values, 0.1) / 60:.1f}-{pct(values, 0.9) / 60:.1f})"


def main():
    args = sys.argv[1:]
    seeds = int(args[0]) if args and args[0].isdigit() else 20
    names = []
    for a in args[1:]:
        names += GROUPS.get(a, [a] if a in SETS else [])
    names = names or list(SETS)
    models = {k: Model(v) for k, v in PROFILES.items()}
    for name in names:
        res = {}
        failed = 0
        for seed in range(seeds):
            opts = {k: v for k, v in SETS[name].items() if k != "_goal"}
            goal = SETS[name].get("_goal")
            mw, w = build(seed=seed, **opts)
            if not assumed_fill(mw, seed):
                failed += 1
                continue
            for prof, model in models.items():
                for way in ("optimal", "middle", "thorough"):
                    g, a, one, share = play(mw, model, way, goal)
                    res.setdefault((prof, way, "goal"), []).append(g)
                    if a is not None:
                        res.setdefault((prof, way, "all"), []).append(a)
                    if prof == "experienced" and way == "thorough":
                        res.setdefault("one", []).append(one)
                        res.setdefault("share", []).append(share or 0)
        print(f"\n== {name} ({seeds} seeds{', ' + str(failed) + ' not filled' if failed else ''}) "
              f"{SETS[name] or '(example defaults)'}")
        for prof in models:
            row = "  ".join(f"{way} {fmt([x for x in res.get((prof, way, 'goal'), []) if x is not None])}"
                            for way in ("optimal", "middle", "thorough"))
            print(f"  {prof:11s} goal: {row}   every check: {fmt(res.get((prof, 'thorough', 'all'), []))}")
        shares = res.get("share", [])
        if shares:
            print(f"  checks done when the goal opens (thorough): {statistics.median(shares) * 100:.0f}% "
                  f"({pct(shares, 0.1) * 100:.0f}-{pct(shares, 0.9) * 100:.0f}%)")
        ones = res.get("one", [])
        if ones:
            print(f"  one choice (thorough): {statistics.median(ones) * 100:.0f}% of steps (90% of seeds under "
                  f"{pct(ones, 0.9) * 100:.0f}%)")


if __name__ == "__main__":
    main()
