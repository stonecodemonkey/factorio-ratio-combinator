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
4. Stuck-train list in the editor: done, waiting for the in-game check. Programs that read `trains` list up to 10 stuck trains (longest first; all trains, or the groups the program names) with a Show button that opens remote view on the train. No chat: player features stay in the GUI.
5. Large-network test: `/ratio-railnet build 12` (369 trains) holds 60 UPS; a recount costs 0.23 to 0.28 ms once a second, an event under 1 µs. The stuck list sorts correctly and Show goes to the train. The stranded train's timer is right (it was "destination full" for its first 45 s). The long-stuck trains were a real gridlock in the generated network (trains packed into the first 70% of sidings, all leaving at once); now trains are spread evenly at 40% by default, the surface is charted, and `visit` lands beside the Ratio combinators. Re-test pending.
6. Manual section, spec section, changelog.
