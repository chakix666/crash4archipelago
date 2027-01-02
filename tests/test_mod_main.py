"""Run with: python -I tests/test_mod_main.py   (needs texlua or lua; skipped without one)

Runs the game mod's real main.lua (bridge, held checks, GOAL, saved effects) under plain Lua with stand-ins for the
UE4SS functions. See tests/lua/test_main.lua."""
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
lua = shutil.which("texlua") or shutil.which("lua") or shutil.which("lua5.4")
if not lua:
    print("skipped: no texlua / lua found")
    sys.exit(1 if os.environ.get("C4_REQUIRE_LUA") else 0)  # the GitHub checks set C4_REQUIRE_LUA: no skipping there
with tempfile.TemporaryDirectory() as tmp:
    res = subprocess.run([lua, os.path.join(ROOT, "tests", "lua", "test_main.lua"),
                          os.path.join(ROOT, "mod", "Crash4AP", "scripts"), tmp + os.sep],
                         capture_output=True, text=True, cwd=tmp)  # (a temporary folder: nothing lands in the repo)
lines = [line for line in res.stdout.splitlines() if line.startswith(("ok", "FAIL"))]
print("\n".join(lines))
if res.returncode != 0 or not lines or any(line.startswith("FAIL") for line in lines):
    print(res.stderr[-2000:])
    print("FAIL: mod main.lua tests")
    sys.exit(1)
print("\nall good")
