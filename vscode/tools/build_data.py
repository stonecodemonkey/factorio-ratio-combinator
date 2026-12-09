"""Turns the game's export (/ratio-probe export, script-output/ratio-vscode-data.json) into
Lua the extension loads (vscode-spec 4.3):
  data/prototypes.lua   the prototype data src/prototypes_shim.lua wraps as `prototypes`
  out/answers.lua       the game resolver's answers, for test/resolver_parity.js
Both are generated and not committed: the export holds every enabled mod's prototypes,
including unpublished ones.

    python tools/build_data.py [path to ratio-vscode-data.json]
"""
import json
import os
import pathlib
import sys

VS = pathlib.Path(__file__).resolve().parent.parent
DEFAULT = pathlib.Path(os.environ.get("APPDATA", "")) / "Factorio" / "script-output" / "ratio-vscode-data.json"


def lua(v, ind=""):
    if v is None:
        return "nil"
    if v is True:
        return "true"
    if v is False:
        return "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return json.dumps(v)  # a JSON string is a valid Lua string for this data (no control chars)
    if isinstance(v, list):
        return "{" + ",".join(lua(x) for x in v) + "}"
    if isinstance(v, dict):
        return "{" + ",".join(f"[{json.dumps(k)}]={lua(x)}" for k, x in v.items()) + "}"
    raise TypeError(type(v))


def main():
    src = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT
    d = json.loads(src.read_text(encoding="utf-8"))

    # Each quality's next_probability, read off its roll at chance 1: the next tier keeps
    # (1 - next_probability) of what reaches it and passes the rest on.
    quals = {q["name"]: q for q in d["kinds"]["quality"]}
    for q in quals.values():
        q["next_probability"] = 0
    for q in quals.values():
        n = q.get("next")
        if n and quals[n].get("next"):
            at1 = next(r["result"] for r in q["rolls"] if r["chance"] == 1)
            quals[n]["next_probability"] = 1 - at1[n]

    data = {
        "game_version": d["game_version"],
        "rocket_lift_weight": d["rocket_lift_weight"],
        "kinds": d["kinds"],
    }
    (VS / "data").mkdir(exist_ok=True)
    (VS / "data" / "prototypes.lua").write_text("return " + lua(data) + "\n", encoding="utf-8", newline="\n")
    (VS / "out").mkdir(exist_ok=True)
    (VS / "out" / "answers.lua").write_text("return " + lua(d["answers"]) + "\n", encoding="utf-8", newline="\n")
    n = sum(len(v) for v in d["kinds"].values())
    print(f"{n} prototypes from game {d['game_version']} -> data/prototypes.lua, out/answers.lua")


main()
