"""Runs every request in requests.json through Claude Code, one fresh session per request.

  python ai/eval/run_agents.py <out-folder> [--kit] [--jobs 5] [--only id,id] [--model m]

Each request runs in <out-folder>/<id>/, with `claude -p "<request>"` and nothing else in
the prompt. With --kit, ai/kit/ (the skill, CLAUDE.md and the Copilot files) is copied
into the folder first, as a player would; without it the run is the baseline.
Keep <out-folder> outside this repository, so its CLAUDE.md files don't load.

The session is isolated: project settings only (no user plugins), no MCP servers, no web
search or fetch (so a baseline can't read the manual online), edits allowed, and Bash only
for ratio-check (which `npm link` in vscode/ puts on the PATH). It may not read this
repository's folder and everything beside it, any other folder next to the run's (other
runs), or any path given with --deny (such as an AI session's scratch folder).
Then score with: python ai/eval/score.py <out-folder>
"""
import argparse
import concurrent.futures
import json
import pathlib
import shutil
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
EVAL = ROOT / "ai" / "eval"
KIT = ROOT / "ai" / "kit"
REQUESTS = json.loads((EVAL / "requests.json").read_text(encoding="utf-8"))
CLAUDE = shutil.which("claude")


def read_rule(path):
    """A Claude Code Read deny rule for an absolute path: C:\\a\\b -> Read(//c/a/b/**)."""
    p = pathlib.Path(path).resolve().as_posix()
    if len(p) > 1 and p[1] == ":":
        p = "/" + p[0].lower() + p[2:]
    return f"Read(/{p}/**)"


def denied(out, folder, extra):
    paths = [ROOT.parent] + [pathlib.Path(d) for d in extra]
    for parent in (out.parent, out):
        paths += [s for s in parent.iterdir() if s.is_dir() and s not in (out, folder)]
    return [read_rule(p) for p in paths]


def run_one(req, out, kit, model, extra):
    folder = out / req["id"]
    if folder.exists():
        shutil.rmtree(folder)
    folder.mkdir(parents=True)
    if kit:
        shutil.copytree(KIT, folder, dirs_exist_ok=True)
    args = [CLAUDE, "-p", req["request"], "--output-format", "json",
            "--permission-mode", "acceptEdits",
            "--allowedTools", "Read", "Write", "Edit", "Glob", "Grep", "Skill", "Bash(ratio-check:*)",
            "--disallowedTools", "WebSearch", "WebFetch", *denied(out, folder, extra),
            "--setting-sources", "project,local", "--strict-mcp-config", "--no-session-persistence"]
    if model:
        args += ["--model", model]
    start = time.time()
    try:
        p = subprocess.run(args, cwd=folder, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8", timeout=1200)
        out_text, err_text, code = p.stdout, p.stderr, p.returncode
    except subprocess.TimeoutExpired:
        out_text, err_text, code = "", "timeout", -1
    (folder / "_run.json").write_text(out_text or "{}", encoding="utf-8")
    if err_text:
        (folder / "_stderr.txt").write_text(err_text, encoding="utf-8")
    try:
        info = json.loads(out_text)
    except json.JSONDecodeError:
        info = {}
    return {"id": req["id"], "exit": code, "seconds": round(time.time() - start),
            "turns": info.get("num_turns"), "cost_usd": info.get("total_cost_usd")}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--kit", action="store_true")
    ap.add_argument("--jobs", type=int, default=5)
    ap.add_argument("--only")
    ap.add_argument("--model")
    ap.add_argument("--deny", action="append", default=[], help="a folder the sessions may not read")
    a = ap.parse_args()
    if not CLAUDE:
        sys.exit("claude is not on the PATH")
    out = pathlib.Path(a.out).resolve()
    if ROOT.parent in out.parents:
        sys.exit("put the out folder outside this repository's workspace")
    out.mkdir(parents=True, exist_ok=True)
    reqs = [r for r in REQUESTS if not a.only or r["id"] in a.only.split(",")]
    for r in reqs:  # make every run folder first, so each session's deny list covers the others
        (out / r["id"]).mkdir(exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(a.jobs) as pool:
        results = list(pool.map(lambda r: run_one(r, out, a.kit, a.model, a.deny), reqs))
    for r in results:
        print(f"{r['id']:16} exit {r['exit']:>3}  {r['seconds']:>4} s  turns {r['turns']}  ${r['cost_usd']}")
    (out / "runs.json").write_text(json.dumps({"kit": a.kit, "model": a.model, "runs": results}, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
