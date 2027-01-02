"""Check the game mod's Lua files without the game.   Run: python tools/lua_check.py

1. Syntax of every file (texluac -p).
2. UNDEFINED NAMES: every global name a file uses (read from texluac's bytecode listing: GETTABUP/SETTABUP on _ENV)
   must be a Lua built-in or a UE4SS function. In Lua a name that is not a local is silently a global, so a helper
   that was moved to another file, or a typo, does not fail when the file loads: it fails in game, only when that
   line runs. This catches it here instead.
3. LOAD TESTS: each tests/lua/load_*.lua loads the whole mod with stand-ins for UE4SS (tests/lua/standins.lua), runs its
   set-up, and tests one part of it. Each file runs in its own Lua, so no test can lean on another file's leftovers.

Exit code 1 on any problem.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = os.path.join(ROOT, "mod", "Crash4AP", "scripts")
LUA_TESTS = os.path.join(ROOT, "tests", "lua")
LAST_CHECK = "no deleted game object was touched"  # the last line of finish() in tests/lua/standins.lua

LUA_BUILTINS = {
    "assert", "collectgarbage", "dofile", "error", "getmetatable", "ipairs", "load", "loadfile", "next", "pairs",
    "pcall", "print", "rawequal", "rawget", "rawlen", "rawset", "require", "select", "setmetatable", "tonumber",
    "tostring", "type", "xpcall", "_G", "_VERSION",
    "coroutine", "debug", "io", "math", "os", "package", "string", "table", "utf8",
}
# UE4SS Lua API used by the mod (https://docs.ue4ss.com/lua-api.html)
UE4SS_API = {
    "RegisterHook", "UnregisterHook", "NotifyOnNewObject", "FindFirstOf", "FindAllOf", "FindObject",
    "StaticFindObject", "StaticConstructObject", "ForEachUObject", "ExecuteInGameThread", "ExecuteWithDelay",
    "ExecuteAsync", "LoopAsync", "RegisterKeyBind", "IsKeyBindRegistered", "Key", "ModifierKey", "FName", "FText",
    "FString", "RegisterConsoleCommandHandler", "RegisterCustomEvent", "LoadAsset", "UEHelpers",
}
ALLOWED = LUA_BUILTINS | UE4SS_API
_NAME = re.compile(r'[GS]ETTABUP.*_ENV "([A-Za-z_][A-Za-z0-9_]*)"')


def luac() -> str:
    exe = shutil.which("texluac") or shutil.which("luac") or shutil.which("luac5.3") or shutil.which("luac5.4")
    if not exe:
        print("skipped: no texluac / luac found")
        # the GitHub checks set C4_REQUIRE_LUA: no skipping there
        sys.exit(1 if os.environ.get("C4_REQUIRE_LUA") else 0)
    return exe


def globals_used(exe: str, path: str):
    """{name: [line numbers]} of the global names a Lua file reads or writes."""
    with tempfile.TemporaryDirectory() as tmp:
        res = subprocess.run([exe, "-l", "-o", os.path.join(tmp, "out"), path], capture_output=True, text=True)
    if res.returncode != 0:
        raise SyntaxError(res.stderr.strip())
    out = {}
    for line in res.stdout.splitlines():
        m = _NAME.search(line)
        if m:
            ln = re.search(r"\[(\d+)\]", line)
            out.setdefault(m.group(1), []).append(int(ln.group(1)) if ln else 0)
    return out


def test_problem(code, lines):
    """Why a load test did not pass (None: it did). Its exit code alone is not enough: a file that forgets finish()
    ends with 0, whatever failed in it."""
    if any(line.startswith("FAIL") for line in lines):
        return "a check failed"
    if not any(LAST_CHECK in line for line in lines):
        return "it did not get to finish() at its end"
    return f"exit code {code}" if code else None


def main() -> int:
    exe = luac()
    problems = 0
    files = sorted(f for f in os.listdir(SCRIPTS) if f.endswith(".lua"))
    for name in files:
        path = os.path.join(SCRIPTS, name)
        try:
            used = globals_used(exe, path)
        except SyntaxError as e:
            print(f"FAIL: {name}: syntax error: {e}")
            problems += 1
            continue
        bad = {g: lines for g, lines in used.items() if g not in ALLOWED}
        if bad:
            problems += 1
            for g, lines in sorted(bad.items()):
                print(f"FAIL: {name}: undefined name '{g}' used on line(s) {sorted(set(lines))[:8]}")
        else:
            print(f"ok  : {name}: syntax, and every name it uses is defined ({len(used)} built-in / UE4SS names)")
    lua = shutil.which("texlua") or shutil.which("lua") or shutil.which("lua5.4")
    if not lua and os.environ.get("C4_REQUIRE_LUA"):
        print("FAIL: no Lua interpreter for the load test (C4_REQUIRE_LUA is set)")
        problems += 1
    if lua:
        # run in a temporary folder: main.lua writes files next to "." when there is no LOCALAPPDATA (Linux), and a
        # file named ".\\Crash4AP\\mod_info.txt" once ended up in the repository that way
        for test in sorted(f for f in os.listdir(LUA_TESTS) if f.startswith("load_") and f.endswith(".lua")):
            with tempfile.TemporaryDirectory() as tmp:
                res = subprocess.run([lua, os.path.join(LUA_TESTS, test), SCRIPTS, LUA_TESTS],
                                     capture_output=True, text=True, cwd=tmp)
            print(f"-- {test}")
            lines = [line for line in res.stdout.splitlines() if line.startswith(("ok", "FAIL"))]
            print("\n".join(lines))
            why = test_problem(res.returncode, lines)
            if why:
                print(res.stderr[-3000:])
                print(f"FAIL: {test}: {why}")
                problems += 1
    print("\nall good" if problems == 0 else f"\n{problems} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
