"""Turn Python values into Lua source, so the client can hand slot data to the game mod.

The UE4SS Lua mod cannot read JSON, but it can load a Lua file. The client writes
<seed folder>/slot_data.lua containing `return { ... }`, and the mod loads it.
Kept in its own file (no Archipelago imports) so it can be tested on its own.
"""
import re
from typing import Any

_IDENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_LUA_WORDS = {"and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto",
              "if", "in", "local", "nil", "not", "or", "repeat", "return", "then", "true",
              "until", "while"}


def lua_string(s: str) -> str:
    out = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "\\r")
    return '"' + out + '"'


def to_lua(value: Any, indent: int = 0) -> str:
    """Lua source for a value made of dicts, lists, strings, numbers, bools and None."""
    pad, pad_in = "  " * indent, "  " * (indent + 1)
    if value is None:
        return "nil"
    if isinstance(value, bool):  # before int: bool is a kind of int in Python
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, float):
        return repr(value)
    if isinstance(value, str):
        return lua_string(value)
    if isinstance(value, (list, tuple)):
        if not value:
            return "{}"
        items = [pad_in + to_lua(v, indent + 1) + "," for v in value]
        return "{\n" + "\n".join(items) + "\n" + pad + "}"
    if isinstance(value, dict):
        if not value:
            return "{}"
        items = []
        for k in sorted(value, key=str):
            if isinstance(k, str) and _IDENT.match(k) and k not in _LUA_WORDS:
                key = k
            elif isinstance(k, bool):
                raise TypeError("bool keys are not supported")
            elif isinstance(k, int):
                key = f"[{k}]"
            else:
                key = f"[{lua_string(str(k))}]"
            items.append(f"{pad_in}{key} = {to_lua(value[k], indent + 1)},")
        return "{\n" + "\n".join(items) + "\n" + pad + "}"
    raise TypeError(f"cannot write {type(value).__name__} to Lua")


def slot_data_file(slot_data: dict, seed: str, slot: int) -> str:
    """Full text of slot_data.lua."""
    header = (f"-- Written by the Crash 4 Archipelago client. Seed {seed}, slot {slot}.\n"
              "-- The game mod loads this. Do not edit by hand (it is rewritten on every connect).\n")
    return header + "return " + to_lua(slot_data) + "\n"
