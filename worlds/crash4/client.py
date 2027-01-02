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

<bridge_root>/status.txt (client -> game, rewritten every few seconds; see status.py): the connection status
    STATE <state> / SERVER <address> / SLOT <name> / REASON <text> / TIME <unix seconds> / LAUNCHER <path> /
    VERSION <version>
<bridge_root>/last_connect.txt (client only, see last_connect.py): the last server / slot / password that worked;
    a client the game starts connects with them at once.
<bridge_root>/connect.txt (game -> client): a connect request from the game's connect box (F1): read, deleted, used.
<bridge_root>/chat.txt (game -> client): lines typed in the game's chat box (F2), handled like lines typed in this
    client's window (chat, !commands, /commands); see chat.py.
<bridge_root>/mod_info.txt (game -> client, at start-up): VERSION / MOD_DIR / UE4SS_LOG, for bug reports
    (see report.py).
<bridge_root>/reports/ (client): bug report zips (/report, F3 in the game); logs/UE4SS.previous.log: the game's log,
    copied when the game closes.
<bridge_root>/game.txt (game -> client, every 5 s): TIME <unix seconds>. A client started by the game
    (--from-game) closes itself when the game's process is gone (asked every 2 s); this heartbeat is the backup.

<bridge_root>/client.lock (client only, see one_client.py): held while a client runs, so a second one closes itself.

feed.txt (client -> game, appended; see feed.py): the in-game message feed, one server message per line:
    <number>\t<colour>\t<text>\t<colour>\t<text>...   only messages that involve this slot, plus chat

