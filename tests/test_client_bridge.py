"""Run with: python -I tests/test_client_bridge.py   (no Archipelago needed: tiny stand-ins for its client modules)

The real client.py, driven through whole scenarios from the 2026-11-28 code reviews: a reconnect must not re-send old
deaths, a client restart must keep counting DeathLinks, checks are sent once and never lost."""
import asyncio
import importlib
import json
import os
import shutil
import sys
import tempfile
import time
import types

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)


# ---- stand-ins for the Archipelago modules client.py imports
class _CommonContext:
    def __init__(self, server_address=None, password=None):
        self.seed_name, self.slot = None, 1
        self.server = object()  # connected (None = no connection)
        self.items_received, self.checked_locations, self.missing_locations = [], set(), set()
        self.locations_info = {}
        self.sent = []      # every message sent to the "server"
        self.deaths_sent = 0
        # logging in, as Archipelago 0.6.8's CommonClient does it
        self.password, self.username, self.auth = password, None, None
        self.input_requests, self.input_queue = 0, asyncio.Queue()
        self.connects_sent = []  # (slot, password) of every Connect packet

    async def server_auth(self, password_requested=False):  # CommonClient 0.6.8, lines 525-529
        if password_requested and not self.password:
            self.password = await self.console_input()
            return self.password

    async def get_username(self):  # CommonClient 0.6.8, lines 531-536
        if not self.auth:
            self.auth = self.username
            if not self.auth:
                self.auth = await self.console_input()

    async def console_input(self):  # CommonClient 0.6.8, lines 561-565 (no window here)
        self.input_requests += 1
        return await self.input_queue.get()

    async def send_connect(self, **kwargs):
        self.connects_sent.append((self.auth, self.password))

    async def disconnect(self, allow_autoreconnect=False):
        for _ in range(3):  # closing the socket and waiting for the server task: other tasks run meanwhile
            await asyncio.sleep(0)
        self.auth = None  # (reset_server_state)

    async def connect(self, address=None):  # CommonClient 0.6.8: disconnect first, then the server task
        await self.disconnect()
        self.connected_with = (address, self.username, self.password)

    async def send_msgs(self, msgs):
        self.sent += msgs

    async def send_death(self, text=""):
        self.deaths_sent += 1

    async def update_death_link(self, on):  # CommonClient 0.6.8, lines 775-783
        self.tags = (getattr(self, "tags", {"AP"}) | {"DeathLink"}) if on else (getattr(self, "tags", {"AP"})
                                                                                 - {"DeathLink"})

    def on_deathlink(self, data):
        pass

    def on_print_json(self, args):
        self.printed = getattr(self, "printed", 0) + 1  # the client window would show it

    def slot_concerns_self(self, slot):
        return slot == self.slot

    class _Names:
        def __init__(self, table):
            self.table = table

        def lookup_in_slot(self, code, slot=None):
            return self.table.get(code, f"Unknown {code}")

    item_names = _Names({4950806: "Hidden Gem (Booty Calls)"})
    location_names = _Names({4941140: "Rude Awakening - Sapphire Relic", 500: "Blizzard Bluff: Trophy Race"})


import logging
_quiet_logger = logging.getLogger("Client.test")  # a real logger (the client listens to it), printing nothing
_quiet_logger.propagate = False
_quiet_logger.addHandler(logging.NullHandler())
_quiet_logger.setLevel(logging.INFO)


class LogCatcher(logging.Handler):
    """Collects what the client logs while active (with ... as caught: caught.records)."""
    def __enter__(self):
        self.records = []
        _quiet_logger.addHandler(self)
        return self

    def __exit__(self, *exc):
        _quiet_logger.removeHandler(self)

    def emit(self, record):
        self.records.append(record)

def _get_base_parser(description=None):
    """Like CommonClient.get_base_parser (Archipelago 0.6.8): --connect and --password."""
    import argparse
    parser = argparse.ArgumentParser(description=description)
    parser.add_argument("--connect", default=None)
    parser.add_argument("--password", default=None)
    return parser


fake = {
    "Utils": types.SimpleNamespace(init_logging=lambda *a, **k: None),
    "CommonClient": types.SimpleNamespace(ClientCommandProcessor=object, CommonContext=_CommonContext,
                                          get_base_parser=_get_base_parser, gui_enabled=False, server_loop=None,
                                          logger=_quiet_logger),
    "NetUtils": types.SimpleNamespace(ClientStatus=types.SimpleNamespace(CLIENT_GOAL=30)),
}
sys.modules.update(fake)
pkg = types.ModuleType("worlds.crash4")
pkg.__path__ = [os.path.join(ROOT, "worlds", "crash4")]
sys.modules["worlds"] = types.ModuleType("worlds")
sys.modules["worlds.crash4"] = pkg
client = importlib.import_module("worlds.crash4.client")
client_status = importlib.import_module("worlds.crash4.status")


