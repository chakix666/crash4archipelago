"""Run with: python -I tests/test_mod_lua.py   (needs texluac / texlua; skipped without them)

The game mod's Lua: syntax, no undefined names (a moved helper or a typo would otherwise only fail in game), and a
load test with stand-ins for UE4SS. See tools/lua_check.py."""
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.exit(subprocess.run([sys.executable, os.path.join(ROOT, "tools", "lua_check.py")]).returncode)
