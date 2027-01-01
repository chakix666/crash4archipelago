"""Real Archipelago Generate.py runs for Crash 4: several option sets, N seeds each, two Crash 4 players per seed.

Needs a copy of Archipelago's source (git clone https://github.com/ArchipelagoMW/Archipelago) with this repo's
worlds/crash4 copied into its worlds/ folder, and Archipelago's requirements installed (or pure-Python copies of
schema and jellyfish on PYTHONPATH; SKIP_REQUIREMENTS_UPDATE=1 stops Generate.py asking to install packages).

    python tools/real_generate.py <archipelago folder> [seeds per option set, default 5]

Also run Archipelago's own tests there:  python -m pytest test/general"""
import os, subprocess, sys, tempfile, yaml
AP = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else "Archipelago"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = yaml.safe_load(open(os.path.join(HERE, "examples", "Crash4_Player.yaml")))["Crash Bandicoot 4"]
# Option sets. "_other": also add one APQuest player (default options) to the multiworld.
SETS = {
    "example yaml (defaults)": {},
    "preset Easy": {"difficulty_curve": "easy", "final_boss_keys_needed": 3, "relic_checks": "sapphire",
                    "include_nsane": False, "include_nverted": False, "trap_percentage": 5},
    "preset Hard": {"difficulty_curve": "off", "final_boss_keys_needed": 5, "relic_checks": "sapphire_gold_platinum",
                    "include_nsane": True, "include_nverted": False, "trap_percentage": 15},
    "preset Extreme": {"difficulty_curve": "off", "final_boss_keys_needed": 6, "relic_checks": "all",
                       "include_nsane": True, "include_nverted": True, "trap_percentage": 20, "death_link": True},
    "open dimensions, tapes off": {"dimension_passes": "open", "include_tapes": False},
    "clears only, no locks": {"include_gems": False, "include_tapes": False, "relic_checks": "none",
                              "level_locks": False},
    "20 of 20 keys, 100% traps": {"final_boss_keys": 20, "final_boss_keys_needed": 20, "trap_percentage": 100},
    "tapes only": {"include_gems": False, "relic_checks": "none"},
    "defaults + APQuest": {"_other": True},
    "N. Verted + APQuest": {"include_nverted": True, "_other": True},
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
            changes = {k: v for k, v in over.items() if k != "_other"}
            if "_other" in over:
                yaml.safe_dump({"name": "Quester", "game": "APQuest", "APQuest": {}},
                               open(os.path.join(pdir, "q.yaml"), "w"))
            for i in (1, 2):
                opts = dict(BASE); opts.update(changes)
                yaml.safe_dump({"name": f"Crash{i}", "game": "Crash Bandicoot 4", "Crash Bandicoot 4": opts},
                               open(os.path.join(pdir, f"p{i}.yaml"), "w"))
            r = subprocess.run([sys.executable, "Generate.py", "--player_files_path", pdir, "--outputpath", out,
                                "--seed", str(seed), "--spoiler", "1"], cwd=AP, env=env,
                               capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL)
            zips = [f for f in os.listdir(out) if f.endswith(".zip")]
            if r.returncode == 0 and zips:
                ok += 1
            else:
                fails += 1
                print(f"FAIL {name} seed {seed}:\n" + (r.stdout + r.stderr)[-1500:])
    print(f"{'ok  ' if ok == seeds else 'FAIL'}: {name}: {ok}/{seeds} seeds generated")
sys.exit(1 if fails else 0)