def connect(root, missing=(4941100, 4941101, 4941102)):
    """A new client process connecting to seed 123, slot 1 (DeathLink on)."""
    ctx = client.Crash4Context(None, None, root)
    ctx.seed_name, ctx.slot = "123", 1
    ctx.missing_locations = set(missing)
    ctx.slot_data = {"death_link": True}
    ctx._open_bridge()
    return ctx


def append(ctx, text):
    with open(os.path.join(ctx.bridge_dir, "outbox.txt"), "a", newline="\n") as f:
        f.write(text)


def poll(ctx):
    asyncio.run(ctx.poll_outbox())


def checks_sent(ctx):
    return [loc for m in ctx.sent if m.get("cmd") == "LocationChecks" for loc in m["locations"]]


with tempfile.TemporaryDirectory() as root:
    ctx = connect(root)
    append(ctx, "LOC 4941100\nDEATH\nDEATH\n")
    poll(ctx)
    check(ctx.deaths_sent == 1 and checks_sent(ctx) == [4941100],
          "first poll: the check is sent, and 2 deaths at once go out as one")
    poll(ctx)
    poll(ctx)
    check(ctx.deaths_sent == 1 and checks_sent(ctx) == [4941100],
          "later polls send nothing again (no repeat while the server has not answered yet)")
    append(ctx, "LOC 49411")  # the game is half-way through writing a line
    poll(ctx)
    check(checks_sent(ctx) == [4941100], "a half-written line is not sent")
    append(ctx, "01\n")
    poll(ctx)
    check(checks_sent(ctx) == [4941100, 4941101], "...and is sent once complete, with the right id")

    # reconnect (same client process): the server already has 4941100, 4941101 is lost in transit
    ctx.missing_locations = {4941101, 4941102}
    ctx.sent = []
    ctx._open_bridge()
    poll(ctx)
    check(ctx.deaths_sent == 1, "reconnect: old deaths are NOT sent again")
    check(checks_sent(ctx) == [4941101], "reconnect: a check the server does not have yet is sent again")

    # disconnected, then connected again but not logged in yet ("Enter slot name"): nothing is sent or lost
    slot = ctx.slot
    ctx.slot = None
    append(ctx, "DEATH\n")
    poll(ctx)
    check(ctx.deaths_sent == 1, "not logged in to the slot: a new death is not sent (and nothing fails)")
    ctx.slot = slot
    poll(ctx)
    check(ctx.deaths_sent == 2, "...it is sent once logged in again")
    poll(ctx)
    check(ctx.deaths_sent == 2, "...and only once")

    # a death goes out AT MOST once. The outbox position is saved
    # before sending, so a send that fails (or a client that stops right there) loses that one death; it is never
    # sent twice (a DeathLink sent twice would kill everyone twice).
    real_send = ctx.send_death
    async def failing_send(text=""):
        raise ConnectionError("the server went away mid-send")
    ctx.send_death = failing_send
    append(ctx, "DEATH\n")
    try:
        poll(ctx)
    except ConnectionError:
        pass
    ctx.send_death = real_send
    poll(ctx)
    ctx2b = client.Crash4Context(None, None, root)  # a restarted client reads the saved position
    ctx2b.seed_name, ctx2b.slot, ctx2b.slot_data = ctx.seed_name, ctx.slot, ctx.slot_data
    ctx2b._open_bridge()
    check(ctx.deaths_sent == 2 and ctx2b.state.outbox_done == ctx.state.outbox_done,
          "DeathLink at most once: a death whose send failed is not sent again (the decided trade-off)")

    # DeathLinks received: the game applies DEATHS n when n grows
    ctx.on_deathlink({})
    ctx.on_deathlink({})
    inbox = open(os.path.join(ctx.bridge_dir, "inbox.txt")).read()
    check("DEATHS 2" in inbox, "two DeathLinks received: inbox says DEATHS 2")

    # our OWN death coming back from the server (it goes to everyone with DeathLink, the sender too) is ignored
    ctx.player_names = {1: "Chaki", 2: "Chaki2"}
    ctx.on_deathlink({"source": "Chaki", "cause": "Crash died", "time": 1.0})
    inbox = open(os.path.join(ctx.bridge_dir, "inbox.txt")).read()
    check("DEATHS 2" in inbox and "DEATHS 3" not in inbox, "our own death bounced back is NOT applied (still DEATHS 2)")

    # the client is closed and started again
    ctx2 = connect(root, missing={4941102})
    poll(ctx2)
    check(ctx2.deaths_sent == 0, "client restart: old deaths are NOT sent again")
    ctx2.player_names = {1: "Chaki", 2: "Chaki2"}
    ctx2.on_deathlink({"source": "Chaki2", "cause": "Chaki2 wiped out", "time": 2.0})
    inbox = open(os.path.join(ctx2.bridge_dir, "inbox.txt")).read()
    check("DEATHS 3" in inbox, "client restart: the next DeathLink is number 3, so the game applies it")
    append(ctx2, "DEATH\nGOAL\n")
    poll(ctx2)
    check(ctx2.deaths_sent == 1, "a new death after the restart is sent once")
    check(sum(1 for m in ctx2.sent if m.get("cmd") == "StatusUpdate") == 1, "the goal is sent once")
    poll(ctx2)
    check(sum(1 for m in ctx2.sent if m.get("cmd") == "StatusUpdate") == 1, "...and not again")

    # the level panel's "Items:" line: what is behind each location still to do (LocationScouts)
    async def scouting():
        sc = client.Crash4Context(None, None, root)
        sc.seed_name, sc.slot = "456", 1
        sc.missing_locations = {1, 2, 3}
        scouts = lambda: [m["locations"] for m in sc.sent if m.get("cmd") == "LocationScouts"]
        sc.on_package("Connected", {"slot_data": {"show_level_items": True}})
        await asyncio.sleep(0)
        check(scouts() == [[1, 2, 3]], "connect: every location still to do is scouted")
        sc.locations_info = {1: None, 2: None}
        sc.on_package("RoomUpdate", {})
        await asyncio.sleep(0)
        check(len(scouts()) == 1, "a location is not asked about twice in one connection")
        sc.missing_locations = {1, 2, 3, 4}
        sc.on_package("RoomUpdate", {})
        await asyncio.sleep(0)
        check(scouts()[-1] == [4], "a location with no answer yet is scouted later")
        sc2 = client.Crash4Context(None, None, root)
        sc2.seed_name, sc2.slot, sc2.missing_locations = "789", 1, {1}
        sc2.on_package("Connected", {"slot_data": {"show_level_items": False}})
        await asyncio.sleep(0)
        check(not [m for m in sc2.sent if m.get("cmd") == "LocationScouts"], "show_level_items off: nothing scouted")
    asyncio.run(scouting())

    # the in-game message feed: server messages that involve us go to feed.txt (see test_feed.py for the details)
    fd = connect(root)
    fd.player_names = {1: "Chaki", 2: "Chaki2", 3: "Bob"}
    def send(finder, receiver, item, loc):
        return {"cmd": "PrintJSON", "type": "ItemSend", "receiving": receiver,
                "item": {"item": item, "location": loc, "player": finder, "flags": 1},
                "data": [{"type": "player_id", "text": str(finder)}, {"text": " sent "},
                         {"type": "item_id", "text": str(item), "player": receiver, "flags": 1}, {"text": " to "},
                         {"type": "player_id", "text": str(receiver)}, {"text": " ("},
                         {"type": "location_id", "text": str(loc), "player": finder}, {"text": ")"}]}
    feed_path = os.path.join(fd.bridge_dir, "feed.txt")
    fd.on_print_json(send(2, 1, 4950806, 500))
    fd.on_print_json(send(2, 3, 77, 600))          # Chaki2 -> Bob: not about us
    fd.on_print_json({"type": "Join", "slot": 2, "data": [{"text": "Chaki2 joined"}]})
    fd.on_print_json({"type": "Chat", "slot": 2, "message": "hi", "data": [{"text": "Chaki2: hi"}]})
    lines = open(feed_path, encoding="utf-8").read().splitlines()
    check(fd.printed == 4, "every message still goes to the client window")
    check(len(lines) == 2 and "\tplum\tHidden Gem (Booty Calls)\t" in lines[0] and lines[1].endswith("\tChaki2: hi"),
          "feed.txt gets the item for us (colour coded) and the chat, not the others' swap or the join")
    nums = [int(l.split("\t")[0]) for l in lines]
    check(nums[1] > nums[0], "feed line numbers grow")
    for _ in range(client.FEED_MAX_LINES):
        fd.on_print_json({"type": "Chat", "slot": 2, "data": [{"text": "spam"}]})
    lines = open(feed_path, encoding="utf-8").read().splitlines()
    check(len(lines) <= client.FEED_MAX_LINES, f"feed.txt is cut back when it grows too long ({len(lines)} lines)")
    before = len(open(feed_path, encoding="utf-8").read().splitlines())
    fd.on_print_json({"type": "CommandResult", "data": [{"text": "Commands:\n!help\n!hint"}]})
    after = open(feed_path, encoding="utf-8").read().splitlines()
    check(len(after) == before + 3 and after[-3].endswith("\tCommands:") and after[-1].endswith("\t!hint"),
          "the reply to !help goes to feed.txt, one line per line")
    later = connect(root)  # a client restart: numbers must still grow past the old ones
    later.player_names = fd.player_names
    later.on_print_json({"type": "Chat", "slot": 2, "data": [{"text": "after restart"}]})
    last = open(feed_path, encoding="utf-8").read().splitlines()[-1]
    check(int(last.split("\t")[0]) > max(int(l.split("\t")[0]) for l in lines),
          "after a client restart the numbers still grow (the game never shows a line twice or skips one)")

    # the connection status for the game: <root>/status.txt (see test_status.py for the rules)
    st = connect(root)
    st.player_names, st.server_address = {1: "Chaki"}, "archipelago.gg:38281"
    st.server = types.SimpleNamespace(socket=object())
    st_path = os.path.join(root, "status.txt")
    st.write_status(now=1000)
    check(open(st_path).read() == "STATE connected\nSERVER archipelago.gg:38281\nSLOT Chaki\nREASON \nTIME 1000\n"
          f"VERSION {client.client_version()}\n",
          "status.txt in the bridge root says connected, with the server and slot")
    st.server, st.slot = None, None
    st.write_status(now=1001)
    check(open(st_path).read().startswith("STATE connecting\n"),
          "a change is written at once (lost the socket, address kept: connecting)")
    st.write_status(now=1001.5)
    check("TIME 1001\n" in open(st_path).read(), "no change: not rewritten within 2 s")
    st.write_status(now=1003.5)
    check("TIME 1003\n" in open(st_path).read(), "no change: rewritten after 2 s anyway (the game sees we run)")
    st.event_invalid_slot = types.MethodType(client.Crash4Context.event_invalid_slot, st)
    try:
        client.Crash4Context.event_invalid_slot(st)
    except AttributeError:
        pass  # the stand-in has no event_invalid_slot of its own (the real one raises an Exception)
    st.write_status(now=1004)
    check("STATE refused\n" in open(st_path).read() and "REASON wrong slot name\n" in open(st_path).read(),
          "a refused slot name shows as refused, with the reason")
    st.write_status(force_state="closed", now=1005)
    check(open(st_path).read().startswith("STATE closed\n"), "on exit the client writes closed")

    # closing with the game: only a client the game started, only when game.txt stops
    gc = connect(root)
    gc.started = 0
    game_txt = os.path.join(root, "game.txt")
    with open(game_txt, "w") as f:
        f.write("TIME 1000\n")
    check(not gc.game_closed(now=5000), "a client started by hand never closes with the game")
    gc.from_game = True
    check(not gc.game_closed(now=1010), "started by the game, game heartbeat fresh: keeps running")
    check(gc.game_closed(now=5000), "started by the game, heartbeat stopped: closes")
    check(not gc.game_closed(now=1005, running=False),
          "the game never seen running (e.g. a wrong process name), heartbeat fresh: 'not running' alone is ignored")
    check(gc.game_closed(now=1000 + client_status.QUICK_GONE_S + 1, running=False),
          "never seen, Windows finds no game AND the heartbeat stopped: the game closed while the client started")
    check(not gc.game_closed(now=1010, running=True) and gc.game_closed(now=1010, running=False),
          "seen running, then Windows says it is gone: closes at once, even with a fresh heartbeat")
    check(gc.game_closed(now=5000, running=None), "Windows cannot be asked: the heartbeat still closes it")
    os.remove(game_txt)
    stopped = []
    gc.ui = types.SimpleNamespace(stop=lambda: stopped.append(True))
    gc.exit_event = asyncio.Event()
    gc.close_client()
    check(stopped == [True] and gc.exit_event.is_set(),
          "closing the client stops its window too, then ends the client (like Archipelago's /exit)")

    # remembering the connection
    lc_path = os.path.join(root, "last_connect.txt")
    rm = connect(root)
    rm.server_address, rm.auth, rm.password = "wss://archipelago.gg:38281", "Chaki", None
    rm.missing_locations = set()  # nothing to scout: this test is only about saving the details
    rm.on_package("Connected", {"slot_data": {}})
    check(open(lc_path).read() == "SERVER wss://archipelago.gg:38281\nSLOT Chaki\nPASSWORD \n",
          "a successful login saves the server and slot in last_connect.txt")
    # a slot link pasted as the server: the login never reaches last_connect.txt or status.txt
    rm2 = connect(root)
    rm2.server_address, rm2.auth, rm2.password = "ws://Chaki:hunter2@archipelago.gg:38281", "Chaki", "hunter2"
    rm2.missing_locations = set()
    rm2.on_package("Connected", {"slot_data": {}})
    saved = open(lc_path).read()
    rm2.write_status(force_state="connected", now=2000)
    shown = open(os.path.join(root, "status.txt")).read()
    check(saved.startswith("SERVER ws://archipelago.gg:38281\n") and "SERVER ws://archipelago.gg:38281" in shown
          and "hunter2@" not in saved and "hunter2" not in shown,
          "a login in the server address is not saved in last_connect.txt nor shown in status.txt")
    rm.on_package("Connected", {"slot_data": {}})  # (back to the plain details for the tests below)
    fresh = client.Crash4Context(None, None, root)
    fresh.server_address = fresh.username = fresh.password = None
    check(fresh.use_last_connect() and fresh.server_address == "wss://archipelago.gg:38281" and
          fresh.username == "Chaki" and fresh.password is None, "a new client takes the saved details")
    fresh.event_invalid_slot = None
    try:
        client.Crash4Context.event_invalid_slot(fresh)
    except AttributeError:
        pass
    check(fresh.username is None, "a refused slot name is forgotten, so the next /connect asks for it")
    os.remove(lc_path)
    check(not client.Crash4Context(None, None, root).use_last_connect(), "nothing saved yet: nothing taken")

    # a (re)connect empties Archipelago's item list; the items come right after
    # "Connected". The inbox must not show the new session with no items in between.
    rc = connect(root)
    rc.items_received = [types.SimpleNamespace(item=4940200)]
    rc.session = 111
    rc._write_inbox()
    inbox_path = os.path.join(rc.bridge_dir, "inbox.txt")
    rc.items_received = []  # what Archipelago does on a reconnect
    rc.on_package("Connected", {"slot_data": {}})  # (no DeathLink: no task to start outside a loop)
    text = open(inbox_path, encoding="utf-8").read()
    check("SESSION 111" in text and "ITEM 0 4940200" in text,
          "right after Connected the old inbox stays (no new session with an empty item list)")
    rc.on_package("RoomUpdate", {})
    check("SESSION 111" in open(inbox_path, encoding="utf-8").read(), "...also when another update comes first")
    rc.items_received = [types.SimpleNamespace(item=4940200)]
    rc.on_package("ReceivedItems", {"index": 0, "items": []})
    text = open(inbox_path, encoding="utf-8").read()
    check("SESSION 111" not in text and "ITEM 0 4940200" in text,
          "once the items arrived: the new session WITH its items")
    # a connect with no items at all (the server then sends no ReceivedItems): written after INBOX_WAIT_S. The wait
    # is made long here, so a slow or busy computer cannot run past it before the check (a flaky failure seen once)
    saved_wait, client.INBOX_WAIT_S = client.INBOX_WAIT_S, 60.0
    rc.on_package("Connected", {"slot_data": {}})  # (no DeathLink: no task to start outside a loop)
    client.INBOX_WAIT_S = saved_wait
    new_session = rc.session
    rc.items_received = []
    rc.inbox_catch_up()
    check(f"SESSION {new_session}" not in open(inbox_path, encoding="utf-8").read() and rc.inbox_wait_until > 0,
          "no items yet: still waiting")
    rc.inbox_wait_until = 1.0  # (the wait is over)
    rc.inbox_catch_up()
    check(f"SESSION {new_session}" in open(inbox_path, encoding="utf-8").read(),
          "no items came at all: the inbox is written once the wait is over")

    # the game's connect box: connect.txt is taken once, and the client connects with it
    req_path = os.path.join(root, "connect.txt")
    with open(req_path, "w") as f:
        f.write("SERVER other.host:40000\nSLOT Crash Fan\nPASSWORD pw\n")
    cb = client.Crash4Context(None, None, root)
    cb.refused, cb.last_error = "wrong slot name", "old problem"
    called = []
    async def fake_connect(address=None):
        called.append((address, cb.username, cb.password))
    cb.connect = fake_connect
    cb.input_requests, cb.input_queue = 1, asyncio.Queue()  # the old connection waits for a typed slot name
    req = cb.take_connect_request()
    check(req == {"server": "other.host:40000", "slot": "Crash Fan", "password": "pw"} and not os.path.exists(req_path),
          "connect.txt is read and deleted (so it is used once)")
    asyncio.run(cb.connect_from_game(req))
    check(called == [("other.host:40000", "Crash Fan", "pw")] and cb.refused == "" and cb.last_error == "",
          "a connect request reconnects with the new server, slot and password (old problems cleared)")
    check(cb.input_requests == 0 and cb.input_queue.qsize() == 1,
          "a question the old connection still waited on is let go first (no window to answer it)")
    cb.from_game = True
    check(cb.hidden(), "a client the game started has no window")
    check(cb.take_connect_request() is None, "no request file: nothing to do")

    # the old connection waits at a password prompt (the room needs one, none was known);
    # the player types it into the F1 box. The let-go prompt must not wipe the new password, nor send a Connect.
    cp = client.Crash4Context(None, None, root)
    cp.auth = "OldSlot"

    async def password_race():
        old = asyncio.create_task(cp.server_auth(password_requested=True))
        await asyncio.sleep(0)
        waiting = cp.input_requests
        await cp.connect_from_game({"server": "new.host:2", "slot": "NewSlot", "password": "hunter2"})
        await old
        return waiting
    waiting = asyncio.run(password_race())
    check(waiting == 1 and cp.refused == "" and cp.password == "hunter2"
          and cp.connected_with == ("new.host:2", "NewSlot", "hunter2"),
          "F1 at a password prompt: the typed password survives the old prompt being let go (connects with it)")
    check(cp.connects_sent == [], "...and the old prompt sends no Connect for the connection being closed")

    # the request is TAKEN (renamed) before it is read, so a newer request the game writes
    # meanwhile is not deleted unread
    with open(req_path, "w") as f:
        f.write("SERVER first.host:1\nSLOT A\n")
    real_open = open
    def open_then_game_writes(path, *a, **k):
        fh = real_open(path, *a, **k)
        if path.endswith("connect.txt.taking"):
            with real_open(req_path, "w") as g:  # the game writes a newer request while the old one is being read
                g.write("SERVER second.host:2\nSLOT B\n")
        return fh
    client.open = open_then_game_writes
    try:
        first = cb.take_connect_request()
    finally:
        del client.open
    second = cb.take_connect_request()
    check(first and first["server"] == "first.host:1" and second and second["server"] == "second.host:2",
          "a newer connect request written while the old one is taken survives and is taken next")
    check(not os.path.exists(req_path + ".taking"), "the taken request file is cleaned up")

    # Windows refuses a replace while the game reads the file: tried again
    real_replace, fails = client.os.replace, [2]
    def flaky_replace(src, dst):
        if fails[0] and not dst.endswith(".taking"):
            fails[0] -= 1
            raise PermissionError("the game has the file open")
        return real_replace(src, dst)
    client.os.replace = flaky_replace
    try:
        target = os.path.join(root, "flaky.txt")
        client._atomic_write(target, "hello\n")
        check(open(target).read() == "hello\n" and fails[0] == 0, "a refused replace is tried again and then works")
        fails[0] = 99
        boom = client.Crash4Context(None, None, root)
        boom.seed_name, boom.slot, boom.slot_data = "flaky", 1, {}
        try:
            boom.on_package("Connected", {"slot_data": {}})
            survived = True
        except Exception:
            survived = False
        check(survived, "a bridge file that cannot be written never escapes on_package (no lost connection)")
    finally:
        client.os.replace = real_replace

    # active.txt cannot be written at Connected (the game holds it): DeathLink and the
    # scouting still happen, and the bridge loop writes the files once it can, so the game switches to the new seed
    real_atomic = client._atomic_write
    held = [1]
    def held_active(path, text, *tries):
        if held[0] and path.endswith("active.txt"):
            held[0] -= 1
            raise PermissionError("the game has active.txt open")
        return real_atomic(path, text, *tries)
    client._atomic_write = held_active
    try:
        rb = client.Crash4Context(None, None, root)
        rb.seed_name, rb.slot = "retry_seed", 1
        rb.missing_locations = {4941140}
        dl = []
        async def fake_dl(on):
            dl.append(on)
        rb.update_death_link = fake_dl
        async def connected():
            rb.on_package("Connected", {"slot_data": {"death_link": True}})
            await asyncio.sleep(0)
        asyncio.run(connected())
        scouted = [m for m in rb.sent if m.get("cmd") == "LocationScouts"]
        check(dl == [True] and scouted and rb.bridge_files_pending,
              "active.txt held at Connected: DeathLink is still on, the locations still scouted, the files pending")
        rb.exit_event = asyncio.Event()
        async def one_round():
            async def stop_soon():
                await asyncio.sleep(0.1)
                rb.exit_event.set()
            await asyncio.gather(client.bridge_loop(rb), stop_soon())
        asyncio.run(one_round())
        active = open(os.path.join(root, "active.txt")).read().strip()
        check(not rb.bridge_files_pending and active == os.path.basename(rb.bridge_dir),
              "...the bridge loop writes them once it can: active.txt names the new seed folder")
    finally:
        client._atomic_write = real_atomic

    # chat from the game: chat.txt taken once, each line handled like typed input
    chat_path = os.path.join(root, "chat.txt")
    with open(chat_path, "w") as f:
        f.write("hello\n!hint Akano\n")
    ch = connect(root)
    typed = []
    ch.command_processor = lambda ctx: (lambda line: typed.append(line))
    lines = ch.take_chat()
    check(lines == ["hello", "!hint Akano"] and not os.path.exists(chat_path) and
          not os.path.exists(chat_path + ".sending"), "chat.txt is taken whole and deleted")
    for line in lines:
        ch.chat_from_game(line)
    check(typed == ["hello", "!hint Akano"], "each chat line goes through the client's own input handling")
    ch.slot = None
    ch.chat_from_game("lost?")
    check(typed == ["hello", "!hint Akano"], "not logged in: a chat line is not sent")
    check(ch.take_chat() == [], "no chat.txt: nothing")

    # /show opens the hidden client's window (once)
    sh = connect(root)
    opened = []
    sh.ui = None
    sh.run_gui = lambda: (opened.append(True), setattr(sh, "ui", object()))
    client.Crash4CommandProcessor._cmd_show(types.SimpleNamespace(ctx=sh))
    client.Crash4CommandProcessor._cmd_show(types.SimpleNamespace(ctx=sh))
    check(opened == [True], "/show opens the client window, a second /show does not open another")
    seen = []
    client._window_visible = lambda visible: seen.append(visible)
    sh.from_game = True
    client.Crash4CommandProcessor._cmd_hide(types.SimpleNamespace(ctx=sh))
    check(seen == [False] and sh.window_hidden and sh.hidden(), "/hide puts the window away (the client keeps running)")
    client.Crash4CommandProcessor._cmd_show(types.SimpleNamespace(ctx=sh))
    check(seen == [False, True] and not sh.window_hidden and opened == [True], "/show brings the same window back")
    closed_by = []
    sh.close_client = lambda: closed_by.append(True)
    client.Crash4CommandProcessor._cmd_restart(types.SimpleNamespace(ctx=sh))
    check(closed_by == [True], "/restart closes this client (the game then starts a new one)")

    # "/" commands from the game work while not connected, and their answer reaches the game's feed
    off = connect(root)
    off.slot = None
    feed_file = os.path.join(off.bridge_dir, "feed.txt")
    before_lines = open(feed_file, encoding="utf-8").read().splitlines() if os.path.exists(feed_file) else []
    def fake_processor(ctx):
        return lambda line: client.logger.info("Answer one\nAnswer two") if line == "/help" else None
    off.command_processor = fake_processor
    off.chat_from_game("/help")
    after_lines = open(feed_file, encoding="utf-8").read().splitlines()
    check(len(after_lines) == len(before_lines) + 2 and after_lines[-1].endswith("\tAnswer two"),
          "a /command from the game runs while not connected, its answer goes to the feed (one line each)")

    # "You start with: ..." once per seed, from the items Archipelago sends with location -2
    def it(code, loc):
        return types.SimpleNamespace(item=code, location=loc, player=1)
    names = {4940070: "Progressive Dimension Pass", 4940060: "Triple Spin", 4940200: "Extra Life"}
    got = client.starting_item_names([it(4940070, -2), it(4940060, -2), it(4940070, -2), it(4940200, 4941100)], 1,
                                     lambda code, slot: names[code])
    check(got == ["Progressive Dimension Pass x2", "Triple Spin"],
          "starting items: only location -2, a repeated one counted (" + ", ".join(got) + ")")
    st_ctx = connect(root)
    st_ctx.state.start_shown = False
    st_ctx.item_names = types.SimpleNamespace(lookup_in_slot=lambda code, slot=None: names.get(code, "?"))
    feed_file = os.path.join(st_ctx.bridge_dir, "feed.txt")
    before = open(feed_file, encoding="utf-8").read() if os.path.exists(feed_file) else ""
    st_ctx.items_received = [it(4940060, -2), it(4940200, 4941100)]
    st_ctx.on_package("ReceivedItems", {"index": 0, "items": []})
    st_ctx.on_package("ReceivedItems", {"index": 0, "items": []})  # (a reconnect sends index 0 again)
    after = open(feed_file, encoding="utf-8").read()
    added = after[len(before):]
    check(added.count("You start with: Triple Spin") == 1 and st_ctx.state.start_shown,
          "the feed says \"You start with: Triple Spin\" once, also after a reconnect")
    none_ctx = connect(root)
    none_ctx.state.start_shown = False
    none_ctx.item_names = st_ctx.item_names
    before = open(feed_file, encoding="utf-8").read()
    none_ctx.items_received = [it(4940200, 4941100)]
    none_ctx.on_package("ReceivedItems", {"index": 0, "items": []})
    check("You start with" not in open(feed_file, encoding="utf-8").read()[len(before):],
          "no starting items: nothing is shown")

    # two connects in the same millisecond still get different sessions (the old flaky "still waiting" check)
    sess = connect(root)
    s1 = sess.session
    sess.on_package("Connected", {"slot_data": {}})
    s2 = sess.session
    sess.on_package("Connected", {"slot_data": {}})
    check(s2 > s1 and sess.session > s2, "a connect right after another (same millisecond) gets a new, higher session")

    # /report: from the game's chat box (or F3) the zip is made and the answer goes to the feed;
    # no folder opens over the game. Typed in the client window, the folder opens.
    rp = connect(root)
    def report_processor(ctx):  # (like Archipelago's: "/report a b" -> _cmd_report("a", "b"))
        return lambda line: client.Crash4CommandProcessor._cmd_report(types.SimpleNamespace(ctx=ctx),
                                                                      *line.split()[1:])
    rp.command_processor = report_processor
    opened_dirs = []
    had_startfile = hasattr(client.os, "startfile")
    real_startfile = getattr(client.os, "startfile", None)
    client.os.startfile = lambda path: opened_dirs.append(path)
    try:
        feed_file = os.path.join(rp.bridge_dir, "feed.txt")
        before_lines = open(feed_file, encoding="utf-8").read().splitlines() if os.path.exists(feed_file) else []
        rp.chat_from_game("/report the gate did not open")
        reports = os.path.join(root, "reports")
        zips = sorted(os.listdir(reports)) if os.path.isdir(reports) else []
        after_lines = open(feed_file, encoding="utf-8").read().splitlines()
        check(len(zips) == 1 and any("Bug report saved" in x for x in after_lines[len(before_lines):]),
              "/report from the game: the zip is made and the feed says where")
        check(opened_dirs == [], "...no folder opens over the game")
        import zipfile
        with zipfile.ZipFile(os.path.join(reports, zips[0])) as z:
            txt = z.read("report.txt").decode()
        check("Note from the player: the gate did not open" in txt and "Crash 4 apworld build" in txt,
              "...with the player's note and the versions")
        rp.make_report("typed in the window")
        check(len(opened_dirs) == 1 and opened_dirs[0] == reports,
              "/report typed in the client window opens the folder")
    finally:
        if had_startfile:
            client.os.startfile = real_startfile
        else:
            del client.os.startfile
        shutil.rmtree(os.path.join(root, "reports"), ignore_errors=True)

    # a dangerous seed name from the server
    ctx3 = client.Crash4Context(None, None, root)
    ctx3.seed_name, ctx3.slot, ctx3.slot_data = "..\\..\\Windows", 1, {}
    ctx3._open_bridge()
    check(os.path.dirname(os.path.realpath(ctx3.bridge_dir)) == os.path.realpath(root),
          "a seed name with '..' still gets a folder inside the bridge root: " + os.path.basename(ctx3.bridge_dir))

