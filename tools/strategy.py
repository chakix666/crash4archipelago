"""A strategic player for the dry runs (Branch 2 step 5 research, owner 2026-12-04).

Run from the repo root:
    python -I tools/strategy.py [seeds] [variant ...]        (variants: see tools/lock_tests.py; default baseline)

The thorough player in tools/dry_run.py does every check it can reach. This file adds players who think first:
they look at what each level holds and what the locks ask for, and only do enough to move on (owner's ideas 1-7).

What a player knows (the in-game level panel, option "Show Level Items", on by default): for every level, how many
of each kind of item are still inside (passes, masks, characters, gems, relics, tapes ...), but NOT which check holds
them. So a player picks a level for what is inside, then keeps playing it (cheapest checks first) until the panel
shows none of the useful items left. With the panel off ("blind") the player only knows how many checks are left.

THE PLAYERS
  thorough   tools/dry_run.py's player: everything it can reach, best checks-per-minute first
  rusher     only works towards the goal; goes after a lock only when nothing for the goal is in sight
  chaser     the goal AND the locks: picks the lock worth the most (what's behind it) for the least work, and
             collects just enough for it
  balanced   the chaser, plus it does the cheap checks left in a level before leaving (5 minutes or less)
  blind      the chaser with the level panel off: it can only guess what a level holds, so it plays every check
             of a level except the expensive relics

THE TIME MODEL (dry_run.py's EXPERIENCED numbers, played run by run)
  1. A run of a level costs dry_run's run time (x the failed-tries factor for hard levels). The first run clears the
     level. Each gem still to get comes with that run with a chance by kind (FIRST_RUN; harder levels lower), later
     runs LATER_RUN each. On average all 6 gems take about 2 runs, as before (CALIBRATION line in the output).
     A player only does another run while it still wants an item it can't see the place of.
  2-6. Tapes, relics (a time trial per tier; a better tier gives the lower ones too), N. Sane relics and bosses
     cost what dry_run.py says. Moving on the map costs dry_run's map time per visit plus SWITCH when the level is
     in another dimension than the last one.
  7. Stuck: no level shows anything the player wants (for the goal or a lock). Then it falls back to the thorough
     choice for one visit; counted.

WHAT IS MEASURED (vocabulary agreed with the owner, 2026-12-04)
  blocking lock    a lock the player reached (its level could be played but for the lock) without enough items
  decorative lock  a lock already met when the player reached it
  decision         a choice where a second level scored at least DECISION_SHARE of the best one
  wasted checks    checks done before the goal that are not in dry_run's smallest set of checks for the goal
  strategy payoff  hours to the goal of the thorough player / of this player (2.0 = twice as fast)
  stuck            visits where nothing in sight helped
"""
import math
import os
import random
import statistics
import sys
from collections import Counter
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dry_run as dr  # noqa: E402
import lock_tests as LT  # noqa: E402
import variety as V  # noqa: E402
import harness  # noqa: E402
from dry_run import D, build, assumed_fill, world_mod, Model, EXPERIENCED, state_for, split, BOSSES  # noqa: E402
from worlds.crash4 import items as I  # noqa: E402

FIRST_RUN = {"40% Fruit": 0.95, "60% Fruit": 0.85, "80% Fruit": 0.60, "All Crates": 0.55,
             "Deaths 3 or Fewer": 0.70, "Hidden Gem": 0.45}
LATER_RUN = 0.85
SWITCH = 1.0             # minutes, on top of dry_run's map time, for changing dimension
CHEAP = 5.0              # the balanced player does leftover checks up to this many minutes
DECISION_SHARE = 0.75
EXPENSIVE = ("Platinum", "Developer", "N. Sane")
GEMS = set(FIRST_RUN)

PASSES = {I.dimension_pass_name(d): d for d in D.DIMENSIONS}
GATES = {I.mask_item_name(m) for m in D.MASKS} | {I.character_item_name(c) for c in D.CHARACTERS}


