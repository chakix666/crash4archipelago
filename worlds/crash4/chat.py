"""Chat from the game (in-game UI step 5).

The game's chat box (F2 on the world map) appends one line per message to <bridge_root>/chat.txt. The client moves
the file aside (so the game can start a new one at once), reads it, deletes it and handles each line exactly like a
line typed into the client window: text is chat for the server, "!hint ..." and other "!" commands go to the
server, "/" commands run in the client. Kept free of Archipelago imports so the tests can run without it.
"""
from typing import List, Optional

FILE = "chat.txt"


def chat_lines(text: Optional[str]) -> List[str]:
    """The messages in chat.txt: one per line, empty lines left out."""
    return [line.strip() for line in (text or "").splitlines() if line.strip()]
