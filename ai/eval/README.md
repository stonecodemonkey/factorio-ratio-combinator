# Does an AI write working Ratio?

The test for the AI instructions in `ai/kit/`: 15 requests, written the way a player asks, each with a behaviour test.

| File | What |
| --- | --- |
| `requests.json` | The requests. Each pins its wiring (which wire, which signal) and its file name, so its behaviour can be tested |
| `behaviour.lua` | A tick-by-tick test per request, on the mod's own compiler and runtime. Inputs are held a few ticks before each check, so a script one tick slower than needed still passes |
| `answers/` | Reference answers. They must pass every test (`tests/run_tests.py` checks), and their line counts are the yardstick |
| `run_agents.py` | Runs each request through a fresh Claude Code session (`claude -p`), with or without the kit |
| `score.py` | Scores a folder: compiles (`ratio-check` against the real game data), behaves, lines |
| `runs/` | The scripts and scores of each recorded run |

```text
npm link                                   # in vscode/, once: puts ratio-check on the PATH
python ai/eval/run_agents.py %TEMP%\ratio-eval\baseline
python ai/eval/run_agents.py %TEMP%\ratio-eval\kit --kit
python ai/eval/score.py %TEMP%\ratio-eval\baseline %TEMP%\ratio-eval\kit
```

Keep the run folders outside this repository and away from anything Ratio. `run_agents.py` denies each session reads of this repository's workspace, of the other run folders and of every `--deny` folder, and turns off web search. Without that, a baseline session can find the reference or the answers on disk.

## Results, Dec 9, 2026

Claude Code 2.1.330, default model (Claude Opus 5.5), one run per request in each condition.

| | Baseline (no kit) | With the kit |
| --- | --- | --- |
| Wrote a file | 6 of 15 | 15 of 15 |
| Compiles | 1 of 15 | **15 of 15** |
| Passes the behaviour test | 1 of 15 | **15 of 15** |
| Lines of code, against the answers' 66 | 93 (for 6 files) | 125 |
| Average time, turns, cost | 28 s, 7.8 turns, $0.18 | 20 s, 8.8 turns, $0.28 |

**Baseline.** With no instructions, Claude either declined to guess the syntax (9 requests: it explained the logic and asked for the docs) or guessed and failed to compile (5). The one pass, `asteroids`, came from searching the Factorio `script-output` folder, finding a Ratio example in a log, and guessing the rest. Before the runs were isolated, baseline sessions found Ratio files elsewhere on the disk and passed 4 of 15; those runs were discarded.

**With the kit.** Every script compiled and behaved as asked; every reply said it had passed `ratio-check` and explained the wiring. The scripts run about twice the answers' length. The difference is the tunable `const`s and the `show` lines the skill asks for, not convoluted logic. Every one used the built-in the job called for (`latch`, `held`, `pulse`, `rose`, `rate`, `stacks`, `argmax`, bundles with `where`).

**Not measured.** "Compiles on the first try": the session's JSON output doesn't list its tool calls. Copilot: it can't be run from here, and its files carry the same rules and the same skill.
