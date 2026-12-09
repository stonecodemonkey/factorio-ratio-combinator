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
import re
import sys

VS = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import paths  # noqa: E402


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


# Locale sections to try for each kind word, in order (vscode-spec 5: hover names).
SECTIONS = {
    "item": ("item-name", "entity-name", "equipment-name"),
    "fluid": ("fluid-name",),
    "virtual": ("virtual-signal-name",),
    "recipe": ("recipe-name", "item-name", "fluid-name", "entity-name"),
    "entity": ("entity-name",),
    "location": ("space-location-name",),
    "asteroid": ("asteroid-chunk-name",),
    "quality": ("quality-name",),
}


def load_locale():
    """English locale strings from the game's data folders and every unzipped mod."""
    game, mods = paths.game_data(), paths.user_data() / "mods"
    folders = [p for p in game.iterdir() if p.is_dir()]
    folders += [p for p in mods.iterdir() if p.is_dir()] if mods.is_dir() else []
    loc = {}
    for folder in folders:
        for f in sorted((folder / "locale" / "en").glob("*.cfg")):
            section = None
            for line in f.read_text(encoding="utf-8", errors="replace").splitlines():
                line = line.strip()
                if line.startswith("[") and line.endswith("]"):
                    section = line[1:-1]
                elif "=" in line and section and not line.startswith(";"):
                    key, value = line.split("=", 1)
                    loc.setdefault(section, {}).setdefault(key, value)
    return loc


def english_names(kinds):
    loc = load_locale()

    def plain(text):
        # Locale strings can hold rich text and parameters; keep them readable.
        text = re.sub(r"\[[a-z-]+=([a-z0-9-]+)\]", r"\1", text)
        return re.sub(r"__\w+__\w*__", "", text).strip()

    names = {}
    for kind, protos in kinds.items():
        for p in protos:
            n = p["name"]
            tries = [(s, n) for s in SECTIONS[kind]]
            if kind == "item" and p.get("place_result"):
                tries.append(("entity-name", p["place_result"]))
            for section, key in tries:
                text = loc.get(section, {}).get(key)
                if text:
                    names[f"{kind}/{n}"] = plain(text)
                    break
    return names


def main():
    src = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else paths.user_data() / "script-output" / "ratio-vscode-data.json"
    if not src.is_file():
        sys.exit(f"No {src}: in Factorio, with the Ratio mod from this repo, type /ratio-probe export.")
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
    names = english_names(d["kinds"])
    (VS / "data" / "names.json").write_text(json.dumps(names, ensure_ascii=False, sort_keys=True), encoding="utf-8")
    print(f"{len(names)} English names -> data/names.json")
    (VS / "out").mkdir(exist_ok=True)
    (VS / "out" / "answers.lua").write_text("return " + lua(d["answers"]) + "\n", encoding="utf-8", newline="\n")
    n = sum(len(v) for v in d["kinds"].values())
    print(f"{n} prototypes from game {d['game_version']} -> data/prototypes.lua, out/answers.lua")


main()
