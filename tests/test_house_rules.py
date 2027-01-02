"""Run with: python -I tests/test_house_rules.py   (no Archipelago needed)

The project's own rules about the code, as far as a computer can check them. What they are and why: docs/DEVELOPMENT.md,
"House rules". A size limit is a question, not a verdict: "is this still one thing?". If it is, and splitting it would
make it harder to read, it goes into ALLOWED with the reason.
"""
import glob
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)
from measure import lua_functions, python_functions  # noqa: E402  (lines and decisions of every function)

FILE_LINES, FUNCTION_LINES, FUNCTION_DECISIONS = 1000, 100, 30
CLOSE = 0.9  # from this part of a limit on, a note says so (it does not fail)

# What may be over a limit: what it is -> (how much it may have, why). Not more of it without asking the owner.
OLD = "older than this rule; simplify it when it has to change next"
ALLOWED = {
    "mod/Crash4AP/scripts/level_panel.lua: Panel.level_line, decisions": (34, OLD),
    "mod/Crash4AP/scripts/locks.lua: Diag.check_state, decisions": (35, OLD),
    "mod/Crash4AP/scripts/locks.lua: Diag.lock_message, decisions": (48, OLD),
    "mod/Crash4AP/scripts/sync.lua: Sync.enforce, decisions": (39, OLD),
    "mod/Crash4AP/scripts/sync.lua: Sync.tick, decisions": (41, OLD),
    "mod/Crash4AP/scripts/ui_feed.lua: Feed.tick, decisions": (36, OLD),
    "mod/Crash4AP/scripts/ui_status.lua: Status.view, decisions": (34, OLD),
    "worlds/crash4/client.py": (1006, "older than this rule; split before the next feature goes into it"),
}
ALLOWED["mod/Crash4AP/debug_panel.py: run_window, lines"] = (
    194, "one window, laid out from top to bottom; every part shares the same widgets, and only developers see it")
GENERATED = ("mod/Crash4AP/scripts/generated_data.lua",)  # (written by a tool, nobody reads it from top to bottom)

CODE = ("mod/Crash4AP/*.py", "mod/Crash4AP/scripts/*.lua", "worlds/crash4/**/*.py", "tools/*.py", "tests/*.py",
        "tests/lua/*.lua")
TEXT = CODE + ("*.md", "docs/**/*.md", "worlds/crash4/docs/*.md", ".github/**/*.md", ".github/**/*.yml")

CHAT_LINK = re.compile(r"claude\.ai/(chat|code|share)/\w*[0-9a-f]{6}", re.I)
MONTH = "(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)"
STORY = re.compile(rf"\b20\d\d-\d\d-\d\d\b|\b\d{{1,2}} {MONTH}\b|\bCR-\d+\b|\b[ST]-\d\d\b|\b[Rr]ound \d")
# a whole step of the mod run with pcall, its answer not looked at: an error in it would be lost (U.guard itself is in
# util.lua, so that file is left out)
HIDDEN = re.compile(r"(?:^|\bthen|\bdo|\belse|[;)])\s*pcall\((?:[A-Z]\w*\.[\w.]+|[a-z_]\w*[,)])")


def files(patterns):
    found = {os.path.relpath(p, ROOT).replace(os.sep, "/")
             for pattern in patterns for p in glob.glob(os.path.join(ROOT, pattern), recursive=True)}
    return sorted(f for f in found if f not in GENERATED and "__pycache__" not in f)


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as f:
        return f.read()


def too_long(sizes, allowed):
    """sizes: [(name, how much, limit)]. Returns (too much, close to the limit, entries of `allowed` not needed)."""
    bad = [f"{name}: {lines}" for name, lines, limit in sizes if lines > allowed.get(name, (limit,))[0]]
    close = [f"{name}: {lines} of {limit}" for name, lines, limit in sizes if limit * CLOSE < lines <= limit]
    needed = {name for name, lines, limit in sizes if lines > limit}
    return bad, close, sorted(set(allowed) - needed)


def lines_with(pattern, names):
    return [f"{name}:{number}: {line.strip()[:90]}" for name in names
            for number, line in enumerate(read(name).splitlines(), 1) if pattern.search(line)]


def none(found, msg):
    check(not found, msg)
    for line in found:
        print("       ", line)


# ---- the checks themselves catch what they are for
sample = """local function a(x)
  for i = 1, 2 do if x and i then return "if" end end -- if
  return function() while x do x = x or 1 end end
end
function B.c(x) return x end
"""
check(sorted(lua_functions(sample)) == [("(a function inside a)", 1, 3), ("B.c", 1, 1), ("a", 4, 4)],
      "the lines and the decisions of Lua functions are counted")
check(list(python_functions("def f(x):\n    if x and 1:\n        return [y for y in x]\n")) == [("f", 3, 4)],
      "...and of Python ones")
check(too_long([("f", 11, 10), ("g", 12, 10), ("h", 10, 10), ("i", 5, 10)], {"g": (12, ""), "i": (20, "")})
      == (["f: 11"], ["h: 10 of 10"], ["i"]), "...too long, allowed, close to it, and an exception not needed")
check(all(HIDDEN.search(s) for s in
          ("  pcall(Diag.draw, AP)", "if x then pcall(AP.scan) end", "f(function() pcall(scan) end)",
           "function(self) pcall(f, self) end"))
      and not any(HIDDEN.search(s) for s in
                  ("local ok = pcall(Diag.draw)", "pcall(function() x:y() end)", "U.guard(Diag.draw)")),
      "...a step whose error would be lost")
check(all(STORY.search(s) for s in ("seen on 3 Dec", "(2026-12-01)", "CR-18", "S-04", "in round 3"))
      and not any(STORY.search(s) for s in ("RelicT1-3", "level 3-1", "the 10 may differ", "every 2 s")),
      "...the story of a change")
