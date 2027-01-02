"""Bug reports for players: one zip with what is needed to look into a problem.

/report [note] in the client window or the game's chat box (F2), or F3 in the game, makes
<bridge_root>/reports/Crash4AP_report_<date-time>.zip with:
    report.txt                  the player's note, the time, versions, seed / slot / server (never the password),
                                a fingerprint of every mod file
    UE4SS.log                   the game's log of this session
    UE4SS.previous.log          the log of the session before (the client copies it when the game closes: the game
                                writes a new log on every start, so after a crash the useful one would be gone)
    client.log                  this client's log
    seed/<file>                 the seed folder's bridge files (settings, items, checks, the mod's state, status)
    bridge/<file>               the bridge folder's own small files (status, active seed, last connect WITHOUT the
                                password)
Never in it: the room password (last_connect.txt is copied without its PASSWORD line; connect.txt, which can hold
one, is left out; logins in addresses and the password itself are taken out of every log), crash dumps (too big; asked
for by hand when needed).

<bridge_root>/mod_info.txt (written by the mod at start-up) says where the mod and the game's log are:
    VERSION <the mod's version>
    MOD_DIR <the mod's scripts folder>
    UE4SS_LOG <the game's UE4SS.log>
"""
import hashlib
import os
import re
import shutil
import time
import urllib.parse
import zipfile
from typing import Dict, Iterable, List, Optional, Tuple

MOD_INFO_FILE = "mod_info.txt"
REPORTS_DIR = "reports"
LOGS_DIR = "logs"
PREVIOUS_LOG = "UE4SS.previous.log"
SEED_FILES = ("slot_data.lua", "inbox.txt", "outbox.txt", "lua_state.txt", "client_state.txt", "feed.txt")
BRIDGE_FILES = ("status.txt", "active.txt", "game.txt", "mod_info.txt", "last_connect.txt")
NEVER = ("connect.txt", "connect.txt.taking")  # (may hold a password)
MAX_FILE_BYTES = 20 * 1024 * 1024  # a file bigger than this is cut to its last part (logs can grow)


def read_mod_info(bridge_root: str) -> Dict[str, str]:
    """MOD_DIR / UE4SS_LOG from mod_info.txt ({} when the game has not written it)."""
    info: Dict[str, str] = {}
    try:
        with open(os.path.join(bridge_root, MOD_INFO_FILE), encoding="utf-8", errors="replace") as f:
            for line in f:
                key, _, value = line.rstrip("\r\n").partition(" ")
                if key and value:
                    info[key] = value
    except OSError:
        pass
    return info


def without_password(text: str) -> str:
    """last_connect.txt without its PASSWORD line (server and slot stay: they help)."""
    return "".join(line for line in text.splitlines(keepends=True) if not line.startswith("PASSWORD"))


def split_login(address: Optional[str]) -> Tuple[str, str, str]:
    """(address without a login, slot name, password) of a server address: the website's slot links look like
    archipelago://Slot:password@host:port, and players paste them into the F1 box or /connect. Left in the address,
    Archipelago writes the password into its log. "ws://S:p@h:1" -> ("ws://h:1", "S", "p"), "S:p@h:1" -> ("h:1", "S",
    "p"); "h:1" and "[::1]:38281" stay as they are, with "" for the other two. The website's links end in "?game=...",
    and say "None" when there is no password."""
    text = str(address or "")
    scheme, sep, rest = text.partition("://")
    if not sep:
        scheme, rest = "", text
    login, _, host = rest.rpartition("@")
    host = host.partition("?")[0]
    slot, _, password = login.partition(":")
    password = "" if password == "None" else urllib.parse.unquote(password)
    return scheme + sep + host, urllib.parse.unquote(slot), password


def address_without_login(address: Optional[str]) -> str:
    return split_login(address)[0]


# A login in an address, in any text: after "://" up to the last @ of the word, and "slot:password@" without it.
_LOGIN = re.compile(rb"(://)[^/\s]*@|(?<![^\s\"'(])[^\s/:@]+:[^\s/]*@(?=[\w\[])")
SHORTEST_SECRET = 4  # a shorter password is not searched for by itself: too many other words would be hit


def without_secrets(data: bytes, secrets: Iterable[str] = ()) -> bytes:
    """A log without logins in addresses and without the given passwords (as whole words)."""
    data = _LOGIN.sub(lambda m: m.group(1) or b"", data)
    for secret in secrets:
        word = str(secret or "").encode("utf-8")
        if len(word) >= SHORTEST_SECRET and word != b"None":  # (the website's links say "None" for no password)
            data = re.sub(rb"(?<!\w)" + re.escape(word) + rb"(?!\w)", b"(password)", data)
    return data


def without_login_lines(text: str) -> str:
    """status.txt / last_connect.txt with every SERVER line's login taken out (files from older builds too)."""
    out = []
    for line in text.splitlines(keepends=True):
        if line.startswith("SERVER "):
            end = "\n" if line.endswith("\n") else ""
            line = "SERVER " + address_without_login(line[7:].strip()) + end
        out.append(line)
    return "".join(out)


def mod_fingerprint(mod_dir: Optional[str]) -> List[str]:
    """One line per mod script: name, size, the first 12 characters of its SHA-256. Shows exactly which version of
    every file the player has, also when only some were updated."""
    if not mod_dir or not os.path.isdir(mod_dir):
        return ["(mod folder not known: the game has not written mod_info.txt yet)"]
    out = []
    for name in sorted(os.listdir(mod_dir)):
        path = os.path.join(mod_dir, name)
        if not os.path.isfile(path) or not name.endswith(".lua"):
            continue
        try:
            with open(path, "rb") as f:
                data = f.read()
            out.append(f"{name} {len(data)} {hashlib.sha256(data).hexdigest()[:12]}")
        except OSError as e:
            out.append(f"{name} (cannot read: {e})")
    return out


