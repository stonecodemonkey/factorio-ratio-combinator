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

## Scenario guides

### Logistics stock alarms

Waiting for the user's screenshot: `/ratio-scene alarms` builds the setup (iron low, processing units high), and both alarms sound after 30 s. The script is `ratio/scene_scripts.lua`; keep this copy and the guide's the same. Script tested outside the game: an alarm sets when an item crosses its mark (after 30 s), stays on while it hovers, and clears only 10% past the mark. Two programmable speakers: `L > 0` "Stock low" and `H > 0` "Stock high".

```ratio
-- Stock alarms with hysteresis: an alarm sets when an item crosses its mark
-- and clears only once it is back past the mark by the margin.
-- No input wire: reads the logistic network the combinator stands in.
-- Red output: #L = items too low, #H = items too high.
--   Speaker 1: condition L > 0, alert "Stock low".
--   Speaker 2: condition H > 0, alert "Stock high".

const low    = {#iron-plate: 5k, #copper-plate: 5k, #steel-plate: 1k, #processing-unit: 200}
const high   = {#iron-plate: 50k, #copper-plate: 50k, #processing-unit: 2k}
const margin = 0.1                     -- clear 10% past the mark
const settle = 30s                     -- must be out of range this long to sound

let stock = logistics.contents

mem low_on  = {}                       -- items in low alarm
mem high_on = {}                       -- items in high alarm
low_on  := max(low_on where stock[sig] < low[sig] * (1 + margin),     -- stays until well above low
               low - stock where it > 0 each 1)                         -- sets below low
high_on := max(high_on where stock[sig] > high[sig] * (1 - margin),   -- stays until well below high
               stock where high[sig] > 0 and it > high[sig] each 1)    -- sets above high

out red #L = count(low_on) when held(count(low_on) > 0, settle)
out red #H = count(high_on) when held(count(high_on) > 0, settle)

show "Items low" count(low_on)
show "Most short" argmax(low_on * (low - stock) / low)
show "Items high" count(high_on)
show "Most over" argmax(high_on * (stock - high) / high)
warn "No logistic network here" when not logistics.exists
```

## Not pushed

The trains research and its decisions are committed but not pushed (`709655a`, `b779128`). Push when the user asks.
