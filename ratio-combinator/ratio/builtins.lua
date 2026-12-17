-- The catalogue of built-ins (spec 13.3). The checker reads it to know which
-- milestone a missing built-in arrives in, and the editor's reference panel
-- (spec 5.5) is drawn from it, so the two cannot drift apart.
--
-- kind: "fn" function, "global" global name or record, "prop" Signal property.
-- m: the milestone that brings it.
local M = {}

M.CURRENT = 6

M.GROUPS = { "Maths", "Aggregates", "Signals and quality", "Temporal", "Game data", "Globals" }

local L = {}
local function add(group, kind, name, sig, m, desc, example)
  L[#L + 1] = { group = group, kind = kind, name = name, sig = sig, m = m, desc = desc, example = example }
end

local G = "Maths"
add(G, "fn", "abs", "abs(x)", 2, "Absolute value. Element-wise on a Bundle.", "abs(net)")
add(G, "fn", "sign", "sign(x)", 2, "-1, 0 or 1.", "sign(delta(stock))")
add(G, "fn", "min", "min(a, b, ...) or min(b)", 2, "Smallest of the values; with one Bundle, its smallest value. A Bundle and a number apply element-wise.", "min(chest, 100)")
add(G, "fn", "max", "max(a, b, ...) or max(b)", 2, "Largest of the values; with one Bundle, its largest value. A Bundle and a number apply element-wise.", "max(net, 0)")
add(G, "fn", "clamp", "clamp(x, lo, hi)", 2, "x limited to the range lo to hi.", "clamp(space / load, 0, 3)")
add(G, "fn", "floor", "floor(x)", 2, "Round down.", "floor(stock / 50)")
add(G, "fn", "ceil", "ceil(x)", 2, "Round up.", "ceil(need)")
add(G, "fn", "round", "round(x)", 2, "Round to the nearest whole number, halves away from zero.", "round(avg(chest))")
add(G, "fn", "sqrt", "sqrt(x)", 2, "Square root; 0 for negative numbers.", "sqrt(area)")
add(G, "fn", "random", "random(n)", 2, "A whole number from 1 to n, from this combinator's own generator.", "r := random(6) when pulse(1s)")
add(G, "fn", "bit_and", "bit_and(a, b)", 2, "Bitwise AND on 32-bit integers, like the arithmetic combinator.", "bit_and(flags, 4)")
add(G, "fn", "bit_or", "bit_or(a, b)", 2, "Bitwise OR on 32-bit integers.", "bit_or(flags, 1)")
add(G, "fn", "bit_xor", "bit_xor(a, b)", 2, "Bitwise XOR on 32-bit integers.", "bit_xor(a, b)")
add(G, "fn", "shift", "shift(x, n)", 2, "Shift left by n bits, or right for negative n (sign kept).", "shift(x, -4)")

G = "Aggregates"
add(G, "fn", "sum", "sum(b)", 2, "Total of all values in a Bundle.", "sum(chest)")
add(G, "fn", "count", "count(b)", 2, "Number of signals in a Bundle with a value other than 0.", "count(short)")
add(G, "fn", "avg", "avg(b)", 2, "Mean of the non-zero values; 0 for an empty Bundle.", "avg(chest)")
add(G, "fn", "argmin", "argmin(b)", 2, "The signal with the smallest value, or none. Ties go to the earliest signal.", "argmin(balance)")
add(G, "fn", "argmax", "argmax(b)", 2, "The signal with the largest value, or none. Ties go to the earliest signal.", "argmax(need)")
add(G, "fn", "top", "top(b, k)", 2, "The k entries with the largest values.", "top(need, 3) each 1")
add(G, "fn", "bottom", "bottom(b, k)", 2, "The k entries with the smallest values.", "bottom(stock, 2)")
add(G, "fn", "any", "any(b)", 2, "True if any value is non-zero (or true).", "any(chest < 10)")
add(G, "fn", "all", "all(b)", 2, "True if every value is non-zero; true for an empty Bundle.", "all(hub >= reserve)")

G = "Signals and quality"
add(G, "fn", "with_quality", "with_quality(s, q)", 2, "The same signal at quality q.", "with_quality(#speed-module-3, rare)")
add(G, "fn", "level", "level(q)", 2, "The quality's level as the game defines it (legendary is 5).", "level(legendary)")
add(G, "fn", "rank", "rank(q)", 2, "Position in the quality chain: normal 0, uncommon 1, ...", "rank(sig.quality)")
add(G, "fn", "next", "next(q)", 2, "The quality tier above q.", "next(rare)")
add(G, "fn", "quality", "quality(#name)", 2, "A quality by name, for modded tiers.", "quality(#legendary)")
add(G, "fn", "stacks", "stacks(b)", 5, "Slots used: each count divided by its stack size, rounded up.", "sum(stacks(chest))")
add(G, "prop", "quality", "sig.quality", 2, "A signal's quality.", "chest where sig.quality >= epic")
add(G, "prop", "base", "sig.base", 2, "The same signal at normal quality.", "chest by sig.base")
add(G, "prop", "stack", "sig.stack", 5, "Stack size of an item.", "chest each ceil(it / sig.stack)")
add(G, "prop", "per_rocket", "sig.per_rocket", 5, "Items of this kind per rocket.", "need / sig.per_rocket")
add(G, "prop", "spoil_time", "sig.spoil_time", 5, "Spoil time of a fresh item (a Duration).", "sig.spoil_time in min")
add(G, "prop", "kind", "sig.kind", 5, "The signal's kind, compared with a kind word: item, fluid, virtual, recipe, entity, location, asteroid or quality.", "chest where sig.kind == fluid")
add(G, "fn", "signal_of", "signal_of(\"prefix\", n)", 6, "The signal named prefix followed by the whole number n, or none if there is no such signal. With \"signal-\", 10 to 35 give the letters A to Z.", "signal_of(\"signal-\", wagon.place)")

G = "Temporal"
add(G, "fn", "prev", "prev(x)", 4, "x as it was on the last run. On the first run, x itself.", "prev(stock)")
add(G, "fn", "delta", "delta(x)", 4, "x - prev(x): the change since the last run.", "delta(chest[#coal])")
add(G, "fn", "rose", "rose(c)", 4, "True on the run where c becomes true.", "n += 1 when rose(ready)")
add(G, "fn", "fell", "fell(c)", 4, "True on the run where c becomes false.", "fell(silo.ready)")
add(G, "fn", "changed", "changed(x)", 4, "True when x differs from last run; for a Bundle, when any entry differs.", "changed(argmax(need))")
add(G, "fn", "since", "since(c)", 4, "Time since c was last true: 0 while it is true.", "since(fell(waiting)) > 3s")
add(G, "fn", "held", "held(c, d)", 4, "True once c has been true without a break for d.", "held(low, 30s)")
add(G, "fn", "pulse", "pulse(d)", 4, "True for one run every d.", "out #P = 1 when pulse(10min)")
add(G, "fn", "latch", "latch(on: a, off: b)", 4, "Set-reset latch: becomes true when a, false when b. If both, off wins.", "latch(on: oil < 1k, off: oil > 5k)")
add(G, "fn", "rate", "rate(x, w)", 4, "How fast x changes, averaged over a constant window w (a Rate).", "rate(stock, 1min) in /min")
add(G, "fn", "smooth", "smooth(x, w)", 4, "Exponential moving average of x with time constant w.", "smooth(power, 10s)")
add(G, "fn", "max_over", "max_over(x, w)", 6, "The largest x of the last w (a constant Duration from 1s to 1h), exact to w/60.", "max_over(power, 1h)")
add(G, "fn", "min_over", "min_over(x, w)", 6, "The smallest x of the last w (a constant Duration from 1s to 1h), exact to w/60.", "min_over(chest[#coal], 10min)")
add(G, "fn", "avg_over", "avg_over(x, w)", 6, "The average of x over the last w (a constant Duration from 1s to 1h), exact to w/60.", "avg_over(sum(red_in), 1h)")
add(G, "fn", "integral", "integral(x), integral(x, lo, hi)", 6, "Running total of x over time: x times the seconds since the last run, added every run. A Rate gives the amount that has passed. lo and hi keep the total in range.", "integral(80 - temp, -500, 500)")

G = "Game data"
add(G, "fn", "recipe", "recipe(s)", 5, "A recipe's ingredients, products and time.", "recipe(#iron-gear-wheel).ingredients")
add(G, "fn", "machine", "machine(s)", 5, "A crafting machine's speed, module slots and base productivity.", "machine(#assembling-machine-2).speed")
add(G, "fn", "machines", "machines(r, rate, m, speed:, prod:)", 5, "Machines needed to make rate of the recipe's main product.", "machines(gear, 20/s, am2)")
add(G, "fn", "inputs_for", "inputs_for(r, rate)", 5, "Ingredient rates needed for rate of the main product.", "inputs_for(gear, 20/s)")
add(G, "fn", "output_of", "output_of(r, n, m, speed:, prod:)", 5, "Product rates of n machines.", "output_of(gear, 4, am2)")
add(G, "fn", "recycle", "recycle(s)", 6, "Expected recycler output for one item.", "recycle(#iron-gear-wheel)")
add(G, "fn", "self_recycles", "self_recycles(s)", 6, "True if recycling the item gives back the item itself.", "over where self_recycles(sig)")
add(G, "fn", "rockets_for", "rockets_for(b)", 5, "Launches needed to send a Bundle of items.", "rockets_for(requests)")
add(G, "fn", "quality_odds", "quality_odds(chance, from: q)", 5, "Expected share of output at each tier.", "quality_odds(0.248, from: rare)")
add(G, "fn", "made", "made(b)", 5, "This surface's production rate of each signal in b, over the last minute.", "made(buffers)")
add(G, "fn", "spoiling", "spoiling(d)", 6, "For the chests wired directly to this combinator's input: how many of each item are in stacks that spoil within d. Read once a second.", "spoiling(2min)[#pentapod-egg] > 0")
add(G, "fn", "used", "used(b)", 5, "This surface's consumption rate of each signal in b, over the last minute.", "used(buffers)")

G = "Globals"
add(G, "global", "tick", "tick", 2, "The game tick, as a Number.", "out #T = tick")
add(G, "global", "now", "now", 2, "Time since the game started, as a Duration.", "now in min")
add(G, "global", "silo", "silo.exists, silo.ready", 4, "The rocket silo wired directly to this combinator's input, and whether a rocket is ready to launch.", "fell(silo.ready)")
add(G, "global", "daylight", "daylight.darkness, .night, .solar, .until_dusk, .until_dawn, .day_length", 6, "Day and night on this surface: how dark it is (0 to 0.85), whether it is night (every lamp on), what a solar panel gives now as a share of a Nauvis panel at noon (4 at noon on Vulcanus, 3 on a platform over Nauvis), the time until it starts getting dark and until it starts getting light, and the length of a day. Platforms are always day.", "daylight.until_dusk in min")
add(G, "global", "here", "here", 6, "This surface's location, such as #location:fulgora; none on a platform in transit.", "here == #location:nauvis")
add(G, "global", "best_quality", "best_quality", 5, "The highest quality this force has unlocked.", "rank(best_quality)")
add(G, "global", "platform", "platform.exists, .at, .destination, .moving, .progress, .speed", 6, "The space platform this combinator is on: whether there is one, where it is stopped, where it is going, whether it is in transit, the fraction of the trip done, and its speed (a Rate, in km).", "platform.speed in /s")
add(G, "global", "trains", "trains.count, .moving, .at_signal, .no_path, .full, .no_schedule, .manual, .stuck, .longest_stuck, .arrivals; trains(\"group\").field", 6, "Trains on this surface: how many, how many in each state, how many are stuck (at a signal or with no path), the longest any has been stuck, and arrivals at stations per minute. trains(\"Ore\") counts one train group. Updated once a second.", "warn \"Train stuck\" when trains.longest_stuck > 2min")
add(G, "global", "wagon", "wagon.exists, .contents, .free, .size, .fluid, .place, .cars, .at_station", 6, "The cargo or fluid wagon standing still over the wagon reader wired directly to this combinator's input: whether there is one, its items by quality and its fluid, its empty slots and slots (for a fluid wagon, unused capacity and capacity), whether it is a fluid wagon, its place in the train counted from the front, the carriages in its train, and whether the train waits at a station.", "wagon.exists and sum(wagon.contents) > 0")
add(G, "global", "logistics", "logistics.exists, .contents, .robots, .idle_robots", 5, "The logistic network this combinator is in: whether there is one, its items, and its logistic robots (all, and idle).", "logistics.idle_robots / max(1, logistics.robots)")

M.list = L

-- name -> entry, per kind
M.by_kind = { fn = {}, global = {}, prop = {} }
for _, e in ipairs(L) do M.by_kind[e.kind][e.name] = e end

-- The milestone a built-in arrives in, if it is later than this one.
function M.later(kind, name)
  local e = M.by_kind[kind][name]
  if e and e.m > M.CURRENT then return e.m end
end


return M
