"""Bug reports (worlds/crash4/report.py): what goes into the zip, and what never does."""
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
    # newline="": the file gets exactly these bytes (on Windows "\n" would become "\r\n" and change sizes and
    # contents)
    with open(path, "w", encoding="utf-8", newline="") as f:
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
    write(os.path.join(game, "UE4SS.log"), "game log of this session\n")  # (the next one has the password in it)
    write(os.path.join(root, "mod_info.txt"),
          f"MOD_DIR {mods}\nUE4SS_LOG {os.path.join(game, 'UE4SS.log')}\n")
    # (a slot link pasted as the server carries the password in the address)
    write(os.path.join(root, "last_connect.txt"),
          "SERVER archipelago://Chaki:hunter2@localhost:38281\nSLOT Chaki\nPASSWORD hunter2\n")
    write(os.path.join(root, "connect.txt"), "SERVER x\nSLOT y\nPASSWORD secret\n")
    write(os.path.join(root, "status.txt"), "STATE connected\nSERVER ws://Chaki:hunter2@localhost:38281\n")
    for name in ("slot_data.lua", "inbox.txt", "outbox.txt", "lua_state.txt"):
        write(os.path.join(seed, name), name + "\n")
    client_log = os.path.join(tmp, "logs", "Crash Bandicoot 4 Client_2026.txt")
    # a link pasted into the F1 box ends up in the logs too (older builds wrote it there): with and without "://"
    write(client_log, "client log\nConnecting to Archipelago server at ws://Chaki:hunter2@localhost:38281\n")
    write(os.path.join(seed, "feed.txt"), "1|white|Connecting to Chaki:hunter2@localhost:38281 as Chaki...\n")

    check(report.read_mod_info(root).get("UE4SS_LOG", "").endswith("UE4SS.log"), "mod_info.txt is read")
    check(report.without_password("SERVER a\nSLOT b\nPASSWORD c\n") == "SERVER a\nSLOT b\n",
          "last_connect.txt loses its PASSWORD line, keeps server and slot")
    awl = report.address_without_login
    check(awl("ws://S:p@h:1") == "ws://h:1" and awl("S:p@h:1") == "h:1" and awl("h:1") == "h:1"
          and awl("[::1]:38281") == "[::1]:38281" and awl(None) == "" and awl("") == ""
          and awl("archipelago://S:p@ss@archipelago.gg:38281") == "archipelago://archipelago.gg:38281",
          "a login in a server address is taken out (with or without a scheme; an @ in the password too)")

    # the game closes: its log is kept as UE4SS.previous.log
    kept = report.keep_previous_log(root)
    check(kept and open(kept).read() == "game log of this session\n", "the game's log is copied when the game closes")
    write(os.path.join(game, "UE4SS.log"), "game log after a restart\n[cbox] request for Chaki at "
          "archipelago://Chaki:hunter2@localhost:38281 written\nthe password is hunter2, hunter22 is not\n")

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
    check(text["UE4SS.log"].startswith("game log after a restart\n")
          and text["UE4SS.previous.log"] == "game log of this session\n",
          "this session's log and the one before (after a restart)")
    all_text = "\n".join(text.values())
    check("hunter2" not in all_text.replace("hunter22", "") and "secret" not in all_text
          and not any("connect.txt" == n.split("/")[-1] for n in names),
          "never in the report: the password (last_connect.txt cleaned, connect.txt left out)")
    check("archipelago://localhost:38281 written" in text["UE4SS.log"]
          and "the password is (password), hunter22 is not" in text["UE4SS.log"]
          and text["client.log"].endswith("at ws://localhost:38281\n")
          and text["seed/feed.txt"] == "1|white|Connecting to localhost:38281 as Chaki...\n",
          "...the logs and the feed keep everything else")
    check(report.without_secrets(b"[12:30:01] a: b@c, None 123", ("None", "123")) == b"[12:30:01] a: b@c, None 123",
          "...ordinary lines stay as they are; no password (\"None\") or a very short one is not searched for")
    check("SLOT Chaki" in text["bridge/last_connect.txt"], "...the server and slot stay")
    check("SERVER archipelago://localhost:38281" in text["bridge/last_connect.txt"]
          and "SERVER ws://localhost:38281" in text["bridge/status.txt"],
          "...a login in a SERVER line is taken out (last_connect.txt and status.txt)")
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

    # two reports in the same second are two files, each with its own note
    p1 = report.build_report(bare, None, None, "first", {}, now=1797000100)
    p2 = report.build_report(bare, None, None, "second", {}, now=1797000100)
    with zipfile.ZipFile(p1) as z1, zipfile.ZipFile(p2) as z2:
        notes = (z1.read("report.txt").decode(), z2.read("report.txt").decode())
    check(p1 != p2 and "first" in notes[0] and "second" in notes[1] and p2.endswith("_2.zip"),
          "two reports in the same second: two zips (the second gets _2), neither written over")

    # the previous game log is copied in pieces, whole; a failed copy keeps the old one
    big = os.path.join(game, "UE4SS.log")
    with open(big, "wb") as f:
        f.write(b"x" * (3 * 1024 * 1024 + 5))
    kept = report.keep_previous_log(root)
    check(os.path.getsize(kept) == 3 * 1024 * 1024 + 5, "a big game log is copied whole (in 1 MB pieces)")
    real_copy = report.shutil.copyfileobj
    def broken_copy(a, b, n=0):
        b.write(b"half")
        raise OSError("disk full")
    report.shutil.copyfileobj = broken_copy
    try:
        try:
            report.keep_previous_log(root)
        except OSError:
            pass
    finally:
        report.shutil.copyfileobj = real_copy
    check(os.path.getsize(kept) == 3 * 1024 * 1024 + 5, "...a copy that fails half-way leaves the last good one")
finally:
    shutil.rmtree(tmp, ignore_errors=True)
done()