def item_kind(item):
    """What the level panel would call this item."""
    if item is None:
        return "filler"
    n = item.name
    if n in I.COLLECTIBLES:
        return world_mod.GROUP_TO_KIND[I.COLLECTIBLES[n].group]
    if n in PASSES:
        return "pass"
    if n in GATES:
        return "gate"
    if n == I.NVERTED_PASS:
        return "nvpass"
    return "other"


class Seed:
    """One built seed, seen the way a player sees it."""

    def __init__(self, mw, w, goal):
        self.mw, self.w, self.goal = mw, w, goal
        self.model = Model(EXPERIENCED)
        self.locs = [l for l in mw.get_locations(1) if l.address is not None]
        self.by_level = {}
        for l in self.locs:
            self.by_level.setdefault(split(l.name)[0], []).append(l)
        self.key = {lv.name: world_mod.GAME_KEYS[lv.name] for lv in D.LEVELS}
        self.dim_of = {}
        self.gate_of = {}
        for name in self.by_level:
            node = w.level_to_node[self.key[name]]
            self.dim_of[name] = D.DIMENSIONS[D.dimension_number(node) - 1]
            self.gate_of[name] = list(w._items_needed_for(name))
        self.gem_counts = {}
        for l in self.locs:
            lv, nv, ck = split(l.name)
            if ck in GEMS:
                self.gem_counts[(lv, nv)] = self.gem_counts.get((lv, nv), 0) + 1

    def pass_needed(self, name):
        d = self.dim_of[name]
        return None if (d == D.STARTING_DIMENSION or not self.w.options.shuffle_dimensions) \
            else I.dimension_pass_name(d)

    def otherwise_open(self, name, st):
        p = self.pass_needed(name)
        return (p is None or st.has(p, 1)) and all(st.has(g, 1) for g in self.gate_of[name])

    # ---- actions inside a level: (cost in minutes, [locations], kind of action)
    def run_cost(self, level, nv):
        return self.model.run(level, nv) * (1 + EXPERIENCED["fail"] * (max(1.0, dr.difficulty_factor(level)) - 1))

    def actions(self, level, todo):
        """The player's moves in a level, cheapest first (the runs, which clear the level, always first)."""
        m, p = self.model, EXPERIENCED
        out = []
        if not todo:
            return out
        if level in BOSSES:
            return [(m.tries_cost(p["boss"][0], p["boss"][1], level), list(todo), "boss")]
        for nv in (False, True):
            side = [l for l in todo if split(l.name)[1] == nv and (split(l.name)[2] == "Clear" or
                                                                    split(l.name)[2] in GEMS)]
            if side:
                out.append((self.run_cost(level, nv), side, "run"))
        for l in todo:
            ck = split(l.name)[2]
            if ck == "Flashback Tape":
                out.append((m.batch([l.name], {}) / (1 + p["thinking"]) - p["map"], [l], "tape"))
            elif ck == "N. Sane Relic":
                out.append((m.tries_cost(m.run(level), p["nsane_tries"], level), [l], "nsane"))
        tiers = sorted({dr.RELIC_TIERS.index(split(l.name)[2].split()[0]) for l in todo
                        if split(l.name)[2].endswith(" Relic") and split(l.name)[2].split()[0] in dr.RELIC_TIERS})
        for t in tiers:
            one = D.RELIC_GOAL_TIMES[level][t] / 60 + p["reset"]
            cover = [l for l in todo if split(l.name)[2].endswith(" Relic") and split(l.name)[2].split()[0]
                     in dr.RELIC_TIERS and dr.RELIC_TIERS.index(split(l.name)[2].split()[0]) <= t]
            out.append((m.tries_cost(one, p["relic_tries"][dr.RELIC_TIERS[t]], level), cover,
                        "relic-" + dr.RELIC_TIERS[t]))
        runs = [a for a in out if a[2] == "run"]
        return runs + sorted((a for a in out if a[2] != "run"), key=lambda a: a[0])

    def check_costs(self, level, todo):
        """Rough cost of each check on its own, in play order (for the player's estimates)."""
        out = []
        for cost, locs, kind in self.actions(level, todo):
            if kind == "run":
                clear = [l for l in locs if split(l.name)[2] == "Clear"]
                gems = [l for l in locs if l not in clear]
                extra = cost * 0.6  # the gem runs after the first, shared out (about 2 runs for all 6)
                for l in clear:
                    out.append((cost, l))
                for l in gems:
                    out.append((extra / max(1, len(gems)) + (0 if clear else cost / len(gems)), l))
            else:
                for i, l in enumerate(locs):
                    out.append((cost if i == 0 else 0.0, l))
        return out


