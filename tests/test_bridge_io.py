"""Run with: python -I tests/test_bridge_io.py   (no Archipelago needed: bridge_io.py has no Archipelago imports)

The client's file-bridge logic, including the cases from the 2026-11-28 code reviews:
DeathLink replay on reconnect, the DeathLink count after a client restart, half-written outbox lines, and server
seed names used as folder names."""
import importlib.util
import os
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("bio", os.path.join(ROOT, "worlds", "crash4", "bridge_io.py"))
bio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bio)


sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from checks import check, done  # noqa: E402  (records failures, lists them at the end)


def write(folder, name, text):
    with open(os.path.join(folder, name), "w", newline="\n") as f:
        f.write(text)


# ---------------------------------------------------------------- reading the outbox
r = bio.read_outbox(b"LOC 4941100\nLOC 49412", 0)
check(r.locations == {4941100} and r.end == len(b"LOC 4941100\n"),
      "a half-written last line is not used (no wrong id), and is read once complete")
r2 = bio.read_outbox(b"LOC 4941100\nLOC 4941206\n", r.end)
check(r2.locations == {4941100, 4941206}, "...the completed line is read on the next poll")

data = b"DEATH\nLOC 5\nDEATH\nGOAL\n"
first = bio.read_outbox(data, 0)
check(first.new_deaths == 2 and first.goal and first.locations == {5}, "deaths, goal and checks are read")
again = bio.read_outbox(data, first.end)
check(again.new_deaths == 0, "handled deaths are never counted again (no DeathLink replay)")
check(again.locations == {5} and again.goal, "checks and goal are still seen (sending them twice is harmless)")
more = bio.read_outbox(data + b"DEATH\n", first.end)
check(more.new_deaths == 1, "a new death after the handled part counts once")
check(bio.read_outbox(b"DEATH\n", 50).new_deaths == 1, "a replaced (shorter) outbox is read from the start")
check(bio.read_outbox(b"LOC abc\nLOC\nFOO 1\n\n", 0).locations == set(), "broken lines are ignored")
check(bio.read_outbox(b"LOC 7\r\nDEATH\r\n", 0) == bio.OutboxRead({7}, False, 1, 14), "Windows line endings work")

# ---------------------------------------------------------------- client state over reconnects and restarts
with tempfile.TemporaryDirectory() as d:
    # a seed folder from an older client: outbox with old deaths, no client_state.txt, the game applied 8 DeathLinks
    write(d, "outbox.txt", "LOC 1\nDEATH\nDEATH\nDEATH\nLOC 2\n")
    write(d, "lua_state.txt", "APPLIED 31\nDEATHS 8\nSENT 1\n")
    st = bio.ClientState.load(d)
    check(bio.read_outbox(open(os.path.join(d, "outbox.txt"), "rb").read(), st.outbox_done).new_deaths == 0,
          "upgrading an old seed folder does not re-send its old deaths")
    check(st.deaths == 8, "the DeathLink count starts from what the game already applied (client restart case)")
    st.deaths = 9
    st.outbox_done = 3
    write(d, bio.ClientState.FILE, st.text())
    st2 = bio.ClientState.load(d)
    check((st2.outbox_done, st2.deaths) == (3, 9), "the state is kept over a reconnect / client restart")
    write(d, "lua_state.txt", "DEATHS 12\n")
    check(bio.ClientState.load(d).deaths == 12, "the count never goes below what the game applied")
with tempfile.TemporaryDirectory() as d:
    st = bio.ClientState.load(d)
    check((st.outbox_done, st.deaths) == (0, 0), "a brand-new seed folder starts at zero")
    check(st.start_shown is False and "START_SHOWN" not in st.text(), "...and has not shown its starting items")
    st.start_shown = True
    write(d, bio.ClientState.FILE, st.text())
    check(bio.ClientState.load(d).start_shown is True, "\"You start with\" shown once: remembered over restarts")

# ---------------------------------------------------------------- seed names from the server
name = bio.bridge_folder_name
check(name("53535748039953134255", 1) == "53535748039953134255_1", "normal seed names keep their folder name")
for bad in ["../../evil", "..\\..\\evil", "C:\\Windows", "/etc/passwd", "a\nb", "", None, "seed name!", "ä€"]:
    n = name(bad, 2)
    check(all(c.isalnum() and c.isascii() or c in "_-" for c in n) and n.endswith("_2"),
          f"seed name {bad!r} becomes a safe folder name: {n}")
check(len(name("x" * 500, 1)) <= 85, "very long seed names are shortened")
with tempfile.TemporaryDirectory() as root:
    check(bio.is_inside(root, os.path.join(root, name("../../evil", 1))), "a cleaned name stays inside the root")
    check(not bio.is_inside(root, os.path.join(root, "..", "evil")), "a path leaving the root is caught")
    check(not bio.is_inside(root, root), "the root itself is not a seed folder")

done()
