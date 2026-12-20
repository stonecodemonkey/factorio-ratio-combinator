"""Run the Ratio compiler tests outside Factorio.

Uses lupa's Lua 5.2 runtime (the Lua version Factorio uses):
    python -m pip install -r tests/requirements.txt
    python tests/run_tests.py

Also compiles every ```ratio code block in the player docs, so the examples
there cannot drift from the language.
"""
import json
import pathlib
import re
import subprocess
import sys

from lupa import lua52

ROOT = pathlib.Path(__file__).resolve().parent.parent
MOD = ROOT / "ratio-combinator"
TESTS = ROOT / "tests"
DOCS = [ROOT / "README.md", ROOT / "docs" / "manual.md", ROOT / "docs" / "portal.md", ROOT / "docs" / "tutorial.md", ROOT / "docs" / "vscode-tutorial.md", ROOT / "docs" / "fcpu-users.md", ROOT / "docs" / "wagon-reader.md",
        ROOT / "ai" / "ratio-reference.md", ROOT / "ai" / "ratio-examples.md",
        *sorted((ROOT / "docs" / "scenarios").glob("*.md"))]
# Docs whose examples are billboard programs, compiled with { board = true }, so an `out`
# fails. A block whose first line is "-- on the combinator" is checked as a combinator's.
_BOARDS = json.loads((ROOT / "tests" / "board_docs.json").read_text(encoding="utf-8"))
BOARD_DOCS = [ROOT / d for d in _BOARDS["board_docs"]]
COMBINATOR_MARKER = _BOARDS["combinator_marker"]

CHECK = '''function(src, board)
  local compiler = require("ratio/compiler")
  local prog, err = compiler.compile(src, require("mock_resolver"), board and { board = true } or nil)
  if not prog then return "does not compile: " .. compiler.format_error(err) end
  if #prog.warnings > 0 then return "warns: " .. table.concat(prog.warnings, " | ") end
  return nil
end'''


def check_docs(lua) -> int:
    check = lua.eval(CHECK)
    blocks = failed = 0
    for doc in DOCS + BOARD_DOCS:
        text = doc.read_text(encoding="utf-8")
        for m in re.finditer(r"```ratio\n(.*?)```", text, re.S):
            blocks += 1
            src = m.group(1)
            board = doc in BOARD_DOCS and not src.startswith(COMBINATOR_MARKER)
            problem = check(src, board)
            if problem:
                failed += 1
                line = text[: m.start()].count("\n") + 1
                print(f"FAIL  {doc.relative_to(ROOT).as_posix()}:{line}: example {problem}")
    print(f"{blocks} doc examples, {failed} failing")
    return failed


def check_ai_answers(lua) -> int:
    """The AI request set's reference answers must pass its behaviour tests (ai/eval/)."""
    ev = ROOT / "ai" / "eval"
    lua.execute(f'package.path = "{(ev / "?.lua").as_posix()};" .. package.path')
    beh = lua.execute('return require("behaviour")')
    failed = 0
    reqs = json.loads((ev / "requests.json").read_text(encoding="utf-8"))
    for r in reqs:
        src = (ev / "answers" / r["file"]).read_text(encoding="utf-8")
        res = beh.evaluate(r["id"], src, r.get("board", False))
        ok, msg = res if isinstance(res, tuple) else (res, None)
        if not ok:
            failed += 1
            print(f"FAIL  ai/eval/answers/{r['file']}: {msg}")
    print(f"{len(reqs)} AI eval answers, {failed} failing")
    return failed


def main() -> int:
    lua = lua52.LuaRuntime(unpack_returned_tuples=True)
    path = ";".join(str(p / "?.lua").replace("\\", "/") for p in (MOD, TESTS))
    lua.execute(f'package.path = "{path};" .. package.path')
    failed = lua.execute('return require("test_compiler")')
    failed += check_docs(lua)
    failed += check_ai_answers(lua)
    # ai/ is generated from ai/language.md, builtins.lua and library.lua: it must be current.
    failed += subprocess.run([sys.executable, str(ROOT / "tools" / "build_ai_reference.py"), "--check"]).returncode
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
