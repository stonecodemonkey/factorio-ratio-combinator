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

  -- /ratio-scene billboard (spec 14.4). A board's program: the spec 14.3 example, on a
  -- constant combinator with 12,400 iron plates and 300 coal and no water: both the
  -- warning and the alert fire.
  billboard_example = [==[
input c = red_in
show "Iron smelting"
show "[item=iron-plate] Iron plates" c[#iron-plate]
show "Ore in, per min" rate(c[#iron-ore], 1min) in /min
warn "Coal low" when c[#coal] < 500
alert "No water" when c[#fluid:water] == 0
]==],

  -- Ten lines on a large board's seven rows: six rows, then "+4 more". A long label is cut,
  -- and the tick counter shows rows updating in place.
  billboard_more = [==[
mem n = 0
n += 1
warn "Check the coal"
show "Status board"
show "Ticks since built" n
show "Belt throughput, items per minute" 2700
show "[item=iron-plate] Iron" 1
show "[item=copper-plate] Copper" 2
show "[item=steel-plate] Steel" 3
show "[fluid=water] Water" 4
show "Line 8" 8
show "Line 9" 9
]==],

  -- Exactly twelve lines on an extra-large board: every colour, nothing cut.
  billboard_full = [==[
mem s = 0
every 1s:
    s += 1
alert "Alert rows are red"
warn "Warning rows are yellow"
show "Headings are orange"
show "Seconds since built" s
show "[item=iron-gear-wheel] Gears" 1234
show "[item=electronic-circuit] Green circuits" 56
show "[item=advanced-circuit] Red circuits" 7.5
show "[item=processing-unit] Blue circuits" 0
show "[fluid=petroleum-gas] Petroleum gas" 25000
show "A label as long as a row can be on this size" 1
show "Row eleven" 11
show "Row twelve, the last that fits" 12
]==],

  -- A program a board refuses: the screen shows the error, not old rows.
  billboard_error = [==[
input c = red_in
show "Iron" c[#iron-plate]
out #A = c[#iron-plate]
]==],
}
