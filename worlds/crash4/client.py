"""Archipelago client for Crash Bandicoot 4.

Sits between the Archipelago server (websocket) and the UE4SS Lua mod (plain
files). UE4SS Lua cannot open sockets, so the two programs talk through a
folder, the "bridge":

    <bridge_root>/active.txt                 name of the current seed folder
    <bridge_root>/<seed>/inbox.txt           client -> game (rewritten atomically)
    <bridge_root>/<seed>/outbox.txt          game -> client (game only appends)
    <bridge_root>/<seed>/slot_data.lua       the seed's settings, as a Lua table (rewritten on connect)

inbox.txt lines:
    SEED <seed_name> <slot>
    ITEM <index> <item_code>        every item received so far, in order
    DEATHS <n>                      DeathLink counter (game applies when n grows)
    SESSION <n>                     changes on every (re)connect: the game re-syncs its save then
    CHECKED <location_code>         a location of this seed already checked on the server
    MISSING <location_code>         a location of this seed not checked yet
    SCOUT <location> <own> <item> <flags>
                                    what is behind a location not checked yet (own = 1 when the item is for this
                                    game); only with the "show_level_items" option. Scouting creates no hints.

outbox.txt lines:
    LOC <location_code>             a check was made
    GOAL                            the game was beaten
    DEATH                           the player died (for DeathLink)
"""
import asyncio
import os
import time
import tempfile
from typing import List, Optional

import Utils
from CommonClient import (ClientCommandProcessor, CommonContext, get_base_parser, gui_enabled,
                          logger, server_loop)
from NetUtils import ClientStatus

from .bridge_format import slot_data_file


def default_bridge_root() -> str:
    base = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
    return os.path.join(base, "Crash4AP")


def _atomic_write(path: str, text: str) -> None:
    folder = os.path.dirname(path)
    fd, tmp = tempfile.mkstemp(dir=folder, prefix=".tmp_")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        os.replace(tmp, path)  # the Lua side never sees a half-written file
    except Exception:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise


class Crash4CommandProcessor(ClientCommandProcessor):
    def _cmd_bridge(self) -> None:
        """Show where the game bridge folder is."""
        logger.info(f"Bridge folder: {self.ctx.bridge_dir or self.ctx.bridge_root}")