# a website slot link opens the client (the Launcher passes the link as the first argument)
a = client.parse_launch_args(["archipelago://Chaki:se%20cret@archipelago.gg:38281?game=Crash%20Bandicoot%204"])
check(a.connect == "archipelago.gg:38281" and a.slot == "Chaki" and a.password == "se cret",
      "a slot link gives server host:port (no password in it), the slot name and the password")
a = client.parse_launch_args(["archipelago://Chaki@localhost"])
check(a.connect == "localhost" and a.slot == "Chaki" and a.password is None, "...a link without port or password")
a = client.parse_launch_args(["--connect", "localhost:38281", "--from-game"])
check(a.connect == "localhost:38281" and a.slot is None and a.from_game, "...and the usual arguments still work")
a = client.parse_launch_args(["archipelago://Chaki:pw@[::1]:38281"])
check(a.connect == "[::1]:38281" and a.slot == "Chaki", "...an IPv6 link keeps the brackets: " + a.connect)
for bad, why in (("archipelago://Chaki@host:abc", "a port that is not a number"),
                 ("archipelago://Chaki@host:99999", "a port out of range")):
    try:
        client.parse_launch_args([bad])
        check(False, f"{why} is refused cleanly")
    except SystemExit:
        check(True, f"{why} is refused cleanly (a usage message, not a crash)")
try:
    client.parse_launch_args(["http://example.com"])
    check(False, "a link that is not archipelago:// is refused")
except SystemExit:
    check(True, "a link that is not archipelago:// is refused")

# background jobs are kept until they end, and their errors are logged
async def _jobs():
    ctx4 = client.Crash4Context(None, None, root)

    async def fine():
        return 1

    async def broken():
        raise RuntimeError("boom")

    ctx4._spawn(fine())
    ctx4._spawn(broken())
    kept = len(ctx4._tasks)
    with LogCatcher() as caught:
        await asyncio.sleep(0.01)
    return kept, len(ctx4._tasks), caught.records


kept, left, records = asyncio.run(_jobs())
check(kept == 2 and left == 0, "background jobs are kept while they run and let go when they end")
check(any("background job" in r.getMessage() and r.exc_info for r in records),
      "...and an error inside one is written to the log, with its traceback")
c5 = client.Crash4Context(None, None, root)
check(c5.room_seed is None, "room_seed starts empty (set from RoomInfo)")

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
    client.open = held_open
    try:
        nothing = kr.take_connect_request()
    finally:
        del client.open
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
