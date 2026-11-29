"""Connection status for the game (in-game UI step 3).

The client writes <bridge_root>/status.txt every few seconds (in the main bridge folder, not a seed folder: the
game needs it before any seed is known):

    STATE <state>       connected / connecting / waiting / reconnecting / refused / not_connected / closed
    SERVER <address>    the server the client uses (may be empty)
    SLOT <name>         the slot name (may be empty)
    REASON <text>       why it is not connected, in plain words (may be empty)
    TIME <seconds>      when this was written (Unix time). The game treats an old TIME as "client not running",
                        so a crashed or closed client shows up even without a last write.

Kept free of Archipelago imports so the tests can run without it.
"""
from typing import Optional

STATES = ("connected", "connecting", "waiting", "reconnecting", "refused", "not_connected", "closed")

# The server's ConnectionRefused error codes, in plain words.
REFUSAL_WORDS = {
    "InvalidSlot": "wrong slot name",
    "InvalidGame": "that slot is not a Crash Bandicoot 4 slot",
    "InvalidPassword": "wrong password",
    "IncompatibleVersion": "the client is too old for this server (update Archipelago)",
    "InvalidItemsHandling": "the server does not accept this client",
}


def refusal_reason(errors) -> str:
    words = [REFUSAL_WORDS.get(e, str(e)) for e in (errors or [])]
    return ", ".join(words) or "refused by the server"


def connection_state(has_socket: bool, logged_in: bool, address: Optional[str], refused: str,
                     error: str, reconnecting: bool, waiting_for_input: bool) -> "tuple[str, str]":
    """(state, reason) from what the client knows. Pure, so it can be tested."""
    if has_socket and logged_in:
        return "connected", ""
    if waiting_for_input:
        ask = "type your slot name or password in the client window"
        return "waiting", f"{refused}: {ask}" if refused else ask
    if refused:
        return "refused", refused
    if has_socket:
        return "connecting", ""
    if reconnecting:
        return "reconnecting", error or "connection lost"
    if not address:
        return "not_connected", error or "no server chosen yet"
    if error:
        return "not_connected", error
    return "connecting", ""


def _clean(text: Optional[str]) -> str:
    # one line each: no line breaks inside a value
    return " ".join(str(text or "").split())


def status_text(state: str, server: Optional[str], slot: Optional[str], reason: str, now: float) -> str:
    return (f"STATE {state}\nSERVER {_clean(server)}\nSLOT {_clean(slot)}\nREASON {_clean(reason)}\n"
            f"TIME {int(now)}\n")
