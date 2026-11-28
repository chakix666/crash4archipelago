"""Run with: python -I tests/test_client_bridge.py   (no Archipelago needed: tiny stand-ins for its client modules)

The real client.py, driven through whole scenarios from the 2026-11-28 code reviews: a reconnect must not re-send old
deaths, a client restart must keep counting DeathLinks, checks are sent once and never lost."""
import asyncio
import importlib
import os
import sys
import tempfile
import types

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)


def check(cond, msg):
    if not cond:
        print("FAIL:", msg)
        sys.exit(1)
    print("ok  :", msg)


# ---- stand-ins for the Archipelago modules client.py imports
class _CommonContext:
    def __init__(self, server_address=None, password=None):
        self.seed_name, self.slot = None, 1
        self.server = object()  # connected (None = no connection)
        self.items_received, self.checked_locations, self.missing_locations = [], set(), set()
        self.locations_info = {}
        self.sent = []      # every message sent to the "server"
        self.deaths_sent = 0

    async def send_msgs(self, msgs):
        self.sent += msgs

    async def send_death(self, text=""):
        self.deaths_sent += 1

    async def update_death_link(self, on):
        pass

    def on_deathlink(self, data):
        pass


fake = {
    "Utils": types.SimpleNamespace(init_logging=lambda *a, **k: None),
    "CommonClient": types.SimpleNamespace(ClientCommandProcessor=object, CommonContext=_CommonContext,
                                          get_base_parser=None, gui_enabled=False, server_loop=None,
                                          logger=types.SimpleNamespace(info=lambda *a: None)),
    "NetUtils": types.SimpleNamespace(ClientStatus=types.SimpleNamespace(CLIENT_GOAL=30)),
}
sys.modules.update(fake)
pkg = types.ModuleType("worlds.crash4")
pkg.__path__ = [os.path.join(ROOT, "worlds", "crash4")]
sys.modules["worlds"] = types.ModuleType("worlds")
sys.modules["worlds.crash4"] = pkg
client = importlib.import_module("worlds.crash4.client")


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
    check(ctx.deaths_sent == 2 and checks_sent(ctx) == [4941100], "first poll: 2 deaths and the check are sent")
    poll(ctx)
    poll(ctx)
    check(ctx.deaths_sent == 2 and checks_sent(ctx) == [4941100],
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
    check(ctx.deaths_sent == 2, "reconnect: old deaths are NOT sent again")
    check(checks_sent(ctx) == [4941101], "reconnect: a check the server does not have yet is sent again")

    # disconnected, then connected again but not logged in yet ("Enter slot name"): nothing is sent or lost
    slot = ctx.slot
    ctx.slot = None
    append(ctx, "DEATH\n")
    poll(ctx)
    check(ctx.deaths_sent == 2, "not logged in to the slot: a new death is not sent (and nothing fails)")
    ctx.slot = slot
    poll(ctx)
    check(ctx.deaths_sent == 3, "...it is sent once logged in again")
    poll(ctx)
    check(ctx.deaths_sent == 3, "...and only once")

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

    # a dangerous seed name from the server
    ctx3 = client.Crash4Context(None, None, root)
    ctx3.seed_name, ctx3.slot, ctx3.slot_data = "..\\..\\Windows", 1, {}
    ctx3._open_bridge()
    check(os.path.dirname(os.path.realpath(ctx3.bridge_dir)) == os.path.realpath(root),
          "a seed name with '..' still gets a folder inside the bridge root: " + os.path.basename(ctx3.bridge_dir))

print("\nall good")