def expected_cost_to_find(costs, k):
    """The player knows k useful items sit in these checks (in play order) but not where. Expected minutes until
    the last of them turns up: sum of each check's cost x the chance the last one is at or after it."""
    m = len(costs)
    if k <= 0 or m == 0:
        return 0.0
    k = min(k, m)
    total = 0.0
    denom = math.comb(m, k)
    for j, (c, _) in enumerate(costs, start=1):
        p_last_at_or_after = 1 - math.comb(j - 1, k) / denom
        total += c * p_last_at_or_after
    return total


class Player:
    def __init__(self, seed: Seed, style, rnd):
        self.s, self.style, self.rnd = seed, style, rnd
        self.done = set()
        self.owned = []
        self.minutes = 0.0
        self.where = D.STARTING_DIMENSION
        self.stuck = self.decisions = self.choices = self.visits = 0
        self.lock_seen = {}       # level key -> "blocking" / "decorative"
        self.trace = []           # (level, minutes, goal reached)
        self.first_run_done = set()
        self.spent = Counter()
        self.block_kinds = Counter()  # (kind, met when reached) -> lock parts
        self.have_at_open = {}    # level key -> what the player owned of each lock kind when it reached the level

    # ---- what the player wants right now
    def goal_gaps(self, st):
        g = self.s.goal
        passes = sum(st.has(I.dimension_pass_name(d), 1) for d in D.DIMENSIONS if d != D.STARTING_DIMENSION)
        return {"pass": max(0, g["passes"] - passes),
                "gems": max(0, g["gems"] - st.count(world_mod.COUNTER["gems"], 1)),
                "relics": max(0, g["relics"] - st.count(world_mod.COUNTER["relics"], 1))}

    def todo(self, name):
        return [l for l in self.s.by_level[name] if id(l) not in self.done]

    def panel(self, name, todo=None):
        """What the level panel shows: item kinds left in the level (for the blind player: expected numbers)."""
        todo = self.todo(name) if todo is None else todo
        if self.style != "blind":
            return Counter(item_kind(l.item) for l in todo)
        left = [l for l in self.s.locs if id(l) not in self.done]
        share = Counter(item_kind(l.item) for l in left)
        return Counter({k: v * len(todo) / max(1, len(left)) for k, v in share.items()})

    def values(self, st, target=None):
        """How much the player wants one item of each kind now."""
        gaps = self.goal_gaps(st)
        need_gate = any(not st.has(g, 1) for n in self.s.by_level if self.todo(n)
                        and (self.s.pass_needed(n) is None or st.has(self.s.pass_needed(n), 1))
                        for g in self.s.gate_of[n])
        v = {"pass": 2.0 + (4.0 if gaps["pass"] else 0.0), "gate": 3.0 if need_gate else 0.5,
             "nvpass": 2.0 if any("(N. Verted)" in l.name for l in self.s.locs) else 0.0,
             "gems": 1.0 if gaps["gems"] else 0.0, "relics": 1.2 if gaps["relics"] else 0.0,
             "tapes": 0.0, "nsane": 0.0, "filler": 0.0, "other": 0.0}
        caps = {"gems": gaps["gems"], "relics": gaps["relics"]}
        if target:
            key, gap, worth = target
            per = worth / max(1, sum(gap.values()))
            for k, g in gap.items():
                v[k] = v.get(k, 0) + per
                caps[k] = max(caps.get(k, 0), g)
        return v, caps

    def reachable_todo(self, name, st):
        reach = {id(l) for l in st.reachable_locations(1)}
        return [l for l in self.todo(name) if id(l) in reach]

    def level_value(self, name, v, caps, todo=None):
        """Value of what the panel shows in this level that the player can get now (a check it can't reach yet,
        e.g. an N. Verted one without the pass, doesn't count)."""
        pnl = self.panel(name, todo)
        total = 0.0
        useful = 0.0
        for k, n in pnl.items():
            if v.get(k, 0) <= 0:
                continue
            take = min(n, caps[k]) if k in caps else n
            total += take * v[k]
            useful += take
        return total, useful

    def estimate(self, name, useful):
        todo = self.todo(name)
        costs = self.s.check_costs(name, todo)
        if self.style == "blind":
            work = sum(c for c, l in costs if not any(e in split(l.name)[2] for e in EXPENSIVE))
        else:
            work = expected_cost_to_find(costs, max(1, round(useful)))
        travel = EXPERIENCED["map"] + (SWITCH if self.s.dim_of[name] != self.where else 0)
        return (work + travel) * (1 + EXPERIENCED["thinking"])

    def estimate_all(self, name, todo):
        travel = EXPERIENCED["map"] + (SWITCH if self.s.dim_of[name] != self.where else 0)
        return sum(c for c, _ in self.s.check_costs(name, todo)) + travel

    def behind_value(self, name, base_v):
        """What the player thinks a locked level holds. Here: what its level panel shows (the original dry runs).
        tools/research2.py's player can't see inside locked levels, like the real game (see there)."""
        return sum(n * base_v.get(k, 0) for k, n in self.panel(name).items())

    def lock_targets(self, st, open_levels):
        """Locked levels that could otherwise be played: (key, gap per kind, what's behind it)."""
        out = []
        base_v, _ = self.values(st)
        for name in self.s.by_level:
            key = self.s.key[name]
            lock = self.s.w.locks.get(key)
            if not lock or not self.todo(name) or name in open_levels or not self.s.otherwise_open(name, st):
                continue
            gap = {k: n - st.count(world_mod.COUNTER[k], 1) for k, n in lock.items()}
            gap = {k: g for k, g in gap.items() if g > 0}
            if not gap:
                continue
            behind = self.behind_value(name, base_v) + 0.3 * len(self.todo(name))
            # how much work to fill the gap with what is in sight
            work = 0.0
            for k, g in gap.items():
                offers = []
                for lv in open_levels:
                    n = self.panel(lv, open_levels[lv]).get(k, 0)
                    if n > 0:
                        offers.append((self.estimate(lv, n) / n, n))
                offers.sort()
                got = 0
                for per, n in offers:
                    take = min(n, g - got)
                    work += per * take
                    got += take
                    if got >= g:
                        break
                if got < g:
                    work += 1e6  # not enough in sight
            out.append((key, gap, behind, work))
        return out

    # ---- playing
    def note_locks(self, st):
        for name in self.s.by_level:
            key = self.s.key[name]
            lock = self.s.w.locks.get(key)
            if lock and key not in self.lock_seen and self.s.otherwise_open(name, st):
                met = all(st.count(world_mod.COUNTER[k], 1) >= n for k, n in lock.items())
                self.lock_seen[key] = "decorative" if met else "blocking"
                for k, n in lock.items():
                    self.block_kinds[(k, st.count(world_mod.COUNTER[k], 1) >= n)] += 1
                self.have_at_open[key] = {k: st.count(world_mod.COUNTER[k], 1) for k in lock}

    def do_action(self, action):
        cost, locs, kind = action
        got = []
        if kind == "run":
            level = split(locs[0].name)[0]
            nv = split(locs[0].name)[1]
            first = (level, nv) not in self.first_run_done
            self.first_run_done.add((level, nv))
            hard = dr.difficulty_factor(level)
            for l in locs:
                ck = split(l.name)[2]
                if ck == "Clear":
                    got.append(l)
                else:
                    p = FIRST_RUN[ck] ** hard if first else LATER_RUN
                    if self.rnd.random() < p:
                        got.append(l)
        else:
            got = list(locs)
        self.minutes += cost * (1 + EXPERIENCED["thinking"])
        self.spent[kind.split("-")[0]] += cost * (1 + EXPERIENCED["thinking"])
        for l in got:
            self.done.add(id(l))
            if l.item is not None and l.item.advancement:
                self.owned.append(l.item)
        return got

    def visit(self, name, st, stop_when_done, cheap_extras=False):
        travel = EXPERIENCED["map"] + (SWITCH if self.s.dim_of[name] != self.where else 0)
        self.minutes += travel * (1 + EXPERIENCED["thinking"])
        self.spent["map"] += travel * (1 + EXPERIENCED["thinking"])
        self.where = self.s.dim_of[name]
        self.visits += 1
        guard = 0
        while guard < 40:
            guard += 1
            reach = {id(l) for l in st.reachable_locations(1)}
            todo = [l for l in self.todo(name) if id(l) in reach]
            acts = self.s.actions(name, todo)
            if not acts:
                break
            if stop_when_done():
                break
            if self.style in ("blind", "thorough"):
                cheap = [a for a in acts if not any(e in a[2] for e in ("Platinum", "Developer", "nsane"))]
                # the expensive relics last: only when a level has nothing else left (the thorough player would
                # otherwise never touch them, and could wait forever for a key sitting in one)
                if cheap:
                    acts = cheap
                elif self.style == "blind":
                    break
            self.do_action(acts[0])
            st = state_for(self.s.mw, self.owned)
            self.note_locks(st)
            if dr.goal_reached(st, self.s.goal):
                return st
        if cheap_extras:
            for a in self.s.actions(name, self.todo(name)):
                if a[0] <= CHEAP and a[2] in ("run", "tape", "relic-Sapphire"):
                    self.do_action(a)
            st = state_for(self.s.mw, self.owned)
            self.note_locks(st)
        return st

    def play(self):
        s = self.s
        st = state_for(s.mw, self.owned)
        self.note_locks(st)
        while not dr.goal_reached(st, s.goal) and self.minutes < 60 * 60:
            reach = {}
            for l in st.reachable_locations(1):
                if l.address is not None and id(l) not in self.done:
                    reach.setdefault(split(l.name)[0], []).append(l)
            if not reach:
                return None
            target = None
            if self.style == "thorough":
                self.choices += 1
                name = max(reach, key=lambda n: len(reach[n]) / self.estimate_all(n, reach[n]))
                st = self.visit(name, st, lambda: False)
                self.trace.append((name, self.minutes))
                continue
            if self.style in ("chaser", "balanced", "blind"):
                targets = self.lock_targets(st, reach)
                feasible = [t for t in targets if t[3] < 1e6]
                if feasible:
                    key, gap, behind, work = max(feasible, key=lambda t: t[2] / max(1.0, t[3]))
                    target = (key, gap, behind)
            v, caps = self.values(st, target)
            scored = []
            for name in reach:
                val, useful = self.level_value(name, v, caps, reach[name])
                if val > 0:
                    scored.append((val / self.estimate(name, useful), name))
            if not scored and self.style == "rusher":
                targets = [t for t in self.lock_targets(st, reach) if t[3] < 1e6]
                if targets:
                    key, gap, behind, work = max(targets, key=lambda t: t[2] / max(1.0, t[3]))
                    target = (key, gap, behind)
                    v, caps = self.values(st, target)
                    for name in reach:
                        val, useful = self.level_value(name, v, caps, reach[name])
                        if val > 0:
                            scored.append((val / self.estimate(name, useful), name))
            if not scored:
                # stuck: nothing in sight helps; the thorough choice for one visit
                self.stuck += 1
                gem_counts = s.gem_counts
                name = max(reach, key=lambda n: len(reach[n]) / s.model.batch([l.name for l in reach[n]],
                                                                               gem_counts))
                for a in s.actions(name, self.todo(name)):
                    self.do_action(a)
                self.minutes += EXPERIENCED["map"] * (1 + EXPERIENCED["thinking"])
                self.visits += 1
                st = state_for(s.mw, self.owned)
                self.note_locks(st)
                self.trace.append((name, self.minutes))
                continue
            scored.sort(reverse=True)
            self.choices += 1
            if len(scored) > 1 and scored[1][0] >= DECISION_SHARE * scored[0][0]:
                self.decisions += 1
            name = scored[0][1]
            v_at, caps_at = v, caps

            def done_here(name=name):
                now = state_for(s.mw, self.owned)
                tgt = None
                if target:
                    lock = s.w.locks[target[0]]
                    gap = {k: n - now.count(world_mod.COUNTER[k], 1) for k, n in lock.items()}
                    gap = {k: g for k, g in gap.items() if g > 0}
                    tgt = (target[0], gap, target[2]) if gap else None
                v2, caps2 = self.values(now, tgt)
                return self.level_value(name, v2, caps2, self.reachable_todo(name, now))[0] <= 0

            if self.style == "blind":
                st = self.visit(name, st, lambda: False)
            else:
                st = self.visit(name, st, done_here, cheap_extras=self.style == "balanced")
            self.trace.append((name, self.minutes))
        return self.minutes


