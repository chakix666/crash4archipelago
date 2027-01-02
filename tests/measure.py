"""How big is a function, and how many decisions does it take? (used by test_house_rules.py)

A decision is every place where the code can go two ways: if, elseif, a loop, and, or. A function with 50 of them has
50 things to keep in your head, whatever its length. A function written inside another one is counted on its own."""
import ast
import re
from typing import Iterator, NamedTuple

TOKEN = re.compile(r"""--\[(=*)\[.*?\]\1\] | --[^\n]* | \[(=*)\[.*?\]\2\]
    | "(?:\\.|[^"\\\n])*" | '(?:\\.|[^'\\\n])*' | (?P<word>[A-Za-z_]\w*) """, re.S | re.X)
LUA_DECISIONS = ("if", "elseif", "while", "for", "repeat", "and", "or")


class Function(NamedTuple):
    name: str
    lines: int
    decisions: int


def lua_name(text: str, at: int, outer: str) -> str:
    """The name of the function whose "function" stands at `at`."""
    named = re.match(r"function\s+([\w.:]+)", text[at:])
    if named:
        return named.group(1)
    line = text[text.rfind("\n", 0, at) + 1:at]
    given = re.search(r"([\w.]+)\s*=\s*$", line)
    return given.group(1) if given else f"(a function inside {outer})"


def lua_functions(text: str) -> Iterator[Function]:
    blocks = []  # the open blocks: [word, name, where it starts, decisions]
    loop_head = False  # between "for" / "while" and its "do": that "do" opens no block of its own
    for token in TOKEN.finditer(text):
        word = token.group("word")
        if word == "function":
            outer = next((b[1] for b in reversed(blocks) if b[0] == "function"), "the file")
            blocks.append([word, lua_name(text, token.start(), outer), token.start(), 1])
            continue
        if word in LUA_DECISIONS:
            inside = next((b for b in reversed(blocks) if b[0] == "function"), None)
            if inside:
                inside[3] += 1
        if word in ("if", "for", "while", "repeat") or (word == "do" and not loop_head):
            blocks.append([word, "", 0, 0])
        loop_head = word in ("for", "while") or (loop_head and word != "do")
        if word in ("end", "until"):
            kind, name, start, decisions = blocks.pop()
            if kind == "function":
                yield Function(name, text.count("\n", start, token.start()) + 1, decisions)


def python_functions(text: str) -> Iterator[Function]:
    def decisions(node) -> int:
        count = 0
        for child in ast.iter_child_nodes(node):
            if isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef)):
                continue
            count += isinstance(child, (ast.If, ast.IfExp, ast.For, ast.AsyncFor, ast.While, ast.ExceptHandler,
                                        ast.comprehension))
            count += len(child.values) - 1 if isinstance(child, ast.BoolOp) else 0
            count += decisions(child)
        return count
    for node in ast.walk(ast.parse(text)):
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            yield Function(node.name, node.end_lineno - node.lineno + 1, 1 + decisions(node))
