"""Connection status for the game.

The client writes <bridge_root>/status.txt every few seconds (in the main bridge folder, not a seed folder: the
game needs it before any seed is known):

    STATE <state>       connected / connecting / waiting / reconnecting / refused / not_connected / closed
    SERVER <address>    the server the client uses (may be empty)
    SLOT <name>         the slot name (may be empty)
    REASON <text>       why it is not connected, in plain words (may be empty)
    TIME <seconds>      when this was written (Unix time). The game treats an old TIME as "client not running",
                        so a crashed or closed client shows up even without a last write.
    LAUNCHER <path>     the ArchipelagoLauncher.exe this client runs from (only in an installed Archipelago), so the
                        game can start the client next time, wherever Archipelago is installed.
    VERSION <n.n.n>     the client's version: the mod says so when its own is another one.

A client the game started (--from-game) closes itself when the game is closed: every 2 s it asks Windows whether
the game's process (GAME_EXE) still runs, and closes within seconds once it is gone (a
good experience over a long wait). Backup, only when Windows cannot be asked: the game writes
<bridge_root>/game.txt every 5 s ("TIME <seconds>"), and a stop of GAME_GONE_S counts as closed.

Kept free of Archipelago imports so the tests can run without it.
"""
from typing import Optional

GAME_EXE = "CrashBandicoot4.exe"  # the game's process (the crash reports name the module CrashBandicoot4)
GAME_GONE_S = 30   # no game heartbeat for this long: the game is gone
QUICK_GONE_S = 10  # ... or this long, when Windows also finds no game process (two signs agree: safe to close)
START_GRACE_S = 60  # right after the client starts, wait this long before judging the heartbeat

STATES = ("connected", "connecting", "waiting", "reconnecting", "refused", "not_connected", "closed")

# The server's ConnectionRefused error codes, in plain words.
REFUSAL_WORDS = {
    "InvalidSlot": "wrong slot name",
    "InvalidGame": "that slot is not a Crash Bandicoot 4 slot",
    "InvalidPassword": "wrong password",
    "IncompatibleVersion": "the client is too old for this server (update Archipelago)",
    "InvalidItemsHandling": "the server does not accept this client",
}


# Archipelago's connection error messages, in plain words for the game's feed (a short status on the
# map, the wordy part in the feed). Checked in this order; the first match wins.
FRIENDLY_ERRORS = (
    ("connection refused by the server", "nothing answered at that address (is the server running?)"),
    ("timed out", "the server didn't answer in time"),
    ("invalid uri", "that server address isn't valid"),
    ("lost connection", "lost the connection to the server"),
    ("failed to connect", "could not reach the server"),
)


def friendly_error(message: Optional[str]) -> str:
    low = (message or "").lower()
    for find, words in FRIENDLY_ERRORS:
        if find in low:
            return words
    return message or ""


def refusal_reason(errors) -> str:
    words = [REFUSAL_WORDS.get(e, str(e)) for e in (errors or [])]
    return ", ".join(words) or "refused by the server"


def connection_state(has_socket: bool, logged_in: bool, address: Optional[str], refused: str,
                     error: str, reconnecting: bool, waiting_for_input: bool,
                     hidden: bool = False) -> "tuple[str, str]":
    """(state, reason) from what the client knows. Pure, so it can be tested. hidden: the client has no window (the
    game started it), so a question it waits on must be answered with the game's connect box (F1)."""
    if has_socket and logged_in:
        return "connected", ""
    if waiting_for_input:
        ask = ("press F1 on the world map and enter the details" if hidden
               else "type your slot name or password in the client window")
        return "waiting", f"{refused}: {ask}" if refused else ask
    if refused:
        return "refused", refused
    if has_socket:
        return "connecting", ""
    if reconnecting:
        return "reconnecting", error or "lost the connection to the server"
    if not address:
        return "not_connected", error or "no server chosen yet"
    if error:
        return "not_connected", error
    return "connecting", ""


def _clean(text: Optional[str]) -> str:
    # one line each: no line breaks inside a value
    return " ".join(str(text or "").split())


def status_text(state: str, server: Optional[str], slot: Optional[str], reason: str, now: float,
                launcher: Optional[str] = None, version: str = "") -> str:
    text = (f"STATE {state}\nSERVER {_clean(server)}\nSLOT {_clean(slot)}\nREASON {_clean(reason)}\n"
            f"TIME {int(now)}\n")
    if launcher:
        text += f"LAUNCHER {_clean(launcher)}\n"
    if version:
        text += f"VERSION {_clean(version)}\n"
    return text


def game_time(text: Optional[str]) -> Optional[int]:
    """The TIME of game.txt (None when missing or unreadable)."""
    for line in (text or "").splitlines():
        if line.startswith("TIME "):
            try:
                return int(line[5:].strip())
            except ValueError:
                return None
    return None


def tasklist_answer(returncode: Optional[int], stdout: Optional[str], exe: str = GAME_EXE) -> Optional[bool]:
    """What a `tasklist` run tells us: True / False, or None when the run failed (a failed
    run must not read as "the game is gone" and close the client while the game still runs; None lets the game.txt
    heartbeat decide instead)."""
    if returncode != 0:
        return None
    return process_listed(stdout, exe)


def process_listed(tasklist_csv: Optional[str], exe: str = GAME_EXE) -> Optional[bool]:
    """From Windows' `tasklist /FO CSV /NH` output: is the process there? None when the output is unusable."""
    if tasklist_csv is None:
        return None
    want = f'"{exe.lower()}"'
    return any(line.strip().lower().startswith(want) for line in tasklist_csv.splitlines())


def process_id(tasklist_csv: Optional[str], exe: str = GAME_EXE) -> Optional[int]:
    """The process number from the same output: "CrashBandicoot4.exe","1234","Console","1","2,000,000 K"."""
    for line in (tasklist_csv or "").splitlines():
        parts = line.strip().split('","')
        if len(parts) > 1 and parts[0].lower() == f'"{exe.lower()}' and parts[1].isdigit():
            return int(parts[1])
    return None


def _heartbeat_old(text: Optional[str], now: float, limit: float) -> bool:
    """Did the game stop writing game.txt? text None = there is no such file. A file without a time is being written
    right now: not known, so no."""
    if text is None:
        return True
    t = game_time(text)
    return t is not None and now - t > limit


def game_gone_unseen(text: Optional[str], now: float) -> bool:
    """For a client that never saw the game running (the game was closed while the client was still starting):
    Windows finds no game process AND the heartbeat is QUICK_GONE_S old, two signs that agree."""
    return _heartbeat_old(text, now, QUICK_GONE_S)


def game_gone(text: Optional[str], now: float, started: float, running: Optional[bool] = None) -> bool:
    """True when a client started by the game should close. running = what Windows says about the game's process
    (True / False); None = unknown, then the heartbeat in game.txt decides."""
    if running is not None:
        return not running
    if now - started < START_GRACE_S:
        return False
    return _heartbeat_old(text, now, GAME_GONE_S)
