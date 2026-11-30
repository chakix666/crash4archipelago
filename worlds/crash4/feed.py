"""The in-game message feed: which server messages the game shows, and how they are written for it.

The server sends every message as a PrintJSON packet: a list of parts (plain text, a player, an item, a location
...). The client turns the ones that involve this slot into one line of feed.txt in the bridge folder:

    <number>\\t<colour>\\t<text>\\t<colour>\\t<text>...

The colours are the ones Archipelago's own client uses (see COLOURS); an empty colour means plain white text.
<number> only ever grows, so the game shows each line once, even after the file was shortened.
Plain functions only (no Archipelago imports), so tests can call them directly.
"""
from typing import Callable, Iterable, List, Optional, Tuple

# Archipelago's colours (NetUtils.JSONtoTextParser.color_codes): name -> hex. The game mod has the same table.
COLOURS = {
    "magenta": "EE00EE",    # this slot / player
    "yellow": "FAFAD2",     # other players
    "plum": "AF99EF",       # progression item
    "slateblue": "6D8BE8",  # useful item
    "cyan": "00EEEE",       # filler item
    "salmon": "FA8072",     # trap item
    "green": "00FF7F",      # location
    "blue": "6495ED",       # entrance
    "red": "EE0000",
    "orange": "FF7700",
    "white": "FFFFFF",
}

# a hint's status in the same colours as Archipelago's own client (NetUtils.status_colors; code review L10):
# 0 unspecified, 10 no priority, 20 avoid, 30 priority, 40 found
HINT_STATUS_COLOURS = {0: "white", 10: "slateblue", 20: "salmon", 30: "plum", 40: "green"}

# which messages the feed shows: items and hints only when they involve us, chat and server messages always
ITEM_TYPES = ("ItemSend", "ItemCheat")
ALWAYS_TYPES = ("Chat", "ServerChat", "Countdown",
                "CommandResult", "AdminCommandResult")  # replies to our own !commands: only ever sent to us

Segment = Tuple[str, str]  # (colour name or "", text)


def item_colour(flags: int) -> str:
    """The colour of an item, from its flags (as Archipelago's client does)."""
    if flags & 0b001:
        return "plum"       # progression
    if flags & 0b010:
        return "slateblue"  # useful
    if flags & 0b100:
        return "salmon"     # trap
    return "cyan"           # filler


def concerns_us(args: dict, concerns_self: Callable[[int], bool]) -> bool:
    """Should the game show this PrintJSON packet? concerns_self(slot) says whether a slot is us (or our group)."""
    kind = args.get("type", "")
    if kind in ITEM_TYPES or kind == "Hint":
        item = args.get("item") or {}
        finder = item.get("player") if isinstance(item, dict) else getattr(item, "player", None)
        receiver = args.get("receiving")
        return any(p is not None and concerns_self(p) for p in (finder, receiver))
    if kind in ALWAYS_TYPES or kind == "":
        return True  # chat, and server-wide notices without a type (e.g. "Cheat console: sending ... to ...")
    if kind in ("Goal", "Release", "Collect"):
        slot = args.get("slot")
        return slot is not None and concerns_self(slot)
    return False  # joins, leaves, tag changes, tutorial text ...


def segments(parts: Iterable[dict], concerns_self: Callable[[int], bool],
             player_name: Callable[[int], str], item_name: Callable[[int, int], str],
             location_name: Callable[[int, int], str]) -> List[Segment]:
    """The packet's parts as (colour, text) pieces. The *_name functions turn ids into names; item_name and
    location_name take (id, owning player), like Archipelago's lookup_in_slot."""
    out: List[Segment] = []
    for part in parts:
        kind = part.get("type", "text")
        text = str(part.get("text", ""))
        colour = ""
        try:
            if kind == "player_id":
                player = int(text)
                colour = "magenta" if concerns_self(player) else "yellow"
                text = player_name(player)
            elif kind == "player_name":
                colour = "yellow"
            elif kind in ("item_id", "item_name"):
                if kind == "item_id":
                    text = item_name(int(text), part.get("player"))
                colour = item_colour(int(part.get("flags", 0) or 0))
            elif kind in ("location_id", "location_name"):
                if kind == "location_id":
                    text = location_name(int(text), part.get("player"))
                colour = "green"
            elif kind == "entrance_name":
                colour = "blue"
            elif kind == "hint_status":
                colour = HINT_STATUS_COLOURS.get(part.get("hint_status"), "red")
            elif kind == "color":
                colour = str(part.get("color", "")).split(";")[0]
        except (ValueError, KeyError, TypeError):
            pass  # an id we cannot name: keep the raw text
        if colour not in COLOURS:
            colour = ""
        if text:
            out.append((colour, text))
    return out


def clean(text: str) -> str:
    """Tabs and line breaks would break the line format: turn them into spaces."""
    return " ".join(text.replace("\t", " ").replace("\r", " ").split("\n"))


def split_lines(segs: List[Segment]) -> List[List[Segment]]:
    """A message with line breaks (e.g. the reply to !help) as one list of pieces per line, so each becomes its
    own feed line instead of one very long one. Empty lines are left out."""
    lines: List[List[Segment]] = [[]]
    for colour, text in segs:
        parts = text.replace("\r", "").split("\n")
        for i, part in enumerate(parts):
            if i > 0:
                lines.append([])
            if part:
                lines[-1].append((colour, part))
    return [line for line in lines if any(t.strip() for _, t in line)]


def feed_line(number: int, segs: List[Segment]) -> Optional[str]:
    """One feed.txt line (with its newline), or None when there is nothing to show."""
    segs = [(c, clean(t)) for c, t in segs if clean(t)]
    if not segs:
        return None
    return str(number) + "".join(f"\t{c}\t{t}" for c, t in segs) + "\n"


def parse_line(line: str) -> Optional[Tuple[int, List[Segment]]]:
    """The reverse of feed_line (used by tests; the game mod has its own reader)."""
    fields = line.rstrip("\n").split("\t")
    if len(fields) < 3 or len(fields) % 2 == 0 or not fields[0].isdigit():
        return None
    return int(fields[0]), [(fields[i], fields[i + 1]) for i in range(1, len(fields), 2)]


def keep_last(lines: List[str], limit: int) -> List[str]:
    """When feed.txt grows past `limit` lines it is rewritten with only the newest ones."""
    return lines[-limit:] if len(lines) > limit else lines
