"""Run with: python -I tests/test_chat.py   (no Archipelago needed)

Lines from the game's chat box (in-game UI step 5, see chat.py)."""
import importlib.util
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("chat", os.path.join(ROOT, "worlds", "crash4", "chat.py"))
chat = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chat)


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)


check(chat.chat_lines("hi there\n!hint Akano\r\n\n  \n/missing\n") == ["hi there", "!hint Akano", "/missing"],
      "one message per line, empty lines left out")
check(chat.chat_lines("") == [] and chat.chat_lines(None) == [], "no file text: no messages")

done()
