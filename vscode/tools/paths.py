"""Where Factorio is, for the build tools (vscode/README.md, docs/vscode-tutorial.md).

The game's data folder (icons and English names), first found of:
  1. the environment variable FACTORIO_DATA (the folder holding base/, core/, space-age/)
  2. Steam's default folder, then every Steam library listed in libraryfolders.vdf
  3. the standalone installer's folder, C:\\Program Files\\Factorio\\data

The user data folder (script-output/ and mods/): FACTORIO_USER, else %APPDATA%\\Factorio.
"""
import os
import pathlib
import re
import sys

STEAM_ROOTS = [
    pathlib.Path(r"C:\Program Files (x86)\Steam"),
    pathlib.Path(r"C:\Program Files\Steam"),
]
STANDALONE = [pathlib.Path(r"C:\Program Files\Factorio\data")]


def _is_data(p):
    return (p / "base" / "info.json").is_file() and (p / "core").is_dir()


def game_data():
    env = os.environ.get("FACTORIO_DATA")
    if env:
        p = pathlib.Path(env)
        if not _is_data(p) and _is_data(p / "data"):
            p = p / "data"
        if _is_data(p):
            return p
        sys.exit(f"FACTORIO_DATA is {env}, which has no base/ and core/ folders.")
    tries = []
    for root in STEAM_ROOTS:
        tries.append(root / "steamapps" / "common" / "Factorio" / "data")
        vdf = root / "steamapps" / "libraryfolders.vdf"
        if vdf.is_file():
            for lib in re.findall(r'"path"\s+"([^"]+)"', vdf.read_text(encoding="utf-8", errors="replace")):
                tries.append(pathlib.Path(lib.replace("\\\\", "\\")) / "steamapps" / "common" / "Factorio" / "data")
    tries += STANDALONE
    for p in tries:
        if _is_data(p):
            return p
    sys.exit("Can't find Factorio. Set FACTORIO_DATA to the game's data folder "
             "(the one holding base, core and space-age), then run the build again.")


def user_data():
    env = os.environ.get("FACTORIO_USER")
    p = pathlib.Path(env) if env else pathlib.Path(os.environ.get("APPDATA", "")) / "Factorio"
    if not p.is_dir():
        sys.exit(f"Can't find Factorio's user data folder at {p}. Set FACTORIO_USER to it.")
    return p
