# To do

Everything waiting to be done, in one place. Tick items off by deleting them once they're committed. Larger ideas that aren't scheduled yet stay in the roadmap, section 13.7 of the [spec](ratio-spec.md).

## Next bug-fix release

Small fixes that don't justify a release of their own. When a release is prepared, do every item here, add each to `changelog.txt`, and clear this section.

| Found | Fix | Where | Notes |
| --- | --- | --- | --- |
| 2026-11-29 | Set the item weight to 20 kg, so 50 fit in a rocket like vanilla combinators (now 44) | `data.lua`, item section: `item.weight = 20 * kg` | The weight is computed from the recipe, which is heavier than a vanilla combinator's. The selector combinator gets a fixed 20 kg for the same reason. Prototype change: needs a full restart to test. |

## Features

### `trains` built-in (planned for 1.1)

Design and decisions: [trains-research.md](trains-research.md).

1. Add `/ratio-probe trains` and check the items marked **(verify)** in the research in game: the state names, the event fields and what `ticks_in_station` counts.
2. Build it: state counts cached once a second, state-change ticks in `storage`, `trains.stuck(d)`, `trains.longest_stuck`, `trains.arrivals` and the group filter.
3. Compiler tests, a build-test command that sets up stuck trains, then a local test in a fresh save. **Don't push until the user has tested it locally.**
4. Manual section, spec section, changelog.

### Decide: real game alerts from `alert`

Today `alert` and `warn` show only in the combinator's editor and status icon. They could also raise a game alert with the item's icon and name, so no programmable speaker is needed and the alert can say which item. Not decided yet; if wanted, it goes on the roadmap.

## Not pushed

Everything since `5a0a68f` is committed but not pushed: the trains research, this list, `/ratio-scene` and the stock-alarm guide. `git log origin/main..HEAD` shows it. Push only when the user asks.
