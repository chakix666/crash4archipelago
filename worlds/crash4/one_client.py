"""Only one client at a time.

Two clients on the same bridge folder both send the game's checks, both write status.txt, and take the game's messages
away from each other. So a client holds a lock on <bridge_root>/client.lock while it runs; a second one finds it held
and closes itself. Windows lets go of the lock by itself when the client ends, also after a crash, so an old file never
blocks anything.

Kept free of Archipelago imports so the tests can run without it.
"""
import os
import time
from typing import Optional

FILE = "client.lock"
WAIT_S = 5.0             # an old client may still be closing (/restart, or its window was just closed)
WAIT_FROM_GAME_S = 15.0  # (nobody watches a client the game started: it can wait longer)


def _lock(fd: int) -> None:
    """Lock the file without waiting; OSError when somebody else holds it."""
    if os.name == "nt":
        import msvcrt
        msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
    else:
        import fcntl
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)


class ClientLock:
    def __init__(self, bridge_root: str) -> None:
        self.path = os.path.join(bridge_root, FILE)
        self.fd: Optional[int] = None

    def take(self, wait_s: float = 0.0) -> bool:
        """True: this is the only client now (or the file cannot be used at all: then better two clients than none).
        False: another client still runs after wait_s."""
        try:
            os.makedirs(os.path.dirname(self.path), exist_ok=True)
            fd = os.open(self.path, os.O_RDWR | os.O_CREAT)
        except OSError:
            return True
        end = time.monotonic() + wait_s
        while True:
            try:
                _lock(fd)
                self.fd = fd
                return True
            except OSError:
                if time.monotonic() >= end:
                    os.close(fd)
                    return False
                time.sleep(0.25)

    def release(self) -> None:
        if self.fd is not None:
            os.close(self.fd)  # (lets go of the lock too)
            self.fd = None
