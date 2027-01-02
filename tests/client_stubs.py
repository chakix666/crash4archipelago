"""The real client.py on small stand-ins for the Archipelago modules it imports (used by test_client_bridge.py and
test_client_trouble.py)."""
import asyncio
import importlib
import logging
import os
import sys
import types

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)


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
bridge_io = importlib.import_module("worlds.crash4.bridge_io")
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
