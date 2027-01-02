"""What does the mod do differently from before?   Run: python tools/compare_visit.py [version] [--all]

Plays one scripted visit (tests/lua/visit.lua: the map, locked spots, two level starts, a new save) twice, on stand-ins
for the game: once with the mod of `version` (a tag, a branch or a commit; "main" when none is given) and once with the
mod as it is now. Then it shows the steps that are not the same: "-" only before, "+" only now.

It does not decide whether a difference is right. Nothing different: the change was pure tidying, as far as the visit
goes. Something different: every line of it should be something the change was meant to do.
Exit code: 0 the same, 1 different, 2 it could not run.
"""
import argparse
import difflib
import io
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS = "mod/Crash4AP/scripts"
LUA_TESTS = os.path.join(ROOT, "tests", "lua")
SHOWN = 60  # lines of differences shown for one visit (--all shows every one)


def find_lua():
    return shutil.which("texlua") or shutil.which("lua") or shutil.which("lua5.4")


def output(lua, scripts, save):
    """Everything one visit prints."""
    with tempfile.TemporaryDirectory() as tmp:
        res = subprocess.run([lua, os.path.join(LUA_TESTS, "visit.lua"), scripts, LUA_TESTS, save],
                             capture_output=True, text=True, encoding="utf-8", errors="replace", cwd=tmp)
    if res.returncode != 0:
        raise RuntimeError(f"the visit stopped: {(res.stderr or res.stdout)[-800:]}")
    return res.stdout


def play(lua, scripts, save):
    """(the steps, {"chapter|what": how many searches}) of one visit."""
    steps, searches = [], {}
    for line in output(lua, scripts, save).splitlines():
        if line.startswith("STEP "):  # (without what changes on every run or with every moved line)
            steps.append(re.sub(r"0x[0-9a-fA-F]+", "0x...", re.sub(r"[^\s'\"]*?(\w+\.lua):\d+", r"\1", line[5:])))
        elif line.startswith("SEARCH "):
            chapter, count, what = line[7:].split("|", 2)
            searches[f"{chapter}|{what}"] = int(count)
    return steps, searches


def old_scripts(version, folder):
    """The mod's scripts as they were in `version`, from git."""
    packed = subprocess.run(["git", "archive", version, SCRIPTS], cwd=ROOT, capture_output=True)
    if packed.returncode != 0:
        raise RuntimeError(f"git does not know {version!r}: {packed.stderr.decode(errors='replace').strip()}")
    with tarfile.open(fileobj=io.BytesIO(packed.stdout)) as tar:
        tar.extractall(folder, filter="data")
    return os.path.join(folder, *SCRIPTS.split("/"))


def differences(before, now):
    """The lines that differ, each block under the chapter of the visit it is in."""
    out, blocks = [], difflib.SequenceMatcher(None, before, now, autojunk=False).get_opcodes()
    for kind, a, b, c, d in blocks:
        if kind == "equal":
            continue
        chapter = next((s for s in reversed(now[:c + 1]) if s.startswith("== ")), "== (start)")
        out += [chapter] + ["  - " + s for s in before[a:b]] + ["  + " + s for s in now[c:d]]
    return out


def main() -> int:
    ask = argparse.ArgumentParser(description="What does the mod do differently from before?")
    ask.add_argument("version", nargs="?", default="main", help="a tag, branch or commit (default: main)")
    ask.add_argument("--all", action="store_true", help="show every difference")
    args = ask.parse_args()
    lua = find_lua()
    if not lua:
        print("needs texlua or lua")
        return 2
    same = True
    with tempfile.TemporaryDirectory() as tmp:
        try:
            old = old_scripts(args.version, tmp)
            for save in ("old save", "new save"):
                before, searches_before = play(lua, old, save)
                now, searches = play(lua, os.path.join(ROOT, *SCRIPTS.split("/")), save)
                found = differences(before, now)
                found += [f"searches of the whole game, {key.replace('|', ': ')}: {searches_before.get(key, 0)} -> "
                          f"{searches.get(key, 0)}" for key in sorted(set(searches_before) | set(searches))
                          if searches_before.get(key, 0) != searches.get(key, 0)]
                print(f"{save}: {len(before)} steps with {args.version}, {len(now)} now: "
                      f"{'the same' if not found else 'DIFFERENT'}")
                print("\n".join(found if args.all else found[:SHOWN]))
                if len(found) > SHOWN and not args.all:
                    print(f"... and {len(found) - SHOWN} more lines (--all shows them)")
                same = same and not found
        except RuntimeError as e:
            print(e)
            return 2
    return 0 if same else 1


if __name__ == "__main__":
    sys.exit(main())
