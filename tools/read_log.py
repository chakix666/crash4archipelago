"""What went wrong and what was slow in a game session?   Run: python tools/read_log.py [UE4SS.log or a bug report zip]

Without a file: the log of the last time the game ran on this computer. Shows:
  1. which versions ran;
  2. ERRORS: everything the mod or UE4SS reported as gone wrong;
  3. SLOW: what took long on the game thread (that is a stutter), the worst first, and where it was felt. Behind a
     loading screen nobody notices it, so those are marked "loading".
The log of a player has only steps of 50 ms or more; in developer mode it has every one (docs/DEVELOPMENT.md).
Exit code: 1 when there are errors, 2 without a log.
"""
import argparse
import os
import re
import sys
import zipfile
from datetime import datetime
from typing import Dict, List, NamedTuple, Optional

LINE = re.compile(r"^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)[.\d]*\] \[Lua\] (?:\[Crash4AP\] )?(.*)$")
COST = (re.compile(r"took ([\d.]+) ms"), re.compile(r" in ([\d.]+) ms"), re.compile(r"\(([\d.]+) ms"),
        re.compile(r"by name: ([\d.]+) ms"))
WRONG = re.compile(r"\[error\]|FAILED|could NOT|\b[Ee]rror: |\berror\b|(?<!0 )\bfailed\b|\bcannot (?:save|write)\b"
                   r"|could not be (?:written|read|put)|not loaded|stack traceback")
LOADING_S = 10  # this long after a level or the map was made, the loading screen is usually still up
SLOW_MS = 30    # less than this is not listed (at 60 pictures a second, one lasts 17 ms)


class Slow(NamedTuple):
    ms: float
    when: str
    where: str
    text: str


def place(text: str) -> Optional[str]:
    """Where the game goes, from the line the mod writes for every new "game flow"."""
    made = re.search(r"game flow created: (\w+) /(\w+)/", text)
    if not made:
        return None
    kind, folder = made.groups()
    return "the map" if "Map" in kind else "a menu" if "Menu" in kind else f"level {folder}"


def cost(text: str) -> float:
    return max((float(found) for pattern in COST for found in pattern.findall(text)), default=0.0)


def kind_of(text: str) -> str:
    """The same step at another time has other numbers, and another name of the same kind of object."""
    lookup = re.search(r"slow lookup by name: [\d.]+ ms \((.*?)\).*?([^.:/ ]+)$", text)
    if lookup:
        return f"first lookup of {re.sub(r'(_C)?_?[0-9]+$', '', lookup.group(2))} ({lookup.group(1)})"
    return re.sub(r"[\d.]+", "N", re.sub(r"\[(slow|time)\] ", "", text))


def read(lines) -> "tuple[List[str], Dict[str, int], List[Slow]]":
    """(facts about the session, {error: how often}, the slow steps)"""
    facts, errors, slow = [], {}, []
    where, since = "start-up", None
    for line in lines:
        m = LINE.match(line.rstrip("\r\n"))
        if not m:
            continue
        when, text = datetime.strptime(m.group(1), "%Y-%m-%d %H:%M:%S"), m.group(2)
        if place(text):
            where, since = place(text), when
        if re.match(r"\[status\] versions|\[game\] game check|\[dev\]", text):
            facts.append(text)
        if WRONG.search(text):
            errors[text] = errors.get(text, 0) + 1
        ms = cost(text)
        if ms >= SLOW_MS:
            loading = since is None or (when - since).total_seconds() < LOADING_S
            slow.append(Slow(ms, when.strftime("%H:%M:%S"), where + (", loading" if loading else ""), text))
    return facts, errors, slow


def report(lines, most: int = 15) -> "tuple[str, bool]":
    """(the text to show, were there errors?)"""
    facts, errors, slow = read(lines)
    out = facts or ["(no version line: the mod is older than 1.0.4, or the client did not run)"]
    out += ["", f"ERRORS: {sum(errors.values()) or 'none'}"]
    out += [f"  {count}x {text[:220]}" for text, count in errors.items()]
    kinds: Dict[str, List[Slow]] = {}
    for step in slow:
        kinds.setdefault(kind_of(step.text), []).append(step)
    ranked = sorted(kinds.items(), key=lambda k: (all("loading" in s.where for s in k[1]), -max(s.ms for s in k[1])))
    out += ["", f"SLOW ({SLOW_MS} ms or more): {len(slow) or 'none'}"]
    for kind, steps in ranked[:most]:
        worst = max((s for s in steps), key=lambda s: ("loading" not in s.where, s.ms))
        out.append(f"  {worst.ms:4.0f} ms  {len(steps)}x  {worst.when}  {worst.where:22}  {kind[:110]}")
    if len(ranked) > most:
        out.append(f"  ... and {len(ranked) - most} more kinds")
    return "\n".join(out), bool(errors)


def default_log() -> Optional[str]:
    """The log named in mod_info.txt, which the mod writes at every start of the game."""
    base = os.environ.get("LOCALAPPDATA") or os.path.join(os.path.expanduser("~"), "AppData", "Local")
    try:
        with open(os.path.join(base, "Crash4AP", "mod_info.txt"), encoding="utf-8") as f:
            return next((line[10:].strip() for line in f if line.startswith("UE4SS_LOG ")), None)
    except OSError:
        return None


def lines_of(path: str) -> List[str]:
    if zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as z:
            return z.read("UE4SS.log").decode("utf-8", "replace").splitlines()
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read().splitlines()


def main() -> int:
    ask = argparse.ArgumentParser(description="What went wrong and what was slow in a game session?")
    ask.add_argument("log", nargs="?", help="UE4SS.log or a bug report zip (default: this computer's last game)")
    path = ask.parse_args().log or default_log()
    if not path or not os.path.isfile(path):
        print("no log found: give its path")
        return 2
    text, wrong = report(lines_of(path))
    print(text)
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