client_state.txt (the client's own memory for this seed, see bridge_io.py):
    OUTBOX_DONE <bytes>             how much of outbox.txt is handled (old deaths are never sent again)
    DEATHS <n>                      DeathLinks received so far (kept over client restarts)
"""
import argparse
import asyncio
import json
import logging
import os
import time
import tempfile
from typing import List, Optional

import Utils
from CommonClient import (ClientCommandProcessor, CommonContext, get_base_parser, gui_enabled,
                          logger, server_loop)
from NetUtils import ClientStatus

from .bridge_format import slot_data_file
from .bridge_io import ClientState, bridge_folder_name, is_inside, read_outbox
from .feed import concerns_us, feed_line, keep_last, parse_line, segments, split_lines
from .chat import FILE as CHAT_FILE, chat_lines
from .report import address_without_login, build_report, keep_previous_log, read_mod_info, split_login
from .one_client import WAIT_FROM_GAME_S, WAIT_S, ClientLock
from .last_connect import FILE as LAST_CONNECT_FILE, REQUEST_FILE as CONNECT_REQUEST_FILE, last_connect_text, \
    parse_last_connect
from .game_process import GameProcess
from .status import GAME_EXE, connection_state, friendly_error, game_gone, game_gone_unseen, game_time, \
    refusal_reason, status_text

FEED_MAX_LINES = 200  # feed.txt is cut back to the newest FEED_KEEP_LINES when it grows past this
FEED_KEEP_LINES = 50
GAME_FRESH_S = 12     # the game writes game.txt every 5 s while it runs


class _Collect(logging.Handler):
    """Collects what the client logs while it handles one command from the game (for the game's feed)."""
    def __init__(self) -> None:
        super().__init__()
        self.lines: List[str] = []

    def emit(self, record: logging.LogRecord) -> None:
        try:
            self.lines.extend(line for line in record.getMessage().splitlines() if line.strip())
        except Exception:
            pass


def _window_visible(visible: bool) -> None:
    """Hide / show the client's window without closing it (kivy's own window calls)."""
    from kivy.core.window import Window
    if visible:
        Window.show()
    else:
        Window.hide()


def build_name() -> str:
    """Which build of the apworld this is (tools/build_apworld.py adds build_info.py; none when run from source)."""
    try:
        from .build_info import BUILD  # type: ignore
        return BUILD
    except Exception:
        return "from source"


def client_version() -> str:
    """The release this client is from, e.g. "1.0.4" (archipelago.json, also inside the apworld); "" when unknown."""
    path = os.path.join(os.path.dirname(__file__), "archipelago.json")
    try:  # (through this file's own loader: inside an apworld there is no file on the disk to open)
        return str(json.loads(__loader__.get_data(path))["world_version"])
    except Exception:
        return ""


def starting_item_names(items, slot, name_of) -> List[str]:
    """The starting items (Archipelago sends them with location -2) as names, a repeated item counted once with
    "x2" ("Progressive Dimension Pass x2"), in the order they came."""
    counts: dict = {}
    for item in items:
        if getattr(item, "location", None) == -2:
            name = name_of(item.item, slot)
            counts[name] = counts.get(name, 0) + 1
    return [name if n == 1 else f"{name} x{n}" for name, n in counts.items()]


def _client_log_path() -> Optional[str]:
    """This client's log file (Archipelago's file handler), if there is one."""
    for h in logging.getLogger().handlers:
        name = getattr(h, "baseFilename", None)
        if name:
            return name
    return None


def launcher_path() -> Optional[str]:
    """ArchipelagoLauncher.exe of the installed Archipelago this client runs from (None when run from source)."""
    try:
        if getattr(Utils, "is_frozen", lambda: False)():
            path = Utils.local_path("ArchipelagoLauncher.exe")
            return path if os.path.isfile(path) else None
    except Exception:
        pass
    return None


def default_bridge_root() -> str:
    # the same folder the game mod uses: %LOCALAPPDATA%\Crash4AP, else <home>\AppData\Local\Crash4AP
    base = os.environ.get("LOCALAPPDATA") or os.path.join(os.path.expanduser("~"), "AppData", "Local")
    return os.path.join(base, "Crash4AP")


# On every (re)connect Archipelago empties its item list, and the server sends the items right after "Connected" (in
# the same message batch, and only when there ARE items). An inbox written at Connected would have the new SESSION but
# no ITEM lines, and a game that read that version would re-sync the save as if nothing had been received (every gem,
# relic and tape taken out until the next inbox). So the inbox waits for the items, or this long when none come.
INBOX_WAIT_S = 1.0

REQUEST_KEPT_S = 120.0   # a connect request that could not be read is tried again this long
REPLACE_TRIES = 10       # Windows refuses to replace a file while the game has it open for reading:
REPLACE_WAIT_S = 0.05    # try again a few times (at most 0.5 s in all) before giving up
# (The client does nothing else meanwhile. So a file that bridge_loop writes again by itself is tried ONCE, tries=1:
# its next try comes 0.5 s later, and the client goes on answering the server.)


def _atomic_write(path: str, text: str, tries: int = REPLACE_TRIES) -> None:
    folder = os.path.dirname(path)
    fd, tmp = tempfile.mkstemp(dir=folder, prefix=".tmp_")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        for attempt in range(tries):  # the Lua side never sees a half-written file
            try:
                os.replace(tmp, path)
                break
            except PermissionError:
                if attempt == tries - 1:
                    raise
                time.sleep(REPLACE_WAIT_S)
    except Exception:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise


class Crash4CommandProcessor(ClientCommandProcessor):
    def _cmd_bridge(self) -> None:
        """Show where the game bridge folder is."""
        logger.info(f"Bridge folder: {self.ctx.bridge_dir or self.ctx.bridge_root}")

    def _cmd_show(self) -> None:
        """Show this client's window (a client the game starts runs without one)."""
        logger.info(self.ctx.show_window())

    def _cmd_hide(self) -> None:
        """Hide this client's window again; the client keeps running."""
        logger.info(self.ctx.hide_window())

    def _cmd_restart(self) -> None:
        """Close this client so the game starts a fresh one (typed in the game's chat box, F2)."""
        self.ctx.restart_for_game()

    def _cmd_report(self, *note: str) -> None:
        """Make a bug report: /report what happened (F3 in the game does the same)."""
        self.ctx.make_report(" ".join(note))


class Crash4Context(CommonContext):
    game = "Crash Bandicoot 4"
    items_handling = 0b111  # receive everything, including our own items
    command_processor = Crash4CommandProcessor

    def __init__(self, server_address: Optional[str], password: Optional[str],
                 bridge_root: str) -> None:
        address, slot, link_password = split_login(server_address)
        super().__init__(address or None, password or link_password or None)
        if slot:
            self.username = slot
        self.bridge_root = bridge_root
        self.bridge_dir: Optional[str] = None
        self.slot_data: dict = {}
        self.state = ClientState()  # loaded from the seed folder when the bridge opens
        self.sent_this_connection: set = set()
        self.scouted: set = set()  # locations already asked about (LocationScouts) this connection
        self.goal_sent = False
        self.bridge_files_pending = False  # slot_data.lua / active.txt still to write
        self.bridge_fail_logged = False
        self.connect_gen = 0  # counts the game's connect requests (connect_from_game): old questions see it change
        self.connect_lock = asyncio.Lock()  # one connect request at a time
        self.switching = False  # a connect request from the game is being carried out
        self.request_left = None  # a taken connect request whose file could not be deleted (take_connect_request)
        self.session = 0
        self.feed_number = 0  # number of the last feed.txt line written (only ever grows)
        self.refused = ""  # why the server refused the last login, in plain words (cleared on the next try)
        self.last_error = ""  # the last connection problem (cleared once connected)
        self.status_written = ("", 0.0)  # (what, when) was last written to status.txt
        self.from_game = False  # started by the game mod: close when the game is closed
        self.command_from_game = False  # a /command typed in the game's chat box is running now
        self.game_process = GameProcess(GAME_EXE)
        self.game_seen = False  # Windows has shown the game's process running at least once
        self.version_checked = False  # the mod was asked for its version (check_mod_version)
        self.status_fail_logged = False
        self.window_hidden = False  # /hide put the window away (the client keeps running)
        self.started = time.time()
        self.inbox_pending = False  # inbox.txt still has to be written (again)
        self.inbox_fail_logged = False
        self.inbox_wait_until = 0.0  # after Connected: the inbox waits for the item list until then (see INBOX_WAIT_S)
        self.room_seed: Optional[str] = None  # the seed name from RoomInfo (ctx.seed_name can still be empty then)
        self._tasks: set = set()  # background jobs started with _spawn (kept so they are not lost, see there)
        os.makedirs(bridge_root, exist_ok=True)

    def _spawn(self, coro) -> None:
        """Start a background job (e.g. a message to the server). The job is kept in self._tasks until it ends, so
        Python cannot throw it away half-way, and an error inside it is written to the log instead of vanishing."""
        try:
            task = asyncio.get_running_loop().create_task(coro)
        except RuntimeError:  # no event loop running (only in tests): nothing can run it
            coro.close()
            return
        self._tasks.add(task)

        def done(t: "asyncio.Task") -> None:
            self._tasks.discard(t)
            if not t.cancelled() and t.exception() is not None:
                logger.error("A background job of the client failed", exc_info=t.exception())
        task.add_done_callback(done)

    # --------------------------------------------------------- AP events
    async def server_auth(self, password_requested: bool = False) -> None:
        # the server asks for a password and none is known yet: it is needed, not wrong (a wrong one is refused with
        # InvalidPassword, see REFUSAL_WORDS)
        gen = self.connect_gen
        self.refused = "password needed" if password_requested and not self.password else ""
        if password_requested and not self.password:
            await super().server_auth(password_requested)
        # the game asked for a NEW connection while this question waited: it belongs to
        # the old connection, which is being closed. Send nothing for it.
        if self.connect_gen != gen:
            return
        await self.get_username()
        await self.send_connect()

    def on_package(self, cmd: str, args: dict) -> None:
        # Archipelago treats an error here as a lost connection: a bridge file the game holds open for a moment must
        # not cost the connection. bridge_loop writes it again.
        try:
            self._on_package(cmd, args)
        except Exception:
            logger.exception(f"Updating the bridge files after {cmd} failed (tried again every 0.5 s)")

    def _on_package(self, cmd: str, args: dict) -> None:
        if cmd == "RoomInfo":
            # remember the seed name ourselves: in the first real test ctx.seed_name was still None at Connected
            self.room_seed = args.get("seed_name")
        if cmd == "Connected":
            self.refused, self.last_error = "", ""
            self.save_last_connect()
            self.slot_data = args.get("slot_data", {})
            # unique per connect, even after a client restart; always higher than the last one (two connects in one
            # millisecond must not get the same number)
            self.session = max(int(time.time() * 1000), self.session + 1)
            self.inbox_wait_until = time.time() + INBOX_WAIT_S  # written once the items are here (inbox_catch_up)
            # DeathLink and scouting first: they do not need the bridge files, and a
            # bridge file that cannot be written yet (below) must not skip them
            # (on or off: this client may have been connected to another seed before)
            self._spawn(self.update_death_link(bool(self.slot_data.get("death_link"))))
            self.scouted = set()
            self._scout_missing()
            self._open_bridge()
        elif cmd in ("ReceivedItems", "RoomUpdate", "LocationInfo"):
            if cmd == "ReceivedItems":
                self.inbox_wait_until = 0.0  # the item list is complete again
                if args.get("index") == 0:
                    self._show_starting_items()
            if cmd == "RoomUpdate":
                self._scout_missing()
            self.write_inbox_now()

    def _show_starting_items(self) -> None:
        """Once per seed: "You start with: ..." in the game's feed (shown when the map appears). Starting items are
        the ones Archipelago sends with location -2 (the YAML's start_inventory, and anything the generator gives at
        the start). Nothing is shown when there are none."""
        if self.state.start_shown or not self.bridge_dir:
            return
        names = starting_item_names(self.items_received, self.slot,
                                    lambda item, slot: self.item_names.lookup_in_slot(item, slot))
        self.state.start_shown = True
        self._save_state()
        if names:
            text = "You start with: " + ", ".join(names)
            logger.info(text)
            self.feed_text(text)

    def _scout_missing(self) -> None:
        """Ask what is behind every location still to do that has no answer yet and was not asked this connection
        (create_as_hint 0: no hint, nobody is told). Used by the level panel's "Items:" line."""
        if not self.slot_data.get("show_level_items", True):
            return
        ask = set(self.missing_locations) - set(self.locations_info) - self.scouted
        if ask:
            self.scouted |= ask
            self._spawn(self.send_msgs([{"cmd": "LocationScouts", "create_as_hint": 0,
                                         "locations": sorted(ask)}]))

    # ------------------------------------------------- connection status
    # Archipelago stops a refused login with an exception before on_package sees it, so the reasons are caught here.
    def event_invalid_slot(self):
        self.refused = refusal_reason(["InvalidSlot"])
        self.username = None  # a remembered or old slot name was wrong: ask for it at the next /connect
        super().event_invalid_slot()

    def event_invalid_game(self):
        self.refused = refusal_reason(["InvalidGame"])
        super().event_invalid_game()

    def handle_connection_loss(self, msg: str) -> None:
        self.last_error = friendly_error(msg)
        super().handle_connection_loss(msg)

    async def send_connect(self, **kwargs) -> None:
        self.refused = ""  # a new login attempt: the last refusal no longer applies
        await super().send_connect(**kwargs)

    def current_status(self) -> "tuple[str, str]":
        if self.switching:
            return "connecting", ""  # (not the old server any more)
        server = self.server
        return connection_state(
            has_socket=bool(server and getattr(server, "socket", None)),
            logged_in=self.slot is not None,
            address=self.server_address,
            refused=self.refused,
            error=self.last_error,
            reconnecting=getattr(self, "autoreconnect_task", None) is not None,
            waiting_for_input=getattr(self, "input_requests", 0) > 0,
            hidden=self.hidden(),
        )

    def hidden(self) -> bool:
        """No window: a client the game started runs without one, or /hide put it away."""
        return self.from_game and (getattr(self, "ui", None) is None or self.window_hidden)

    def write_status(self, force_state: Optional[str] = None, now: Optional[float] = None) -> None:
        """Rewrite status.txt when the status changed, or every 2 s anyway (the game uses TIME to see we run)."""
        now = time.time() if now is None else now
        state, reason = (force_state, "") if force_state else self.current_status()
        slot = self.own_name() if self.slot is not None else (getattr(self, "username", None) or "")
        server = address_without_login(self.server_address)  # (a login in the address is never shown)
        what = f"{state}|{reason}|{server}|{slot}"
        if what == self.status_written[0] and now - self.status_written[1] < 2:
            return
        _atomic_write(os.path.join(self.bridge_root, "status.txt"),
                      status_text(state, server, slot, reason, now, launcher_path(), client_version()),
                      REPLACE_TRIES if force_state else 1)
        self.status_written = (what, now)
        self.status_fail_logged = False

    def mod_version(self) -> str:
        """The mod's version, as it wrote it at the game's last start (for the bug report)."""
        info = read_mod_info(self.bridge_root)
        return info.get("VERSION") or ("older than 1.0.4" if info else "? (the game has not been started yet)")

    def check_mod_version(self, now: Optional[float] = None) -> None:
        """A mod older than 1.0.4 does not know its version, so the client tells the player to update it, once, when the
        game runs. (From 1.0.4 on the mod compares the two itself, ui_status.lua.)"""
        if self.version_checked or not self.feed_folder():
            return
        try:
            with open(os.path.join(self.bridge_root, "game.txt"), encoding="utf-8") as f:
                beat = game_time(f.read())
        except OSError:
            return
        if beat is None or (time.time() if now is None else now) - beat > GAME_FRESH_S:
            return  # (the game does not run: mod_info.txt is from another day, perhaps from before an update)
        self.version_checked = True
        info = read_mod_info(self.bridge_root)
        if info and not info.get("VERSION"):
            text = f"The mod in the game is older than this client ({client_version()}): install the new mod files too"
            logger.warning(text)
            self.feed_text(text, "orange")

    def game_closed(self, now: Optional[float] = None, running: Optional[bool] = None) -> bool:
        """Only for a client the game started: is the game gone? running = what Windows says about the game's
        process (None = unknown: then the game.txt heartbeat decides)."""
        if not self.from_game:
            return False
        if running and not self.game_seen:
            logger.info(f"Watching the game ({GAME_EXE}): this client closes when the game is closed.")
        if running:
            self.game_seen = True
        # "not running" only counts once the game was seen running: a wrong process name must never close the
        # client at start; until then (and when Windows cannot be asked) the game.txt heartbeat decides
        if running is not None and self.game_seen:
            return game_gone(None, 0, 0, running)
        try:
            with open(os.path.join(self.bridge_root, "game.txt"), encoding="utf-8") as f:
                text = f.read()
        except OSError:
            text = None
        now = time.time() if now is None else now
        # never saw the game, Windows finds none AND the heartbeat stopped: the game was closed while this client was
        # still starting (the launcher takes ~12 s): close now instead of after the 60 s + 30 s backup
        if running is False and not self.game_seen and game_gone_unseen(text, now):
            return True
        return game_gone(text, now, self.started)

    # ------------------------------------------------- remember the connection
    def save_last_connect(self) -> None:
        """After a successful login: remember what worked, for the next time the game starts the client."""
        slot = getattr(self, "auth", None) or getattr(self, "username", None)
        # (no login in the saved address; the password has its own PASSWORD line)
        server = address_without_login(getattr(self, "server_address", None))
        if not server or not slot:
            return
        try:
            _atomic_write(os.path.join(self.bridge_root, LAST_CONNECT_FILE),
                          last_connect_text(server, slot, getattr(self, "password", None)))
        except OSError:
            logger.exception("Could not save the connection details")

    def use_last_connect(self) -> bool:
        """For a client the game started with no server given: take the saved details. True when there were any."""
        try:
            with open(os.path.join(self.bridge_root, LAST_CONNECT_FILE), encoding="utf-8") as f:
                last = parse_last_connect(f.read())
        except OSError:
            last = None
        if not last:
            return False
        self.use_details(last)  # Archipelago logs in with the saved slot name without asking
        logger.info(f"Connecting with the last details that worked: {last['slot']} at {last['server']} "
                    f"(to use other details, type /connect <address> in this window).")
        return True

    def take_connect_request(self) -> Optional[dict]:
        """A connect request from the game's connect box (connect.txt): take it, return it (or None).

        Taken like chat.txt: first renamed to connect.txt.taking, then read and deleted. A newer request the game
        writes meanwhile lands in a fresh connect.txt and is taken next time; reading first and deleting after could
        delete that newer request unread. One that cannot be read now (a virus scanner has it open) is kept for the
        next round."""
        path = os.path.join(self.bridge_root, CONNECT_REQUEST_FILE)
        taking = path + ".taking"
        try:
            os.replace(path, taking)
            self.request_left = None
        except OSError:
            # no new request (or the game is still writing it: next time): one left over from the last round?
            try:
                if time.time() - os.path.getmtime(taking) > REQUEST_KEPT_S:
                    os.remove(taking)
                    return None
            except OSError:
                return None
        try:
            with open(taking, encoding="utf-8") as f:
                text = f.read()
        except OSError:
            return None
        done = self.request_left == text  # (carried out already, only its file was still there)
        try:
            os.remove(taking)
            self.request_left = None
        except OSError:
            self.request_left = text
        return None if done else parse_last_connect(text)

    def use_details(self, details: dict) -> None:
        """Log in with these details next (server, slot, password): the slot name is used without asking. The server
        may be a slot link (archipelago://slot:password@host): what it says wins, and the address is kept without it."""
        self.server_address, slot, password = split_login(details["server"])
        self.username = slot or details["slot"]
        self.password = password or details["password"] or None
        self.auth = None  # (the slot name of the old connection must not be reused: get_username takes the new one)
        self.refused, self.last_error = "", ""

    async def connect(self, address: Optional[str] = None) -> None:
        """Archipelago's own connect (/connect, connect_from_game), with a login taken out of the address first:
        Archipelago writes the address into its log as it is."""
        if address:
            address, slot, password = split_login(address)
            self.username = slot or self.username
            self.password = password or self.password
        await super().connect(address or None)

    async def connect_from_game(self, details: dict) -> None:
        """The connect box in the game asked for another server / slot: drop the current connection, connect anew.
        Runs beside bridge_loop (closing the old connection can take a while). With several requests in a row only the
        newest one connects."""
        logger.info(f"The game asks to connect: {details['slot']} at {address_without_login(details['server'])}")
        # a question still waiting for typed input (slot name, password) can never be answered without a window:
        # let it go first, or the old connection would wait on it for ever
        self.connect_gen += 1
        gen = self.connect_gen
        while getattr(self, "input_requests", 0) > 0:
            self.input_requests -= 1
            self.input_queue.put_nowait(None)
        self.switching = True
        try:
            async with self.connect_lock:
                # close the old connection FIRST: the question let go above carries on while it closes, and
                # Archipelago's server_auth then writes None into self.password. The new details set AFTER that win
                # (otherwise the password typed in the connect box would be wiped and the game would ask for it again).
                await self.stop_connecting()
                await self.disconnect()
                await asyncio.sleep(0)  # (one more turn for a let-go question)
                if self.connect_gen != gen:
                    return
                self.use_details(details)
                await self.connect(self.server_address)  # (its own disconnect has nothing left to do)
        finally:
            if self.connect_gen == gen:
                self.switching = False

    async def stop_connecting(self) -> None:
        """An attempt to connect that has no answer yet: give it up. Archipelago's disconnect would wait for it, up to
        20 s with a server that takes the connection and then says nothing."""
        task = getattr(self, "server_task", None)
        if task is not None and not task.done() and not self.server:
            self.disconnected_intentionally = True  # (no automatic reconnect)
            task.cancel()
            await asyncio.wait([task])

    def take_chat(self) -> List[str]:
        """Lines from the game's chat box: chat.txt is moved aside first (the game may append to a new one at once),
        then read and deleted."""
        path = os.path.join(self.bridge_root, CHAT_FILE)
        taken = path + ".sending"
        try:
            os.replace(path, taken)  # fails while the game has the file open: try again next time
        except OSError:
            return []
        try:
            with open(taken, encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            text = ""
        try:
            os.remove(taken)
        except OSError:
            pass
        return chat_lines(text)

    def chat_from_game(self, line: str) -> None:
        """A line from the game's chat box, handled like a line typed in this window. "/" commands are the
        client's own: they work while not connected too, and what they answer goes to the game's feed as well."""
        if line.startswith("/"):
            answer = _Collect()
            logger.addHandler(answer)
            self.command_from_game = True  # (/report: no folder opens over the game)
            try:
                self.command_processor(self)(line)
            finally:
                self.command_from_game = False
                logger.removeHandler(answer)
            for text in answer.lines:
                self.feed_text(text)
            return
        if self.slot is None:
            logger.info(f"From the game, not sent (not connected): {line}")
            return
        self.command_processor(self)(line)

    # ------------------------------------------------- the window (/show, /hide)
    def show_window(self) -> str:
        if getattr(self, "ui", None) is None:
            self.run_gui()
            self.window_hidden = False
            return "Client window opened. /hide puts it away again (the client keeps running)."
        if self.window_hidden:
            _window_visible(True)
            self.window_hidden = False
            return "Client window shown again."
        return "The client window is already open."

    def hide_window(self) -> str:
        if getattr(self, "ui", None) is None or self.window_hidden:
            return "The client window is already hidden (/show brings it back)."
        _window_visible(False)
        self.window_hidden = True
        return "Client window hidden; the client keeps running (/show brings it back)."

    # ------------------------------------------------- bug reports (/report, F3 in the game; see report.py)
    def make_report(self, note: str) -> Optional[str]:
        """Build the bug report zip. From the game the answer goes to the feed; typed in this window, its folder
        opens too."""
        facts = {
            "Client version": client_version() or "?",
            "Mod version": self.mod_version(),
            "Crash 4 apworld build": build_name(),
            "Archipelago version": getattr(Utils, "__version__", "?"),
            "Seed folder": self.bridge_dir or "(not logged in to a slot)",
            "Slot": str(getattr(self, "auth", None) or "?"),
            "Server": address_without_login(getattr(self, "server_address", None)) or "?",
            "Connected": "yes" if self.slot is not None else "no",
            "Started by the game": "yes" if self.from_game else "no",
        }
        try:
            path = build_report(self.bridge_root, self.bridge_dir, _client_log_path(), note, facts,
                                password=getattr(self, "password", None))
        except Exception as e:
            logger.error(f"Could not make the bug report: {e}")
            return None
        logger.info(f"Bug report saved: {path} (send this file with your bug report). It holds your game and log "
                    "paths, with your Windows user name: look through it before you post it publicly.")
        if not getattr(self, "command_from_game", False) and hasattr(os, "startfile"):
            try:
                os.startfile(os.path.dirname(path))  # the folder, in Windows Explorer
            except OSError:
                pass
        return path

    def keep_game_log(self) -> None:
        """The game is gone (closed or crashed): keep a copy of its log before it starts again and writes a new
        one, so a report made after a crash still has it."""
        try:
            copy = keep_previous_log(self.bridge_root)
            if copy:
                logger.info(f"Kept the game's log of this session for bug reports: {copy}")
        except OSError as e:
            logger.info(f"Could not keep a copy of the game's log: {e}")

    def restart_for_game(self) -> None:
        """/restart: close this client; the game starts a fresh one once it sees it closed."""
        logger.info("Restarting: this client closes, the game starts a new one.")
        self.close_client()

    def close_client(self) -> None:
        """Close the whole client, window included, like Archipelago's own /exit. Only setting exit_event is not
        enough: the shutdown then waits for the window, which stays open."""
        if getattr(self, "ui", None):
            self.ui.stop()
        self.exit_event.set()

    def on_print_json(self, args: dict) -> None:
        super().on_print_json(args)  # the client window and its log, as usual
        try:
            self._feed(args)
        except Exception:
            logger.exception("Could not write the in-game message feed")

    def _feed(self, args: dict) -> None:
        """Write a server message that involves this slot to feed.txt for the in-game message feed."""
        if not self.bridge_dir or self.slot is None or not concerns_us(args, self.slot_concerns_self):
            return
        segs = segments(args.get("data", []), self.slot_concerns_self,
                        lambda p: self.player_names.get(p, f"Player {p}"),
                        lambda i, p: self.item_names.lookup_in_slot(i, p),
                        lambda loc, p: self.location_names.lookup_in_slot(loc, p))
        self._feed_write(self.bridge_dir, segs)

    def feed_folder(self) -> Optional[str]:
        """The seed folder the game reads feed.txt from: ours once logged in, else the one the game uses now."""
        if self.bridge_dir:
            return self.bridge_dir
        try:
            with open(os.path.join(self.bridge_root, "active.txt"), encoding="utf-8") as f:
                name = f.read().strip()
        except OSError:
            return None
        folder = os.path.join(self.bridge_root, name)
        return folder if name and is_inside(self.bridge_root, folder) and os.path.isdir(folder) else None

    def feed_text(self, text: str, colour: str = "") -> None:
        """Put the client's own words into the game's feed (e.g. the answer to /help typed in the F2 box)."""
        folder = self.feed_folder()
        if folder:
            self._feed_write(folder, [(colour, text)])

    def _feed_write(self, folder: str, segs) -> None:
        path = os.path.join(folder, "feed.txt")
        try:
            with open(path, encoding="utf-8") as f:
                lines = f.readlines()
        except FileNotFoundError:
            lines = []
        # The number only grows, also over client restarts: above the last line already in the file, and never
        # below the clock in milliseconds (in case the file was deleted).
        last = parse_line(lines[-1]) if lines else None
        new: List[str] = []
        for piece in split_lines(segs):  # a reply over several lines (e.g. !help): one feed line each
            number = max(self.feed_number + 1, (last[0] + 1) if last else 0, int(time.time() * 1000))
            line = feed_line(number, piece)
            if line is None:
                continue
            self.feed_number = number
            lines.append(line)
            new.append(line)
        if not new:
            return
        if len(lines) > FEED_MAX_LINES:
            try:
                _atomic_write(path, "".join(keep_last(lines, FEED_KEEP_LINES)), 1)
                return
            except PermissionError:
                pass  # (the game reads it right now: cut back with the next message)
        with open(path, "a", encoding="utf-8", newline="\n") as f:
            f.write("".join(new))  # one write: the game only reads complete lines

    def own_name(self):
        """This slot's player name (the "source" the server puts on our own DeathLinks)."""
        names = getattr(self, "player_names", None) or {}
        return names.get(self.slot) or getattr(self, "auth", None)

    def on_deathlink(self, data: dict) -> None:
        # The server sends every DeathLink to everyone with the DeathLink tag, the sender too. Archipelago's
        # client only recognises the LAST death it sent (by its time), so when two deaths went out together (e.g.
        # both saved up during a reconnect) the first came back and killed Crash again.
        # A death that comes from this slot is never applied.
        if data.get("source") is not None and data.get("source") == self.own_name():
            return
        if not self.slot_data.get("death_link"):
            return  # (this seed has DeathLink off)
        self.state.deaths += 1
        self._save_state()  # kept over client restarts (the game only applies DEATHS when it grows)
        self.write_inbox_now()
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
        seed = self.seed_name or self.room_seed or "unknown_seed"
        # the seed name comes from the server: cleaned before it becomes a folder name, and checked to stay inside
        name = bridge_folder_name(seed, self.slot)
        folder = os.path.join(self.bridge_root, name)
        if not is_inside(self.bridge_root, folder):
            raise ValueError(f"bridge folder {folder!r} is not inside {self.bridge_root!r}")
        # first what a failed write below must not keep from the seed before
        self.sent_this_connection = set()
        self.goal_sent = False
        self.bridge_files_pending = True  # until everything below is written (_write_bridge_files)
        self.bridge_fail_logged = False
        # what this seed folder already handled: old deaths in outbox.txt are never sent again, and the DeathLink
        # count carries on from where it was (also after a client restart)
        self.state = ClientState.load(folder)
        self.bridge_dir = folder
        self._write_bridge_files()

    def _write_bridge_files(self) -> None:
        """The seed folder, its settings (slot_data.lua), then active.txt: the game switches to this seed folder when
        it sees active.txt, and its settings are already there. (Windows can refuse a write while the game or a virus
        scanner holds the file; bridge_loop calls this again until it works, so the game never stays on the old
        seed.)"""
        name = os.path.basename(self.bridge_dir)
        os.makedirs(self.bridge_dir, exist_ok=True)
        open(os.path.join(self.bridge_dir, "outbox.txt"), "a").close()
        self._save_state()
        _atomic_write(os.path.join(self.bridge_dir, "slot_data.lua"),
                      slot_data_file(self.slot_data, name, self.slot), 1)
        _atomic_write(os.path.join(self.bridge_root, "active.txt"), name, 1)
        self.bridge_files_pending = False
        logger.info(f"Bridge ready at {self.bridge_dir}. Start Crash 4 with the Crash4AP mod.")

    def _save_state(self) -> None:
        if self.bridge_dir:
            _atomic_write(os.path.join(self.bridge_dir, ClientState.FILE), self.state.text())

    def inbox_catch_up(self) -> None:
        """Called by the bridge loop: a connect that brought no items (none received yet) still gets its inbox, and an
        inbox that could not be written is written again, until it works."""
        if self.inbox_wait_until and time.time() >= self.inbox_wait_until:
            self.inbox_wait_until = 0.0
            self.inbox_pending = True
        if self.inbox_pending and self.slot is not None:  # still connected (a lost connection empties the item list)
            self._write_inbox()

    def write_inbox_now(self) -> None:
        """Something for the game has come: write it at once; if the game reads the file right now, bridge_loop does
        it 0.5 s later (inbox_catch_up)."""
        try:
            self._write_inbox()
        except PermissionError:
            pass

    def _write_inbox(self) -> None:
        if not self.bridge_dir or self.inbox_wait_until:
            return  # (no seed yet, or just connected and the item list is not here yet)
        self.inbox_pending = True  # until it is written
        seed = self.seed_name or self.room_seed
        lines: List[str] = [f"SEED {seed} {self.slot}"]
        for index, item in enumerate(self.items_received):
            lines.append(f"ITEM {index} {item.item}")
        lines.append(f"DEATHS {self.state.deaths}")
        lines.append(f"SESSION {self.session}")
        lines += [f"CHECKED {loc}" for loc in sorted(self.checked_locations)]
        lines += [f"MISSING {loc}" for loc in sorted(self.missing_locations)]
        # scouted items (CommonContext keeps the server's LocationInfo answers in locations_info)
        for loc in sorted(self.missing_locations):
            info = self.locations_info.get(loc)
            if info is not None:
                own = 1 if info.player == self.slot else 0
                lines.append(f"SCOUT {loc} {own} {info.item} {info.flags}")
        _atomic_write(os.path.join(self.bridge_dir, "inbox.txt"), "\n".join(lines) + "\n", 1)
        self.inbox_pending = self.inbox_fail_logged = False

    async def poll_outbox(self) -> None:
        """Send what the game wrote to outbox.txt (only complete lines; see bridge_io.read_outbox)."""
        # Only while logged in to the slot. Between a disconnect and the next login (e.g. waiting at "Enter slot
        # name") there is no slot: sending a death failed (KeyError in send_death, seen) and the death was
        # lost. Whatever the game writes meanwhile stays in outbox.txt and is sent after the login.
        if not self.bridge_dir or self.slot is None or self.server is None:
            return
        try:
            with open(os.path.join(self.bridge_dir, "outbox.txt"), "rb") as f:
                data = f.read()
        except FileNotFoundError:
            return
        read = read_outbox(data, self.state.outbox_done)
        if read.end != self.state.outbox_done:
            # saved BEFORE sending the deaths: a death goes out at most once, even if the client stops right here
            self.state.outbox_done = read.end
            self._save_state()
        if read.goal and not self.goal_sent:
            self.goal_sent = True
            await self.send_msgs([{"cmd": "StatusUpdate", "status": ClientStatus.CLIENT_GOAL}])
        # several at once were made while not connected: together they are one death for the others
        if self.slot_data.get("death_link") and read.new_deaths:
            await self.send_death("Crash died.")
        # every location still to do on the server, sent once per connection (a reconnect sends any left again)
        new_checks = (read.locations & set(self.missing_locations)) - self.sent_this_connection
        if new_checks:
            self.sent_this_connection |= new_checks
            await self.send_msgs([{"cmd": "LocationChecks", "locations": sorted(new_checks)}])


async def bridge_loop(ctx: Crash4Context) -> None:
    rounds = 0
    while not ctx.exit_event.is_set():
        rounds += 1
        try:
            await ctx.poll_outbox()
        except Exception:
            logger.exception("Bridge poll failed")
        if ctx.bridge_files_pending and ctx.bridge_dir and ctx.slot is not None:
            try:
                ctx._write_bridge_files()
            except Exception:
                # tried again every round; logged once, so a file held for long does not flood the log
                if not ctx.bridge_fail_logged:
                    ctx.bridge_fail_logged = True
                    logger.exception("The bridge files (slot_data.lua / active.txt) could not be written yet: "
                                     "trying again every 0.5 s")
        try:
            ctx.write_status()
        except Exception:
            if not ctx.status_fail_logged:  # (once: it is written again every round)
                ctx.status_fail_logged = True
                logger.exception("status.txt could not be written yet: trying again every 0.5 s")
        try:
            ctx.check_mod_version()
        except Exception:
            logger.exception("Checking the mod's version failed")
        try:
            ctx.inbox_catch_up()
        except Exception:
            if not ctx.inbox_fail_logged:  # (once, like the files above)
                ctx.inbox_fail_logged = True
                logger.exception("inbox.txt could not be written yet: trying again every 0.5 s")
        try:
            request = ctx.take_connect_request()
            if request:
                ctx._spawn(ctx.connect_from_game(request))  # (beside this loop: status.txt must go on)
        except Exception:
            logger.exception("Connecting as the game asked failed")
        try:
            for line in ctx.take_chat():
                ctx.chat_from_game(line)
        except Exception:
            logger.exception("Sending chat from the game failed")
        check_game = ctx.from_game and rounds % 4 == 0  # every 2 s
        # asked on a thread: the client keeps answering the server meanwhile, but this loop waits for the answer
        # (at most tasklist's 5 s timeout, game_process.py) before its next round
        running = await asyncio.to_thread(ctx.game_process.running) if check_game else None
        if check_game and ctx.game_closed(running=running):
            ctx.keep_game_log()
            logger.info("The game was closed: closing this client too (it was started by the game).")
            ctx.close_client()
            break
        await asyncio.sleep(0.5)


def parse_launch_args(launch_args) -> "argparse.Namespace":
    """The client's command line. Besides --connect / --password it takes a connection link, as the Archipelago
    website's slot links give it (archipelago://slot:password@host:port?game=Crash%20Bandicoot%204): the Launcher
    passes that link to us because our Component says supports_uri and game_name (see __init__.py). The link is split
    so the server address is only host:port (the game's status line never shows the password); the slot name goes in
    args.slot."""
    import urllib.parse
    parser = get_base_parser(description="Crash Bandicoot 4 Archipelago client")
    parser.add_argument("--bridge-dir", default=default_bridge_root(),
                        help="Folder shared with the Crash4AP UE4SS mod")
    parser.add_argument("--from-game", action="store_true",
                        help="Started by the game mod: close when the game is closed")
    parser.add_argument("url", nargs="?",
                        help="Archipelago connection link, e.g. archipelago://Slot:password@archipelago.gg:38281")
    args = parser.parse_args(list(launch_args))
    args.slot = None
    if args.url:
        url = urllib.parse.urlparse(args.url)
        if url.scheme != "archipelago" or not url.hostname:
            parser.error(f"bad link {args.url!r}: expected archipelago://slot:password@host:port")
        try:
            port = url.port  # a port that is not a number, or out of range, raises ValueError
        except ValueError:
            parser.error(f"bad link {args.url!r}: the port must be a number from 1 to 65535")
        host = f"[{url.hostname}]" if ":" in url.hostname else url.hostname  # IPv6 addresses keep their brackets
        args.connect = host + (f":{port}" if port else "")
        if url.username:
            args.slot = urllib.parse.unquote(url.username)
        if url.password and url.password != "None":  # (the website's way of saying: no password)
            args.password = urllib.parse.unquote(url.password)
    return args


def already_running(args: "argparse.Namespace") -> str:
    """Another client runs already, so this one closes. Returns what to tell the player. A client opened with a slot
    link (or server and slot) passes them on first, like the game's connect box does."""
    running = "A Crash Bandicoot 4 client is already running, and only one can run at a time."
    server, slot, password = split_login(args.connect)
    slot, password = args.slot or slot, args.password or password
    if server and slot and not args.from_game:
        try:
            _atomic_write(os.path.join(args.bridge_dir, CONNECT_REQUEST_FILE),
                          last_connect_text(server, slot, password))
            return f"{running} It connects to {server} as {slot} now."
        except OSError:
            logger.exception("Could not pass the connection details to the running client")
    return (f"{running} The game starts one by itself, without a window: press F1 in the game to change the server, "
            "or type /show in the game's chat box (F2) to see its window.")


def launch(*launch_args: str) -> None:
    Utils.init_logging("Crash4Client", exception_logger="Client")

    async def main(args) -> None:
        ctx = Crash4Context(args.connect, args.password, args.bridge_dir)
        if args.slot:
            ctx.username = args.slot  # from a website slot link
        ctx.from_game = args.from_game
        started = " (started by the game)" if ctx.from_game else ""
        logger.info(f"Crash Bandicoot 4 client, build {build_name()}{started}")
        if ctx.from_game and not args.connect:
            request = ctx.take_connect_request()  # the game's connect box started us: its details first
            if request:
                ctx.use_details(request)
            else:
                ctx.use_last_connect()  # day to day: the game starts the client, the client connects by itself
        ctx.server_task = asyncio.create_task(server_loop(ctx), name="ServerLoop")
        if gui_enabled and not ctx.from_game:  # started by the game: no window (the game shows status, feed, F1, F2)
            ctx.run_gui()
        ctx.run_cli()
        bridge_task = asyncio.create_task(bridge_loop(ctx), name="Crash4Bridge")
        await ctx.exit_event.wait()
        try:
            ctx.write_status(force_state="closed")  # the game shows "client closed" at once
        except Exception:
            pass
        ctx.server_address = None
        await ctx.shutdown()
        await bridge_task

    import colorama
    args = parse_launch_args(launch_args)
    lock = ClientLock(args.bridge_dir)
    if not lock.take(WAIT_FROM_GAME_S if args.from_game else WAIT_S):
        text = already_running(args)
        logger.info(f"{text} This one closes.")
        if not args.from_game:  # (the player opened it: say so on the screen, there is no client window yet)
            try:
                Utils.messagebox("Crash Bandicoot 4 Client", text)
            except Exception:
                logger.exception("Could not show the message")
        return
    colorama.init()
    try:
        asyncio.run(main(args))
    finally:
        colorama.deinit()
        lock.release()


if __name__ == "__main__":
    launch()
