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

1. Add `/ratio-probe trains` and check the items marked **(verify)** in the research in game: the state names, the event fields and what `ticks_in_station` counts.
2. Build it: state counts cached once a second, state-change ticks in `storage`, `trains.stuck(d)`, `trains.longest_stuck`, `trains.arrivals` and the group filter.
3. Compiler tests, a build-test command that sets up stuck trains, then a local test in a fresh save. **Don't push until the user has tested it locally.**
4. Manual section, spec section, changelog.
