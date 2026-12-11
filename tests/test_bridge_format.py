"""Run with: python -I tests/test_bridge_format.py   (needs texlua for the Lua round trip)"""
import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("bf", os.path.join(ROOT, "worlds", "crash4", "bridge_format.py"))
bf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bf)


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)


check(bf.to_lua(True) == "true" and bf.to_lua(0) == "0", "bools and ints")
check(bf.to_lua('a"b\\c') == '"a\\"b\\\\c"', "strings are escaped")
check(bf.to_lua({}) == "{}", "empty table")

sample = {
    "relic_checks": 2, "include_nverted": False, "death_link": True,
    "locks": {"1-2": {"mask": "Ika-Ika", "gems": 20}, "end": {"x": 1}},
    "list": ["a", 1, None],
}
text = bf.slot_data_file(sample, "S1", 3)
lua = shutil.which("texlua") or shutil.which("lua") or shutil.which("lua5.4")
if not lua:
    if os.environ.get("C4_REQUIRE_LUA"):  # set by the GitHub checks: there a missing Lua is an error
        check(False, "no Lua interpreter found (C4_REQUIRE_LUA is set)")
    print("skip: no Lua interpreter, round trip not tested")
else:
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "slot_data.lua")
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        script = os.path.join(d, "read.lua")
        with open(script, "w", encoding="utf-8") as f:
            f.write('local t = dofile(arg[1])\n'
                    'print(t.relic_checks, t.include_nverted, t.death_link, t.locks["1-2"].mask,'
                    ' t.locks["1-2"].gems, t.locks["end"].x, t.list[1], t.list[2])\n')
        out = subprocess.run([lua, script, path], capture_output=True, text=True)
        check(out.returncode == 0, "Lua loads the file " + out.stderr.strip())
        check(out.stdout.split() == ["2", "false", "true", "Ika-Ika", "20", "1", "a", "1"],
              "values survive the round trip: " + out.stdout.strip())
done()
