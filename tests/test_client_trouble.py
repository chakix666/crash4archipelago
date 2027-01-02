"""Run with: python -I tests/test_client_trouble.py   (no Archipelago needed: see client_stubs.py)

The real client.py when something goes wrong: a connection that breaks, a second client, files the game holds, a
question to Windows that fails, a mod of another version."""
import asyncio
import json
import os
import sys
import tempfile
import time
import types

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)
from client_stubs import ROOT, LogCatcher, bridge_io, client, connect  # noqa: E402

# ---- things that go wrong around the connection (each one seen with the real client)
LINK = "archipelago://Chaki:hunter2@archipelago.gg:38281?game=Crash%20Bandicoot%204&room=x"
with tempfile.TemporaryDirectory() as root:
    # a slot link pasted into the F1 box or /connect: Archipelago logs the address as it is, so no login stays in it
    ln = client.Crash4Context(None, None, root)
    ln.use_details({"server": LINK, "slot": "typed", "password": ""})
    check((ln.server_address, ln.username, ln.password) == ("archipelago://archipelago.gg:38281", "Chaki", "hunter2"),
          "a slot link as the server: split into address, slot and password")
    with LogCatcher() as caught:
        asyncio.run(ln.connect_from_game({"server": LINK, "slot": "Chaki", "password": ""}))
        asyncio.run(ln.connect("Chaki:hunter2@localhost:1"))
    check(ln.connected_with == ("localhost:1", "Chaki", "hunter2")
          and not any("hunter2" in r.getMessage() for r in caught.records),
          "...Archipelago and our log never get the password in the address")
    ln = client.Crash4Context("ws://Chaki:hunter2@h:1", None, root)
    check(ln.username == "Chaki" and ln.password == "hunter2", "...nor when it is given at the start")
    none = client.split_login("archipelago://Chaki:None@h:1")
    check(none == ("archipelago://h:1", "Chaki", ""), "...the website's \"None\" means no password")

    # DeathLink on in one seed, then the same client connects to a seed with it off
    dl = client.Crash4Context(None, None, root)
    dl.seed_name = "dl"

    async def two_seeds():
        for on in (True, False):
            dl.slot_data = {}
            dl.on_package("Connected", {"slot_data": {"death_link": on}})
            await asyncio.sleep(0)
            tags.append(set(dl.tags))
        before = dl.state.deaths
        dl.on_deathlink({"source": "Somebody"})
        return dl.state.deaths - before
    tags = []
    check(asyncio.run(two_seeds()) == 0 and "DeathLink" in tags[0] and "DeathLink" not in tags[1],
          "DeathLink goes off again in a seed without it, and a death that still arrives changes nothing")

    # inbox.txt cannot be written when an item arrives: bridge_loop writes it later, without a new message
    ib = connect(root)
    ib.exit_event = asyncio.Event()
    real_atomic, blocked = client._atomic_write, [True]

    def no_inbox(path, text, *tries):
        if blocked[0] and path.endswith("inbox.txt"):
            raise PermissionError("a virus scanner has it")
        return real_atomic(path, text, *tries)
    client._atomic_write = no_inbox

    async def rounds():
        loop = asyncio.create_task(client.bridge_loop(ib))
        await asyncio.sleep(1.2)  # (three rounds)
        failed = sum("inbox.txt could not" in r.getMessage() for r in caught.records)
        blocked[0] = False
        await asyncio.sleep(0.6)
        ib.exit_event.set()
        await loop
        return failed
    try:
        with LogCatcher() as caught:
            ib.items_received = [types.SimpleNamespace(item=4940200)]
            ib.on_package("ReceivedItems", {"index": 1, "items": []})
            pending = ib.inbox_pending
            failed = asyncio.run(rounds())
    finally:
        client._atomic_write = real_atomic
    inbox = open(os.path.join(ib.bridge_dir, "inbox.txt"), encoding="utf-8").read()
    check(pending and "ITEM 0 4940200" in inbox and not ib.inbox_pending,
          "an item whose inbox.txt could not be written still reaches the game")
    check(failed == 1, f"...the error is logged once, not every round ({failed})")

    # a reconnect whose first file cannot be written: checks lost on the way are sent again all the same
    rc = connect(root)
    rc.sent_this_connection, rc.goal_sent = {4941100}, True

    def nothing_works(path, text, *tries):
        raise PermissionError("held")
    client._atomic_write = nothing_works
    try:
        rc.on_package("Connected", {"slot_data": {}})
    finally:
        client._atomic_write = real_atomic
    check(rc.sent_this_connection == set() and not rc.goal_sent and rc.bridge_files_pending,
          "a reconnect that could not write its files still forgets what the last connection sent")

    # a slow change of server does not stop bridge_loop: status.txt goes on, and it does not show the old server
    sl = client.Crash4Context(None, None, root)
    sl.exit_event = asyncio.Event()
    sl.slot = None
    connected = []

    async def slow_disconnect(allow_autoreconnect=False):
        await asyncio.sleep(0.8)
    sl.disconnect = slow_disconnect

    async def switch():
        with open(os.path.join(root, "connect.txt"), "w") as f:
            f.write("SERVER first:1\nSLOT A\n")
        loop = asyncio.create_task(client.bridge_loop(sl))
        await asyncio.sleep(0.2)
        with open(os.path.join(root, "connect.txt"), "w") as f:
            f.write("SERVER second:2\nSLOT B\n")
        beats, state = [], sl.current_status()[0]
        real_status = sl.write_status
        sl.write_status = lambda *a, **k: (beats.append(1), real_status(*a, **k))
        await asyncio.sleep(1.1)
        during = len(beats)
        await asyncio.sleep(1.6)
        sl.exit_event.set()
        await loop
        return during, state
    during, state = asyncio.run(switch())
    check(during >= 2 and state == "connecting", f"changing the server: the loop goes on ({during} rounds)")
    check(sl.connected_with[0] == "second:2" and sl.username == "B" and not sl.switching,
          "...and of two requests only the newest one connects")

    # a connect request that cannot be read (held by a virus scanner) is kept for the next round
    kr = client.Crash4Context(None, None, root)
    with open(os.path.join(root, "connect.txt"), "w") as f:
        f.write("SERVER kept:1\nSLOT K\n")

    def held_open(path, *a, **k):
        raise PermissionError("held")
    bridge_io.open = held_open
    try:
        nothing = kr.take_connect_request()
    finally:
        del bridge_io.open
    again = kr.take_connect_request()
    check(nothing is None and again and again["server"] == "kept:1" and kr.take_connect_request() is None,
          "a connect request that could not be read is not lost, and is used once")
    with open(os.path.join(root, "connect.txt"), "w") as f:
        f.write("SERVER once:1\nSLOT K\n")
    real_remove = client.os.remove
    client.os.remove = held_open
    try:
        first, second = kr.take_connect_request(), kr.take_connect_request()
    finally:
        client.os.remove = real_remove
    check(first and first["server"] == "once:1" and second is None and kr.take_connect_request() is None,
          "...also when its file cannot be deleted at once")

