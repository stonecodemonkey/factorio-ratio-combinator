-- Compiler and runtime tests, run outside Factorio by tests/run_tests.py.
local compiler = require("ratio/compiler")
local runtime = require("ratio/runtime")
local lexer = require("ratio/lexer")
local mock = require("mock_resolver")
local examples = require("ratio/examples")

local passed, failed = 0, 0
local function test(name, f)
  local ok, err = pcall(f)
  if ok then
    passed = passed + 1
  else
    failed = failed + 1
    print("FAIL  " .. name .. "\n      " .. tostring(err))
  end
end

local function I(n, q) return "item/" .. n .. "/" .. (q or "normal") end
local function V(c) return "virtual/signal-" .. c .. "/normal" end
local function Q(q) return "quality/" .. q .. "/normal" end

local function compile(src)
  local prog, err = compiler.compile(src, mock)
  if not prog then error("compile error: " .. compiler.format_error(err), 2) end
  return prog
end

local function compile_error(src)
  local prog, err = compiler.compile(src, mock)
  if prog then error("expected a compile error, but it compiled", 2) end
  return err
end

-- Returns run, env for one program whose mem and temporal state persist between
-- calls, committed the way program.lua commits them.
-- run(red, green, tick) -> red_out, green_out, ctx. The tick defaults to one
-- more than the last call's, starting at 0. env.unit is the unit number (for
-- every-block phases) and env.silo a table { exists = bool, ready = bool }.
local function runner(src, budget)
  local prog = compile(src)
  local state, hidden, held = {}, {}, {}
  local env = { unit = 0, silo = nil, tick = -1 }
  local function run(red, green, tick)
    env.tick = tick or (env.tick + 1)
    local ctx = {
      ops = 0, budget = budget or 1e9, tick = env.tick, state = state, unit = env.unit,
      shows = {}, alerts = {}, warn = false, red = red or {}, green = green or {},
      rand = function(n) return n end,
      silo = function(field) return env.silo ~= nil and env.silo[field] == true end,
    }
    runtime.prepare_state(ctx, hidden, held)
    if not prog.run(ctx) then return nil, nil, ctx end
    runtime.commit_state(ctx, hidden, held)
    local _, r = runtime.emit(ctx.out_red)
    local _, g = runtime.emit(ctx.out_green)
    return r, g, ctx
  end
  return run, env, prog
end

