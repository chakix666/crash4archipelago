"""Run with: python -I tests/test_read_log.py   (no Archipelago needed)

tools/read_log.py: the errors and the slow steps of a game session."""
import importlib.util
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)

spec = importlib.util.spec_from_file_location("read_log", os.path.join(ROOT, "tools", "read_log.py"))
log = importlib.util.module_from_spec(spec)
spec.loader.exec_module(log)

DAY = "-".join(("2030", "01", "01"))
SESSION = [f"[{DAY} {time}] [Lua] [Crash4AP] {text}" for time, text in (
    ("10:00:00", "[game] game check: 30 of 30 game functions found"),
    ("10:00:10", "[newsave] game flow created: BP_GameFlow_MapCrash_C /L111/Maps/L111_MASTER.L111 | 1-1 unlocked=true"),
    ("10:00:11", "[slow] [items] panel drawn: 4 rows (255 ms in 9 steps)"),
    ("10:01:00", "[newsave] game flow created: LavaSPGameFlow /L078/Maps/L078_MASTER.L078 | 1-1 unlocked=true"),
    ("10:01:03", "[time] slow lookup by name: 89 ms (found) /Engine/Transient.X.UI_SP_HUD_Screen_PC_C_214"),
    ("10:03:00", "[slow] [time] background check took 319.0 ms (in a level) [level end 319]"),
    ("10:04:00", "[slow] [time] background check took 60.0 ms (in a level) [level end 59]"),
    ("10:04:01", "[time] feed redraw took 12 ms"),
    ("10:04:02", "[error] ui_feed.lua:12: attempt to index a nil value"),
    ("10:04:03", "[sync] wrote 3 changes into the save (0 failed, 0 not written)"),
    ("10:04:04", "received Gold Relic (Shipping Error)"),
    ("10:04:05", "[mapready] repeat pass at 8000 ms done"))]
for line in ("[effect] queue error, reset: x", "[journal] highlighted: error x", "[journal] list filled: error x",
             "cannot save lua_state.txt (the previous one is kept): x", "cannot write C:\\x: y", "poll error: x",
             "check 4941500 could not be written: will try again", "[sync] module not loaded: x"):
    check(log.WRONG.search(line), f"an error line is seen: {line[:60]}")
facts, errors, slow = log.read(["[" + DAY + " 09:59:59] [PS] Failed to find GMalloc", *SESSION])
check(list(errors) == ["[error] ui_feed.lua:12: attempt to index a nil value"],
      "only real errors count (not '0 failed', not the level Shipping Error, not UE4SS's own start)")
check([(s.ms, s.where) for s in slow] == [(255.0, "the map, loading"), (89.0, "level L078, loading"),
                                          (319.0, "level L078"), (60.0, "level L078")],
      "slow steps: how long, and where it was; quick ones and plain times are not listed")
text, wrong = log.report(SESSION)
rows = [line for line in text.splitlines() if " ms  " in line]
check(wrong and "319 ms  2x  10:03:00" in rows[0] and "255 ms" in rows[1],
      "the same step is one row with its worst time; what was felt in play comes before loading screens")
check("first lookup of UI_SP_HUD_Screen_PC (found)" in text, "a lookup is named after the kind of object")
check("game check" in text and log.report([])[1] is False, "the session's facts; an empty log has no errors")

done()
