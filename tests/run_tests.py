"""Run the Ratio compiler tests outside Factorio.

Uses lupa's Lua 5.2 runtime (the Lua version Factorio uses):
    python -m pip install -r tests/requirements.txt
    python tests/run_tests.py
"""
import pathlib
import sys

from lupa import lua52

ROOT = pathlib.Path(__file__).resolve().parent.parent
MOD = ROOT / "mod" / "ratio-combinator"
TESTS = ROOT / "tests"


def main() -> int:
    lua = lua52.LuaRuntime(unpack_returned_tuples=True)
    path = ";".join(str(p / "?.lua").replace("\\", "/") for p in (MOD, TESTS))
    lua.execute(f'package.path = "{path};" .. package.path')
    failed = lua.execute('return require("test_compiler")')
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
