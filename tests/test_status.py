"""Run with: python -I tests/test_status.py   (no Archipelago needed)

The connection status the client writes to status.txt for the game (in-game UI step 3, see status.py)."""
import importlib.util
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("status", os.path.join(ROOT, "worlds", "crash4", "status.py"))
status = importlib.util.module_from_spec(spec)
spec.loader.exec_module(status)


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)


def state(**kw):
    base = dict(has_socket=False, logged_in=False, address="archipelago.gg:38281", refused="", error="",
                reconnecting=False, waiting_for_input=False)
    base.update(kw)
    return status.connection_state(**base)


check(state(has_socket=True, logged_in=True) == ("connected", ""), "socket open and logged in = connected")
check(state(has_socket=True) == ("connecting", ""), "socket open, not logged in yet = connecting")
check(state(has_socket=True, waiting_for_input=True)[0] == "waiting", "the client waiting for typing = waiting")
check(state(has_socket=True, refused="wrong slot name") == ("refused", "wrong slot name"),
      "a refused login says why")
check(state(waiting_for_input=True, refused="wrong password")[1].startswith("wrong password: type"),
      "a wrong password asks to type it again")
check(state(reconnecting=True, error="lost the connection to the server") ==
      ("reconnecting", "lost the connection to the server"), "connection lost = reconnecting, with the reason")
check(state(reconnecting=True) == ("reconnecting", "lost the connection to the server"),
      "reconnecting: a default reason")
check(state(address=None) == ("not_connected", "no server chosen yet"), "no server yet = not connected")
check(state(error="Failed to connect to the multiworld server") ==
      ("not_connected", "Failed to connect to the multiworld server"), "a failed first connect = not connected")
check(state() == ("connecting", ""), "an address and no problem yet = connecting")
check(status.refusal_reason(["InvalidSlot"]) == "wrong slot name" and
      status.refusal_reason([]) == "refused by the server" and status.refusal_reason(["Odd"]) == "Odd",
      "the server's refusal codes in plain words")

text = status.status_text("refused", "archipelago.gg:38281", "Chaki", "wrong\nslot  name", 1795900000.7)
check(text == "STATE refused\nSERVER archipelago.gg:38281\nSLOT Chaki\nREASON wrong slot name\nTIME 1795900000\n",
      "status.txt: one value per line, line breaks inside a value removed, whole seconds")
check(status.status_text("closed", None, None, "", 5) == "STATE closed\nSERVER \nSLOT \nREASON \nTIME 5\n",
      "status.txt: empty values stay empty")
check(set(status.STATES) >= {"connected", "connecting", "waiting", "reconnecting", "refused", "not_connected",
                             "closed"}, "every state the game knows is listed")

check(status.status_text("connected", "s", "Chaki", "", 7, "C:\\AP\\ArchipelagoLauncher.exe").endswith(
      "TIME 7\nLAUNCHER C:\\AP\\ArchipelagoLauncher.exe\n"), "status.txt: the launcher path when known")
check("LAUNCHER" not in status.status_text("connected", "s", "Chaki", "", 7), "no launcher line when unknown")

# a client started by the game closes when the game's heartbeat (game.txt) stops
G, S = status.GAME_GONE_S, status.START_GRACE_S
check(status.game_time("TIME 1234\n") == 1234 and status.game_time("") is None and status.game_time("TIME x") is None,
      "game.txt: TIME read, broken or empty = none")
check(not status.game_gone(None, 100, started=100 - S + 1), "just started: never closes (grace time)")
check(status.game_gone(None, 1000, started=0), "after the grace time, no game.txt = the game is gone")
check(not status.game_gone("TIME 1000", 1000 + G, started=0), "a heartbeat " + str(G) + " s old is still fine")
check(status.game_gone("TIME 1000", 1000 + G + 1, started=0), "an older heartbeat = the game was closed")

csv = '"CrashBandicoot4.exe","12345","Console","1","1,234,567 K"\r\n'
check(status.process_listed(csv) is True, "tasklist lists the game: running")
check(status.process_listed("INFO: No tasks are running which match the specified criteria.\r\n") is False,
      "tasklist finds nothing (any language): not running")
check(status.process_listed('"crashbandicoot4.exe","1"') is True, "the name is compared without caring about case")
check(status.process_listed(None) is None, "no output: unknown")
# a tasklist run that FAILED says nothing about the game (it must not read as "gone")
check(status.tasklist_answer(1, "") is None, "tasklist failed (no output): unknown, so the heartbeat decides")
check(status.tasklist_answer(0, "INFO: No tasks are running which match the specified criteria.\r\n") is False,
      "tasklist ran and found no game: not running")
check(status.tasklist_answer(0, csv) is True, "tasklist ran and lists the game: running")
check(status.status_text("connected", "s", "p", "", 0, "C:\\AP\nSTATE closed").splitlines()[-1]
      == "LAUNCHER C:\\AP STATE closed", "a launcher path with a line break stays on one line in status.txt")
check(status.connection_state(True, False, "h", "password needed", "", False, True, hidden=True)[1]
      .startswith("password needed: press F1"), "a password asked for the first time: 'password needed', not 'wrong'")
check(status.game_gone(None, 0, started=0, running=True) is False and
      status.game_gone("TIME 0", 10 ** 9, started=0, running=False) is True,
      "what Windows says wins over the heartbeat (no 30 s wait)")
check(status.game_gone(None, 1000, started=0, running=None), "Windows unknown: the heartbeat decides (backup)")

check(state(waiting_for_input=True, hidden=True)[1] == "press F1 on the world map and enter the details",
      "no client window: the waiting reason points to the game's connect box")
check(state(waiting_for_input=True, hidden=True, refused="wrong password")[1].startswith("wrong password: press F1"),
      "no client window, wrong password: says so and points to F1")

for msg, words in [
        ("Connection refused by the server. May not be running Archipelago on that address or port.",
         "nothing answered at that address (is the server running?)"),
        ("Failed to connect to the multiworld server. Connection timed out.", "the server didn't answer in time"),
        ("Failed to connect to the multiworld server (invalid URI)", "that server address isn't valid"),
        ("Lost connection to the multiworld server, type /connect to reconnect", "lost the connection to the server"),
        ("Failed to connect to the multiworld server", "could not reach the server"),
        ("Something new", "Something new")]:
    check(status.friendly_error(msg) == words, "plain words: " + msg[:45] + " -> " + words)

csv2 = '"CrashBandicoot4.exe","1234","Console","1","2,000,000 K"\n'
check(status.process_id(csv2) == 1234 and status.process_id("INFO: No tasks are running\n") is None
      and status.process_id(None) is None, "the process number from tasklist's answer")
check(status.status_text("connected", "s", "p", "", 0, None, "1.0.4").endswith("VERSION 1.0.4\n"),
      "status.txt has the client's version")

Q = status.QUICK_GONE_S
check(status.game_gone_unseen("TIME 1000", 1000 + Q + 1) and not status.game_gone_unseen("TIME 1000", 1000 + Q - 1)
      and status.game_gone_unseen(None, 5), "never-seen game: gone once the heartbeat is " + str(Q) + " s old")

done()
