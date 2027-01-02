"""The client's side of the file bridge, as plain functions with no Archipelago imports (so tests can run them).

Four things here:

1. bridge_folder_name: the seed folder name. The seed name comes from the server, so it is cleaned before it
   becomes part of a file path (only letters, digits, "_" and "-"), and is_inside checks the result stays in the
   bridge folder.

2. ClientState: what the client must remember between runs, kept in <seed folder>/client_state.txt:
     OUTBOX_DONE <bytes>   how much of outbox.txt has been fully handled
     DEATHS <n>            how many DeathLinks were received (the game applies DEATHS <n> when n grows)
   Without OUTBOX_DONE a reconnect would send EVERY old death to the other players again; without DEATHS a restarted
   client would count from 0, and the game would ignore new DeathLinks until the count caught up.

3. read_outbox: reads outbox.txt (written by the game, which only appends). Only COMPLETE lines (ending in a
   newline) are used: a line the game is still writing is left for the next read, so a half-written "LOC 49412"
   can never be sent as a wrong location.
     - LOC lines: all of them, every time. Sending a location twice is harmless (the server ignores checks it
       already has), and re-reading them all means a check is never lost if a send failed.
     - DEATH lines: only the ones after OUTBOX_DONE. A death must go out at most once.
     - GOAL: whether any complete GOAL line exists.

4. HandedOver: a file the game writes for the client to take (connect.txt, chat.txt).
"""
import os
import re
import time
from typing import NamedTuple, Optional, Set

_UNSAFE = re.compile(r"[^A-Za-z0-9_-]")


def bridge_folder_name(seed: Optional[str], slot: int) -> str:
    """The seed folder's name, '<seed>_<slot>', safe to use as one folder name on any system."""
    clean = _UNSAFE.sub("_", str(seed or ""))[:80].strip("_") or "unknown_seed"
    return f"{clean}_{int(slot)}"


def is_inside(root: str, path: str) -> bool:
    """True when path is inside root (after resolving '..' and links)."""
    root_r, path_r = os.path.realpath(root), os.path.realpath(path)
    try:
        return os.path.commonpath([root_r, path_r]) == root_r and path_r != root_r
    except ValueError:  # e.g. different drives on Windows
        return False


class ClientState:
    FILE = "client_state.txt"

    def __init__(self, outbox_done: int = 0, deaths: int = 0, start_shown: bool = False) -> None:
        self.outbox_done = outbox_done
        self.deaths = deaths
        self.start_shown = start_shown  # "You start with: ..." was put in the feed for this seed (once)

    @classmethod
    def load(cls, folder: str) -> "ClientState":
        """The saved state of a seed folder. Without one (made by an older client, or it cannot be read) it starts with:
        outbox_done = everything already in outbox.txt (those deaths were sent back then: never again), and
        deaths = what the game says it applied (DEATHS in its lua_state.txt), so new DeathLinks count from there."""
        state = cls()
        path = os.path.join(folder, cls.FILE)
        if os.path.exists(path):
            values = _read_pairs(path)
            state.outbox_done = values.get("OUTBOX_DONE", -1)
            state.deaths = values.get("DEATHS", 0)
            state.start_shown = values.get("START_SHOWN", 0) == 1
        else:
            state.outbox_done = -1
        if state.outbox_done < 0:  # no such file, or it is damaged or cannot be read now: no death is sent twice
            state.outbox_done = complete_length(_read_bytes(os.path.join(folder, "outbox.txt")))
        # never count below what the game already applied (also covers a lost or older client_state.txt)
        game = _read_pairs(os.path.join(folder, "lua_state.txt")).get("DEATHS", 0)
        state.deaths = max(state.deaths, game)
        return state

    def text(self) -> str:
        return (f"OUTBOX_DONE {self.outbox_done}\nDEATHS {self.deaths}\n"
                + ("START_SHOWN 1\n" if self.start_shown else ""))


class OutboxRead(NamedTuple):
    locations: Set[int]   # every location id in a complete LOC line
    goal: bool            # a complete GOAL line exists
    new_deaths: int       # DEATH lines after the handled part
    end: int              # where the complete lines end (the new OUTBOX_DONE)


class HandedOver:
    """A file the game writes for the client to take, once. It is renamed first (the game can write a new one at once),
    then read and deleted. One that cannot be read now (a virus scanner has it open) is kept for the next round, for at
    most keep_s seconds. newest_wins: a new one replaces one still waiting (a connect request); else the one still
    waiting comes first (chat)."""
    def __init__(self, path: str, keep_s: float, newest_wins: bool = False) -> None:
        self.path, self.taking = path, path + ".taking"
        self.keep_s, self.newest_wins = keep_s, newest_wins
        self.done: Optional[str] = None  # text that was handed out already, but its file could not be deleted

    def take(self) -> Optional[str]:
        """The text, or None: nothing there, or not now."""
        waiting = os.path.exists(self.taking)
        fresh = False
        if self.newest_wins or not waiting or self.done is not None:
            try:
                os.replace(self.path, self.taking)
                self.done, fresh = None, True
            except OSError:  # no new file, or the game still has it open: next time
                if not waiting:
                    return None
        try:
            if not fresh and time.time() - os.path.getmtime(self.taking) > self.keep_s:
                os.remove(self.taking)
                return None
            with open(self.taking, encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            return None
        handed_out = self.done == text
        try:
            os.remove(self.taking)
            self.done = None
        except OSError:
            self.done = text
        return None if handed_out else text


def complete_length(data: bytes) -> int:
    """Length of the part of data made of complete lines (up to and including the last newline)."""
    return data.rfind(b"\n") + 1


def read_outbox(data: bytes, done: int) -> OutboxRead:
    end = complete_length(data)
    if done > len(data):  # the file was replaced by a shorter one: everything in it is new
        done = 0
    locations: Set[int] = set()
    goal = False
    new_deaths = 0
    pos = 0
    for raw in data[:end].split(b"\n")[:-1]:
        start, pos = pos, pos + len(raw) + 1
        parts = raw.decode("utf-8", "replace").split()
        if not parts:
            continue
        if parts[0] == "LOC" and len(parts) == 2 and parts[1].isdigit():
            locations.add(int(parts[1]))
        elif parts[0] == "GOAL":
            goal = True
        elif parts[0] == "DEATH" and start >= done:
            new_deaths += 1
    return OutboxRead(locations, goal, new_deaths, end)


def _read_bytes(path: str) -> bytes:
    try:
        with open(path, "rb") as f:
            return f.read()
    except OSError:
        return b""


def _read_pairs(path: str) -> dict:
    """'KEY <number>' lines of a small state file (later lines win; other lines are ignored)."""
    out = {}
    for line in _read_bytes(path).decode("utf-8", "replace").splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[1].isdigit():
            out[parts[0]] = int(parts[1])
    return out
