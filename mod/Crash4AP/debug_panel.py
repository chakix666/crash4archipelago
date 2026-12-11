"""Crash 4 AP - debug panel.

A small window you keep open next to the game. Everything you change here is saved
straight away to a file the mod re-reads every ~2 seconds:

    %LOCALAPPDATA%\\Crash4AP\\debug_state.lua

So you never need to restart the game to try a different number. New values are used
the next time you walk onto a map node (the lock check runs on arrival).

Run it with:   python debug_panel.py
(needs plain Python 3 from python.org; Tkinter is included with it)

It reads the starting values from  scripts\\requirements.lua  and the level names from
scripts\\generated_data.lua, which sit next to this file.
"""
import os
import re
import sys
import time

# "relics" = any relic
COUNT_KINDS = ["gems", "relics", "relics_sapphire", "relics_gold", "relics_platinum", "relics_developer", "tapes",
               "nsane"]
CHECK_KEYS = ["clear", "nvclear", "g1", "g2", "g3", "g4", "g5", "g6", "n1", "n2", "n3", "n4", "n5", "n6", "tape",
              "nsane", "r1", "r2", "r3", "r4"]
CHECK_LABELS = ["Clear", "NV clear", "G1 40%", "G2 60%", "G3 80%", "G4 crates", "G5 deaths", "G6 hidden",
                "NV1", "NV2", "NV3", "NV4", "NV5", "NV6", "Tape", "N.Sane relic", "Sapphire", "Gold", "Platinum",
                "Developer"]


def parse_name_list(generated_data_text, field):
    """A list of names from generated_data.lua, e.g. field "dimensions" reads  D.dimensions = { "a", "b" }."""
    block = re.search(r"D\." + field + r"\s*=\s*\{(.*?)\}", generated_data_text, re.S)
    return re.findall(r'"([^"]*)"', block.group(1)) if block else []


def _names(field):
    # dimension, mask and character names come from generated_data.lua (made from data.py): one place for them
    # (code review 2026-11-29, L6; they used to be copied here by hand)
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "scripts", "generated_data.lua")
    try:
        with open(path, encoding="utf-8") as f:
            return parse_name_list(f.read(), field)
    except OSError:
        return []


MASKS = _names("masks")
CHARACTERS = _names("characters")
DIM_NAMES = _names("dimensions")


# ---------------------------------------------------------------------------------------------
# Plain logic (no window) - kept separate so it can be tested without a screen.
# ---------------------------------------------------------------------------------------------

def bridge_root():
    # the same folder as the client and the mod: %LOCALAPPDATA%, else <home>\AppData\Local
    base = os.environ.get("LOCALAPPDATA") or os.path.join(os.path.expanduser("~"), "AppData", "Local")
    return os.path.join(base, "Crash4AP")


def state_path():
    return os.path.join(bridge_root(), "debug_state.lua")


def parse_level_keys(generated_data_text):
    """Returns [(node_key, level_name), ...] in story order, from generated_data.lua."""
    names = [m.group(1) for m in re.finditer(r'\{ index = \d+, name = "([^"]+)"', generated_data_text)]
    keys = {}
    block = re.search(r"D\.game_keys\s*=\s*\{(.*?)\}", generated_data_text, re.S)
    if block:
        for m in re.finditer(r'\["([^"]+)"\]\s*=\s*"([^"]+)"', block.group(1)):
            keys[m.group(1)] = m.group(2)
    out = []
    for n in names:
        k = keys.get(n) or keys.get(n.replace(",", ""))
        if k:
            out.append((k, n))
    return out


def parse_requirements(text):
    """Returns {node_key: {"mask":..,"character":..,"gems":..,...}} from requirements.lua."""
    reqs = {}
    for m in re.finditer(r'\["([^"]+)"\]\s*=\s*\{([^}]*)\}', text):
        key, body = m.group(1), m.group(2)
        entry = reqs.setdefault(key, {})
        for s in re.finditer(r'(mask|character)\s*=\s*"([^"]+)"', body):
            entry[s.group(1)] = s.group(2)
        for n in re.finditer(r"(gems|relics_sapphire|relics_gold|relics_platinum|relics_developer|relics|tapes|clears)"
                             r"\s*=\s*(\d+)", body):
            entry[n.group(1)] = int(n.group(2))
    return {k: v for k, v in reqs.items() if v}


def clean_reqs(reqs):
    out = {}
    for key, e in reqs.items():
        c = {}
        if e.get("mask") in MASKS:
            c["mask"] = e["mask"]
        if e.get("character") in CHARACTERS:
            c["character"] = e["character"]
        for kind in COUNT_KINDS:
            if int(e.get(kind) or 0) > 0:
                c[kind] = int(e[kind])
        if c:
            out[key] = c
    return out