check(CHAT_LINK.search("https://claude.ai/code/" + "session_01abcdef99")
      and not CHAT_LINK.search("claude.ai/code/session_..."),
      "...a link to a chat")



def shared_names(scripts):
    """Problems with the shared table (Diag) of the mod. scripts: {file name: its text}. A name that several files use
    is in the list at the top of one file that sets it; a name of one file only lives in that file's own table."""
    code = {name: re.sub(r"--[^\n]*", "", text) for name, text in scripts.items()}
    used, is_set, listed, problems = {}, {}, {}, []
    for name, text in code.items():
        for word in set(re.findall(r"\b[Dd]iag\.(\w+)", text)):
            used.setdefault(word, set()).add(name)
        words = re.findall(r"function Diag\.(\w+)", text)
        for left in re.findall(r"((?:[\w.\[\]]+, *)*\b[\w.]+) = ", text):
            words += re.findall(r"\bDiag\.(\w+)(?![\w.\[])", left)
        for word in words:
            is_set.setdefault(word, set()).add(name)
        head = re.search(r"On\s+the\s+shared\s+table,\s+for\s+other\s+files: (.*?)\.\)",
                         re.sub(r"\n-- ", " ", scripts[name]), re.S)
        for word in re.findall(r"Diag\.(\w+)", head[1]) if head else ():
            listed.setdefault(word, set()).add(name)
            if name not in is_set.get(word, ()):
                problems.append(f"{name}: lists Diag.{word}, and does not set it")
    for word, names in sorted(used.items()):
        if "diag.lua" in is_set.get(word, ()):
            continue  # (the shared table's own file)
        if len(names) > 1 and len(listed.get(word, ())) != 1:
            problems.append(f"Diag.{word}: used by {', '.join(sorted(names))}, listed by "
                            f"{len(listed.get(word, ()))} files")
        if len(names) == 1 and (word in listed or re.search(rf"function Diag\.{word}\b", code[min(names)])):
            problems.append(f"Diag.{word}: only {min(names)} uses it: it belongs in that file's own table")
    return problems


TOP = "-- (On the shared table, for\n-- other files: %s.)\n"
check(not shared_names({"a.lua": TOP % "Diag.x, Diag.y" + "function Diag.x() end\nDiag.y, Z.n = 1, 2",
                        "b.lua": "Diag.x(Diag.y)"})
      and len(shared_names({"a.lua": "function Diag.x() end", "b.lua": "Diag.x()"})) == 1
      and len(shared_names({"a.lua": TOP % "Diag.x" + "function Diag.x() end", "b.lua": "Diag.y = 1"})) == 1
      and len(shared_names({"a.lua": "function Diag.x() Diag.x() end"})) == 1,
      "...the lists of shared names: right, one missing, one nobody else uses, one of a single file")

# a file name Windows cannot make: then nobody on Windows can check the project out
BAD_NAME = re.compile(r'[\\:*?"<>|]|[. ](?:/|$)|(?:^|/)(?:nul|con|aux|prn|com\d|lpt\d)(?:\.|/|$)', re.I)
check(all(BAD_NAME.search(s) for s in (".\\Crash4AP\\mod_info.txt", "a/nul", "docs/con.txt", "what?.md", "dir./x"))
      and not any(BAD_NAME.search(s) for s in (".github/workflows/tests.yml", "docs/console.md", "a/null.py")),
      "...a file name Windows cannot make")

# ---- the project
code = files(CODE)
sizes = [(name, len(read(name).splitlines()), FILE_LINES) for name in code]
for name in code:
    functions = lua_functions if name.endswith(".lua") else python_functions
    for function in functions(read(name)):
        sizes += [(f"{name}: {function.name}, lines", function.lines, FUNCTION_LINES),
                  (f"{name}: {function.name}, decisions", function.decisions, FUNCTION_DECISIONS)]
bad, close, unneeded = too_long(sizes, ALLOWED)
none(bad, f"no file over {FILE_LINES} lines, no function over {FUNCTION_LINES} lines or {FUNCTION_DECISIONS} decisions")
none(unneeded, "every exception in ALLOWED is still needed")
for line in close:
    print("note: close to the limit:", line)
none(lines_with(HIDDEN, [n for n in code if n.startswith("mod/") and n.endswith(".lua")
                          and not n.endswith("/util.lua")]),
     "the mod runs its steps with U.guard, which logs errors")
none(lines_with(re.compile(r"ExecuteWithDelay\("), [n for n in code if n.startswith("mod/") and n.endswith(".lua")
                                                     and not n.endswith("/util.lua")]),
     "the mod does a step later with U.later, which logs errors")
none(shared_names({os.path.basename(n): read(n) for n in code
                   if n.startswith("mod/Crash4AP/scripts/") and n.endswith(".lua")}),
     "the names several files of the mod share are listed at the top of the file they belong to")
none(lines_with(STORY, [n for n in code if n != "tests/test_house_rules.py"]),
     "no dates, review numbers or rounds in the code (they go into the branch file)")
none(lines_with(CHAT_LINK, files(TEXT)), "no link to a chat anywhere")
listed = subprocess.run(["git", "ls-files", "-z"], cwd=ROOT, capture_output=True)  # (no git: nothing to look at)
none([n for n in listed.stdout.decode("utf-8", "replace").split("\0") if n and BAD_NAME.search(n)],
     "every file in the project has a name that Windows can make")
roadmap = read("docs/ROADMAP.md")
none([b for b in files(("docs/branches/*.md",)) if os.path.basename(b) not in roadmap],
     "the roadmap links to every branch's file")

done()