class Crash4Context(CommonContext):
    game = "Crash Bandicoot 4"
    items_handling = 0b111  # receive everything, including our own items
    command_processor = Crash4CommandProcessor

    def __init__(self, server_address: Optional[str], password: Optional[str],
                 bridge_root: str) -> None:
        super().__init__(server_address, password)
        self.bridge_root = bridge_root
        self.bridge_dir: Optional[str] = None
        self.slot_data: dict = {}
        self.outbox_lines_done = 0
        self.death_counter = 0
        self.goal_sent = False
        self.session = 0
        os.makedirs(bridge_root, exist_ok=True)

    # --------------------------------------------------------- AP events
    async def server_auth(self, password_requested: bool = False) -> None:
        if password_requested and not self.password:
            await super().server_auth(password_requested)
        await self.get_username()
        await self.send_connect()

    def on_package(self, cmd: str, args: dict) -> None:
        if cmd == "RoomInfo":
            # remember the seed name ourselves: in the first real test ctx.seed_name was still None at Connected
            self.room_seed = args.get("seed_name")
        if cmd == "Connected":
            self.slot_data = args.get("slot_data", {})
            self.session = int(time.time() * 1000)  # unique per connect, even after a client restart
            self._open_bridge()
            if self.slot_data.get("death_link"):
                asyncio.create_task(self.update_death_link(True))
            if self.slot_data.get("show_level_items", True) and self.missing_locations:
                # ask once what is behind every location still to do (create_as_hint 0: no hint, nobody is told)
                asyncio.create_task(self.send_msgs([{"cmd": "LocationScouts", "create_as_hint": 0,
                                                     "locations": sorted(self.missing_locations)}]))
            self._write_inbox()
        elif cmd in ("ReceivedItems", "RoomUpdate", "LocationInfo"):
            self._write_inbox()

    def on_deathlink(self, data: dict) -> None:
        self.death_counter += 1
        self._write_inbox()
        super().on_deathlink(data)

    def run_gui(self) -> None:
        from kvui import GameManager

        class Crash4Manager(GameManager):
            logging_pairs = [("Client", "Archipelago")]
            base_title = "Archipelago Crash Bandicoot 4 Client"

        self.ui = Crash4Manager(self)
        self.ui_task = asyncio.create_task(self.ui.async_run(), name="UI")

    # ------------------------------------------------------------ bridge
    def _open_bridge(self) -> None:
        seed = self.seed_name or getattr(self, "room_seed", None) or "unknown_seed"
        name = f"{seed}_{self.slot}"
        self.bridge_dir = os.path.join(self.bridge_root, name)
        os.makedirs(self.bridge_dir, exist_ok=True)
        outbox = os.path.join(self.bridge_dir, "outbox.txt")
        open(outbox, "a").close()
        self.outbox_lines_done = 0  # re-read everything; the server de-duplicates
        self.goal_sent = False
        # Settings first, then active.txt: when the game sees the new seed, its settings are already there.
        _atomic_write(os.path.join(self.bridge_dir, "slot_data.lua"),
                      slot_data_file(self.slot_data, seed, self.slot))
        _atomic_write(os.path.join(self.bridge_root, "active.txt"), name)
        logger.info(f"Bridge ready at {self.bridge_dir}. Start Crash 4 with the Crash4AP mod.")

    def _write_inbox(self) -> None:
        if not self.bridge_dir:
            return
        seed = self.seed_name or getattr(self, "room_seed", None)
        lines: List[str] = [f"SEED {seed} {self.slot}"]
        for index, item in enumerate(self.items_received):
            lines.append(f"ITEM {index} {item.item}")
        lines.append(f"DEATHS {self.death_counter}")
        lines.append(f"SESSION {self.session}")
        lines += [f"CHECKED {loc}" for loc in sorted(self.checked_locations)]
        lines += [f"MISSING {loc}" for loc in sorted(self.missing_locations)]
        # scouted items (CommonContext keeps the server's LocationInfo answers in locations_info)
        for loc in sorted(self.missing_locations):
            info = self.locations_info.get(loc)
            if info is not None:
                own = 1 if info.player == self.slot else 0
                lines.append(f"SCOUT {loc} {own} {info.item} {info.flags}")
        _atomic_write(os.path.join(self.bridge_dir, "inbox.txt"), "\n".join(lines) + "\n")

    async def poll_outbox(self) -> None:
        if not self.bridge_dir:
            return
        path = os.path.join(self.bridge_dir, "outbox.txt")
        try:
            with open(path, "r", encoding="utf-8") as f:
                lines = f.read().splitlines()
        except FileNotFoundError:
            return
        new_lines = lines[self.outbox_lines_done:]
        self.outbox_lines_done = len(lines)

        locations = set()
        for raw in new_lines:
            parts = raw.strip().split()
            if not parts:
                continue
            if parts[0] == "LOC" and len(parts) == 2 and parts[1].isdigit():
                locations.add(int(parts[1]))
            elif parts[0] == "GOAL" and not self.goal_sent:
                self.goal_sent = True
                await self.send_msgs([{"cmd": "StatusUpdate", "status": ClientStatus.CLIENT_GOAL}])
            elif parts[0] == "DEATH" and self.slot_data.get("death_link"):
                await self.send_death("Crash died.")
        new_checks = locations - set(self.checked_locations)
        if new_checks:
            await self.send_msgs([{"cmd": "LocationChecks", "locations": sorted(new_checks)}])


async def bridge_loop(ctx: Crash4Context) -> None:
    while not ctx.exit_event.is_set():
        try:
            await ctx.poll_outbox()
        except Exception:
            logger.exception("Bridge poll failed")
        await asyncio.sleep(0.5)


def launch(*launch_args: str) -> None:
    Utils.init_logging("Crash4Client", exception_logger="Client")

    async def main(args) -> None:
        ctx = Crash4Context(args.connect, args.password, args.bridge_dir)
        ctx.server_task = asyncio.create_task(server_loop(ctx), name="ServerLoop")
        if gui_enabled:
            ctx.run_gui()
        ctx.run_cli()
        bridge_task = asyncio.create_task(bridge_loop(ctx), name="Crash4Bridge")
        await ctx.exit_event.wait()
        ctx.server_address = None
        await ctx.shutdown()
        await bridge_task

    import colorama
    parser = get_base_parser(description="Crash Bandicoot 4 Archipelago client")
    parser.add_argument("--bridge-dir", default=default_bridge_root(),
                        help="Folder shared with the Crash4AP UE4SS mod")
    args = parser.parse_args(launch_args)
    colorama.init()
    asyncio.run(main(args))
    colorama.deinit()


if __name__ == "__main__":
    launch()