def _q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def to_lua(state):
    """state = {masks, chars, dims, fake (None or dict), reqs}  ->  Lua source the mod loads."""
    lines = ["-- written by debug_panel.py", "return {"]
    lines.append("  masks = { " + ", ".join(_q(m) for m in sorted(state["masks"])) + " },")
    lines.append("  chars = { " + ", ".join(_q(c) for c in sorted(state["chars"])) + " },")
    lines.append("  dims = { " + ", ".join(str(int(d)) for d in sorted(state["dims"])) + " },")
    fake = state.get("fake")
    if fake is not None:
        lines.append("  fake = { " + ", ".join("%s = %d" % (k, int(fake.get(k, 0))) for k in COUNT_KINDS) + " },")
    checks = {k: {c: v for c, v in e.items() if v in ("off", "done") and c in CHECK_KEYS}
              for k, e in state.get("checks", {}).items()}
    checks = {k: e for k, e in checks.items() if e}
    if checks:
        lines.append("  checks = {")
        for k, e in sorted(checks.items()):
            fields = ", ".join("%s = %s" % (c, _q(v)) for c, v in sorted(e.items()))
            lines.append("    [%s] = { %s }," % (_q(k), fields))
        lines.append("  },")
    iconprobe = state.get("iconprobe")
    if iconprobe:
        lines.append("  iconprobe = { id = %d }," % int(iconprobe["id"]))
    probe = state.get("probe")
    if probe:
        lines.append("  probe = { id = %d }," % int(probe["id"]))
    sync = state.get("sync")
    if sync:
        lines.append("  sync = { gems = %d, id = %d }," % (int(sync["gems"]), int(sync["id"])))
    lines.append("  reqs = {")
    for key, e in sorted(clean_reqs(state["reqs"]).items()):
        bits = []
        if "mask" in e:
            bits.append("mask = " + _q(e["mask"]))
        if "character" in e:
            bits.append("character = " + _q(e["character"]))
        for kind in COUNT_KINDS:
            if kind in e:
                bits.append("%s = %d" % (kind, e[kind]))
        lines.append("    [%s] = { %s }," % (_q(key), ", ".join(bits)))
    lines.append("  },")
    lines.append("}")
    return "\n".join(lines) + "\n"


def write_state(state, path=None):
    path = path or state_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(to_lua(state))
    for _ in range(5):  # the game may be reading the file at this very moment
        try:
            os.replace(tmp, path)
            return
        except OSError:
            time.sleep(0.2)
    with open(path, "w", encoding="utf-8") as f:
        f.write(to_lua(state))


def describe(entry):
    if not entry:
        return ""
    bits = []
    if "mask" in entry:
        bits.append(entry["mask"] + " mask")
    if "character" in entry:
        bits.append(entry["character"])
    for kind in COUNT_KINDS:
        if kind in entry:
            bits.append("%d %s" % (entry[kind], kind))
    return ", ".join(bits)


# ---------------------------------------------------------------------------------------------
# The window
# ---------------------------------------------------------------------------------------------

