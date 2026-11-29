"""Run with: python -I tests/test_status.py   (no Archipelago needed)

The connection status the client writes to status.txt for the game (in-game UI step 3, see status.py)."""
import importlib.util
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("status", os.path.join(ROOT, "worlds", "crash4", "status.py"))
status = importlib.util.module_from_spec(spec)
spec.loader.exec_module(status)


def check(cond, msg):
    if not cond:
        print("FAIL:", msg)
        sys.exit(1)
    print("ok  :", msg)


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
check(state(reconnecting=True, error="Lost connection to the multiworld server") ==
      ("reconnecting", "Lost connection to the multiworld server"), "connection lost = reconnecting, with the reason")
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

print("\nall good")
