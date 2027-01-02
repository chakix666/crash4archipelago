"""Run with: python -I tests/test_game_process.py   (no Archipelago needed)

How a client the game started sees that the game is closed (worlds/crash4/game_process.py)."""
import importlib.util
import os
import subprocess
import sys
import types

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)

package = types.ModuleType("crash4")
package.__path__ = [os.path.join(ROOT, "worlds", "crash4")]
sys.modules["crash4"] = package
gp = importlib.import_module("crash4.game_process")

ROW = '"Game.exe","{}","Console","1","2,000 K"\n'


class Windows:
    """Stand-in for kernel32: the processes in `alive` run."""
    def __init__(self):
        self.alive, self.open, self.refuse = set(), {}, False

    def OpenProcess(self, rights, inherit, pid):
        if self.refuse or pid not in self.alive:
            return None
        self.open[pid + 1] = pid
        return pid + 1

    def WaitForSingleObject(self, handle, ms):
        return gp.WAIT_TIMEOUT if self.open[handle] in self.alive else 0

    def CloseHandle(self, handle):
        del self.open[handle]


win, asked = Windows(), []


def tasklist(exe):
    asked.append(exe)
    return 0, "".join(ROW.format(pid) for pid in sorted(win.alive)) or "INFO: No tasks are running\n"


real_kernel32, real_tasklist = gp._kernel32, gp._tasklist
gp._kernel32, gp._tasklist = lambda: win, tasklist
game = gp.GameProcess("Game.exe", windows=True)
check(game.running() is False and len(asked) == 1, "no game: tasklist says so")
win.alive = {40}
check([game.running() for _ in range(5)] == [True] * 5 and len(asked) == 2,
      "the game runs: found once with tasklist, then only its handle is asked")
win.alive = {52}
check(game.running() is True and len(asked) == 3 and win.open == {53: 52},
      "it ended and another one runs (Steam started it again): found again, the old handle is closed")
win.alive = set()
check(game.running() is False and not win.open, "...that one ended too: closed")
win.alive, win.refuse = {60}, True
check(game.running() is True and game.running() is True and len(asked) == 6, "no handle to be had: tasklist each time")
gp._tasklist = lambda exe: (1, "")
check(game.running() is None, "tasklist failed: not known")
check(gp.GameProcess("Game.exe", windows=False).running() is None, "not on Windows: not known")
gp._kernel32, gp._tasklist = real_kernel32, real_tasklist

if os.name == "nt":  # the real calls
    child = subprocess.Popen([sys.executable, "-c", "input()"], stdin=subprocess.PIPE)
    real = gp.GameProcess("no_such_program_c4.exe")
    check(real.running() is False, "Windows: a program that does not run is not found")
    real.hold(child.pid)
    check(real.handle and real.running() is True, "Windows: a running process is seen through its handle")
    child.communicate(b"\n")
    check(real.running() is False and real.handle is None, "...and its end too")

done()