def run_window(scripts_dir):
    import tkinter as tk
    from tkinter import ttk

    with open(os.path.join(scripts_dir, "generated_data.lua"), encoding="utf-8") as f:
        levels = parse_level_keys(f.read())
    with open(os.path.join(scripts_dir, "requirements.lua"), encoding="utf-8") as f:
        reqs = parse_requirements(f.read())

    root = tk.Tk()
    root.title("Crash 4 AP - debug panel")
    root.geometry("900x760")

    state = {"masks": {"Akano"}, "chars": {"Tawna"}, "dims": set(), "fake": None, "reqs": reqs, "checks": {}}
    status = tk.StringVar(value="")

    def save(*_):
        state["masks"] = {m for m, v in mask_vars.items() if v.get()}
        state["chars"] = {c for c, v in char_vars.items() if v.get()}
        state["dims"] = {d for d, v in dim_vars.items() if v.get()}
        state["fake"] = {k: _int(fake_vars[k].get()) for k in COUNT_KINDS} if use_fake.get() else None
        try:
            write_state(state)
            status.set("Saved %s  (%s)" % (state_path(), time.strftime("%H:%M:%S")))
        except Exception as e:  # shows the problem instead of closing the window
            status.set("SAVE FAILED: %s" % e)

    def _int(v):
        try:
            return max(0, int(v))
        except (TypeError, ValueError):
            return 0

    top = ttk.Frame(root, padding=8)
    top.pack(fill="x")

    # --- items you own -------------------------------------------------------------------
    own = ttk.LabelFrame(top, text="Items you own (these satisfy mask / character requirements)", padding=6)
    own.grid(row=0, column=0, sticky="nsew", padx=(0, 8))
    mask_vars = {m: tk.BooleanVar(value=m in state["masks"]) for m in MASKS}
    char_vars = {c: tk.BooleanVar(value=c in state["chars"]) for c in CHARACTERS}
    for i, m in enumerate(MASKS):
        ttk.Checkbutton(own, text=m + " mask", variable=mask_vars[m], command=save).grid(row=i, column=0, sticky="w")
    for i, c in enumerate(CHARACTERS):
        ttk.Checkbutton(own, text=c, variable=char_vars[c], command=save).grid(row=i, column=1, sticky="w",
                                                                              padx=(16, 0))

    # --- dimension locks -----------------------------------------------------------------
    dimf = ttk.LabelFrame(top, text="Dimensions LOCKED (tick = locked until you have the pass)", padding=6)
    dimf.grid(row=0, column=1, sticky="nsew", padx=(0, 8))
    dim_vars = {}
    for i, name in enumerate(DIM_NAMES):
        v = tk.BooleanVar(value=False)
        dim_vars[i + 1] = v
        ttk.Checkbutton(dimf, text="%d  %s" % (i + 1, name), variable=v, command=save).grid(
            row=i % 5, column=i // 5, sticky="w", padx=(0, 10))

    # --- fake counts ---------------------------------------------------------------------
    cnt = ttk.LabelFrame(top, text="Counts", padding=6)
    cnt.grid(row=0, column=2, sticky="nsew")
    use_fake = tk.BooleanVar(value=False)
    ttk.Checkbutton(cnt, text="Use fake counts (else real save)", variable=use_fake, command=save).grid(
        row=0, column=0, columnspan=2, sticky="w")
    fake_vars = {}
    for i, kind in enumerate(COUNT_KINDS):
        v = tk.StringVar(value="0")
        fake_vars[kind] = v
        ttk.Label(cnt, text=kind).grid(row=i + 1, column=0, sticky="w")
        sb = ttk.Spinbox(cnt, from_=0, to=999, width=6, textvariable=v, command=save)
        sb.grid(row=i + 1, column=1, sticky="w")
        sb.bind("<KeyRelease>", save)

    # --- save sync experiment ------------------------------------------------------------
    syn = ttk.LabelFrame(root, text="Save sync experiment - USE A SPARE SAVE SLOT (changes the real save's gem flags)",
                         padding=6)
    syn.pack(fill="x", padx=8, pady=(0, 4))
    sync_gems = tk.StringVar(value="12")
    ttk.Label(syn, text="Make the save hold exactly").grid(row=0, column=0)
    ttk.Spinbox(syn, from_=0, to=336, width=6, textvariable=sync_gems).grid(row=0, column=1, padx=4)
    ttk.Label(syn, text="gems").grid(row=0, column=2)

    def do_sync():
        state["sync"] = {"gems": _int(sync_gems.get()), "id": int(time.time())}
        save()
        status.set("Sync requested: %d gems. Watch the UE4SS log for [sync] lines." % state["sync"]["gems"])

    ttk.Button(syn, text="Apply to save", command=do_sync).grid(row=0, column=3, padx=10)

    # --- info panel probe ----------------------------------------------------------------
    prb = ttk.LabelFrame(root, text="Info panel probe (read-only): hover a map node in the game first, then press",
                         padding=6)
    prb.pack(fill="x", padx=8, pady=(0, 4))

    def do_probe():
        state["probe"] = {"id": int(time.time())}
        save()
        status.set("Probe requested. Look for [probe] lines in the UE4SS log.")

    ttk.Button(prb, text="Probe info panel", command=do_probe).grid(row=0, column=0)

    def do_icon_probe():
        state["iconprobe"] = {"id": int(time.time())}
        save()
        status.set("Icon probe requested. Look for [icons] lines in the UE4SS log.")

    ttk.Button(prb, text="Probe text icons (can the text hold pictures?)", command=do_icon_probe).grid(
        row=0, column=1, padx=8)

    # --- per-level requirements ----------------------------------------------------------
    mid = ttk.Frame(root, padding=8)
    mid.pack(fill="both", expand=True)
    tree = ttk.Treeview(mid, columns=("key", "name", "req"), show="headings", height=14)
    for col, text, w in (("key", "Node", 70), ("name", "Level", 220), ("req", "Requirement", 330)):
        tree.heading(col, text=text)
        tree.column(col, width=w, anchor="w")
    sbar = ttk.Scrollbar(mid, orient="vertical", command=tree.yview)
    tree.configure(yscrollcommand=sbar.set)
    tree.grid(row=0, column=0, sticky="nsew")
    sbar.grid(row=0, column=1, sticky="ns")
    mid.rowconfigure(0, weight=1)
    mid.columnconfigure(0, weight=1)
    for key, name in levels:
        tree.insert("", "end", iid=key, values=(key, name, describe(state["reqs"].get(key))))

    edit = ttk.LabelFrame(root, text="Edit the selected level", padding=6)
    edit.pack(fill="x", padx=8, pady=(0, 4))
    mask_var = tk.StringVar(value="")
    char_var = tk.StringVar(value="")
    num_vars = {k: tk.StringVar(value="0") for k in COUNT_KINDS}
    ttk.Label(edit, text="Mask").grid(row=0, column=0)
    mask_box = ttk.Combobox(edit, textvariable=mask_var, values=[""] + MASKS, width=12, state="readonly")
    mask_box.grid(row=0, column=1, padx=4)
    ttk.Label(edit, text="Character").grid(row=0, column=2)
    char_box = ttk.Combobox(edit, textvariable=char_var, values=[""] + CHARACTERS, width=12, state="readonly")
    char_box.grid(row=0, column=3, padx=4)
    for i, kind in enumerate(COUNT_KINDS):
        ttk.Label(edit, text=kind).grid(row=0, column=4 + 2 * i, padx=(10, 0))
        sb = ttk.Spinbox(edit, from_=0, to=999, width=5, textvariable=num_vars[kind])
        sb.grid(row=0, column=5 + 2 * i, padx=2)
        sb.bind("<KeyRelease>", lambda e: apply_edit())
        sb.configure(command=lambda: apply_edit())
    ttk.Label(edit, text="(0 / blank = no requirement)").grid(row=1, column=0, columnspan=6, sticky="w", pady=(4, 0))

    chk = ttk.LabelFrame(root, text="Archipelago checks of the selected level "
                         "(blank = still to do, done = already sent, off = not in the seed)", padding=6)
    chk.pack(fill="x", padx=8, pady=(0, 4))
    chk_vars = {}
    for i, (ck, label) in enumerate(zip(CHECK_KEYS, CHECK_LABELS)):
        v = tk.StringVar(value="")
        chk_vars[ck] = v
        r, c = divmod(i, 8)
        ttk.Label(chk, text=label).grid(row=r * 2, column=c, sticky="w", padx=2)
        cb = ttk.Combobox(chk, textvariable=v, values=["", "done", "off"], width=6, state="readonly")
        cb.grid(row=r * 2 + 1, column=c, padx=2, pady=(0, 4))
        cb.bind("<<ComboboxSelected>>", lambda e: apply_checks())

    loading = {"on": False}

    def selected_key():
        sel = tree.selection()
        return sel[0] if sel else None

    def load_edit(_=None):
        key = selected_key()
        if not key:
            return
        e = state["reqs"].get(key, {})
        loading["on"] = True
        mask_var.set(e.get("mask", ""))
        char_var.set(e.get("character", ""))
        for k in COUNT_KINDS:
            num_vars[k].set(str(e.get(k, 0)))
        ce = state["checks"].get(key, {})
        for ck in CHECK_KEYS:
            chk_vars[ck].set(ce.get(ck, ""))
        loading["on"] = False

    def apply_edit(_=None):
        if loading["on"]:
            return
        key = selected_key()
        if not key:
            return
        e = {"mask": mask_var.get(), "character": char_var.get()}
        for k in COUNT_KINDS:
            e[k] = _int(num_vars[k].get())
        cleaned = clean_reqs({key: e})
        if cleaned:
            state["reqs"][key] = cleaned[key]
        else:
            state["reqs"].pop(key, None)
        tree.set(key, "req", describe(state["reqs"].get(key)))
        save()

    def apply_checks(_=None):
        if loading["on"]:
            return
        key = selected_key()
        if not key:
            return
        ce = {ck: chk_vars[ck].get() for ck in CHECK_KEYS if chk_vars[ck].get() in ("done", "off")}
        if ce:
            state["checks"][key] = ce
        else:
            state["checks"].pop(key, None)
        save()

    tree.bind("<<TreeviewSelect>>", load_edit)
    mask_box.bind("<<ComboboxSelected>>", apply_edit)
    char_box.bind("<<ComboboxSelected>>", apply_edit)

    ttk.Label(root, textvariable=status, foreground="#555").pack(anchor="w", padx=8, pady=(0, 6))
    save()  # write the starting state right away so the mod and the panel agree
    root.mainloop()


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    scripts = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "scripts")
    run_window(scripts)


if __name__ == "__main__":
    main()