local function eq(actual, expected, what)
  what = what and (what .. ": ") or ""
  if type(expected) == "table" then
    if type(actual) ~= "table" then error(what .. "expected a table, got " .. tostring(actual), 2) end
    for k, v in pairs(expected) do
      if actual[k] ~= v then error(what .. "key " .. k .. " expected " .. tostring(v) .. ", got " .. tostring(actual[k]), 2) end
    end
    for k, v in pairs(actual) do
      if expected[k] == nil then error(what .. "unexpected key " .. k .. " = " .. tostring(v), 2) end
    end
  elseif actual ~= expected then
    error(what .. "expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

local function has(s, sub)
  if not tostring(s):find(sub, 1, true) then error("expected '" .. sub .. "' in: " .. tostring(s), 2) end
end

---------------------------------------------------------------------------
-- Lexer
---------------------------------------------------------------------------
test("lexer: numbers, magnitudes, durations and rates", function()
  local toks = lexer.lex("let a = 4k + 1.5M + 2_000 + 5s + 2min + 1h + 60t + 30/s + 4k/min + 0.5/t")
  local nums = {}
  for _, t in ipairs(toks) do
    if t.k == "NUM" then nums[#nums + 1] = t end
  end
  eq(nums[1].v, 4000); eq(nums[2].v, 1500000); eq(nums[3].v, 2000)
  eq(nums[4].v, 300); eq(nums[4].dim, "t")
  eq(nums[5].v, 7200); eq(nums[6].v, 216000); eq(nums[7].v, 60)
  eq(nums[8].v, 0.5); eq(nums[8].dim, "r")
  eq(nums[9].v, 4000 / 3600); eq(nums[10].v, 0.5)
end)

test("lexer: signals with kinds and qualities", function()
  local toks = lexer.lex("let a = #iron-plate@rare + #fluid:water + #A")
  eq(toks[4].name, "iron-plate"); eq(toks[4].quality, "rare")
  eq(toks[6].kind, "fluid"); eq(toks[6].name, "water")
  eq(toks[8].name, "A")
end)

test("lexer: errors", function()
  has(compile_error("let a = 4m").msg, "suffix")
  has(compile_error("let a = 1\n\tlet b = 2").msg, "tabs")
  has(compile_error("let a = (1 +\n 2").msg, "bracket")
  has(compile_error("let a = 1 ! 2").msg, "unexpected character")
end)

---------------------------------------------------------------------------
-- Parser and evaluation basics
---------------------------------------------------------------------------
test("precedence: power, unary minus, left associativity", function()
  local r = runner("out #A = -2 ^ 2\nout #B = 2 + 3 * 4\nout #C = 10 - 4 - 3\nout #D = 2 ^ 3 ^ 2")()
  eq(r, { [V("A")] = -4, [V("B")] = 14, [V("C")] = 3, [V("D")] = 512 })
end)

test("continuation lines and comments", function()
  local src = "let x = if 1 > 2 then 10\n        else 20   -- comment\n\n-- only a comment\nout #A = x"
  eq(runner(src)(), { [V("A")] = 20 })
end)

test("when blocks and guards", function()
  local src = "input c = red_in\nwhen c[#A] > 0:\n    out #B = 1\n    out #C = 2 when c[#A] > 5\nout #D = 3"
  local run = runner(src)
  eq(run({ [V("A")] = 1 }), { [V("B")] = 1, [V("D")] = 3 })
  eq(run({ [V("A")] = 9 }), { [V("B")] = 1, [V("C")] = 2, [V("D")] = 3 })
  eq(run({}), { [V("D")] = 3 })
end)

test("comparison chains", function()
  local src = "input c = red_in\nout #A = 1 when 0 < c[#X] <= 10"
  local run = runner(src)
  eq(run({ [V("X")] = 5 }), { [V("A")] = 1 })
  eq(run({ [V("X")] = 11 }), {})
  eq(run({}), {})
end)

---------------------------------------------------------------------------
-- Spec examples with exact expected outputs
---------------------------------------------------------------------------
test("spec 2.3: simultaneous swap", function()
  local run = runner(examples.swap)
  eq(run(), { [V("A")] = 1, [V("B")] = 2 }, "tick 1")
  eq(run(), { [V("A")] = 2, [V("B")] = 1 }, "tick 2")
  eq(run(), { [V("A")] = 1, [V("B")] = 2 }, "tick 3")
end)

test("spec 2.4: shortfall and empty-chest lamp", function()
  local run = runner(examples.shortfall)
  local r, g = run({ [I("iron-gear-wheel")] = 30 }, { [I("iron-gear-wheel")] = 20 })
  eq(r, { [I("iron-gear-wheel")] = 150, [I("inserter")] = 100 })
  eq(g, r, "green matches red")
  eq(run(), { [I("iron-gear-wheel")] = 200, [I("inserter")] = 100, [V("A")] = 1 })
end)

test("example 1: per-item latch with hysteresis", function()
  local run = runner(examples.stock)
  local stock = { [I("iron-gear-wheel")] = 1000, [I("electronic-circuit")] = 5000, [I("advanced-circuit")] = 1500, [I("steel-plate")] = 2500 }
  local r, _, ctx = run(stock)
  eq(r, {}, "tick 1 emits last tick's (empty) state")
  eq(ctx.shows[1][2], "0")
  eq(run(stock), { [I("iron-gear-wheel")] = 1 }, "tick 2: gears started")
  stock[I("iron-gear-wheel")] = 3000
  eq(run(stock), { [I("iron-gear-wheel")] = 1 }, "tick 3: still below high")
  stock[I("iron-gear-wheel")] = 4500
  eq(run(stock), { [I("iron-gear-wheel")] = 1 }, "tick 4: emits tick 3 state")
  eq(run(stock), {}, "tick 5: stopped above high")
end)

test("example 3: smart requester station", function()
  local run = runner(examples.station)
  local r, g = run({ [I("iron-ore")] = 6000 }, { [V("C")] = 1 })
  eq(r, { [V("L")] = 3, [V("P")] = 80 })
  eq(g, { [I("iron-ore")] = 18800 })
  r, g = run({ [I("iron-ore")] = 26000 }, { [V("C")] = 0 })
  eq(r, { [V("P")] = 50 }, "a train limit of 0 is not emitted (zeros never reach the wire)")
  eq(g, {}, "missing 2800 is below one train load")
end)

test("spec 8.2: collections", function()
  local run = runner(examples.collections)
  local chest = {
    [I("inserter")] = 50, [I("fast-inserter")] = 100, [I("transport-belt")] = 100,
    [I("iron-gear-wheel")] = 500, [I("speed-module-3", "legendary")] = 3, [I("quality-module-3", "rare")] = 2,
  }
  local r, g, ctx = run(chest, { [I("coal")] = 10 })
  -- short: inserter 150 (0.75), belt 300 (0.75): a tie, so signal order decides.
  eq(r, { [I("inserter")] = 1, [I("transport-belt")] = 1 })
  eq(g, { [I("inserter")] = 1, [I("coal")] = 2 })
  eq(ctx.shows[1][2], "2", "kinds short")
  eq(ctx.shows[2][2], "450", "items short")
  eq(ctx.shows[3][2], "3", "legendary modules")
end)

test("all examples compile, or name the milestone that brings their features", function()
  local runnable = {
    copy = true, swap = true, shortfall = true, collections = true, stock = true, station = true,
    dispatch = true, launches = true, oil = true, timers = true,
  }
  for name, src in pairs(examples) do
    local prog, err = compiler.compile(src, mock)
    if runnable[name] then
      if not prog then error(name .. ": " .. compiler.format_error(err)) end
    else
      if prog then error(name .. " compiled, but it uses later-milestone features") end
      if not err.msg:find(" in milestone ", 1, true) then
        error(name .. ": unexpected error " .. compiler.format_error(err))
      end
    end
  end
end)

---------------------------------------------------------------------------
-- Semantics
---------------------------------------------------------------------------
test("emission: round toward zero, 32-bit wrap, division by zero", function()
  local r, _, ctx = runner("out #A = 2147483647 + 1\nout #B = 2.7\nout #C = -2.7\nout #D = 1 / 0\nout #E = 7 % 0")()
  eq(r, { [V("A")] = -2147483648, [V("B")] = 2, [V("C")] = -2 })
  eq(ctx.warn, true, "warn flag")
end)

test("units: literals and conversions", function()
  local r = runner("out #A = 30/s in /min\nout #B = 5s in t\nout #C = 90s in min\nout #D = 2min / 30s\nout #E = 10/s * 3s")()
  eq(r, { [V("A")] = 1800, [V("B")] = 300, [V("C")] = 1, [V("D")] = 4, [V("E")] = 30 })
end)

test("units: errors", function()
  has(compile_error("let x = 5 + 30/s").msg, "units")
  has(compile_error("out #A = 30/s").msg, "cannot emit a Rate")
  has(compile_error("out #A = 5s").msg, "cannot emit a Duration")
  has(compile_error("let x = 5s in /min").msg, "converts a Rate")
end)

test("bundles: union, intersection for division, kept false entries", function()
  local src = "input a = red_in\ninput b = green_in\nout red a / b\nout green a - b\nout #A = all(a >= b)\nout #B = any(a >= b)"
  local r, g = runner(src)({ [I("iron-plate")] = 10, [I("coal")] = 6 }, { [I("iron-plate")] = 5, [I("stone")] = 1 })
  eq(r, { [I("iron-plate")] = 2, [V("B")] = 1 }, "red: division over shared keys; all() false because stone is missing")
  eq(g, { [I("iron-plate")] = 5, [I("coal")] = 6, [I("stone")] = -1, [V("B")] = 1 })
end)

test("bundles: where, each, by with quality", function()
  local src = [[
input c = red_in
out red c where sig.quality >= rare each 1
out green c by sig.quality
show "base" sum(c by sig.base)
]]
  local c = { [I("iron-plate")] = 5, [I("iron-plate", "rare")] = 2, [I("coal", "legendary")] = 1 }
  local r, g, ctx = runner(src)(c)
  eq(r, { [I("iron-plate", "rare")] = 1, [I("coal", "legendary")] = 1 })
  eq(g, { [Q("normal")] = 5, [Q("rare")] = 2, [Q("legendary")] = 1 })
  eq(ctx.shows[1][2], "8")
end)

test("aggregates and ordering", function()
  local src = [[
input c = red_in
out red top(c, 2) each 1
out #M = max(c)
out #N = min(c)
out #V = avg(c)
out #K = count(c)
show "best" argmax(c)
show "worst" argmin(c)
show "empty" argmax({})
]]
  local c = { [I("coal")] = 5, [I("stone")] = 5, [I("iron-plate")] = 1, [I("copper-plate")] = 9 }
  local r, _, ctx = runner(src)(c)
  -- 9 copper, then a 5/5 tie between coal and stone: coal comes first in signal order.
  eq(r, { [I("copper-plate")] = 1, [I("coal")] = 1, [V("M")] = 9, [V("N")] = 1, [V("V")] = 5, [V("K")] = 4 })
  eq(ctx.shows[1][2], "copper-plate")
  eq(ctx.shows[2][2], "iron-plate")
  eq(ctx.shows[3][2], "none")
end)

test("element-wise max with a scalar clamps every signal", function()
  local r = runner("input c = red_in\nout red max(c, 0)")({ [I("coal")] = -5, [I("stone")] = 3 })
  eq(r, { [I("stone")] = 3 })
end)

test("bitwise functions match the vanilla combinator", function()
  local src = "out #A = bit_and(12, 10)\nout #B = bit_or(12, 10)\nout #C = bit_xor(12, 10)\nout #D = shift(-8, -1)\nout #E = shift(-8, 33)\nout #F = shift(2147483647, 1)\nout #G = bit_and(-1, 255)"
  eq(runner(src)(), { [V("A")] = 8, [V("B")] = 14, [V("C")] = 6, [V("D")] = -4, [V("E")] = -16, [V("F")] = -2, [V("G")] = 255 })
end)

test("mem: += and -= deltas are summed", function()
  local src = "input c = red_in\nmem n = 0\nn += 1 when c[#A] > 0\nn += 10 when c[#B] > 0\nn -= 3\nout #N = n"
  local run = runner(src)
  run({ [V("A")] = 1, [V("B")] = 1 })
  eq(run(), { [V("N")] = 8 }, "after one tick: 0 + 1 + 10 - 3")
  eq(run(), { [V("N")] = 5 })
end)

test("mem: bundle and signal cells", function()
  local src = "input c = red_in\nmem seen = {}\nmem last = none\nseen := max(seen, c each 1)\nlast := argmax(c) when count(c) > 0\nout red seen\nout green {last: 7}"
  local run = runner(src)
  run({ [I("coal")] = 4 })
  run({ [I("stone")] = 9 })
  local r, g = run({})
  eq(r, { [I("coal")] = 1, [I("stone")] = 1 })
  eq(g, { [I("stone")] = 7 })
end)

test("random uses the entity's generator", function()
  eq(runner("out #A = random(6)")(), { [V("A")] = 6 }, "mock generator returns n")
end)

test("budget: an over-budget tick does not commit", function()
  local big = {}
  for i = 1, 2000 do big["item/x" .. i .. "/normal"] = i end
  local run = runner("input c = red_in\nmem n = 0\nn += 1\nout red c * 2", 1000)
  local r, _, ctx = run(big)
  eq(r, nil, "over budget")
  if ctx.ops <= 1000 then error("ops were not counted: " .. ctx.ops) end
end)

---------------------------------------------------------------------------
-- Static errors (spec 6.6)
---------------------------------------------------------------------------
test("static rules", function()
  has(compile_error("let a = 1\nlet a = 2").msg, "already declared")
  local e = compile_error("let a = b + 1\nlet b = a")
  has(e.msg, "depends on itself")
  has(compile_error("mem a = 0\na := 1\na := 2").msg, "only one")
  has(compile_error("mem a = 0\na := 1\na += 2").msg, "mixes")
  has(compile_error("let a = 0\na := 1").msg, "only mem cells")
  has(compile_error("let a = #no-such-thing").msg, "unknown signal")
  has(compile_error("let a = it").msg, "'it' can only")
  has(compile_error("out 5").msg, "out #A = value")
  has(compile_error("const x = red_in").msg, "cannot read the wires")
  has(compile_error("let max = 1").msg, "built-in name")
  has(compile_error("when 1 > 0\nout #A = 1").msg, "cannot start with 'when'")
  has(compile_error("  out #A = 1").msg, "unexpected indentation")
  has(compile_error("let x = recipe(#coal)").msg, "milestone 5")
  has(compile_error("let x = here").msg, "milestone 6")
  has(compile_error("input c = red_in\nlet x = c.stack").msg, "needs a Signal")
  has(compile_error("let x = #coal.colour").msg, "is not a property")
  has(compile_error("let x = #coal.stack").msg, "milestone 5")
end)

test("error positions point at the problem", function()
  local e = compile_error("let a = 1\nlet b = a + #nope")
  eq(e.line, 2)
  eq(e.col, 13)
end)

---------------------------------------------------------------------------
-- Time (milestone 4)
---------------------------------------------------------------------------
-- Feed a sequence of red inputs; check each tick's red output.
local function sequence(run, steps)
  for i, step in ipairs(steps) do
    local r = run(step[1], step[3], step.tick)
    eq(r, step[2], "step " .. i)
  end
end

test("prev, delta, rose, fell, changed", function()
  local run = runner([[
input c = red_in
let x = c[#A]
out red #P = prev(x)
out red #D = delta(x)
out red #R = 1 when rose(x > 0)
out red #F = 1 when fell(x > 0)
out red #C = 1 when changed(x)
]])
  sequence(run, {
    { { [V("A")] = 0 }, {} },
    { { [V("A")] = 5 }, { [V("D")] = 5, [V("R")] = 1, [V("C")] = 1 } },
    { { [V("A")] = 5 }, { [V("P")] = 5 } },
    { { [V("A")] = 0 }, { [V("P")] = 5, [V("D")] = -5, [V("F")] = 1, [V("C")] = 1 } },
  })
end)

test("first run after an edit is quiet: prev returns the current value", function()
  local run = runner("input c = red_in\nout red #P = prev(c[#A])\nout red #R = 1 when rose(c[#A] > 0)\nout red #C = 1 when changed(c)")
  eq(run({ [V("A")] = 7 }), { [V("P")] = 7 })
  eq(run({ [V("A")] = 7 }), { [V("P")] = 7 })
  eq(run({ [V("A")] = 7, [V("B")] = 1 }), { [V("P")] = 7, [V("C")] = 1 }, "a Bundle changes when any entry does")
end)

test("temporal calls update whatever the guards, when blocks and and/or around them", function()
  -- Tick 1 has a rising A while G is off. If any rose() skipped that tick, it
  -- would still see A = 0 as last tick's value and fire on tick 2.
  local run = runner([[
input c = red_in
let on = c[#G] > 0
let in_let = on and rose(c[#A] > 0)
out red #L = 1 when in_let
out red #R = 1 when on and rose(c[#A] > 0)
out red #S = 1 when on and on and rose(c[#A] > 0)
when on:
    out red #W = 1 when rose(c[#A] > 0)
out red #I = if on then (if rose(c[#A] > 0) then 1 else 0) else 0
]])
  sequence(run, {
    { {}, {} },
    { { [V("A")] = 1 }, {} },
    { { [V("A")] = 1, [V("G")] = 1 }, {} },
    { { [V("G")] = 1 }, {} },
    { { [V("A")] = 1, [V("G")] = 1 }, { [V("L")] = 1, [V("R")] = 1, [V("S")] = 1, [V("W")] = 1, [V("I")] = 1 } },
  })
end)

test("since, held and pulse count game ticks", function()
  local run = runner([[
input c = red_in
let on = c[#A] > 0
out red #S = since(on) in t
out red #H = 1 when held(on, 3t)
out red #P = 1 when pulse(4t)
]])
  local A = { [V("A")] = 1 }
  sequence(run, {
    { {}, {} },                                    -- tick 0: since counts from the first run
    { A, {} },                                     -- 1
    { A, {} },                                     -- 2
    { A, {} },                                     -- 3
    { A, { [V("H")] = 1, [V("P")] = 1 } },         -- 4: true for 3 ticks since tick 1; first pulse
    { {}, { [V("S")] = 1 } },                      -- 5
    { {}, { [V("S")] = 2 } },                      -- 6
    { {}, { [V("S")] = 3 } },                      -- 7
    { {}, { [V("S")] = 4, [V("P")] = 1 } },        -- 8
    { {}, { [V("S")] = 10, [V("P")] = 1 }, tick = 14 }, -- runs skipped: the pulse stays on the 4t grid
    { {}, { [V("S")] = 12, [V("P")] = 1 }, tick = 16 },
  })
end)

test("latch: named and positional; off wins", function()
  local run = runner([[
input c = red_in
out red #L = 1 when latch(on: c[#A] > 0, off: c[#B] > 0)
out red #M = 1 when latch(c[#A] > 0, c[#B] > 0)
]])
  sequence(run, {
    { {}, {} },
    { { [V("A")] = 1 }, { [V("L")] = 1, [V("M")] = 1 } },
    { {}, { [V("L")] = 1, [V("M")] = 1 } },
    { { [V("A")] = 1, [V("B")] = 1 }, {} },
    { {}, {} },
  })
end)

test("rate: oldest of 8 samples, scalars and Bundles", function()
  local run = runner("input c = red_in\nout red #R = rate(c[#A], 8t) in /t\nout green rate(c, 8t) in /t")
  for t = 0, 20 do
    local r, g = run({ [V("A")] = t * t, [I("coal")] = 3 * t })
    if t == 0 then
      eq(r, {}, "no history yet"); eq(g, {}, "no history yet")
    elseif t == 1 then
      eq(r, { [V("R")] = 1 }); eq(g, { [V("A")] = 1, [I("coal")] = 3 })
    elseif t == 20 then
      -- samples at ticks 12..19: (400 - 144) / 8
      eq(r, { [V("R")] = 32 }); eq(g, { [V("A")] = 32, [I("coal")] = 3 })
    end
  end
end)

test("rate: a long window samples every w/8", function()
  local run = runner("input c = red_in\nout red #R = rate(c[#A], 80t) in /t")
  -- A rises by 2 a tick for 100 ticks.
  for t = 0, 100 do run({ [V("A")] = 2 * t }) end
  eq(run({ [V("A")] = 202 }), { [V("R")] = 2 })
end)

test("smooth: 63% of a step after one time constant", function()
  local run = runner("input c = red_in\nout red #S = smooth(c[#A], 10t)")
  eq(run({}), {})
  local r
  for _ = 1, 10 do r = run({ [V("A")] = 100 }) end
  eq(r, { [V("S")] = 63 })
end)

test("every: fires on its phase, holds lets, outputs and shows between samples", function()
  local run, env = runner([[
input c = red_in
every 4t:
    let s = c[#A]
    out red #S = s
    show "sampled" s
out red #T = s + 1
]])
  env.unit = 1 -- phase 1 in a 4-tick period
  local expect = { [0] = 0, 10, 10, 10, 10, 50, 50, 50, 50, 90 }
  for t = 0, 9 do
    local r, _, ctx = run({ [V("A")] = 10 * t })
    local s = expect[t]
    local want = { [V("T")] = s + 1 }
    if s ~= 0 then want[V("S")] = s end
    eq(r, want, "tick " .. t)
    eq(ctx.shows[1][2], tostring(s), "show at tick " .. t)
  end
end)

test("every: temporal calls see the sample rate; updates run only on samples", function()
  local run, env = runner([[
input c = red_in
mem n = 0
every 4t:
    out red #P = prev(c[#A])
    n += 1
out red #N = n
]])
  env.unit = 0
  local r
  for t = 0, 8 do r = run({ [V("A")] = 10 * t }) end
  -- fired at ticks 0, 4 and 8; at 8, prev is the tick-4 sample
  eq(r, { [V("P")] = 40, [V("N")] = 2 }, "N is the value committed before tick 8")
  eq(run({}), { [V("P")] = 40, [V("N")] = 3 })
end)

test("every: errors and the edge warning", function()
  has(compile_error("every 1t:\n    out #A = 1").msg, "between 2t and 1h")
  has(compile_error("every 2h:\n    out #A = 1").msg, "between 2t and 1h")
  has(compile_error("every 0.5t:\n    out #A = 1").msg, "whole number of ticks")
  has(compile_error("every 5:\n    out #A = 1").msg, "needs a Duration")
  has(compile_error("let p = 5s\nevery p:\n    out #A = 1").msg, "constant Duration")
  has(compile_error("every 1s:\n    mem n = 0").msg, "cannot be declared inside an every block")
  local prog = compile("const p = 2s\ninput c = red_in\nevery p * 2:\n    out #A = 1 when rose(c[#A] > 0)")
  eq(#prog.warnings, 1)
  has(prog.warnings[1], "line 4")
  has(prog.warnings[1], "only looks once per sample")
  eq(prog.periods[1], 240)
end)

test("over-budget runs do not commit temporal state", function()
  local big = {}
  for i = 1, 2000 do big["item/x" .. i .. "/normal"] = i end
  local run = runner("input c = red_in\nout red c * 2\nout green #R = 1 when rose(c[#A] > 0)", 1000)
  local _, g = run({})
  eq(g, {})
  big[V("A")] = 1
  eq(run(big), nil, "over budget")
  _, g = run({ [V("A")] = 1 })
  eq(g, { [V("R")] = 1 }, "the rise is still seen: the over-budget tick changed nothing")
end)

test("temporal static rules", function()
  has(compile_error("input c = red_in\nlet x = c where prev(it) > 0").msg, "inside where, each or by")
  has(compile_error("const k = prev(1)").msg, "cannot be used in a const")
  has(compile_error("mem m = since(true)").msg, "cannot be used in a const")
  has(compile_error("let w = 5s\nlet x = rate(1, w)").msg, "constant Duration")
  has(compile_error("let x = rose(5)").msg, "needs a single Bool")
  has(compile_error("let x = held(true, 5)").msg, "needs a Duration")
  has(compile_error("let x = latch(on: true)").msg, "needs both")
  has(compile_error("let x = latch(on: true, of: false)").msg, "not of:")
  has(compile_error("let x = rate(5s, 1min)").msg, "how fast a count changes")
  has(compile_error("let x = prev(1, 2)").msg, "takes 1 argument")
  has(compile_error("let prev = 1").msg, "built-in name")
  local many = {}
  for i = 1, 65 do many[i] = "let a" .. i .. " = prev(" .. i .. ")" end
  has(compile_error(table.concat(many, "\n")).msg, "at most 64 temporal calls")
end)

test("silo record", function()
  has(compile_error("let x = silo").msg, "is a record")
  has(compile_error("let x = silo.foo").msg, "has no field")
  has(compile_error("const x = silo.ready").msg, "cannot use 'silo'")
  local run, env = runner("out #E = silo.exists\nout #R = silo.ready")
  eq(run(), {})
  env.silo = { exists = true, ready = true }
  eq(run(), { [V("E")] = 1, [V("R")] = 1 })
end)

test("example 2: train dispatching waits 3 s after a departure", function()
  local run = runner(examples.dispatch)
  local demand = { [I("iron-ore")] = 9000, [I("copper-ore")] = 4500, [I("coal")] = 100, [I("wood")] = 50000 }
  local here, gone = { [V("T")] = 1 }, {}
  local function step(depot, tick)
    local r, g, ctx = run(demand, depot, tick)
    return r, ctx
  end
  local r = step(here, 0)
  eq(r, {}, "tick 0: settle time counts from the program start")
  r = step(here, 180)
  eq(r, {}, "tick 180: exactly 3 s is not more than 3 s")
  local ctx
  r, ctx = step(here, 181)
  eq(r, { [I("iron-ore")] = 1 }, "tick 181: two loads of iron ore beat one of copper")
  eq(ctx.shows[1][2], "2")
  eq(step(gone, 182), {}, "train left")
  eq(step(here, 183), {}, "next train waits for the settle time")
  eq(step(here, 362), {})
  eq(step(here, 363), { [I("iron-ore")] = 1 })
end)

test("example 4: rocket launch counter", function()
  local run, env = runner(examples.launches)
  local X = { [V("X")] = 1 }
  local _, _, ctx = run()
  eq(ctx.alerts[1][2], "No silo wired to the input")
  env.silo = { exists = true, ready = true }
  -- { silo ready, green input, expected green output }
  local steps = {
    { true, {}, {} },
    { false, {}, {} },              -- launched: counted this tick, emitted next
    { false, {}, { [V("L")] = 1 } },
    { true, {}, { [V("L")] = 1 } },
    { false, {}, { [V("L")] = 1 } }, -- second launch
    { false, {}, { [V("L")] = 2 } },
    { false, X, { [V("L")] = 2 } },  -- reset pressed
    { false, X, {} },                -- held down: rose fires once
    { false, {}, {} },
  }
  for i, s in ipairs(steps) do
    env.silo.ready = s[1]
    local _, g, c = run({}, s[2])
    eq(g, s[3], "step " .. i)
    ctx = c
  end
  eq(#ctx.alerts, 0, "silo found")
  eq(ctx.shows[1][2], "0")
  if not (tonumber(ctx.shows[2][2]) > 0) then error("per hour should be positive: " .. ctx.shows[2][2]) end
end)

test("example 9: oil cracking with hysteresis", function()
  local run = runner(examples.oil)
  local function tanks(h, l, g)
    return { ["fluid/heavy-oil/normal"] = h * 25000, ["fluid/light-oil/normal"] = l * 25000, ["fluid/petroleum-gas/normal"] = g * 25000 }
  end
  sequence(run, {
    { tanks(0.85, 0.5, 0.5), { [V("H")] = 1 } },
    { tanks(0.6, 0.5, 0.5), { [V("H")] = 1 } }, -- hysteresis: keeps cracking above 50%
    { tanks(0.4, 0.85, 0.5), { [V("L")] = 1 } },
    { tanks(0.4, 0.92, 0.92), { [V("L")] = 1, [V("F")] = 1 } },
    { tanks(0.4, 0.75, 0.96), { [V("F")] = 1 } },
    { tanks(0.4, 0.65, 0.96), {} },
  })
  local _, _, ctx = run(tanks(0.96, 0.96, 0.96), {}, 100)
  eq(#ctx.alerts, 0)
  _, _, ctx = run(tanks(0.96, 0.96, 0.96), {}, 699)
  eq(#ctx.alerts, 0, "599 ticks is under 10 s")
  _, _, ctx = run(tanks(0.96, 0.96, 0.96), {}, 700)
  eq(ctx.alerts[1][2], "Refinery backing up")
end)

test("built-in catalogue matches the checker", function()
  local builtins = require("ratio/builtins")
  local check = require("ratio/check")
  local fns, globals = 0, 0
  for _, e in ipairs(builtins.list) do
    if e.kind == "fn" then fns = fns + 1 end
    if e.kind == "global" then globals = globals + 1 end
    local done = check.implemented(e.kind, e.name)
    if e.m <= builtins.CURRENT and not done then error(e.name .. " is listed for milestone " .. e.m .. " but not implemented") end
    if e.m > builtins.CURRENT and done then error(e.name .. " is implemented but listed for milestone " .. e.m) end
    if not (e.sig and e.desc and e.example and e.group) then error(e.name .. " is missing reference text") end
  end
  eq(fns, 51, "functions (spec 13.3)")
  eq(globals, 7, "globals (spec 13.3)")
  for _, name in ipairs(check.function_names()) do
    if not builtins.by_kind.fn[name] then error("the checker has '" .. name .. "' but the catalogue does not") end
  end
end)

---------------------------------------------------------------------------
-- Editor support (milestone 3)
---------------------------------------------------------------------------
test("editor: lets and mems are listed with their kinds", function()
  local prog = compile([[
input c = red_in
let total = sum(c)
let wait = 2s
mem n = 0
n += 1
out #A = total]])
  eq(#prog.lets, 2)
  local kinds = {}
  for _, d in ipairs(prog.lets) do kinds[d.name] = d.kind end
  eq(kinds, { total = "Number", wait = "Duration" })
  eq(#prog.mems, 1)
  eq(prog.mems[1].name, "n")
end)

test("editor: ctx.watch receives let values only when asked", function()
  local prog = compile([[
input c = red_in
let total = sum(c)
let twice = total * 2
out #A = twice]])
  local function run(watch)
    local ctx = {
      ops = 0, budget = 1e9, tick = 0, state = {}, shows = {}, alerts = {}, warn = false,
      red = { [I("coal")] = 5, [I("wood")] = 2 }, green = {}, watch = watch,
      rand = function(n) return n end,
    }
    assert(prog.run(ctx))
    return ctx
  end
  local w = {}
  run(w)
  local by = {}
  for i, d in ipairs(prog.lets) do by[d.name] = w[i] end
  eq(by, { total = 7, twice = 14 })
  eq(run(nil).watch, nil)
end)

print(string.format("%d passed, %d failed", passed, failed))
return failed
