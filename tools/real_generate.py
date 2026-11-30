"""Real Archipelago Generate.py runs for Crash 4: several option sets, N seeds each, two Crash 4 players per seed.

Needs a copy of Archipelago's source (git clone https://github.com/ArchipelagoMW/Archipelago) with this repo's
worlds/crash4 copied into its worlds/ folder, and Archipelago's requirements installed (or pure-Python copies of
schema and jellyfish on PYTHONPATH, see docs/ROADMAP.md "E2").

    python tools/real_generate.py <archipelago folder> [seeds per option set, default 5]

Also run Archipelago's own tests there:  python -m pytest test/general"""
import os, subprocess, sys, shutil, tempfile, yaml, time
AP = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else "Archipelago"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = yaml.safe_load(open(os.path.join(HERE, "examples", "Crash4_Player.yaml")))["Crash Bandicoot 4"]
SETS = {
    "example yaml (defaults-like)": {},
    "everything on, hard": {"include_nverted": True, "include_nsane": True, "relic_checks": "all",
                            "lock_strictness": "hard", "final_boss_requirement": "both",
                            "final_boss_gems": 120, "final_boss_relics": 30, "death_link": True},
    "clears only, nothing shuffled": {"include_gems": False, "include_tapes": False, "relic_checks": "none",
                                      "shuffle_dimensions": False, "shuffle_masks": False,
                                      "shuffle_characters": False, "lock_strictness": "none"},
    "classic locks, tapes heavy, strict curve": {"lock_scaling": "classic", "lock_weight_gems": 0,
                                                 "lock_weight_relics": 0, "lock_weight_tapes": 10,
                                                 "difficulty_curve": "strict", "trap_percentage": 100},
    "N. Sane relic locks": {"include_nsane": True, "lock_weight_gems": 0, "lock_weight_relics": 0,
                            "lock_weight_tapes": 0, "lock_weight_nsane": 10, "lock_strictness": "hard"},
    "gems+relics goal, no wumpa": {"include_wumpa_gems": False, "final_boss_requirement": "gems_and_relics",
                                   "final_boss_gems": 456, "final_boss_relics": 140, "relic_checks": "all",
                                   "include_nverted": True, "include_nsane": True},
}
seeds = int(sys.argv[2]) if len(sys.argv) > 2 else 5
env = dict(os.environ, SKIP_REQUIREMENTS_UPDATE="1")  # do not ask to install packages
if os.path.isdir(os.path.join(AP, "_deps")):  # pure-Python copies of missing packages
    env["PYTHONPATH"] = os.path.join(AP, "_deps")
fails = 0
for name, over in SETS.items():
    ok = 0
    for seed in range(1, seeds + 1):
        with tempfile.TemporaryDirectory() as tmp:
            pdir, out = os.path.join(tmp, "players"), os.path.join(tmp, "out")
            os.makedirs(pdir); os.makedirs(out)
            for i in (1, 2):
                opts = dict(BASE); opts.update(over)
                yaml.safe_dump({"name": f"Crash{i}", "game": "Crash Bandicoot 4", "Crash Bandicoot 4": opts},
                               open(os.path.join(pdir, f"p{i}.yaml"), "w"))
            r = subprocess.run([sys.executable, "Generate.py", "--player_files_path", pdir, "--outputpath", out,
                                "--seed", str(seed), "--spoiler", "1"], cwd=AP, env=env,
                               capture_output=True, text=True, timeout=120, stdin=subprocess.DEVNULL)
            zips = [f for f in os.listdir(out) if f.endswith(".zip")]
            if r.returncode == 0 and zips:
                ok += 1
            else:
                fails += 1
                print(f"FAIL {name} seed {seed}:\n" + (r.stdout + r.stderr)[-1500:])
    print(f"{'ok  ' if ok == seeds else 'FAIL'}: {name}: {ok}/{seeds} seeds generated")
sys.exit(1 if fails else 0)
