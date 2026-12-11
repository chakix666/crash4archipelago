"""Bug reports (worlds/crash4/report.py, Branch 3 item 6): what goes into the zip, and what never does."""
import importlib.util
import os
import shutil
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("report", os.path.join(ROOT, "worlds", "crash4", "report.py"))
report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(report)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


tmp = tempfile.mkdtemp(prefix="c4ap_report_")
try:
    root = os.path.join(tmp, "Crash4AP")
    seed = os.path.join(root, "seed_1")
    game = os.path.join(tmp, "Win64")
    mods = os.path.join(game, "Mods", "Crash4AP", "scripts")
    write(os.path.join(mods, "main.lua"), "-- main\n")
    write(os.path.join(mods, "sync.lua"), "-- sync\n")
    write(os.path.join(mods, "notes.txt"), "not a script\n")
    write(os.path.join(game, "UE4SS.log"), "game log of this session\n")
    write(os.path.join(root, "mod_info.txt"),
          f"MOD_DIR {mods}\nUE4SS_LOG {os.path.join(game, 'UE4SS.log')}\n")
    write(os.path.join(root, "last_connect.txt"), "SERVER localhost:38281\nSLOT Chaki\nPASSWORD hunter2\n")
    write(os.path.join(root, "connect.txt"), "SERVER x\nSLOT y\nPASSWORD secret\n")
    write(os.path.join(root, "status.txt"), "STATE connected\n")
    for name in ("slot_data.lua", "inbox.txt", "outbox.txt", "lua_state.txt"):
        write(os.path.join(seed, name), name + "\n")
    client_log = os.path.join(tmp, "logs", "Crash Bandicoot 4 Client_2026.txt")
    write(client_log, "client log\n")

    check(report.read_mod_info(root).get("UE4SS_LOG", "").endswith("UE4SS.log"), "mod_info.txt is read")
    check(report.without_password("SERVER a\nSLOT b\nPASSWORD c\n") == "SERVER a\nSLOT b\n",
          "last_connect.txt loses its PASSWORD line, keeps server and slot")

    # the game closes: its log is kept as UE4SS.previous.log
    kept = report.keep_previous_log(root)
    check(kept and open(kept).read() == "game log of this session\n", "the game's log is copied when the game closes")
    write(os.path.join(game, "UE4SS.log"), "game log after a restart\n")

    path = report.build_report(root, seed, client_log, "  N. Verted did not open  ",
                               {"Crash 4 apworld build": "test", "Slot": "Chaki"}, now=1797000000)
    check(os.path.basename(path).startswith("Crash4AP_report_") and path.endswith(".zip")
          and os.path.dirname(path) == os.path.join(root, "reports"), "the zip is saved in <bridge>/reports")
    with zipfile.ZipFile(path) as z:
        names = set(z.namelist())
        text = {n: z.read(n).decode("utf-8") for n in names}
    for want in ("report.txt", "UE4SS.log", "UE4SS.previous.log", "client.log", "seed/slot_data.lua",
                 "seed/inbox.txt", "seed/outbox.txt", "seed/lua_state.txt", "bridge/status.txt",
                 "bridge/last_connect.txt", "bridge/mod_info.txt"):
        check(want in names, "in the report: " + want)
    check(text["UE4SS.log"] == "game log after a restart\n"
          and text["UE4SS.previous.log"] == "game log of this session\n",
          "this session's log and the one before (after a restart)")
    all_text = "\n".join(text.values())
    check("hunter2" not in all_text and "secret" not in all_text and not any("connect.txt" == n.split("/")[-1]
          for n in names), "never in the report: the password (last_connect.txt cleaned, connect.txt left out)")
    check("SLOT Chaki" in text["bridge/last_connect.txt"], "...the server and slot stay")
    rep = text["report.txt"]
    check("Note from the player: N. Verted did not open" in rep and "Crash 4 apworld build: test" in rep,
          "report.txt: the note and the facts")
    check("main.lua 8 " in rep and "sync.lua 8 " in rep and "notes.txt" not in rep.split("Files in this report")[0],
          "report.txt: a fingerprint of every mod script (name, size, hash), not other files")
    check(report.mod_fingerprint(None)[0].startswith("(mod folder not known"), "no mod_info.txt: said so")

    # a report with nothing known yet (no game started, not logged in) still works
    bare = os.path.join(tmp, "Bare")
    os.makedirs(bare)
    with zipfile.ZipFile(report.build_report(bare, None, None, "", {}, now=1797000001)) as z:
        check(z.namelist() == ["report.txt"] and "Note from the player: (none)" in z.read("report.txt").decode(),
              "nothing known yet: a report with report.txt only")
    check(report.keep_previous_log(bare) is None, "no game log known: nothing copied, no error")
finally:
    shutil.rmtree(tmp, ignore_errors=True)
done()