def calibration():
    """Average runs for all 6 gems of a mid-difficulty level (owner: about 2)."""
    rnd = random.Random(1)
    runs = []
    for _ in range(4000):
        left, n = set(FIRST_RUN), 0
        while left:
            n += 1
            left = {g for g in left if rnd.random() >= (FIRST_RUN[g] if n == 1 else LATER_RUN)}
        runs.append(n)
    return statistics.mean(runs)


STYLES = ("thorough", "rusher", "chaser", "balanced", "blind")


def build_with_locks(seed, opts, lock_sizes):
    """tests/harness.py's build, but the locks (same levels, same kinds) get the sizes lock_sizes(w) gives,
    before the rules are made."""
    mw = harness.ap_stubs.MultiWorld()
    w = world_mod.Crash4World(mw, 1)
    w.random = random.Random(seed)
    for k, val in opts.items():
        getattr(w.options, k).value = val
    w.generate_early()
    w.locks = lock_sizes(w)
    w.create_regions()
    w.set_rules()
    w.create_items()
    return mw, w


# Owner, 2026-12-04: gems the least likely lock kind but big when they lock; relics and tapes lock more and bigger.
# Same walk and running count as the generator's progressive locks (a lock never asks for more than the levels
# before it in the walk hold, unless the size range goes past 1.0: then at most what the whole seed holds).
KIND_LOCKS = {
    #          weights (gems, relics, tapes)   share of the running count asked, per kind      cap x today's
    "rare-gems": ({"gems": 1, "relics": 4, "tapes": 3},
                  {"gems": (0.7, 1.0), "relics": (0.6, 0.95), "tapes": (0.6, 1.0)}, 2.5),
    "rare-gems-strong": ({"gems": 1, "relics": 4, "tapes": 3},
                         {"gems": (1.0, 1.5), "relics": (0.9, 1.3), "tapes": (0.9, 1.3)}, 4.0),
}