# ---- two clients at once: the second one closes itself (a slot link is passed on to the first)
with tempfile.TemporaryDirectory() as root:
    from worlds.crash4 import one_client
    first, second = one_client.ClientLock(root), one_client.ClientLock(root)
    check(first.take() and not second.take(0.3), "one client holds the lock, a second one does not get it")
    shown, ran = [], []
    client.Utils.messagebox = lambda title, text, error=False: shown.append(text)
    client.Utils.init_logging = lambda *a, **k: None
    real_wait, client.WAIT_S, client.WAIT_FROM_GAME_S = (client.WAIT_S, client.WAIT_FROM_GAME_S), 0.0, 0.0
    real_run, client.asyncio.run = client.asyncio.run, lambda coro: (ran.append(1), coro.close())
    sys.modules.setdefault("colorama", types.SimpleNamespace(init=lambda: None, deinit=lambda: None))
    try:
        client.launch("--bridge-dir", root)
        check(not ran and len(shown) == 1 and "already running" in shown[0] and "F1" in shown[0],
              "a second client: not run, a message says why")
        client.launch("--bridge-dir", root, "--from-game")
        check(not ran and len(shown) == 1, "...started by the game: closes quietly")
        client.launch("--bridge-dir", root, "archipelago://Chaki:secret@localhost:38281")
        passed_on = client.Crash4Context(None, None, root).take_connect_request()
        check(passed_on == {"server": "localhost:38281", "slot": "Chaki", "password": "secret"}
              and "localhost:38281 as Chaki" in shown[1] and "secret" not in shown[1],
              "...opened with a slot link: the running client gets the details")
        first.release()
        client.launch("--bridge-dir", root)
        check(len(ran) == 1, "the first one is closed: the next one runs")
        check(second.take(), "...and lets go of the lock at the end")
        second.release()
    finally:
        client.asyncio.run, (client.WAIT_S, client.WAIT_FROM_GAME_S) = real_run, real_wait
    with open(os.path.join(root, "blocked"), "w") as f:
        f.write("a file, not a folder")
    check(one_client.ClientLock(os.path.join(root, "blocked")).take(),
          "a folder that cannot be used: the client still runs")

