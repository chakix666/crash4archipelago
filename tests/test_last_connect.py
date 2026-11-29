"""Run with: python -I tests/test_last_connect.py   (no Archipelago needed)

The remembered connection details (in-game UI step 4a, see last_connect.py)."""
import importlib.util
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("last_connect", os.path.join(ROOT, "worlds", "crash4", "last_connect.py"))
lc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lc)


def check(cond, msg):
    if not cond:
        print("FAIL:", msg)
        sys.exit(1)
    print("ok  :", msg)


text = lc.last_connect_text("wss://archipelago.gg:38281", "Chaki", "my pass")
check(text == "SERVER wss://archipelago.gg:38281\nSLOT Chaki\nPASSWORD my pass\n", "the file: server, slot, password")
check(lc.parse_last_connect(text) == {"server": "wss://archipelago.gg:38281", "slot": "Chaki", "password": "my pass"},
      "read back the same")
check(lc.parse_last_connect(lc.last_connect_text("s:1", "Crash Fan 2", None)) ==
      {"server": "s:1", "slot": "Crash Fan 2", "password": ""}, "a slot name with spaces is kept; no password = empty")
check(lc.last_connect_text("s", "a\nb", "x\r\ny").count("\n") == 3, "line breaks inside values are taken out")
check(lc.parse_last_connect("") is None and lc.parse_last_connect("SERVER s\nSLOT \n") is None
      and lc.parse_last_connect(None) is None, "no server or no slot: nothing to connect with")

check(lc.is_disconnect("DISCONNECT\r\n") and not lc.is_disconnect("SERVER s\n") and not lc.is_disconnect(None),
      "a DISCONNECT request is recognised")

print("\nall good")
