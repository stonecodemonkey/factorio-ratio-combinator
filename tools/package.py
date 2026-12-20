"""Build the release zip: dist/<name>_<version>.zip.

    python tools/package.py

The zip holds the mod folder as <name>_<version>/, without the development
tools: ratio/devtools.lua is replaced by a stub that returns {}, and the test
modules it loads are left out. The script stops if the result would not load:
a shipped file requiring a left-out module, a Lua syntax error, or a changelog
whose newest version is not the one in info.json.
"""
import json
import pathlib
import re
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
MOD = ROOT / "ratio-combinator"
DIST = ROOT / "dist"

# Development-only modules (all loaded through ratio/devtools.lua).
DEV_MODULES = {
    "ratio/examples", "ratio/selftest", "ratio/probe", "ratio/probe_space", "ratio/probe_trains",
    "ratio/probe_board", "ratio/probe_export", "ratio/probe_scenarios", "ratio/probe_logistics", "ratio/probe_gleba", "ratio/probe_cost", "ratio/probe_alerts", "ratio/probe_spoil", "ratio/probe_eggburn", "ratio/probe_splitter", "ratio/probe_wagon", "ratio/probe_daylight", "ratio/probe_scripts", "ratio/probe_wagonbp", "ratio/probe_wirereads", "ratio/probe_overgrowth", "ratio/probe_platforms",
    "ratio/buildtest", "ratio/buildtest_space", "ratio/showcase",
    "ratio/scenes", "ratio/scene_scripts", "ratio/scene_crusher", "ratio/scene_balance", "ratio/scene_unload", "ratio/scene_cargo", "ratio/scene_overgrowth", "ratio/railnet",
    "ratio/loadtest", "ratio/loadtest_programs",
}
DEVTOOLS = "ratio/devtools"
# Not nil: require turns a nil result into true. control.lua treats a table
# without hooks as no dev tools.
STUB = "-- Development tools are not part of a release build.\nreturn {}\n"


def fail(message: str) -> None:
    print("package: " + message)
    sys.exit(1)


def main() -> int:
    info = json.loads((MOD / "info.json").read_text(encoding="utf-8"))
    name, version = info["name"], info["version"]

    changelog = (MOD / "changelog.txt").read_text(encoding="utf-8")
    newest = re.search(r"^Version: (\S+)", changelog, re.M)
    if not newest or newest.group(1) != version:
        fail(f"changelog.txt's newest entry is {newest and newest.group(1)}, info.json says {version}")
    if not (MOD / "thumbnail.png").exists():
        fail("thumbnail.png is missing")

    files = {}
    for path in sorted(MOD.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(MOD).as_posix()
        module = rel[:-4] if rel.endswith(".lua") else None
        if module in DEV_MODULES:
            continue
        files[rel] = STUB.encode("utf-8") if module == DEVTOOLS else path.read_bytes()

    # Every require of one of the mod's own modules must point at a shipped
    # file. Other requires, such as "util", are the game's own libraries.
    for rel, data in files.items():
        if not rel.endswith(".lua"):
            continue
        for req in re.findall(r'require\("([^"]+)"\)', data.decode("utf-8")):
            if req.startswith("ratio/") and req + ".lua" not in files:
                fail(f"{rel} requires {req}, which is not in the release")

    # Syntax-check the shipped Lua with Lua 5.2, as Factorio uses.
    try:
        from lupa import lua52
    except ImportError:
        fail("lupa is not installed: python -m pip install -r tests/requirements.txt")
    check = lua52.LuaRuntime().eval("function(s, n) local f, e = load(s, n) return e end")
    for rel, data in files.items():
        if rel.endswith(".lua"):
            err = check(data.decode("utf-8"), rel)
            if err:
                fail(f"syntax error: {err}")

    DIST.mkdir(exist_ok=True)
    out = DIST / f"{name}_{version}.zip"
    folder = f"{name}_{version}"
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for rel, data in files.items():
            z.writestr(f"{folder}/{rel}", data)

    left_out = sorted(m + ".lua" for m in DEV_MODULES)
    print(f"{out.relative_to(ROOT).as_posix()}: {len(files)} files, {out.stat().st_size // 1024} KB")
    print("left out: " + ", ".join(left_out))
    print(f"stubbed: {DEVTOOLS}.lua")
    return 0


if __name__ == "__main__":
    sys.exit(main())