# ---- files the game holds: bridge_loop never waits for them
with tempfile.TemporaryDirectory() as root:
    hl = connect(root)
    hl.exit_event, hl.server_address = asyncio.Event(), "localhost:38281"
    real_replace, held = client.os.replace, [True]

    def held_replace(src, dst):
        if held[0] and dst.endswith(("status.txt", "inbox.txt")):
            raise PermissionError("the game reads it")
        return real_replace(src, dst)

    async def rounds():
        loop = asyncio.create_task(client.bridge_loop(hl))
        longest, last = 0.0, time.monotonic()
        while time.monotonic() - started < 1.3:
            await asyncio.sleep(0.01)
            longest, last = max(longest, time.monotonic() - last), time.monotonic()
        held[0] = False
        await asyncio.sleep(0.7)
        hl.exit_event.set()
        await loop
        return longest
    client.os.replace = held_replace
    try:
        with LogCatcher() as caught:
            hl.items_received = [types.SimpleNamespace(item=4940200)]
            started = time.monotonic()
            hl.write_inbox_now()
            took = time.monotonic() - started
            longest = asyncio.run(rounds())
        said = sum("status.txt could not" in r.getMessage() for r in caught.records)
    finally:
        client.os.replace = real_replace
    check(took < 0.2 and longest < 0.3, f"files held by the game: the client never stops for them ({took:.2f} s, "
          f"{longest:.2f} s)")
    check(said == 1 and "STATE " in open(os.path.join(root, "status.txt")).read() and not hl.inbox_pending,
          f"...logged once ({said}), and both are written as soon as the game lets go")

# ---- the question whether the game still runs fails: the bridge goes on
with tempfile.TemporaryDirectory() as root:
    qf = connect(root)
    qf.exit_event, qf.server_address, qf.from_game = asyncio.Event(), "localhost:38281", True

    def broken():
        raise RuntimeError("no answer")
    qf.game_process.running = broken

    async def rounds():
        loop = asyncio.create_task(client.bridge_loop(qf))
        await asyncio.sleep(2.3)  # (asked in the fourth round)
        alive = not loop.done()
        qf.exit_event.set()
        await loop
        return alive
    with LogCatcher() as caught:
        alive = asyncio.run(rounds())
    check(alive and any("still runs failed" in r.getMessage() for r in caught.records),
          "the question whether the game runs fails: logged, and the bridge goes on")
    with open(os.path.join(root, "game.txt"), "w") as f:
        f.write("")
    check(qf.game_closed(now=qf.started + 1000) is False, "game.txt is empty (being written): not 'the game is closed'")
    os.remove(os.path.join(root, "game.txt"))
    check(qf.game_closed(now=qf.started + 1000) is True, "...no game.txt at all for a long time: closed")

# ---- the mod's version
with tempfile.TemporaryDirectory() as root:
    vc = connect(root)
    feed = os.path.join(vc.bridge_dir, "feed.txt")

    def info(text, beat):
        with open(os.path.join(root, "mod_info.txt"), "w") as f:
            f.write(text)
        with open(os.path.join(root, "game.txt"), "w") as f:
            f.write(f"TIME {beat}\n")
    check(vc.mod_version().startswith("?"), "the mod's version: not known before the game ran")
    info("MOD_DIR x\n", 1000)
    vc.check_mod_version(now=2000)
    check(not vc.version_checked and not os.path.exists(feed),
          "an old mod, but the game does not run: nothing said yet")
    vc.check_mod_version(now=1005)
    vc.check_mod_version(now=1006)
    check(open(feed).read().count("older than this client") == 1 and vc.mod_version() == "older than 1.0.4",
          "...the game runs: the player is told once to install the new mod files")
    vc2 = connect(root)
    vc2.server_address = "localhost:38281"
    os.remove(feed)
    info("VERSION 1.0.4\nMOD_DIR x\n", 1000)
    vc2.check_mod_version(now=1005)
    check(vc2.version_checked and not os.path.exists(feed) and vc2.mod_version() == "1.0.4",
          "...a mod that knows its version compares it itself")
    with open(os.path.join(ROOT, "worlds", "crash4", "archipelago.json"), encoding="utf-8") as f:
        check(client.client_version() == json.load(f)["world_version"],
              "the client's version is the one in archipelago.json")
    vc2.write_status(force_state="connected", now=3000)
    check(f"VERSION {client.client_version()}\n" in open(os.path.join(root, "status.txt")).read(),
          "...and status.txt tells the mod")

done()
