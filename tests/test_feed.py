"""Run with: python -I tests/test_feed.py   (no Archipelago needed)

The in-game message feed (worlds/crash4/feed.py): which server messages are shown, their colours, and the
feed.txt line format. The packets below are shaped like real Archipelago PrintJSON packets."""
import importlib.util
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("feed", os.path.join(ROOT, "worlds", "crash4", "feed.py"))
feed = importlib.util.module_from_spec(spec)
spec.loader.exec_module(feed)


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)


US, OTHER, THIRD = 1, 2, 3
NAMES = {US: "Chaki", OTHER: "Chaki2", THIRD: "Bob"}
ITEMS = {(35010017, US): "Low Gravity", (4950806, US): "Hidden Gem (Booty Calls)", (77, THIRD): "Sword"}
LOCS = {(4941141, US): "Rude Awakening - Gold Relic", (500, OTHER): "Blizzard Bluff: Trophy Race",
        (600, OTHER): "Somewhere"}
me = lambda p: p == US
names = (me, lambda p: NAMES[p], lambda i, p: ITEMS[(i, p)], lambda l, p: LOCS[(l, p)])


def item_send(finder, receiver, item, flags, loc):
    """What the server sends when `finder` checks `loc` holding `item` for `receiver`."""
    data = [{"type": "player_id", "text": str(finder)}, {"text": " sent "},
            {"type": "item_id", "text": str(item), "player": receiver, "flags": flags}, {"text": " to "},
            {"type": "player_id", "text": str(receiver)}, {"text": " ("},
            {"type": "location_id", "text": str(loc), "player": finder}, {"text": ")"}]
    return {"cmd": "PrintJSON", "type": "ItemSend", "receiving": receiver,
            "item": {"item": item, "location": loc, "player": finder, "flags": flags}, "data": data}


# --- which messages the game shows
check(feed.concerns_us(item_send(US, OTHER, 35010017, 4, 4941141), me), "an item WE send is shown")
check(feed.concerns_us(item_send(OTHER, US, 4950806, 1, 500), me), "an item we RECEIVE is shown")
check(not feed.concerns_us(item_send(OTHER, THIRD, 77, 0, 600), me), "two other players' swap is NOT shown")
check(feed.concerns_us({"type": "Chat", "slot": OTHER, "data": [{"text": "hi"}]}, me), "chat is shown")
check(feed.concerns_us({"type": "ServerChat", "data": [{"text": "server says"}]}, me), "server chat is shown")
check(not feed.concerns_us({"type": "Join", "slot": OTHER, "data": [{"text": "joined"}]}, me), "joins are not shown")
check(not feed.concerns_us({"type": "Goal", "slot": OTHER, "data": []}, me), "another player's goal is not shown")
check(feed.concerns_us({"type": "Goal", "slot": US, "data": []}, me), "our own goal is shown")
check(feed.concerns_us({"type": "Hint", "receiving": US, "item": {"player": OTHER}, "data": []}, me),
      "a hint about an item for us is shown")
check(not feed.concerns_us({"type": "Tutorial", "data": [{"text": "help"}]}, me), "tutorial text is not shown")
check(feed.concerns_us({"data": [{"text": 'Cheat console: sending "Wumpa Bundle" to Chaki'}]}, me),
      "a server-wide notice without a type (the server console's /send) is shown")

# --- colours (as Archipelago's own client)
segs = feed.segments(item_send(OTHER, US, 4950806, 1, 500)["data"], *names)
check(segs == [("yellow", "Chaki2"), ("", " sent "), ("plum", "Hidden Gem (Booty Calls)"), ("", " to "),
               ("magenta", "Chaki"), ("", " ("), ("green", "Blizzard Bluff: Trophy Race"), ("", ")")],
      "received progression item: other player yellow, item plum, us magenta, location green")
segs = feed.segments(item_send(US, OTHER, 35010017, 4, 4941141)["data"],
                     me, lambda p: NAMES[p], lambda i, p: "Low Gravity", lambda l, p: LOCS[(l, US)])
check(segs[0] == ("magenta", "Chaki") and segs[2] == ("salmon", "Low Gravity"), "sent trap: us magenta, item salmon")
check(feed.item_colour(0) == "cyan" and feed.item_colour(2) == "slateblue" and feed.item_colour(3) == "plum",
      "filler cyan, useful slate blue, progression wins over useful")
segs = feed.segments([{"type": "player_id", "text": "9"}, {"text": " ok"}], me,
                     lambda p: NAMES[p], lambda i, p: "", lambda l, p: "")
check(segs == [("yellow", "9"), ("", " ok")], "an unknown player id keeps its number instead of failing")
# hint status colours as in Archipelago's own client (code review L10)
hs = [feed.segments([{"type": "hint_status", "hint_status": st, "text": "(x)"}], *names)[0][0]
      for st in (0, 10, 20, 30, 40, 99)]
check(hs == ["white", "slateblue", "salmon", "plum", "green", "red"],
      "hint status colours: unspecified white, no priority slate blue, avoid salmon, priority plum, found green")
segs = feed.segments([{"type": "color", "color": "red;bold", "text": "Alert"}, {"type": "color", "color": "nope",
                      "text": "x"}], *names)
check(segs == [("red", "Alert"), ("", "x")], "colour parts: first known colour, unknown colours become white")

# --- the feed.txt line format
line = feed.feed_line(17, [("magenta", "Chaki"), ("", " got\tit\n"), ("", "")])
check(line == "17\tmagenta\tChaki\t\t got it \n", "one line, tab separated, tabs and line breaks in text removed")
check(feed.parse_line(line) == (17, [("magenta", "Chaki"), ("", " got it ")]), "the line reads back the same")
check(feed.feed_line(1, [("", "")]) is None, "nothing to show: no line")
check(feed.parse_line("abc\tx\ty\n") is None and feed.parse_line("5\tx\n") is None, "broken lines are refused")
check(feed.keep_last([str(i) for i in range(10)], 4) == ["6", "7", "8", "9"], "a long feed keeps the newest lines")

# replies to our own commands (e.g. !help), and messages over several lines
check(feed.concerns_us({"type": "CommandResult", "data": []}, lambda p: p == 1) and
      feed.concerns_us({"type": "AdminCommandResult", "data": []}, lambda p: p == 1),
      "replies to our own !commands are shown (the server only sends them to us)")
check(feed.split_lines([("", "Commands:\n!help\r\n\n!hint"), ("plum", " Akano")]) ==
      [[("", "Commands:")], [("", "!help")], [("", "!hint"), ("plum", " Akano")]],
      "a message over several lines becomes one feed line per line (empty lines left out, colours kept)")
check(feed.split_lines([("", "one line")]) == [[("", "one line")]], "a one-line message stays one line")

done()