def kind_locks(self, pools, seed, keep_open, setting):
    weights, ranges, cap_mult = KIND_LOCKS[setting]
    chance, share = world_mod.STRICTNESS[int(self.options.lock_strictness.value)]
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
            caps = {k: math.ceil(pools[k] * share * cap_mult * stage / world_mod.LOCK_STAGES) for k in weights}
            cands = [k for k in weights if have[k] > 0 and caps[k] >= 1]
            if cands:
                kind = rnd.choices(cands, weights=[weights[k] for k in cands])[0]
                lo, hi = ranges[kind]
                need = math.ceil(have[kind] * rnd.uniform(lo, hi))
                self.locks[key] = {kind: max(1, min(need, caps[kind], pools[kind]))}
        for k, n in self._level_lock_supply(lv).items():
            have[k] += n


def parse_variant(variant):
    """'baseline' and lock_tests.py's names; 'goal:P/G/R' = any P passes + G gems + R relics;
    'resize:LO-HI' or 'resize:LO-HI@P/G/R' = locks sized on what the chaser owns when it reaches them x LO..HI."""
    goal, resize, kinds = None, None, None
    name = variant
    if variant.startswith("kinds:"):
        kinds, _, g = variant[len("kinds:"):].partition("@")
        name = "goal:" + g if g else "baseline"
    if variant.startswith("resize:"):
        rest = variant[len("resize:"):]
        rng, _, g = rest.partition("@")
        lo, hi = (float(x) for x in rng.split("-"))
        resize = (lo, hi)
        name = "goal:" + g if g else "baseline"
    if name.startswith("goal:"):
        p, g, r = (int(x) for x in name[len("goal:"):].split("/"))
        goal = LT._goal(p, g, r, cortex=False)
        name = "baseline"
    v = dict(LT.VARIANTS[name])
    if goal:
        v["goal"] = goal
    if kinds:
        v["kinds"] = kinds
    return v, resize


