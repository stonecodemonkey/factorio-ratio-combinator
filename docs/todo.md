# To do

Everything waiting to be done, in one place. Tick items off by deleting them once they're committed. Larger ideas that aren't scheduled yet stay in the roadmap, section 13.7 of the [spec](ratio-spec.md).

## Next bug-fix release

Fixes already made in the code, waiting for the next release. When a release is prepared, add each to `changelog.txt`, check it in game, and clear this section. Small fixes are made right away and wait here, rather than getting a release of their own.

| Fixed | Change | Changelog line | Check in game |
| --- | --- | --- | --- |
| 2026-12-01 | Item weight set to 20 kg in `data.lua`, so 50 Ratio combinators fit in a rocket like vanilla combinators (was 44) | "Ratio combinators now weigh 20 kg, so 50 fit in a rocket, the same as vanilla combinators." Confirmed 2026-12-01: the tooltip shows 50 per rocket |

## Features

### `trains` built-in (planned for 1.1)

Design and decisions: [trains-research.md](trains-research.md).

1. ~~Probe~~: done Dec 1, 2026 (`/ratio-probe trains`); findings in the research doc's "Confirmed in game".
2. ~~Build it~~: done. `ratio/trains.lua` (game side, data in `storage.trains`), the `trains` record and `trains("group")` in the compiler, 5 new tests. A program's own name `trains` still wins, so 1.0 scripts keep compiling. Not built: `trains.stuck(d)` (a count over a threshold); `trains.longest_stuck > 2min` covers the alarm.
3. ~~Local test in game~~: passed Dec 1, 2026. `/ratio-probe trains`: all 12 values as expected, the 20 s warning fired.
4. ~~Stuck-train list in the editor~~: done and checked in game; Show goes to the train, and with radar coverage it is live. Programs that read `trains` list up to 10 stuck trains (longest first; all trains, or the groups the program names) with a Show button that opens remote view on the train. No chat: player features stay in the GUI.
5. ~~Large-network test~~: passed Dec 1, 2026. `/ratio-railnet build 12` (12 x 12 roundabouts, 528 stops, 211 trains at 40%, a radar per roundabout): 60 UPS, recount 0.21 ms once a second, under 1.3 µs an event, 700 arrivals a minute, no gridlock; only the stranded train stays stuck, and its timer is exact. At 70% with trains bunched the network gridlocked, and the built-in and the editor list found every stuck train.
6. ~~Manual and spec~~: done (manual 16, "Trains"; spec 7, the trains table; grammar; roadmap). The changelog is written at release.

## Scenario guides

### Stuck train alarm

Written: `docs/scenarios/stuck-train-alarm.md`, in the index. Waiting for two screenshots from `/ratio-scene trains`: the scene in alt-mode after the alarm sounds (`images/stuck-train-alarm.png`), and the editor with the stuck-trains list (`images/stuck-train-list.png`).
