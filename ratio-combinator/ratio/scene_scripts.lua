-- Ratio scripts used by the /ratio-scene builds, one per scenario guide.
-- Kept apart from scenes.lua, which needs the game, so tests can compile them.
-- Each must match the script in its guide under docs/scenarios/.
return {
  alarms = [==[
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
]==],

  trains = [==[
-- Stuck train alarm: sound an alarm when a train has been stuck too long.
-- No input wire: reads the trains on this surface.
-- Red output: #T = 1 while a train has been stuck too long.
--   Programmable speaker: condition T > 0, alert "Train stuck".
-- The editor lists the stuck trains, with a Show button for each.

const too_long = 1min                 -- short waits at signals are normal

let stuck_long = trains.longest_stuck > too_long

out red #T = 1 when stuck_long

show "Stuck" trains.stuck
show "Longest stuck" trains.longest_stuck
show "No path" trains.no_path
show "Arrivals, per min" trains.arrivals in /min
warn "A train has been stuck too long" when stuck_long
]==],
}