def resized_seed(seed, opts, goal, lo, hi):
    """Step 1: the seed with every lock at 0 (same levels and kinds); the chaser plays it and we note what it owns
    of each kind when it reaches each locked level. Step 2: the same seed with each lock part = that x a random
    LO..HI (at least 1), items placed again."""
    mw0, w0 = build_with_locks(seed, opts, lambda w: {k: {kind: 0 for kind in v} for k, v in w.locks.items()})
    if not assumed_fill(mw0, seed):
        return None
    p0 = Player(Seed(mw0, w0, goal), "chaser", random.Random(f"{seed}-probe"))
    if p0.play() is None:
        return None
    have = p0.have_at_open
    rnd = random.Random(f"{seed}-resize")

    def sizes(w):
        out = {}
        for key, lock in w.locks.items():
            seen = have.get(key)
            out[key] = {k: max(1, round((seen[k] if seen else n) * rnd.uniform(lo, hi))) for k, n in lock.items()}
        return out
    mw, w = build_with_locks(seed, opts, sizes)
    if not assumed_fill(mw, seed):
        return None
    return mw, w


def one(args):
    variant, seed = args
    v, resize = parse_variant(variant)
    LT.apply(v)
    if v.get("kinds"):
        world_mod.Crash4World._make_locks_progressive = (
            lambda self, p, sd, k, setting=v["kinds"]: kind_locks(self, p, sd, k, setting))
    goal = v.get("goal", LT.GOAL_DEFAULT)
    opts = {k: val for k, val in goal.items() if k != "_goal"}
    opts["difficulty_curve"] = 1
    opts.update(v.get("opts", {}))
    if resize:
        got = resized_seed(seed, opts, goal["_goal"], *resize)
        if got is None:
            return None
        mw, w = got
    else:
        mw, w = build(seed=seed, **opts)
        if not assumed_fill(mw, seed):
            return None
    s = Seed(mw, w, goal["_goal"])
    out = {}
    trace = []
    goal_at, _, _, _ = dr.play(mw, Model(EXPERIENCED), "thorough", goal["_goal"], trace)
    before = [t for t in trace if not t[4]]
    use = LT.lock_usefulness(mw, w, trace)
    out["old thorough"] = {"h": goal_at / 60, "checks": sum(len(t[2]) for t in before),
                       "levels": list(dict.fromkeys(t[0] for t in before)),
                       "blocking": sum(p["result"] == "blocked" and p["before_goal"] for p in use.values()),
                       "locks_reached": sum(p["before_goal"] for p in use.values())}
    needed = dr.needed_checks(mw, s.model, s.gem_counts, goal["_goal"])
    needed_names = {l.name for l in s.locs if id(l) in needed}
    for style in STYLES:
        p = Player(s, style, random.Random(f"{seed}-{style}"))
        mins = p.play()
        if mins is None:
            out[style] = None
            continue
        done_names = {l.name for l in s.locs if id(l) in p.done}
        out[style] = {"h": mins / 60, "checks": len(p.done), "wasted": len(done_names - needed_names),
                      "levels": list(dict.fromkeys(t[0] for t in p.trace)),
                      "blocking": sum(r == "blocking" for r in p.lock_seen.values()),
                      "locks_reached": len(p.lock_seen), "decisions": p.decisions, "choices": p.choices,
                      "stuck": p.stuck, "visits": p.visits, "spent": dict(p.spent),
                      "block_kinds": dict(p.block_kinds)}
    out["locks"] = {k: dict(x) for k, x in w.locks.items()}
    return out


