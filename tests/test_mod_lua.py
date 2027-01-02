"""Run with: python -I tests/test_mod_lua.py   (needs texluac / texlua; skipped without them)

The game mod's Lua: syntax, no undefined names (a moved helper or a typo would otherwise only fail in game), and a
load test with stand-ins for UE4SS. See tools/lua_check.py."""
import importlib.util
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHECKER = os.path.join(ROOT, "tools", "lua_check.py")
spec = importlib.util.spec_from_file_location("lua_check", CHECKER)
checker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checker)
last = "ok  : " + checker.LAST_CHECK + " (0)"
for code, lines, passes, what in ((0, ["ok  : x", last], True, "every check ok"),
                                  (0, ["FAIL: x", last], False, "a failed check, exit code 0"),
                                  (0, ["ok  : x"], False, "finish() forgotten"),
                                  (1, ["ok  : x", last], False, "an error")):
    if (checker.test_problem(code, lines) is None) != passes:
        print("FAIL: lua_check.py does not see it:", what)
        sys.exit(1)
sys.exit(subprocess.run([sys.executable, CHECKER]).returncode)
