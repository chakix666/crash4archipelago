"""Run with: python -I tests/test_real_ap.py [archipelago folder]   (or set C4_AP_DIR to the folder)

Runs the REAL Archipelago against this world: its own general tests (test/general), our world's Archipelago-style
tests (worlds/crash4/test) and a few real seeds
(tools/real_generate.py). Without an Archipelago folder it prints "skipped" and passes, so the normal test run still
works without an install; tests/test_ap_rules.py covers the same rules on the stand-in.

The folder is a copy of Archipelago's source (git clone https://github.com/ArchipelagoMW/Archipelago). Packages it
needs but this Python lacks can go in <folder>/_deps (put on PYTHONPATH). This copies worlds/crash4 into
<folder>/worlds/crash4, replacing what is there."""
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ap = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("C4_AP_DIR")
if not ap or not os.path.isfile(os.path.join(ap, "Generate.py")):
    print("skipped: no Archipelago folder (pass one, or set C4_AP_DIR)\n\nall good")
    sys.exit(0)
ap = os.path.abspath(ap)

target = os.path.join(ap, "worlds", "crash4")
shutil.rmtree(target, ignore_errors=True)
shutil.copytree(os.path.join(ROOT, "worlds", "crash4"), target, ignore=shutil.ignore_patterns("__pycache__"))
env = dict(os.environ, SKIP_REQUIREMENTS_UPDATE="1")
if os.path.isdir(os.path.join(ap, "_deps")):
    env["PYTHONPATH"] = os.path.join(ap, "_deps")


def check(cond, msg, detail=""):
    if not cond:
        print("FAIL:", msg)
        print(detail[-3000:])
        sys.exit(1)
    print("ok  :", msg)


# Archipelago's general tests. A test file that can't even load (a package missing in this Python, e.g. websockets
# for test_bounce) is not about our world: it is listed, not failed.
r = subprocess.run([sys.executable, "-m", "pytest", "test/general", "-q", "-p", "no:cacheprovider", "-rfE",
                    "--continue-on-collection-errors"], cwd=ap, env=env, capture_output=True, text=True,
                   stdin=subprocess.DEVNULL, timeout=1800)
out = r.stdout + r.stderr
summary = [l for l in out.splitlines() if " passed" in l or " failed" in l]
failed = [l for l in out.splitlines() if l.startswith(("FAILED", "SUBFAILED"))]
load_errors = [l for l in out.splitlines() if l.startswith("ERROR ")]
for l in load_errors:
    print("note: could not load (missing package?):", l[6:])
check(not failed and summary, f"Archipelago's general tests: {summary[-1] if summary else 'no result'}", out)

# our world's own Archipelago-style tests (worlds/crash4/test), run by Archipelago's pytest
r = subprocess.run([sys.executable, "-m", "pytest", "worlds/crash4/test", "-q", "-p", "no:cacheprovider", "-rfE"],
                   cwd=ap, env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=1800)
out = r.stdout + r.stderr
summary = [line for line in out.splitlines() if " passed" in line or " failed" in line]
check(r.returncode == 0 and summary, f"Crash 4 world tests: {summary[-1] if summary else 'no result'}", out)

r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "real_generate.py"), ap, "2"], cwd=ap, env=env,
                   capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=1800)
lines = [l for l in r.stdout.splitlines() if l.startswith(("ok", "FAIL"))]
for l in lines:
    print("   ", l)
check(r.returncode == 0, "real seeds (tools/real_generate.py, 2 per option set) all generate", r.stdout + r.stderr)
print("\nall good")
