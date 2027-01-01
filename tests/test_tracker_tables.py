"""Run with: python -I tests/test_tracker_tables.py

The Tracker (mod/Crash4AP/scripts/journal.lua) has three tables of its own, as the game shows them: which levels each
dimension lists, which map folder a level loads, and the characters drawn beside its name. They must agree with the
project's level data (worlds/crash4/data.py, docs/GAME_DATA.md)."""
import importlib.util
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402

spec = importlib.util.spec_from_file_location("data", os.path.join(ROOT, "worlds", "crash4", "data.py"))
data = importlib.util.module_from_spec(spec)
sys.modules["data"] = data
spec.loader.exec_module(data)


def read(*path):
    with open(os.path.join(ROOT, *path), encoding="utf-8") as f:
        return f.read()


journal = read("mod", "Crash4AP", "scripts", "journal.lua")


def table(name):
    """The text of `Journal.<name> = { ... }` (up to the closing brace at the start of a line)."""
    return re.search(rf"^Journal\.{name} = \{{\n(.*?)^\}}", journal, re.S | re.M).group(1)


entries = re.compile(r'\["([^"]+)"\] = \{([^}]*)\}')
keys = {data.GAME_KEYS[level.name]: level.name for level in data.LEVELS}

world = {d: re.findall(r'"([^"]+)"', rows) for d, rows in entries.findall(table("WORLD"))}
listed = [key for rows in world.values() for key in rows]
check(sorted(listed) == sorted(keys), "every level is in exactly one dimension's list")
check(all(key.split("-")[0] == d for d, rows in world.items() for key in rows), "...in its own dimension's")

folder = dict(re.findall(r'\["([^"]+)"\] = "(L\d+)"', table("FOLDER")))
check(set(folder) == set(keys), "every level has its map folder")
documented = {}
for name, levels in re.findall(r"^\| (?:Boss/)?(L\d+) \| ([^|]*) \|$", read("docs", "GAME_DATA.md"), re.M):
    for key in re.findall(r"\b(\d+-(?:\d+B?|BOSS)) ", levels):
        documented[key] = name
wrong = {key: (folder[key], documented.get(key)) for key in folder if folder[key] != documented.get(key)}
check(not wrong, f"...the one in docs/GAME_DATA.md {wrong or ''}")

drawn = {keys[key]: set(re.findall(r'"([^"]+)"', who)) for key, who in entries.findall(table("PICTURES"))}
icon = {"Dingodile": "Dingo"}
needed = {level: {icon.get(c, c) for c in who} for level, who in data.LEVEL_CHARACTER_REQUIREMENTS.items()}
wrong = {level for level in set(drawn) | set(needed) if drawn.get(level, set()) - {"Crash"} != needed.get(level, set())}
check(not wrong, f"the characters beside a level's name are the ones it needs {wrong or ''}")

done()
