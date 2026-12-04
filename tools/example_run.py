"""Print one seed played step by step by the chaser player (owner asked for an example run, 2026-12-04).

Run from the repo root:
    python -I tools/example_run.py scan      (one line per seed: hours, blocking locks, locks reached, decisions)
    python -I tools/example_run.py SEED      (that seed, visit by visit: the panel, what was found, locks met)

Uses the "rare gems" locks and the goal 5 passes + 30 relics from tools/strategy.py.
"""
import sys; import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import strategy as S, random
from collections import Counter
V = "kinds:rare-gems@5/0/30"
v, _ = S.parse_variant(V); S.LT.apply(v)
S.world_mod.Crash4World._make_locks_progressive = lambda self,p,sd,k: S.kind_locks(self,p,sd,k,"rare-gems")
goal=v["goal"]; opts={k:x for k,x in goal.items() if k!="_goal"}; opts["difficulty_curve"]=1

def run(seed, log=False):
    mw,w=S.build(seed=seed,**opts)
    if not S.assumed_fill(mw,seed): return None
    s=S.Seed(mw,w,goal["_goal"]); p=S.Player(s,"chaser",random.Random(f"{seed}-chaser"))
    events=[]
    orig_visit=p.visit
    def visit(name, st, stop, cheap_extras=False):
        t0=p.minutes; before=set(p.done); seen=dict(p.lock_seen)
        pnl=p.panel(name, p.reachable_todo(name, st))
        st2=orig_visit(name, st, stop, cheap_extras)
        got=[l for l in s.locs if id(l) in p.done and id(l) not in before]
        newlocks={k:x for k,x in p.lock_seen.items() if k not in seen}
        events.append(dict(level=name, dim=s.dim_of[name], t0=t0, t1=p.minutes, panel=dict(pnl),
            got=[(S.split(l.name)[2], S.item_kind(l.item), l.item.name if l.item else "-") for l in got],
            newlocks=newlocks, gaps=p.goal_gaps(st2), target=p._target))
        return st2
    p.visit=visit
    p._target=None
    orig_values=p.values
    def values(st, target=None):
        p._target=target; return orig_values(st, target)
    p.values=values
    mins=p.play()
    return s, w, p, events, mins

if len(sys.argv)>1 and sys.argv[1]=="scan":
    for seed in range(30):
        r=run(seed)
        if r: s,w,p,ev,m=r; print(seed, round(m/60,2), sum(x=="blocking" for x in p.lock_seen.values()), len(p.lock_seen), p.decisions, p.choices)
else:
    seed=int(sys.argv[1]); s,w,p,ev,m=run(seed)
    key2name={k:n for n,k in s.key.items()}
    print("LOCKS:", {key2name[k]+" @"+s.dim_of[key2name[k]]:x for k,x in w.locks.items()})
    print("START NODES:", [key2name[w.node_to_level[n]] for n in S.D.START_NODES])
    for e in ev:
        tg = e["target"]; tgt = (key2name[tg[0]], tg[1]) if tg else None
        print(f"\n[{e['t0']/60:.2f}h -> {e['t1']/60:.2f}h] {e['level']} ({e['dim']}) target={tgt}")
        print("   panel:", e["panel"])
        print("   got:", e["got"])
        if e["newlocks"]: print("   locks reached:", {key2name[k]:x for k,x in e["newlocks"].items()})
        print("   goal still needs:", e["gaps"])
    print("TOTAL", m/60, "decisions", p.decisions, p.choices)
