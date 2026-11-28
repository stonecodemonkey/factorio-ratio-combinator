-- Programs for /ratio-loadtest (milestone 7, spec 13.5). Pure data, so the
-- compiler tests check that they compile. The inputs are a red wire with 30
-- item signals and a green wire with #signal-T (the tick, changing every tick)
-- and 9 items.
local M = {}

M.programs = {
  idle = "",

  small = [==[
input c = red_in
out #A = 1 when c[#iron-plate] < 2000
out #B = c[#copper-plate] / 2
]==],

  medium = [==[
input c = red_in
const want = {#iron-plate: 3k, #copper-plate: 3k, #steel-plate: 3k,
              #iron-gear-wheel: 3k, #electronic-circuit: 3k, #coal: 3k}
let short = want - c where it > 0
out short
out #S = count(short)
show "Kinds short" count(short)
]==],

  temporal = [==[
input c = red_in
input g = green_in
let t = g[#signal-T]
out #R = rate(c[#iron-plate], 1min) in /min
out #P = 1 when pulse(10s)
out #H = 1 when held(c[#coal] > 100, 5s)
mem n = 0
n += 1 when rose(t % 120 < 60)
out #N = n
]==],

  heavy = [==[
input c = both_in
let s = c * 2 - c / 3
out red s where it > 100
out green top(c, 3) each 1
show "Sum" sum(c)
show "Most" argmax(c)
]==],

  every = [==[
input c = both_in
every 1s:
    let trend = rate(c, 1min)
    out trend where it < 0/s each 1
    show "Draining" count(trend where it < 0/s)
]==],

  pass = [==[
out red red_in
out green green_in
]==],
}

-- The mixed load: out of every 20 combinators, how many run each kind.
M.MIX = { { "small", 6 }, { "medium", 5 }, { "temporal", 4 }, { "heavy", 2 }, { "every", 2 }, { "pass", 1 } }

-- The kind for the i-th combinator (1-based) of a mixed grid.
function M.mixed_kind(i)
  local slot = (i - 1) % 20
  for _, m in ipairs(M.MIX) do
    if slot < m[2] then return m[1] end
    slot = slot - m[2]
  end
  return "small"
end

-- The red source: 30 items with fixed values.
M.RED = {
  "iron-plate", "copper-plate", "steel-plate", "iron-gear-wheel", "electronic-circuit", "advanced-circuit",
  "processing-unit", "coal", "stone", "iron-ore", "copper-ore", "plastic-bar", "sulfur", "battery",
  "engine-unit", "electric-engine-unit", "flying-robot-frame", "low-density-structure", "rocket-fuel",
  "stone-brick", "concrete", "copper-cable", "pipe", "transport-belt", "inserter", "fast-inserter",
  "assembling-machine-1", "small-electric-pole", "solid-fuel", "landfill",
}
-- The green source: #signal-T is set every tick; these 9 items are fixed.
M.GREEN = {
  "iron-plate", "copper-plate", "steel-plate", "coal", "stone", "plastic-bar", "sulfur", "battery", "concrete",
}

-- The suite /ratio-loadtest run measures: { count, kind or "mixed", churn }.
-- With churn, a red signal changes every tick too, so no run can be skipped:
-- the worst case. Without it only #signal-T on green changes.
M.SUITE = {
  { 100, "mixed" }, { 500, "mixed" }, { 2000, "mixed" },
  { 500, "mixed", true }, { 2000, "mixed", true }, { 2000, "idle" },
  { 500, "idle" }, { 500, "small", true }, { 500, "medium", true }, { 500, "temporal" },
  { 500, "heavy" }, { 500, "every" }, { 500, "pass" },
}

return M
