"""Scores a folder of scripts written for the AI request set.

  python ai/eval/score.py <folder> [<folder> ...]

For each request in requests.json, looks for its file in the folder and records:
  compiles   ratio-check passes it against the real game data (no errors)
  behaves    the behaviour test in behaviour.lua passes (mod runtime, mock resolver)
  lines      lines of code, not counting blank and comment-only lines
`python ai/eval/score.py ai/eval/answers` must score 15/15: that checks the tests.
Writes score.json in each folder.
"""
import json
import pathlib
import re
import subprocess
import sys

from lupa import lua52

ROOT = pathlib.Path(__file__).resolve().parents[2]
EVAL = ROOT / "ai" / "eval"
CHECK = ROOT / "vscode" / "bin" / "ratio-check.js"
REQUESTS = json.loads((EVAL / "requests.json").read_text(encoding="utf-8"))


def code_lines(src):
    return sum(1 for line in src.splitlines() if line.strip() and not line.strip().startswith("--"))


def answer_lines():
    return {r["id"]: code_lines((EVAL / "answers" / r["file"]).read_text(encoding="utf-8")) for r in REQUESTS}


def harness():
    lua = lua52.LuaRuntime(unpack_returned_tuples=True)
    paths = [ROOT / "ratio-combinator", ROOT / "tests", EVAL]
    path = ";".join(str(p / "?.lua").replace("\\", "/") for p in paths)
    lua.execute(f'package.path = "{path};" .. package.path')
    return lua.execute('return require("behaviour")')


def ratio_check(path, board):
    args = ["node", str(CHECK)] + (["--billboard"] if board else []) + [str(path)]
    p = subprocess.run(args, capture_output=True, text=True, encoding="utf-8")
    errors = [l for l in p.stdout.splitlines() if ": error:" in l]
    return p.returncode == 0, errors


def score(folder, beh, ref):
    rows = []
    for r in REQUESTS:
        path = folder / r["file"]
        if not path.exists():  # run_agents.py writes one folder per request
            path = folder / r["id"] / r["file"]
        row = {"id": r["id"], "exists": path.exists(), "compiles": False, "behaves": False,
               "lines": None, "answer_lines": ref[r["id"]], "problem": ""}
        if path.exists():
            src = path.read_text(encoding="utf-8")
            row["lines"] = code_lines(src)
            row["compiles"], errors = ratio_check(path, r.get("board", False))
            if errors:
                row["problem"] = errors[0].split(": error: ", 1)[1]
            res = beh.evaluate(r["id"], src, r.get("board", False))
            ok, msg = (res if isinstance(res, tuple) else (res, None))
            row["behaves"] = bool(ok)
            if not ok and not row["problem"]:
                row["problem"] = str(msg)
        else:
            row["problem"] = "no file"
        rows.append(row)
    return rows


def main():
    folders = [pathlib.Path(a) for a in sys.argv[1:]]
    if not folders:
        print(__doc__)
        return 2
    beh, ref = harness(), answer_lines()
    worst = 0
    for folder in folders:
        rows = score(folder, beh, ref)
        (folder / "score.json").write_text(json.dumps(rows, indent=2), encoding="utf-8")
        print(f"\n{folder}")
        print(f"  {'request':16} {'compiles':9} {'behaves':8} {'lines':>5} {'answer':>6}  problem")
        for row in rows:
            print(f"  {row['id']:16} {'yes' if row['compiles'] else 'NO':9} {'yes' if row['behaves'] else 'NO':8} "
                  f"{row['lines'] if row['lines'] is not None else '-':>5} {row['answer_lines']:>6}  {row['problem'][:90]}")
        c = sum(r["compiles"] for r in rows)
        b = sum(r["behaves"] for r in rows)
        print(f"  compiles {c}/{len(rows)}, behaves {b}/{len(rows)}")
        worst = max(worst, len(rows) - b)
    return 0 if worst == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
