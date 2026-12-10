"""Multiworld check with the real Archipelago generator: does the label fix help, and should tokens skip progression
balancing? (Branch 2, Stage A7; the questions parked in round 2.)

    python tools/multiworld_check.py <archipelago folder> [seeds per setup, default 15] [variant name filter]

Runs every VARIANT x SETUP x seed in its own process (a variant changes the world's code before generating), then
prints a table. Per player it measures, from Archipelago's own logic spheres:
  * early %  : how much of the player's checks are in logic in the first 3 spheres (more = more to do early on)
  * goal     : the sphere in which the player's goal is first in logic (how deep the seed's logic goes)
plus how many seeds generated and how long generation took.
"""
import json
import os
import statistics
import subprocess
import sys
import tempfile
import time

VARIANTS = {
    "design (label fix, skip balancing)": {},
    "no label fix": {"label_fix": False},
    "tokens balanced": {"skip_balancing": False},
    "no label fix, tokens balanced": {"label_fix": False, "skip_balancing": False},
}
CRASH_DEFAULT = {}
CRASH_EXTREME = {"difficulty_curve": "off", "final_boss_keys_needed": 6, "relic_checks": "all", "include_nsane": True,
                 "include_nverted": True, "trap_percentage": 20}
SETUPS = {
    "2 Crash + 2 APQuest": [("Crash", CRASH_DEFAULT), ("Crash", CRASH_DEFAULT), ("APQuest", {}), ("APQuest", {})],
    "Crash Extreme + Crash + APQuest": [("Crash", CRASH_EXTREME), ("Crash", CRASH_DEFAULT), ("APQuest", {})],
    "1 Crash + 4 APQuest": [("Crash", CRASH_DEFAULT)] + [("APQuest", {})] * 4,
}


def child(ap: str, variant: dict, setup: list, seed: int) -> dict:
    """One generation, in this process. Returns the measurements as a dict."""
    import yaml
    sys.path.insert(0, ap)
    sys.path.insert(0, os.path.join(ap, "_deps"))
    os.chdir(ap)
    base = yaml.safe_load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "examples",
                                            "Crash4_Player.yaml")))["Crash Bandicoot 4"]
    import Generate
    import Main
    import worlds  # noqa: F401  (loads every world, crash4 included)
    from BaseClasses import ItemClassification
    c4 = sys.modules["worlds.crash4"]
    if variant.get("label_fix") is False:
        c4.LABEL_MARGIN = 1e9                       # every token stays progression
    if variant.get("skip_balancing") is False:
        table = sys.modules["worlds.crash4.items"].ITEM_TABLE
        for name in sys.modules["worlds.crash4.items"].COLLECTIBLES:
            table[name] = table[name]._replace(classification=ItemClassification.progression)
    with tempfile.TemporaryDirectory() as tmp:
        for i, (game, over) in enumerate(setup, start=1):
            if game == "Crash":
                doc = {"name": f"Crash{i}", "game": "Crash Bandicoot 4", "Crash Bandicoot 4": dict(base, **over)}
            else:
                doc = {"name": f"Quest{i}", "game": "APQuest", "APQuest": dict(over)}
            yaml.safe_dump(doc, open(os.path.join(tmp, f"p{i}.yaml"), "w"))
        sys.argv = ["Generate.py", "--player_files_path", tmp, "--seed", str(seed), "--skip_output"]
        start = time.time()
        try:
            erargs, s = Generate.main()
            mw = Main.main(erargs, s)
        except Exception as e:  # a failed generation is a result too
            return {"ok": False, "error": f"{type(e).__name__}: {str(e)[:200]}", "time": time.time() - start}
        took = time.time() - start
    logic = measure(mw)
    for p in mw.player_ids:                       # the game's view: every token counts (as in the mod / tracker)
        if mw.game[p] == "Crash Bandicoot 4":
            mw.worlds[p].count_all_tokens = True
    game = measure(mw)
    players = {p: {"game": mw.game[p], "checks": logic[p]["checks"], "early": logic[p]["early"],
                   "goal": logic[p]["goal"], "early_g": game[p]["early"], "goal_g": game[p]["goal"],
                   "keys_early": keys_early(mw, p)} for p in mw.player_ids}
    return {"ok": True, "time": took, "players": players}