def report_name(now: float) -> str:
    return time.strftime("Crash4AP_report_%Y-%m-%d_%H-%M-%S.zip", time.localtime(now))


def gather(bridge_root: str, seed_dir: Optional[str], client_log: Optional[str]) -> List[Tuple[str, str]]:
    """(name in the zip, path on disk) for every file to put in, in a fixed order; missing files are skipped."""
    files: List[Tuple[str, str]] = []
    info = read_mod_info(bridge_root)
    ue4ss = info.get("UE4SS_LOG")
    if ue4ss:
        files.append(("UE4SS.log", ue4ss))
    files.append((PREVIOUS_LOG, os.path.join(bridge_root, LOGS_DIR, PREVIOUS_LOG)))
    if client_log:
        files.append(("client.log", client_log))
    if seed_dir:
        for name in SEED_FILES:
            files.append(("seed/" + name, os.path.join(seed_dir, name)))
    for name in BRIDGE_FILES:
        files.append(("bridge/" + name, os.path.join(bridge_root, name)))
    return [(arc, path) for arc, path in files if os.path.isfile(path) and os.path.basename(path) not in NEVER]


def summary(note: str, now: float, facts: Dict[str, str], fingerprint: List[str],
            files: List[Tuple[str, str]]) -> str:
    lines = ["Crash Bandicoot 4 Archipelago: bug report", "",
             "Note from the player: " + (note.strip() or "(none)"),
             "Made: " + time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(now)), ""]
    for key in sorted(facts):
        lines.append(f"{key}: {facts[key]}")
    lines += ["", "Mod files (name, bytes, SHA-256 start):"] + ["  " + f for f in fingerprint]
    lines += ["", "Files in this report:"] + ["  " + arc for arc, _ in files]
    return "\n".join(lines) + "\n"


# the game's own data: numbers and names the mod works with, never an address or a password
PLAIN_DATA = ("seed/slot_data.lua", "seed/inbox.txt", "seed/outbox.txt", "seed/lua_state.txt", "seed/client_state.txt")


def _read_for_zip(arc: str, path: str, secrets: Iterable[str] = ()) -> bytes:
    with open(path, "rb") as f:
        size = os.fstat(f.fileno()).st_size
        if size > MAX_FILE_BYTES:
            f.seek(size - MAX_FILE_BYTES)
            data = b"(... cut: only the last part of this file is kept ...)\n" + f.read()
        else:
            data = f.read()
    if arc == "bridge/last_connect.txt":
        data = without_password(data.decode("utf-8", "replace")).encode("utf-8")
    if arc in ("bridge/last_connect.txt", "bridge/status.txt"):
        data = without_login_lines(data.decode("utf-8", "replace")).encode("utf-8")
    return data if arc in PLAIN_DATA else without_secrets(data, secrets)


def saved_password(bridge_root: str) -> str:
    """The PASSWORD of last_connect.txt ("" when there is none)."""
    try:
        with open(os.path.join(bridge_root, "last_connect.txt"), encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.startswith("PASSWORD "):
                    return line[9:].rstrip("\r\n")
    except OSError:
        pass
    return ""


def build_report(bridge_root: str, seed_dir: Optional[str], client_log: Optional[str], note: str,
                 facts: Dict[str, str], now: Optional[float] = None, password: Optional[str] = None) -> str:
    """Write the zip; returns its path. password = the one the client uses now: taken out of every log, like the
    saved one."""
    now = time.time() if now is None else now
    files = gather(bridge_root, seed_dir, client_log)
    info = read_mod_info(bridge_root)
    text = summary(note, now, facts, mod_fingerprint(info.get("MOD_DIR")), files)
    out_dir = os.path.join(bridge_root, REPORTS_DIR)
    os.makedirs(out_dir, exist_ok=True)
    # a new file every time: two reports in the same second (F3 twice) must not get the same name, the second
    # writing over the first. "x" never writes over a file: the next free name is taken instead.
    base = report_name(now)[:-len(".zip")]
    n = 1
    while True:
        out = os.path.join(out_dir, base + (f"_{n}" if n > 1 else "") + ".zip")
        try:
            z = zipfile.ZipFile(out, "x", zipfile.ZIP_DEFLATED)
            break
        except FileExistsError:
            n += 1
    secrets = {password or "", saved_password(bridge_root)}
    with z:
        z.writestr("report.txt", without_secrets(text.encode("utf-8"), secrets))
        for arc, path in files:
            try:
                z.writestr(arc, _read_for_zip(arc, path, secrets))
            except OSError as e:
                z.writestr(arc + ".unreadable.txt", f"could not read {path}: {e}\n")
    return out


def keep_previous_log(bridge_root: str) -> Optional[str]:
    """Copy the game's log to <bridge_root>/logs/UE4SS.previous.log (when the game closes). Returns the copy's path,
    or None when there is no log to copy."""
    src = read_mod_info(bridge_root).get("UE4SS_LOG")
    if not src or not os.path.isfile(src):
        return None
    dst_dir = os.path.join(bridge_root, LOGS_DIR)
    os.makedirs(dst_dir, exist_ok=True)
    dst = os.path.join(dst_dir, PREVIOUS_LOG)
    # copied in pieces (reading the whole log at once would need as much memory as the log is big); the whole log is
    # kept. Into a .tmp file first: a copy that fails half-way never replaces the last good one.
    tmp = dst + ".tmp"
    with open(src, "rb") as f, open(tmp, "wb") as g:
        shutil.copyfileobj(f, g, 1024 * 1024)
    os.replace(tmp, dst)
    return dst
