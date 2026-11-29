"""The last connection details that worked (in-game UI step 4a).

<bridge_root>/last_connect.txt, written by the client after every successful login:

    SERVER <address>     e.g. wss://archipelago.gg:38281
    SLOT <name>          the slot name used to log in
    PASSWORD <password>  may be empty. Kept as plain text in the player's own AppData folder, like a launcher's
                         "remember me".

A client the game starts (--from-game) and given no server connects with these at once, so day to day the player
only starts the game.

<bridge_root>/connect.txt (game -> client, same lines): a connect request from the game's connect box (F1, UI step
4b). The client reads it, deletes it and connects with it; at start it wins over last_connect.txt. A file with the
one line DISCONNECT (the box's Disconnect button) makes the client disconnect instead. Kept free of Archipelago imports so the tests can run without it.
"""
from typing import Optional

FILE = "last_connect.txt"
REQUEST_FILE = "connect.txt"


def _one_line(text: Optional[str]) -> str:
    # slot names and passwords may contain spaces: keep them as they are, only line breaks are taken out
    return str(text or "").replace("\r", "").replace("\n", "")


def last_connect_text(server: Optional[str], slot: Optional[str], password: Optional[str]) -> str:
    return f"SERVER {_one_line(server).strip()}\nSLOT {_one_line(slot)}\nPASSWORD {_one_line(password)}\n"


def is_disconnect(text: Optional[str]) -> bool:
    return (text or "").strip() == "DISCONNECT"


def parse_last_connect(text: Optional[str]) -> Optional[dict]:
    """{"server", "slot", "password"} from the file; None when it has no server or no slot."""
    found = {"server": "", "slot": "", "password": ""}
    for line in (text or "").splitlines():
        key, _, value = line.partition(" ")
        if key == "SERVER":
            found["server"] = value.strip()
        elif key == "SLOT":
            found["slot"] = value
        elif key == "PASSWORD":
            found["password"] = value
    if not found["server"] or not found["slot"].strip():
        return None
    return found
