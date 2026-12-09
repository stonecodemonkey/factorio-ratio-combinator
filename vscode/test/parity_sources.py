"""Writes vscode/out/parity_sources.lua: every library script, spec example and doc block,
for test/parity.lua, and out/corpus.json for the grammar test. Then runs parity.lua under lupa and writes out/parity_lupa.txt."""
import pathlib
import re

from lupa import lua52

VS = pathlib.Path(__file__).resolve().parent.parent
ROOT = VS.parent
MOD = ROOT / "ratio-combinator"
OUT = VS / "out"
OUT.mkdir(exist_ok=True)

BOARD_DOCS = {ROOT / "docs" / "billboards.md"}
DOCS = [ROOT / "README.md", *sorted((ROOT / "docs").glob("*.md")), *sorted((ROOT / "docs" / "scenarios").glob("*.md"))]


def long_string(s):
    eq = "="
    while f"]{eq}]" in s:
        eq += "="
    return f"[{eq}[\n{s}]{eq}]"


lua = lua52.LuaRuntime(unpack_returned_tuples=True)
path = ";".join(str(p / "?.lua").replace("\\", "/") for p in (MOD, ROOT / "tests", VS / "test", OUT))
lua.execute(f'package.path = "{path};" .. package.path')

entries = []
for e in lua.eval('require("ratio/library")').values():
    entries.append((f"library/{e['name']}", e["source"], False))
for k, v in sorted(lua.eval('require("ratio/examples")').items()):
    entries.append((f"example/{k}", v, False))
for doc in DOCS:
    text = doc.read_text(encoding="utf-8")
    for m in re.finditer(r"```ratio\n(.*?)```", text, re.S):
        line = text[: m.start()].count("\n") + 1
        src = m.group(1)
        board = doc in BOARD_DOCS and not src.startswith("-- on the combinator")
        entries.append((f"{doc.name}:{line}", src, board))

with open(OUT / "parity_sources.lua", "w", encoding="utf-8", newline="\n") as f:
    f.write("return {\n")
    for name, src, board in entries:
        f.write(f"  {{ {long_string(name)}, {long_string(src)}, {'true' if board else 'false'} }},\n")
    f.write("}\n")

import json
(OUT / "corpus.json").write_text(json.dumps([{"name": n, "source": s, "board": b} for n, s, b in entries]), encoding="utf-8")
result = lua.execute('return require("parity")')
(OUT / "parity_lupa.txt").write_text(result, encoding="utf-8", newline="\n")
print(len(entries), "programs,", result.count("\n") + 1, "compiles under lupa")