def measure(mw) -> dict:
    """Per player: share of their checks in logic in the first 3 spheres, and the sphere their goal is in logic."""
    from BaseClasses import CollectionState
    total = {p: sum(1 for l in mw.get_locations(p) if l.address is not None) for p in mw.player_ids}
    early = {p: 0 for p in mw.player_ids}
    goal = {}
    state = CollectionState(mw)
    for n, sphere in enumerate(mw.get_spheres()):
        if not sphere:
            break
        for loc in sphere:
            if loc.address is not None and n < 3:
                early[loc.player] += 1
        for loc in sphere:
            if loc.item:
                state.collect(loc.item, True, loc)
        for p in mw.player_ids:
            if p not in goal and mw.completion_condition[p](state):
                goal[p] = n + 1
    return {p: {"checks": total[p], "early": early[p] / max(1, total[p]), "goal": goal.get(p)} for p in mw.player_ids}


def keys_early(mw, p):
    """How many of a Crash player's Progressive Final Boss Keys are in the first 3 spheres (game's view)."""
    if mw.game[p] != "Crash Bandicoot 4":
        return None
    first = set()
    for n, sphere in enumerate(mw.get_spheres()):
        if n >= 3 or not sphere:
            break
        first |= sphere
    return sum(1 for l in first if l.item and l.item.player == p and l.item.name == "Progressive Final Boss Key")


def main() -> None:
    if len(sys.argv) > 1 and sys.argv[1] == "--child":
        ap, variant, setup, seed = sys.argv[2], json.loads(sys.argv[3]), json.loads(sys.argv[4]), int(sys.argv[5])
        print("RESULT " + json.dumps(child(ap, variant, setup, seed)))
        return
    ap = os.path.abspath(sys.argv[1])
    seeds = int(sys.argv[2]) if len(sys.argv) > 2 else 15
    only = sys.argv[3] if len(sys.argv) > 3 else None   # run only the variants whose name contains this text
    env = dict(os.environ, SKIP_REQUIREMENTS_UPDATE="1")
    rows = []
    for setup_name, setup in SETUPS.items():
        for var_name, variant in VARIANTS.items():
            if only and only not in var_name:
                continue
            results = []
            for seed in range(1, seeds + 1):
                r = subprocess.run([sys.executable, os.path.abspath(__file__), "--child", ap, json.dumps(variant),
                                    json.dumps(setup), str(seed)], env=env, capture_output=True, text=True,
                                   timeout=600, stdin=subprocess.DEVNULL)
                line = [x for x in r.stdout.splitlines() if x.startswith("RESULT ")]
                res = json.loads(line[-1][7:]) if line else {"ok": False, "error": r.stderr[-300:], "time": 0}
                if not res["ok"]:
                    print(f"  fail: {setup_name} / {var_name} / seed {seed}: {res['error']}")
                results.append(res)
            rows.append((setup_name, var_name, results))
            print_row(setup_name, var_name, results, setup)
    print("\nearly % = share of the player's checks in logic in the first 3 spheres; goal = spheres until the goal\n"
          "a/b = generator's view (progression copies only) / game's view (every token counts); "
          "keys<3 = keys in the first 3 spheres")


def print_row(setup_name, var_name, results, setup):
    ok = [r for r in results if r["ok"]]
    parts = [f"{setup_name:32} {var_name:36} ok {len(ok):2}/{len(results)}",
             f"time {statistics.mean(r['time'] for r in ok):5.1f}s" if ok else ""]
    for i, (game, _) in enumerate(setup, start=1):
        pl = [r["players"][str(i)] for r in ok]
        if not pl:
            continue
        def avg(key, scale=1.0):
            v = [x[key] for x in pl if x[key] is not None]
            return scale * statistics.mean(v) if v else float("nan")
        text = (f"P{i} {game[:5]} early {avg('early', 100):4.1f}/{avg('early_g', 100):4.1f}% "
                f"goal {avg('goal'):4.1f}/{avg('goal_g'):4.1f}")
        if game == "Crash":
            text += f" keys<3 {avg('keys_early'):3.1f}"
        parts.append(text)
    print(" | ".join(p for p in parts if p), flush=True)


if __name__ == "__main__":
    main()
