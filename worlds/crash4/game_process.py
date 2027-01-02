"""Is the game running? Asked every 2 s by a client the game started (it closes when the game does).

The game's process is found once with Windows' `tasklist`, and then held on to by a handle: asking a handle "has it
ended?" takes no time, while `tasklist` is a new program each time. When the process has ended, tasklist is asked
again (Steam can start the game a second time by itself).

Kept free of Archipelago imports so the tests can run without it.
"""
import os
import subprocess
from typing import Optional

from .status import process_id, tasklist_answer

SYNCHRONIZE = 0x00100000  # all a handle needs to be waited on
WAIT_TIMEOUT = 0x102      # "still running"


def _kernel32():
    import ctypes
    from ctypes import wintypes
    k = ctypes.WinDLL("kernel32", use_last_error=True)
    k.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    k.OpenProcess.restype = wintypes.HANDLE
    k.WaitForSingleObject.argtypes = (wintypes.HANDLE, wintypes.DWORD)
    k.WaitForSingleObject.restype = wintypes.DWORD
    k.CloseHandle.argtypes = (wintypes.HANDLE,)
    return k


def _tasklist(exe: str) -> "tuple[Optional[int], Optional[str]]":
    """(exit code, output) of tasklist for this program; (None, None) when it could not be run."""
    try:
        done = subprocess.run(["tasklist", "/FI", f"IMAGENAME eq {exe}", "/FO", "CSV", "/NH"],
                              capture_output=True, text=True, timeout=5,
                              creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    except Exception:
        return None, None
    return done.returncode, done.stdout


class GameProcess:
    def __init__(self, exe: str, windows: bool = os.name == "nt") -> None:
        self.exe, self.windows = exe, windows
        self.kernel32 = None
        self.handle = None

    def hold(self, pid: Optional[int]) -> None:
        """Keep a handle of this process (without one, tasklist goes on being asked)."""
        try:
            self.kernel32 = self.kernel32 or _kernel32()
            self.handle = (self.kernel32.OpenProcess(SYNCHRONIZE, False, pid) if pid else None) or None
        except Exception:
            self.handle = None

    def let_go(self) -> None:
        if self.handle:
            self.kernel32.CloseHandle(self.handle)
            self.handle = None

    def running(self) -> Optional[bool]:
        """True / False; None when Windows cannot be asked (another system, an error)."""
        if not self.windows:
            return None
        if self.handle:
            if self.kernel32.WaitForSingleObject(self.handle, 0) == WAIT_TIMEOUT:
                return True
            self.let_go()
        code, out = _tasklist(self.exe)
        found = tasklist_answer(code, out, self.exe)
        if found:
            self.hold(process_id(out, self.exe))
        return found