def report(variant, rows, seeds):
    n = len(rows)
    print(f"\n== {variant}: {n} seeds (stand-in fill failed in {seeds - n})")
    print(f"  {'player':12} {'goal h':>7} {'payoff':>7} {'checks':>7} {'wasted':>7} {'levels':>7} {'overlap':>8} "
          f"{'locks met':>10} {'blocking':>9} {'decisions':>10} {'stuck':>6}")
    for style in ("old thorough",) + STYLES:
        rs = [r for r in rows if r.get(style) and r.get("thorough")]
        if not rs:
            continue
        x = [r[style] for r in rs]
        payoff = statistics.median(r["thorough"]["h"] / r[style]["h"] for r in rs if r.get("thorough"))
        dec = (f"{statistics.mean(y['decisions'] for y in x):.1f}/{statistics.mean(y['choices'] for y in x):.0f}"
               if "decisions" in x[0] else "-")
        print(f"  {style:12} {statistics.median(y['h'] for y in x):7.1f} {payoff:7.2f} "
              f"{statistics.median(y['checks'] for y in x):7.0f} "
              f"{(statistics.median(y['wasted'] for y in x) if 'wasted' in x[0] else float('nan')):7.0f} "
              f"{statistics.median(len(y['levels']) for y in x):7.0f} "
              f"{V.overlap([set(y['levels']) for y in x]) * 100:7.0f}% "
              f"{statistics.mean(y['locks_reached'] for y in x):10.1f} "
              f"{statistics.mean(y['blocking'] for y in x):9.1f} {dec:>10} "
              f"{(statistics.mean(y['stuck'] for y in x) if 'stuck' in x[0] else 0):6.1f}"
              + (f"   (failed in {n - len(rs)} seeds)" if len(rs) < n else ""))
    sizes = {k: [lock[k] for r in rows for lock in r["locks"].values() if k in lock] for k in ("gems", "relics",
                                                                                              "tapes")}
    nk = Counter(k for r in rows for lock in r["locks"].values() for k in lock)
    print("  locks per seed by kind: " + ", ".join(f"{k} {c / n:.1f}" for k, c in nk.most_common()))
    for style in ("thorough", "rusher", "chaser"):
        bk = Counter()
        for r in rows:
            if r.get(style):
                bk.update(r[style]["block_kinds"])
        kinds = sorted({k for k, _ in bk})
        print(f"  {style:9} lock parts reached before the goal, per seed (blocking / reached): " + ", ".join(
            f"{k} {bk[(k, False)] / n:.1f} / {(bk[(k, False)] + bk[(k, True)]) / n:.1f}" for k in kinds))
    print("  lock sizes: " + ", ".join(f"{k} median {statistics.median(x):.0f} (max {max(x)})"
                                       for k, x in sizes.items() if x))
    print("  minutes by kind (median per seed):")
    for style in STYLES:
        x = [r[style]["spent"] for r in rows if r.get(style)]
        kinds = sorted({k for y in x for k in y})
        print(f"    {style:12} " + ", ".join(f"{k} {statistics.median(y.get(k, 0) for y in x):.0f}" for k in kinds))


def main():
    seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 100
    variants = sys.argv[2:] or ["baseline"]
    print(f"CALIBRATION: all 6 gems of a level take {calibration():.2f} runs on average (owner: about 2)")
    with Pool(2) as pool:
        for variant in variants:
            rows = [r for r in pool.map(one, [(variant, s) for s in range(seeds)]) if r]
            report(variant, rows, seeds)
            sys.stdout.flush()


if __name__ == "__main__":
    main()
