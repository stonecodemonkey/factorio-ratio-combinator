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
      -- env.flow[key] = { input = per tick, output = per tick }
      flow = function(key, category) return env.flow and env.flow[key] and env.flow[key][category] or 0 end,
      logistics = function(field) if env.logistics then return env.logistics[field] end end,
      -- env.trains[group or ""] = { field = value }
      trains = function(field, group) local t = env.trains and env.trains[group or ""]; return t and t[field] end,
      best_quality = function() return env.best_quality or "normal" end,
      -- env.space: the fields of here and platform, as space.read returns them
      space = function(field) if env.space then return env.space[field] end end,
      -- env.spoiling = { { key, spoil tick, count } }: the wired chests' stacks
      spoiling = function(d)
        local out = {}
        for _, s in ipairs(env.spoiling or {}) do
          if s[2] - env.tick <= d then out[s[1]] = (out[s[1]] or 0) + s[3] end
        end
        return out, #(env.spoiling or {})
      end,
      -- env.wagon = { field = value }: the wagon over the wired reader;
      -- env.wagon_many = true: two readers wired
      wagon = function(field)
        if env.wagon_many then return nil, 0, true end
        if not env.wagon then return nil, 0 end
        if field == "contents" then
          local n = 0
          for _ in pairs(env.wagon.contents or {}) do n = n + 1 end
          return env.wagon.contents or {}, n
        end
        return env.wagon[field]
      end,
      -- env.daylight = { field = value }: the surface's day and night
      daylight = function(field) if env.daylight then return env.daylight[field] end end,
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

local eq
function eq(actual, expected, what)
  what = what and (what .. ": ") or ""
  if type(expected) == "table" then
    if type(actual) ~= "table" then error(what .. "expected a table, got " .. tostring(actual), 2) end
    for k, v in pairs(expected) do
      if type(v) == "table" then
        local ok, e = pcall(eq, actual[k], v, what .. "key " .. k)
        if not ok then error(e, 2) end
      elseif actual[k] ~= v then
        error(what .. "key " .. k .. " expected " .. tostring(v) .. ", got " .. tostring(actual[k]), 2)
      end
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
    dispatch = true, launches = true, oil = true, timers = true, platform = true,
    upcycle = true, mall = true, bottleneck = true, gamedata = true, scrap = true,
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
  has(compile_error("request {#coal: 5}").msg, "Set requests")
  has(compile_error("input c = red_in\nlet x = c.stack").msg, "needs a Signal")
  has(compile_error("let x = #coal.colour").msg, "is not a property")
  has(compile_error("let x = #coal.colour").msg, "is not a property")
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
  eq(fns, 57, "functions (spec 13.3)")
  eq(globals, 10, "globals (spec 13.3)")
  for _, name in ipairs(check.function_names()) do
    if not builtins.by_kind.fn[name] then error("the checker has '" .. name .. "' but the catalogue does not") end
  end
end)

---------------------------------------------------------------------------
-- Game data (milestone 5)
---------------------------------------------------------------------------
test("spec 7.3: recipes, machines and machine counts", function()
  local _, _, ctx = runner([[
const gear = recipe(#iron-gear-wheel)
const am2  = machine(#assembling-machine-2)
let need   = machines(gear, 20/s, am2, speed: 0.3)
let plates = inputs_for(gear, 20/s)
show "Gear assemblers" ceil(need)
show "Plates/min" plates[#iron-plate] in /min
show "exact" need
show "time" gear.time in s
show "slots" am2.slots
show "speed" am2.speed
]])()
  eq(ctx.shows[1][2], "11", "20 x 0.5 / (0.75 x 1.3) = 10.26")
  eq(ctx.shows[2][2], "2400")
  eq(ctx.shows[3][2], "10.26")
  eq(ctx.shows[4][2], "0.50")
  eq(ctx.shows[5][2], "2")
  eq(ctx.shows[6][2], "0.75")
end)

test("machines: quality speed, base productivity and output_of", function()
  local r = runner([[
const gear = recipe(#iron-gear-wheel)
out red #A = machines(gear, 16/s, machine(#foundry)) * 100
out red #B = machines(gear, 16/s, machine(#foundry@rare), prod: 0.5) * 1000
out green output_of(gear, 3, machine(#assembling-machine-3)) in /min
out green #C = machine(#foundry).base_prod * 10
]])
  local red, green = r()
  -- 16 x 0.5 / (1 x 4 x 1.5) = 1.333; rare is 1.6x speed and prod 0.5 + 0.5 = 2: 8 / 12.8 = 0.625
  eq(red, { [V("A")] = 133, [V("B")] = 625 })
  -- 3 x 1.25 / 0.5 s = 7.5 gears/s = 450/min
  eq(green, { [I("iron-gear-wheel")] = 450, [V("C")] = 5 })
end)

test("recipe values: runtime lookup, none, fluids and main product", function()
  local r = runner([[
input c = red_in
let r = recipe(argmax(c))
out red r.ingredients
out green inputs_for(recipe(#basic-oil-processing), 9/s) in /s
show "name" r
show "products" sum(r.products)
]])
  local red, green, ctx = r({ [I("transport-belt")] = 5 })
  eq(red, { [I("iron-plate")] = 1, [I("iron-gear-wheel")] = 1 })
  eq(green, { ["fluid/crude-oil/normal"] = 20 }, "100 crude per 45 gas")
  eq(ctx.shows[1][2], "transport-belt")
  eq(ctx.shows[2][2], "2")
  red, _, ctx = r({})
  eq(red, {}, "recipe(none) is empty")
  eq(ctx.shows[1][2], "none")
  red = r({ [I("coal")] = 5 })
  eq(red, {}, "an item with no recipe gives an empty recipe")
end)

test("signal properties, stacks and rockets_for", function()
  local r = runner([[
input c = red_in
out red stacks(c)
out green #R = rockets_for(c)
out green #S = #yumako.spoil_time in min
out green #T = #iron-plate.stack
out green #P = #iron-gear-wheel.per_rocket
out green c where sig.kind == fluid
out green #K = count(c where item == sig.kind)
]])
  local c = { [I("iron-plate")] = 250, [I("iron-gear-wheel")] = 401, [I("coal")] = 10, ["fluid/water/normal"] = 7 }
  local red, green = r(c)
  eq(red, { [I("iron-plate")] = 3, [I("iron-gear-wheel")] = 5, [I("coal")] = 1 }, "fluids have no stacks")
  eq(green, { [V("R")] = 4, [V("S")] = 60, [V("T")] = 100, [V("P")] = 400, ["fluid/water/normal"] = 7, [V("K")] = 3 })
end)

test("quality_odds and best_quality", function()
  local r, env = runner([[
out red quality_odds(0.1) * 10000
out green quality_odds(0.5, from: epic) * 100
out green #Q = rank(best_quality)
]])
  local red, green = r()
  eq(red, { [Q("normal")] = 9000, [Q("uncommon")] = 900, [Q("rare")] = 90, [Q("epic")] = 9, [Q("legendary")] = 1 })
  eq(green, { [Q("epic")] = 50, [Q("legendary")] = 50 })
  env.best_quality = "rare"
  _, green = r()
  eq(green[V("Q")], 2)
end)

test("spec 7.2: logistics record", function()
  local r, env = runner([[
let free_bots = logistics.idle_robots / max(1, logistics.robots)
warn "Bots under 10% idle" when logistics.exists and free_bots < 0.1
out red logistics.contents
out green #E = logistics.exists
]])
  local red, green, ctx = r()
  eq(red, {}); eq(green, {}); eq(#ctx.alerts, 0)
  env.logistics = { exists = true, robots = 100, idle_robots = 5, contents = { [I("coal")] = 30 } }
  red, green, ctx = r()
  eq(red, { [I("coal")] = 30 })
  eq(green, { [V("E")] = 1 })
  eq(ctx.alerts[1][2], "Bots under 10% idle")
end)

test("game data static rules", function()
  has(compile_error("let x = recipe(#coal)").msg, "no recipe called 'coal'")
  has(compile_error("let x = machine(#iron-plate)").msg, "not a crafting machine")
  has(compile_error("mem r = recipe(#iron-gear-wheel)").msg, "cannot hold a Recipe")
  has(compile_error("let x = recipe(#iron-gear-wheel).colour").msg, "no field '.colour'")
  has(compile_error("let x = machines(recipe(#iron-gear-wheel), 5, machine(#foundry))").msg, "needs a Rate")
  has(compile_error("let x = machines(recipe(#iron-gear-wheel), 5/s, machine(#foundry), speeed: 1)").msg, "no argument called speeed:")
  has(compile_error("let x = quality_odds(0.1, from: 3)").msg, "needs a Quality")
  has(compile_error("let x = 5 + made({#coal: 1})").msg, "units")
  has(compile_error("input c = red_in\nlet x = c where sig.kind == 5").msg, "cannot compare")
  has(compile_error("input c = red_in\nlet x = c where sig.kind < fluid").msg, "only be compared with == and !=")
end)

test("example 6: production bottleneck detection", function()
  local run, env = runner(examples.bottleneck)
  env.unit = 0
  env.flow = {
    [I("electronic-circuit")] = { input = 1 / 60, output = 2 / 60 }, -- 60/min made, 120/min used
    [I("iron-gear-wheel")] = { input = 1, output = 0.5 },
  }
  local function buffers(t)
    return { [I("electronic-circuit")] = 10000 - t, [I("iron-gear-wheel")] = 5000 - t / 10, [I("iron-plate")] = 1000 + t }
  end
  run(buffers(0), {}, 0) -- first sample: no trend yet
  local r, _, ctx = run(buffers(300), {}, 300)
  -- circuits drain 1/tick: 9700 ticks to empty; gears 0.1/tick: 49,700
  eq(r, { [I("electronic-circuit")] = 1 })
  eq(ctx.shows[1][2], "2.69", "9700 ticks in minutes")
  eq(ctx.shows[2][2], "60", "120 - 60 per minute")
  eq(ctx.alerts[1][2], "Bottleneck under 10 min")
  r, _, ctx = run(buffers(301), {}, 301)
  eq(r, { [I("electronic-circuit")] = 1 }, "held between samples")
  eq(ctx.shows[1][2], "2.69")
end)

test("example 7: quality upcycling controller", function()
  local run = runner(examples.upcycle)
  local function ing(q, n)
    return { [I("speed-module-2", q)] = 4 * n, [I("advanced-circuit", q)] = 5 * n, [I("processing-unit", q)] = 5 * n, [I("tungsten-carbide", q)] = n }
  end
  local stock = ing("rare", 5)
  for k, v in pairs(ing("uncommon", 9)) do stock[k] = v end
  for k, v in pairs(ing("epic", 4)) do stock[k] = v end -- 4 crafts: not enough
  local crafted = { [I("speed-module-3")] = 3, [I("speed-module-3", "rare")] = 2, [I("speed-module-3", "legendary")] = 10, [I("coal")] = 1 }
  local red, green, ctx = run(stock, crafted)
  eq(red, { [I("speed-module-3", "rare")] = 1 })
  eq(green, { [I("speed-module-3")] = 1, [I("speed-module-3", "rare")] = 1 })
  eq(ctx.shows[1][2], "2")
  eq(ctx.shows[2][2], "24.80", "0.248 x 10% to go past epic, per 1000")
  crafted[I("speed-module-3", "legendary")] = 50
  red = run(stock, crafted)
  eq(red, {}, "goal met: the assembler idles")
end)

test("example 10: automatic mall management", function()
  local run = runner(examples.mall)
  local full = {
    [I("transport-belt")] = 400, [I("underground-belt")] = 100, [I("splitter")] = 50, [I("inserter")] = 200,
    [I("fast-inserter")] = 100, [I("long-handed-inserter")] = 50, [I("small-electric-pole")] = 200,
    [I("medium-electric-pole")] = 100, [I("pipe")] = 200, [I("pipe-to-ground")] = 50, [I("assembling-machine-2")] = 20,
  }
  local chest = {}
  for k, v in pairs(full) do chest[k] = v end
  chest[I("transport-belt")] = 0
  chest[I("inserter")] = 160 -- 20% short: below the 25% threshold
  local red, green = run(chest)
  eq(red, {}, "tick 1: job is chosen this tick")
  local ctx
  red, green, ctx = run(chest)
  eq(red, { [I("transport-belt")] = 1 })
  eq(green, { [I("iron-plate")] = 10, [I("iron-gear-wheel")] = 10 })
  eq(ctx.shows[1][2], "0")
  eq(ctx.shows[2][2], "1", "queue")
  chest[I("transport-belt")] = 400
  run(chest)
  red, green = run(chest)
  eq(red, {}, "finished, nothing else 25% short")
  eq(green, {})
end)

---------------------------------------------------------------------------
-- Space Age (milestone 6)
---------------------------------------------------------------------------
local function L(n) return "space-location/" .. n .. "/normal" end

test("here and the platform record", function()
  has(compile_error("let x = platform").msg, "is a record")
  has(compile_error("let x = platform.foo").msg, "has no field")
  has(compile_error("const x = platform.at").msg, "cannot use 'platform'")
  local src = table.concat({
    "out #H = here == #location:nauvis",
    "out #E = platform.exists",
    "out #A = platform.at == #location:fulgora",
    "out #D = platform.destination == #location:vulcanus",
    "out #M = platform.moving",
    "out #P = platform.progress * 100",
    "out #S = platform.speed in /s",
    "show \"Here\" here",
  }, "\n")
  local run, env = runner(src)
  -- off a platform, with no reader: none, false, 0
  local r, _, ctx = run()
  eq(r, {})
  eq(ctx.shows[1][2], "none")
  env.space = { here = L("nauvis"), exists = false, at = "", destination = "", moving = false, progress = 0, speed = 0 }
  r = run()
  eq(r, { [V("H")] = 1 })
  env.space = { here = L("fulgora"), exists = true, at = L("fulgora"), destination = "", moving = false, progress = 0, speed = 0 }
  r, _, ctx = run()
  eq(r, { [V("E")] = 1, [V("A")] = 1 })
  eq(ctx.shows[1][2], "fulgora")
  env.space = { here = "", exists = true, at = "", destination = L("vulcanus"), moving = true, progress = 0.25, speed = 9.52 }
  r = run()
  -- the API's speed is per tick; the hub's speed signal reads 571 for 9.52 (probed)
  eq(r, { [V("E")] = 1, [V("D")] = 1, [V("M")] = 1, [V("P")] = 25, [V("S")] = 571 })
  has(compile_error("out #S = platform.speed").msg, "Rate")
end)

test("recycle and self_recycles", function()
  has(compile_error("let x = recycle(#coal)").msg, "has no recycling recipe")
  has(compile_error("let x = self_recycles(5)").msg, "needs a Signal")
  local run = runner(table.concat({
    "out red recycle(#electronic-circuit) * 100",
    "out green recycle(with_quality(#iron-gear-wheel, rare)) * 10",
    "out green #A = self_recycles(#iron-plate)",
    "out green #B = self_recycles(#iron-gear-wheel)",
    "input c = red_in",
    "out green #C = count(c where self_recycles(sig))",
  }, "\n"))
  local r, g = run({ [I("iron-plate")] = 5, [I("steel-plate")] = 5, [I("iron-gear-wheel")] = 5, [V("X")] = 1 })
  eq(r, { [I("iron-plate")] = 25, [I("copper-cable")] = 75 })
  eq(g, { [I("iron-plate", "rare")] = 5, [V("A")] = 1, [V("C")] = 2 })
end)

test("example 5: platform supply", function()
  local run, env = runner(examples.platform)
  local P, R = I("piercing-rounds-magazine"), I("explosive-rocket")
  local C, LDS = I("electronic-circuit"), I("low-density-structure")
  local function at(loc) env.space = { here = L(loc), exists = true, at = L(loc), destination = "", moving = false, progress = 0, speed = 0 } end
  at("nauvis")
  local hub = { [P] = 1000, [R] = 200 }
  local _, g, ctx = run(hub)
  eq(g, { [P] = 2000, [R] = 200, [C] = 10000, [LDS] = 500 }, "requests at Nauvis, no departure without ammo")
  eq(ctx.shows[1][2], "3", "rockets: 1000 rounds at 400 a rocket (the mock gives circuits no weight)")
  hub = { [P] = 2000, [R] = 200, [C] = 10000, [LDS] = 500 }
  _, g = run(hub)
  eq(g[V("D")], 1, "loaded: depart")
  env.space = { here = "", exists = true, at = "", destination = L("vulcanus"), moving = true, progress = 0.5, speed = 4 }
  _, g, ctx = run({ [P] = 1500, [R] = 200 })
  eq(g, {}, "no requests in flight")
  eq(ctx.alerts[1][2], "Ammo low in flight")
  at("vulcanus")
  _, g = run({ [P] = 1500, [R] = 200 })
  eq(g, { [P] = 2000, [R] = 200 }, "ammo only at Vulcanus")
  -- back at Nauvis, armed but the export cargo incomplete: wait 3 min
  env.space = { here = "", exists = true, at = "", destination = L("nauvis"), moving = true, progress = 0.5, speed = 4 }
  run({ [P] = 2000, [R] = 200 })
  at("nauvis")
  hub = { [P] = 2000, [R] = 200, [C] = 5000 }
  _, g = run(hub)
  eq(g[V("D")], nil, "export incomplete")
  for t = 1, 3 * 3600 do _, g = run(hub) end
  eq(g[V("D")], 1, "armed and 3 min in orbit: depart")
end)

test("example 8: Fulgora scrap", function()
  local run = runner(examples.scrap)
  local high = 4000
  -- plates and steel recycle into themselves; gears and circuits do not
  local sorted = {
    [I("iron-plate")] = high + 500, [I("steel-plate")] = high + 100,
    [I("iron-gear-wheel")] = high + 900, [I("electronic-circuit")] = high + 50,
    [I("copper-cable")] = 100,
  }
  local r, g, ctx = run(sorted, {})
  -- fast: both plates (top 4); slow: only the largest, the gears (top 1)
  eq(r, { [I("iron-plate")] = 1, [I("steel-plate")] = 1, [I("iron-gear-wheel")] = 1 })
  eq(g, { [V("S")] = 1 }, "cable has room, so scrap keeps flowing")
  eq(ctx.shows[1][2], "3")
  sorted[I("copper-cable")] = high
  for t = 1, 30 * 60 do r, g, ctx = run(sorted, {}) end
  eq(#ctx.alerts, 0, "not yet: held starts on the first full run")
  r, g, ctx = run(sorted, {})
  eq(g, {}, "everything full: scrap stops")
  eq(ctx.alerts[1][2], "Every output full", "held 30 s")
end)

---------------------------------------------------------------------------
-- Performance (milestone 7)
---------------------------------------------------------------------------
local loadtest = require("ratio/loadtest_programs")

-- The load-test inputs, with the mock's item names: 30 signals on red and
-- 10 on green, as /ratio-loadtest feeds them.
local function load_inputs(tick)
  local red, green = {}, { [V("T")] = tick + 1 }
  local items = { "iron-plate", "copper-plate", "steel-plate", "iron-gear-wheel", "electronic-circuit", "advanced-circuit", "coal", "stone", "iron-ore", "copper-ore" }
  for i = 1, 30 do red[I(items[(i - 1) % #items + 1], i <= 10 and "normal" or (i <= 20 and "rare" or "epic"))] = 100 * i end
  for i = 1, 9 do green[I(items[i])] = 50 * i end
  return red, green
end

test("how each wire is read: not at all, by literal index, or in full", function()
  local function reads(src)
    local p = compile(src)
    local function show(x) if type(x) == "table" then return table.concat(x, ",") end return tostring(x) end
    return show(p.read_red), show(p.read_green), p.inputs_in_every_only
  end
  eq({ reads("out #A = 1") }, { "nil", "nil", false })
  eq({ reads("input c = red_in\nout #A = c[#coal] + c[#iron-plate]") }, { I("coal") .. "," .. I("iron-plate"), "nil", false })
  eq({ reads("out #A = green_in[#signal-T]") }, { "nil", V("T"), false })
  -- any other use reads the whole wire
  eq({ reads("input c = red_in\nout #A = c[#coal]\nout #B = sum(c)") }, { "full", "nil", false })
  eq({ reads("input c = red_in\nlet s = #coal\nout #A = c[s]") }, { "full", "nil", false })
  -- both_in indexed reads that key on both wires; both_in in full reads both in full
  eq({ reads("input c = both_in\nout #A = c[#coal]") }, { I("coal"), I("coal"), false })
  eq({ reads("input c = both_in\nout c") }, { "full", "full", false })
  -- inputs only inside every blocks, including inside a clause there
  eq({ reads("input c = red_in\nevery 1s:\n    out c where it > 5") }, { "full", "nil", true })
  eq({ reads("input c = red_in\nevery 1s:\n    let x = c[#coal]\nout #A = x") }, { I("coal"), "nil", true })
  eq({ reads("input c = red_in\nevery 1s:\n    out c\nout #A = c[#coal]") }, { "full", "nil", false })
  -- the error inside an index still points at the right place
  has(compile_error("out #A = nope[#coal]").msg, "unknown name 'nope'")
end)

test("how logistics.contents is read: not at all, by named items, or in full", function()
  local function reads(src)
    local x = compile(src).read_logistics
    if type(x) == "table" then return table.concat(x, ",") end
    return tostring(x)
  end
  eq(reads("show \"r\" logistics.robots"), "nil")
  eq(reads("show \"c\" logistics.contents[#coal]\nshow \"i\" logistics.contents[#iron-plate@rare]"),
    I("coal") .. "," .. I("iron-plate", "rare"))
  -- any other use reads the whole network
  eq(reads("show \"c\" logistics.contents[#coal]\nshow \"n\" count(logistics.contents)"), "full")
  eq(reads("let s = #coal\nshow \"c\" logistics.contents[s]"), "full")
  -- a let holding logistics.contents: its own uses decide (named while every use is c[#literal])
  eq(reads("let c = logistics.contents\nshow \"c\" c[#coal]\nshow \"q\" c[#iron-plate@rare]"),
    I("coal") .. "," .. I("iron-plate", "rare"))
  eq(reads("let c = logistics.contents\nshow \"c\" c[#coal]\nshow \"n\" count(c)"), "full")
  eq(reads("let c = logistics.contents\nlet d = c\nshow \"c\" d[#coal]"), "full")
  eq(reads("let c = logistics.contents\nshow \"n\" logistics.robots"), "nil")
  eq(reads("let c = logistics.contents\nevery 1s:\n    show \"c\" c[#coal]"), I("coal"))
  eq(reads("every 1s:\n    let c = logistics.contents\nshow \"c\" c[#coal]"), I("coal"))
  eq(reads("let c = logistics.contents\nshow \"c\" c[#coal]\nshow \"d\" logistics.contents[#stone]"),
    I("coal") .. "," .. I("stone"))
  eq(reads("every 1s:\n    let c = logistics.contents[#coal]\nshow \"c\" c"), I("coal"))
end)

test("logistics.contents: a named read gives the same values as a full one", function()
  local stock = { [I("coal")] = 120, [I("iron-plate", "rare")] = 7, [I("stone")] = 3 }
  local function value(src)
    local run, env = runner(src)
    env.logistics = { exists = true, contents = stock, robots = 0, idle_robots = 0 }
    local r = run({})
    return r
  end
  local named = value("out red #A = logistics.contents[#coal]\nout red #B = logistics.contents[#iron-plate@rare]")
  local alias = value("let c = logistics.contents\nout red #A = c[#coal]\nout red #B = c[#iron-plate@rare]")
  local full = value("let c = logistics.contents\nout red #A = c[#coal]\nout red #B = c[#iron-plate@rare]\nshow \"n\" count(c)")
  eq(named, alias)
  eq(named, full)
  eq(named, { [V("A")] = 120, [V("B")] = 7 })
end)

test("logistics.contents: named reads are shared per network and tick", function()
  local saved_defines, saved_game = defines, game
  defines = defines or setmetatable({}, { __index = function() return setmetatable({}, { __index = function() return 1 end }) end })
  local program = require("ratio/program")
  local calls = 0
  local function net(id, stock)
    return { network_id = id, get_item_count = function(spec)
      calls = calls + 1
      return stock[spec.name .. "@" .. spec.quality] or 0
    end }
  end
  local a = net(1, { ["coal@normal"] = 120, ["stone@normal"] = 3 })
  local b = net(2, { ["coal@normal"] = 9 })
  local coal, stone = I("coal"), I("stone")
  game = { tick = 100 }
  local r1, n1 = program._named_contents(a, { coal, stone })
  local r2 = program._named_contents(a, { coal })
  eq(r1, { [coal] = 120, [stone] = 3 }); eq(n1, 2)
  eq(r2, { [coal] = 120 })
  eq(calls, 2, "the second combinator reuses network 1's coal")
  eq(program._named_contents(b, { coal }), { [coal] = 9 }, "another network reads its own")
  eq(calls, 3)
  a.get_item_count = function(spec) calls = calls + 1; return 0 end
  game.tick = 101
  eq(program._named_contents(a, { coal, stone }), {}, "a new tick reads again; zero counts are left out")
  eq(calls, 5)
  defines, game = saved_defines, saved_game
end)

test("pure programs: their runs can be skipped when no input changed", function()
  local function pure(src) return compile(src).pure end
  eq(pure(""), true)
  eq(pure("input c = red_in\nout c * 2 where it > 5\nshow \"n\" count(c)"), true)
  eq(pure("out #A = recipe(#iron-gear-wheel).time in s"), true, "prototype data is fixed")
  eq(pure("mem n = 0\nn += 1"), false, "mem")
  eq(pure("out #A = 1 when pulse(1s)"), false, "temporal")
  eq(pure("every 1s:\n    out #A = 1"), false, "every")
  eq(pure("out #A = tick"), false, "tick")
  eq(pure("out #A = now in s"), false, "now")
  eq(pure("out #A = random(6)"), false, "random")
  eq(pure("out #A = silo.ready"), false, "silo")
  eq(pure("out #A = logistics.robots"), false, "logistics")
  eq(pure("out made({#iron-plate: 1}) in /min"), false, "statistics")
  eq(pure("out #A = rank(best_quality)"), false, "best_quality")
  eq(pure("out #A = here == #location:nauvis"), false, "here")
  eq(pure("out #A = platform.moving"), false, "platform")
  local lt = require("ratio/loadtest_programs").programs
  eq({ pure(lt.idle), pure(lt.small), pure(lt.medium), pure(lt.temporal), pure(lt.heavy), pure(lt.every), pure(lt.pass) },
    { true, true, true, false, true, false, true })
end)

test("emit_same matches emit_map", function()
  local out = { [V("A")] = 2.7, [V("B")] = 0, [V("C")] = 2147483648 }
  local map = runtime.emit_map(out)
  eq(map, { [V("A")] = 2, [V("C")] = -2147483648 })
  eq(runtime.emit_same(out, map), true)
  eq(runtime.emit_same(out, nil), false)
  eq(runtime.emit_same({ [V("A")] = 2 }, map), false, "fewer keys")
  eq(runtime.emit_same({ [V("A")] = 3, [V("C")] = -2147483648 }, map), false, "value differs")
  eq(runtime.emit_same({}, {}), true)
  local arr, keys = runtime.emit_signals(map)
  eq(#arr, 2)
  eq(#keys, 2)
end)

test("load-test programs compile, run within the budget, and the mix adds up", function()
  local total = 0
  for _, m in ipairs(loadtest.MIX) do total = total + m[2] end
  eq(total, 20, "mix slots")
  eq(loadtest.mixed_kind(1), "small")
  eq(loadtest.mixed_kind(20), "pass")
  eq(loadtest.mixed_kind(21), "small")
  local report = {}
  for _, kind in ipairs({ "idle", "small", "medium", "temporal", "heavy", "every", "pass" }) do
    local run, _, prog = runner(loadtest.programs[kind], 1000)
    local peak = 0
    for tick = 0, 120 do
      local red, green = load_inputs(tick)
      local r, _, ctx = run(red, green, tick)
      if r == nil then error(kind .. " went over the budget of 1000 at tick " .. tick) end
      peak = math.max(peak, ctx.ops)
    end
    report[#report + 1] = string.format("%s %d/%s", kind, peak, tostring(prog.estimate))
  end
  print("      load programs, peak ops / static estimate: " .. table.concat(report, ", "))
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

---------------------------------------------------------------------------
-- Script library (the editor's dropdown)
---------------------------------------------------------------------------
local library = require("ratio/library")
local LIB = {}
for _, e in ipairs(library) do LIB[e.name] = e.source end
local function R(n) return "recipe/" .. n .. "/normal" end

test("library: every script compiles with no warnings; names and titles are unique", function()
  local names, titles = {}, {}
  for _, e in ipairs(library) do
    if names[e.name] then error("duplicate name " .. e.name) end
    if titles[e.title] then error("duplicate title " .. e.title) end
    names[e.name], titles[e.title] = true, true
    local prog, err = compiler.compile(e.source, mock)
    if not prog then error(e.name .. ": " .. compiler.format_error(err)) end
    if #prog.warnings > 0 then error(e.name .. ": " .. table.concat(prog.warnings, " | ")) end
  end
  eq(#library, 13, "entries")
end)

local scene_scripts = require("ratio/scene_scripts")

test("scene scripts: every one compiles with no warnings", function()
  for name, src in pairs(scene_scripts) do
    local prog, err = compiler.compile(src, mock)
    if not prog then error(name .. ": " .. compiler.format_error(err)) end
    if #prog.warnings > 0 then error(name .. ": " .. table.concat(prog.warnings, " | ")) end
  end
end)

test("scene billboard: the board programs compile on a board, and the error one doesn't", function()
  for _, name in ipairs({ "billboard_example", "billboard_more", "billboard_full" }) do
    local prog, err = compiler.compile(scene_scripts[name], mock, { board = true })
    if not prog then error(name .. ": " .. compiler.format_error(err)) end
  end
  local prog = compiler.compile(scene_scripts.billboard_error, mock, { board = true })
  eq(prog, nil, "billboard_error compiles on a board")
end)

test("scene alarms: sounds after the settle time, holds while hovering, clears past the margin", function()
  local run, env = runner(scene_scripts.alarms)
  local stock = { [I("iron-plate")] = 4900, [I("copper-plate")] = 20000, [I("steel-plate")] = 2000, [I("processing-unit")] = 500 }
  env.logistics = { exists = true, contents = stock, robots = 0, idle_robots = 0 }
  local function L(ticks)
    local r
    for _ = 1, ticks do r = run() end
    return (r and r[V("L")]) or 0
  end
  eq(L(1700), 0, "below the mark, inside the settle time")
  eq(L(200), 1, "sounds after 30 s")
  stock[I("iron-plate")] = 5200
  eq(L(600), 1, "above the mark but inside the margin: still on")
  stock[I("iron-plate")] = 5600
  eq(L(2), 0, "past the mark + 10%: clears")
end)

test("library latch: on below low, held until high", function()
  local run = runner(LIB.latch)
  local function A(n) return { [V("A")] = n } end
  local on = { [V("A")] = 1 }
  sequence(run, {
    { A(50), {} },
    { A(15), on },
    { A(50), on },
    { A(89), on },
    { A(90), {} },
    { A(50), {} },
    { {}, on },          -- an empty accumulator reads nothing, which is 0
  })
end)

test("library clock: pulse, on/off share and phase", function()
  local run = runner(LIB.clock)
  local S = V("S")
  sequence(run, {
    { {}, { [S] = 1 }, tick = 0 },                     -- the first period starts with the program
    { {}, { [V("P")] = 1, [S] = 1 }, tick = 600 },
    { {}, { [S] = 1, [V("T")] = 1 }, tick = 601 },
    { {}, { [S] = 1, [V("T")] = 119 }, tick = 719 },
    { {}, { [V("T")] = 120 }, tick = 720 },
    { {}, { [V("T")] = 599 }, tick = 1199 },
    { {}, { [V("P")] = 1, [S] = 1 }, tick = 1200 },
  })
end)

test("library delay: on after 5 s on, off after 10 s off, blips ignored", function()
  local run = runner(LIB.delay)
  local A, D = { [V("A")] = 1 }, { [V("D")] = 1 }
  sequence(run, {
    { A, {}, tick = 0 },
    { A, {}, tick = 299 },
    { A, D, tick = 300 },
    { {}, D, tick = 301 },
    { {}, D, tick = 900 },
    { {}, {}, tick = 901 },
    { A, {}, tick = 1000 },     -- a blip
    { {}, {}, tick = 1001 },
    { {}, {}, tick = 1400 },
  })
end)

test("library counter: counts rising edges, resets on #R", function()
  local run = runner(LIB.counter)
  local R_ = { [V("R")] = 1 }
  local function T(id) return { [V("T")] = id } end
  local function C(n) return { [V("C")] = n } end
  sequence(run, {
    { {}, {} },
    { T(5), C(1) },
    { T(5), C(1) },          -- the same train still in the stop
    { {}, C(1) },
    { T(7), C(2) },
    { T(7), {}, R_ },        -- reset
    { T(7), {}, R_ },        -- reset held: no new count
    { {}, {} },
    { T(9), C(1) },
  })
  local _, _, ctx = run({}, {})
  eq(ctx.shows[1][2], "1", "count shown")
  if not (tonumber(ctx.shows[2][2]) > 0) then error("per hour should be positive: " .. ctx.shows[2][2]) end
end)

test("library memory: holds last non-zero values, clears on #R", function()
  local run = runner(LIB.memory)
  local A, B = V("A"), V("B")
  sequence(run, {
    { { [A] = 5, [B] = 3 }, { [A] = 5, [B] = 3 } },
    { {}, { [A] = 5, [B] = 3 } },
    { { [A] = 2 }, { [A] = 2, [B] = 3 } },
    { {}, {}, { [V("R")] = 1 } },
    { {}, {} },
  })
end)

test("library average: smooths and reports the trend", function()
  local run = runner(LIB.average)
  run({}, {}, 0)
  local r, g = run({ [V("A")] = 100 }, {}, 1800)
  eq(r, { [V("A")] = 63 }, "63% of a step after one window")
  if not (g[V("A")] and g[V("A")] > 0) then error("rising signal should have a positive trend") end
end)

test("library top-up: only the missing items", function()
  local run = runner(LIB.topup)
  local r, _, ctx = run({ [I("iron-plate")] = 100, [I("iron-gear-wheel")] = 300, [I("coal")] = 5 })
  eq(r, { [I("iron-plate")] = 300, [I("electronic-circuit")] = 200 })
  eq(ctx.shows[1][2], "2"); eq(ctx.shows[2][2], "500")
end)

test("library pick: most needed item, held until its target", function()
  local run = runner(LIB.pick)
  local full = { [I("transport-belt")] = 400, [I("inserter")] = 200, [I("small-electric-pole")] = 200,
                 [I("pipe")] = 200, [I("iron-gear-wheel")] = 500 }
  local function chest(changes)
    local c = {}
    for k, v in pairs(full) do c[k] = v end
    for k, v in pairs(changes) do c[k] = v end
    return c
  end
  local ins = chest({ [I("inserter")] = 100, [I("pipe")] = 140 })
  local r, g = run(ins)
  eq(r, { [I("inserter")] = 1 }, "inserter is half short, pipe 30%")
  eq(g, { [I("electronic-circuit")] = 10, [I("iron-gear-wheel")] = 10, [I("iron-plate")] = 10 })
  r = run(chest({ [I("inserter")] = 180, [I("pipe")] = 100 }))
  eq(r, { [I("inserter")] = 1 }, "sticks with inserter until its target")
  r = run(chest({ [I("pipe")] = 100 }))
  eq(r, { [I("pipe")] = 1 }, "then the next most needed")
  eq(run(full), {}, "nothing needed")
end)

test("library balance: minus the average and the slack, per item", function()
  local run = runner(LIB.balance)
  local _, g = run({}, { [I("iron-plate")] = 600, [I("coal")] = 60 })
  eq(g, { [I("iron-plate")] = -150, [I("coal")] = -60 })
  _, g = run({}, {})
  eq(g, {}, "empty chests: every inserter is enabled")
end)

test("library train limit: loading and unloading, capped at the room", function()
  local run = runner(LIB.trainlimit)     -- a train carries 4 x 40 x 50 = 8,000 ore
  local function ore(n) return { [I("iron-ore")] = n } end
  sequence(run, {
    { ore(20000), { [V("L")] = 2 } },
    { ore(50000), { [V("L")] = 2 } },      -- capped at the room
    { ore(9000), { [V("L")] = 1 } },
    { ore(7999), {} },
  })
  local unload = runner((LIB.trainlimit:gsub("unloading = false", "unloading = true ")))
  sequence(unload, {                       -- the chests hold 28,800
    { ore(12000), { [V("L")] = 2 } },
    { ore(21000), {} },
  })
end)

test("library cracking: hysteresis on heavy and light", function()
  local run = runner(LIB.cracking)
  local function tanks(h, l, g)
    return { ["fluid/heavy-oil/normal"] = h * 25000, ["fluid/light-oil/normal"] = l * 25000, ["fluid/petroleum-gas/normal"] = g * 25000 }
  end
  sequence(run, {
    { tanks(0.85, 0.5, 0.5), { [V("H")] = 1 } },
    { tanks(0.6, 0.5, 0.5), { [V("H")] = 1 } },
    { tanks(0.4, 0.85, 0.5), { [V("L")] = 1 } },
    { tanks(0.4, 0.92, 0.92), { [V("L")] = 1 } },
    { tanks(0.4, 0.75, 0.96), {} },
  })
end)

test("library asteroids: collector filters and a held crushing recipe", function()
  local run = runner(LIB.asteroids)
  local M, C, O = I("metallic-asteroid-chunk"), I("carbonic-asteroid-chunk"), I("oxide-asteroid-chunk")
  local r, g = run({ [M] = 40, [C] = 5, [I("iron-ore")] = 1000, [I("carbon")] = 100, [I("ice")] = 250 })
  eq(r, { [C] = 1, [O] = 1 }, "metallic is over the cap")
  eq(g, { [R("carbonic-asteroid-crushing")] = 1 }, "carbon is 80% short; no oxide chunks for ice")
  r, g = run({ [M] = 40, [C] = 5, [O] = 10, [I("iron-ore")] = 1000, [I("carbon")] = 450 })
  eq(g, { [R("carbonic-asteroid-crushing")] = 1 }, "held although ice is now further short")
  r, g = run({ [M] = 40, [C] = 5, [O] = 10, [I("iron-ore")] = 1000, [I("carbon")] = 500 })
  eq(g, { [R("oxide-asteroid-crushing")] = 1 }, "carbon reached its target")
end)

test("library gleba: harvest from low to high, per fruit; spoilage warning", function()
  local run = runner(LIB.gleba)
  local Y, J = I("yumako"), I("jellynut")
  sequence(run, {
    { { [Y] = 1500, [J] = 5000 }, { [Y] = 1 } },
    { { [Y] = 7999, [J] = 1999 }, { [Y] = 1, [J] = 1 } },
    { { [Y] = 8000, [J] = 3000 }, { [J] = 1 } },
    { { [Y] = 5000, [J] = 8000 }, {} },
  })
  local spoil = { [Y] = 5000, [J] = 5000, [I("spoilage")] = 10 }
  local _, _, ctx = run(spoil, {}, 100)
  _, _, ctx = run(spoil, {}, 1899)
  eq(#ctx.alerts, 0, "under 30 s")
  _, _, ctx = run(spoil, {}, 1900)
  eq(ctx.alerts[1][2], "Spoilage is not being removed")
end)


---------------------------------------------------------------------------
-- The trains built-in
---------------------------------------------------------------------------
test("trains: record fields and trains(\"group\") reach the game side", function()
  local run, env = runner([[
let stuck_ore = trains("Ore").stuck
out #S = trains.stuck
out #O = stuck_ore
out #L = 1 when trains.longest_stuck > 2min
show "Arrivals, /min" trains.arrivals in /min
]])
  env.trains = { [""] = { stuck = 3, longest_stuck = 7300, arrivals = 2 / 3600 }, Ore = { stuck = 1 } }
  local r, _, ctx = run()
  eq(r, { [V("S")] = 3, [V("O")] = 1, [V("L")] = 1 })
  eq(ctx.shows[1][2], "2")
  env.trains = nil
  r = run()
  eq(r, {}, "no game data: every field reads 0")
end)

test("trains: compile errors point at the fix", function()
  has(compile_error('show "x" trains').msg, "is a record")
  has(compile_error('show "x" trains("Ore")').msg, "needs a field")
  has(compile_error('show "x" trains(1).stuck').msg, "in quotes")
  has(compile_error('show "x" trains.bogus').msg, "no field 'bogus'")
  has(compile_error('show "x" max("a", 1)').msg, "text in quotes")
  has(compile_error('const c = trains.stuck').msg, "cannot use")
end)

test("trains: a program's own name 'trains' still wins (scripts from 1.0 keep compiling)", function()
  local run = runner("let trains = 2\nout #T = trains * 3")
  eq(run(), { [V("T")] = 6 })
  has(compile_error("let trains = 2\nshow \"x\" trains.stuck").msg, "needs a Signal")
  compile(LIB.trainlimit)
end)

test("trains: a program that reads trains is never skipped as pure", function()
  local prog = compile("show \"x\" trains.count")
  eq(prog.uses_trains, true)
end)

test("trains: the editor's stuck list appears only for programs that read the trains built-in", function()
  -- gui.lua shows the list only when the running program has uses_trains.
  eq(compile('show "x" trains.stuck').uses_trains, true)
  eq(compile('show "x" trains("Ore").stuck').uses_trains, true)
  eq(compile('input c = red_in\nshow "x" sum(c)').uses_trains, false, "no trains")
  eq(compile('-- counts trains\nshow "x" 1').uses_trains, false, "the word in a comment")
  eq(compile('show "trains" 1').uses_trains, false, "the word in a label")
  eq(compile('let trains = 2\nshow "x" trains').uses_trains, false, "the program's own name trains")
  eq(compile(LIB.trainlimit).uses_trains, false, "the 1.0 train-limit script")
end)

test("trains: the editor's stuck list covers all trains or just the groups the program names", function()
  local all = compile('show "x" trains.count\nshow "y" trains("Ore").stuck')
  eq(all.trains_all, true)
  local groups = compile('show "x" trains("Ore").stuck\nshow "y" trains("Coal").at_signal')
  eq(groups.trains_all, false)
  eq(groups.train_groups, { Ore = true, Coal = true })
end)

-- ratio/trains.lua against a stand-in for the game.
test("trains game side: counts, stuck timers, groups, arrivals and cleanup", function()
  local saved = { defines = defines, game = game, storage = storage }
  defines = { train_state = {
    on_the_path = 0, no_schedule = 1, no_path = 2, arrive_signal = 3, wait_signal = 4,
    arrive_station = 5, wait_station = 6, manual_control_stop = 7, manual_control = 8, destination_full = 9,
  } }
  local S = defines.train_state
  local surface, force = { index = 1 }, { index = 1 }
  local stock = { valid = true, surface = surface, force = force }
  local list = {}
  local function train(id, state, group, speed)
    local t = { id = id, state = state, group = group, speed = speed or 0, valid = true, front_stock = stock, carriages = { stock } }
    list[#list + 1] = t
    return t
  end
  game = { tick = 1000, train_manager = {
    get_trains = function(f)
      local out = {}
      for _, t in ipairs(list) do if not f.group or t.group == f.group then out[#out + 1] = t end end
      return out
    end,
    get_train_by_id = function(id) for _, t in ipairs(list) do if t.id == id then return t end end end,
  } }
  storage = {}
  package.loaded["ratio/trains"] = nil
  local ok, err = pcall(function()
    local trains = require("ratio/trains")
    local a = train(1, S.wait_signal, "Ore")
    local b = train(2, S.no_path)
    train(3, S.on_the_path, "Ore", 0.5)
    train(4, S.destination_full)
    train(5, S.manual_control)
    trains.on_state({ train = a, tick = 400 })     -- a stuck since tick 400
    local function read(field, group) return trains.read(surface, force, field, group) end
    eq(read("count"), 5)
    eq(read("moving"), 1)
    eq(read("at_signal"), 1)
    eq(read("no_path"), 1)
    eq(read("full"), 1, "destination full is counted but not stuck")
    eq(read("manual"), 1)
    eq(read("stuck"), 2)
    eq(read("longest_stuck"), 600, "a: 1000 - 400; b had no tick and starts now")
    eq(read("count", "Ore"), 2)
    eq(read("stuck", "Ore"), 1)

    -- The editor's list: longest first; groups filter it.
    local all = trains.stuck_trains(surface, force)
    eq(#all, 2)
    eq(all[1].train.id, 1, "a, stuck longest, comes first")
    eq(all[1].stuck, 600)
    eq(all[2].train.id, 2)
    local ore = trains.stuck_trains(surface, force, { Ore = true })
    eq(#ore, 1)
    eq(ore[1].train.id, 1)

    game.tick = 1030
    b.state = S.on_the_path
    eq(read("no_path"), 1, "within a second the cached counts stay")
    game.tick = 1060
    eq(read("no_path"), 0, "after a second they are recounted")
    eq(read("longest_stuck"), 660)

    -- Arrivals: changes into wait_station, counted over the last minute.
    a.state = S.wait_station
    trains.on_state({ train = a, tick = 1060 })
    b.state = S.wait_station
    trains.on_state({ train = b, tick = 1070 })
    game.tick = 1120
    eq(read("arrivals") * 3600, 2, "two arrivals in the last minute")
    eq(read("arrivals", "Ore") * 3600, 1, "one of them in the Ore group")
    game.tick = 1060 + 3600 + 60
    eq(read("arrivals") * 3600, 0, "a minute later they have aged out")

    -- Splitting a train replaces its id; cleanup drops trains that are gone.
    trains.on_created({ train = { id = 9, valid = true }, old_train_id_1 = 1, tick = game.tick })
    eq(storage.trains.since[1], nil)
    eq(storage.trains.since[9], game.tick)
    table.remove(list, 2)                           -- train 2 removed
    game.tick = game.tick + 3600
    read("count")
    eq(storage.trains.since[2], nil, "cleanup removes trains that no longer exist")
  end)
  defines, game, storage = saved.defines, saved.game, saved.storage
  package.loaded["ratio/trains"] = nil
  if not ok then error(err, 0) end
end)

test("billboard: rows and characters per size (spec 14.2)", function()
  local layout = require("ratio/board_layout")
  eq(layout.rows("medium"), 5)
  eq(layout.rows("large"), 7)
  eq(layout.rows("xl"), 12)
  eq(layout.chars("medium"), 23)
  eq(layout.chars("large"), 40)
  eq(layout.chars("xl"), 51)
end)

test("billboard: cutting and wrapping text (spec 14.4)", function()
  local layout = require("ratio/board_layout")
  eq(layout.width("Iron"), 4)
  eq(layout.width("[item=iron-plate] Iron"), 7, "a tag counts as two")
  eq(layout.width("Café"), 4, "a UTF-8 character counts as one")
  eq(layout.fit("Iron plates", 20), "Iron plates", "fits")
  eq(layout.fit("Iron plates", 6), "Iron…", "no space before the ellipsis")
  eq(layout.fit("[item=iron-plate] Iron plates", 6), "[item=iron-plate] Ir…", "the tag is kept whole")
  eq(layout.fit("[item=iron-plate][item=copper-plate] x", 3), "[item=iron-plate]…", "never inside a tag")
  eq(layout.fit("Cafés ouverts", 5), "Café…", "never inside a UTF-8 character")
  eq(layout.wrap("one two three four", 9), { "one two", "three", "four" })
  eq(layout.wrap("abcdefghijkl", 5), { "abcd…" }, "a long word is cut")
end)

test("billboard: what the screen shows (spec 14.4)", function()
  local layout = require("ratio/board_layout")
  local shows = { { "Iron smelting" }, { "[item=iron-plate] Iron plates", "12.4k" }, { "Ore in, per min", "1,800" } }
  local alerts = { { "warn", "Coal low" }, { "alert", "No water" } }
  eq(layout.lines("medium", shows, alerts), {
    { "Coal low", nil, "warn" },
    { "No water", nil, "alert" },
    { "Iron smelting", nil, "heading" },
    { "[item=iron-plate] Iron plates", "12.4k", "show" },
    { "Ore in, per min", "1,800", "show" },
  }, "alerts first, then shows, each in program order; five rows fit exactly")
  -- One line too many: the last row becomes "+2 more", and show lines go before alerts.
  local more = layout.lines("medium", shows, { { "warn", "a" }, { "alert", "b" }, { "warn", "c" } })
  eq(#more, 5)
  eq(more[3], { "c", nil, "warn" })
  eq(more[4], { "Iron smelting", nil, "heading" })
  eq(more[5], { "+2 more", nil, "more" })
  -- The value stays whole; the label is cut to the room left of it (23 characters on a medium).
  local long = layout.lines("medium", { { "Belt throughput, items per minute", "2,700" } }, {})
  eq(long[1], { "Belt throughput,…", "2,700", "show" })
  eq(layout.width(long[1][1]) + 1 + #long[1][2] <= layout.chars("medium"), true)
  eq(layout.lines("medium", {}, {}), {}, "nothing to show")
  -- A program error replaces the rows of the last good run.
  local err = layout.lines("medium", shows, alerts, "line 3, col 1: A billboard has no output wires.")
  eq(err[1], { "Program error", nil, "alert" })
  eq(err[2][3], "alert")
  for i = 2, #err do eq(layout.width(err[i][1]) <= layout.chars("medium"), true) end
  eq(#layout.lines("medium", {}, {}, string.rep("word ", 100)) <= layout.rows("medium"), true, "a long error fits the rows")
end)

test("billboard: the checker refuses out, and only on a board (spec 14.3)", function()
  local board = { board = true }
  local function board_error(src)
    local prog, err = compiler.compile(src, mock, board)
    if prog then error("expected a compile error on a board, but it compiled", 2) end
    return err
  end
  local msg = "A billboard has no output wires. Remove the out line, or use a Ratio combinator to send signals."
  local e = board_error("input c = red_in\nshow \"x\" c[#A]\nout #A = 1")
  eq(e.msg, msg)
  eq(e.line, 3, "the error points at the out line")
  eq(board_error("out red_in").msg, msg)
  eq(board_error("every 1s:\n    out #B = 2").msg, msg, "out inside every")
  eq(board_error("out #A = 1 when 1 > 0").msg, msg, "guarded out")
  -- The same programs still compile on a combinator.
  compile("input c = red_in\nshow \"x\" c[#A]\nout #A = 1")
  compile("every 1s:\n    out #B = 2")
  -- The spec 14.3 example compiles on a board.
  local prog, err = compiler.compile(table.concat({
    "input c = red_in",
    "show \"Iron smelting\"",
    "show \"[item=iron-plate] Iron plates\" c[#iron-plate]",
    "show \"Ore in, per min\" rate(c[#iron-ore], 1min) in /min",
    "warn \"Coal low\" when c[#coal] < 500",
    "alert \"No water\" when c[#fluid:water] == 0",
  }, "\n"), mock, board)
  if not prog then error("spec 14.3 example: " .. compiler.format_error(err)) end
end)

test("show templates: values in the label, signals as icons (spec 15)", function()
  local src = [[
input c = red_in
let best = argmax(c)
show "{}  {}" best, c[best]
show "Empty slots {}" c[#E]
show "{2} of {1}, {2} again" best, c[best]
show "{} at {}" #iron-plate@rare, rare
show "Literal {{x}} and {}" 5
show "Speed {}" 15/s
show "Nothing {}" argmax({})
show "[item=coal] plain label" c[#E]
show "Plain {x} label" 3
]]
  local c = { [I("iron-plate", "rare")] = 1200, [I("coal")] = 7, [V("E")] = 40 }
  local _, _, ctx = runner(src)(c)
  eq(ctx.shows[1], { "[item=iron-plate,quality=rare]  1200", nil, "{}  {}" })
  eq(ctx.shows[1][2], nil, "a template line has no value column")
  eq(ctx.shows[2][1], "Empty slots 40")
  eq(ctx.shows[3][1], "1200 of [item=iron-plate,quality=rare], 1200 again")
  eq(ctx.shows[4][1], "[item=iron-plate,quality=rare] at [quality=rare]")
  eq(ctx.shows[5][1], "Literal {x} and 5")
  eq(ctx.shows[6][1], "Speed 15/s")
  eq(ctx.shows[7][1], "Nothing none")
  -- Labels without {} or {n} are never changed, and keep their value column.
  eq(ctx.shows[8], { "[item=coal] plain label", "40" })
  eq(ctx.shows[8][3], nil, "a plain label is not a template")
  eq(ctx.shows[9], { "Plain {x} label", "3" })
end)

test("show templates: icon tags for each signal kind", function()
  eq(runtime.tshow("item/iron-plate/normal", "Signal"), "[item=iron-plate]")
  eq(runtime.tshow("item/iron-plate/legendary", "Signal"), "[item=iron-plate,quality=legendary]")
  eq(runtime.tshow("fluid/water/normal", "Signal"), "[fluid=water]")
  eq(runtime.tshow("virtual/signal-A/normal", "Signal"), "[virtual-signal=signal-A]")
  eq(runtime.tshow("recipe/iron-gear-wheel/epic", "Signal"), "[recipe=iron-gear-wheel,quality=epic]")
  eq(runtime.tshow("entity/assembling-machine-2/normal", "Signal"), "[entity=assembling-machine-2]")
  eq(runtime.tshow("space-location/fulgora/normal", "Signal"), "[space-location=fulgora]")
  eq(runtime.tshow("asteroid-chunk/metallic-asteroid-chunk/normal", "Signal"), "[img=asteroid-chunk/metallic-asteroid-chunk]")
  eq(runtime.tshow("quality/rare/normal", "Signal"), "[quality=rare]")
  eq(runtime.tshow("", "Signal"), "none")
  eq(runtime.tshow("epic", "Quality"), "[quality=epic]")
  eq(runtime.tshow(2.5, "Number"), "2.50")
  eq(runtime.tshow(true, "Bool"), "yes")
end)

test("show templates: errors", function()
  local function err(src, text, line, col)
    local e = compile_error(src)
    has(e.msg, text)
    if line then eq(e.line, line, "line of: " .. e.msg) end
    if col then eq(e.col, col, "col of: " .. e.msg) end
  end
  err('show "{} and {}" 1', "has 2 {}s but there is 1 value")
  err('show "{}" 1, 2', "has 1 {} but there are 2 values", 1, 14)
  err('show "Count {}"', "has 1 {} but no values", 1, 6)
  err('show "{} {1}" 1, 2', "either {} or {1}")
  err('show "{3}" 1, 2', "{3} has no value")
  err('show "{0}" 1', "{0} has no value")
  err('show "{2}" 1, 2', "value 1 is not used", 1, 12)
  err('show "{} {x" 1', "write {{ for a brace")
  err('show "{} x}" 1', "write }} for a brace")
  err('show "Plain" 1, 2', "put a {} in the label for each", 1, 17)
  err('show "{}" #nope', "unknown signal")
  -- Each value is checked like any other expression.
  err('show "{}" 15/s + 1', "")
end)

test("show templates: in every blocks, with when, and on a billboard", function()
  local src = [[
input c = red_in
every 2t:
    show "Sampled {}" c[#A]
show "Low {}" c[#A] when c[#A] < 5
]]
  local run = runner(src)
  local _, _, ctx = run({ [V("A")] = 3 }, nil, 0)
  eq(ctx.shows[1][1], "Sampled 3")
  eq(ctx.shows[2][1], "Low 3")
  _, _, ctx = run({ [V("A")] = 9 }, nil, 1)
  eq(ctx.shows[1][1], "Sampled 3", "held between samples")
  eq(#ctx.shows, 1, "the guarded line is off")
  local prog, e = compiler.compile('input c = red_in\nshow "{} {}" argmax(c), max(c)', mock, { board = true })
  if not prog then error(compiler.format_error(e)) end
end)

test("show templates: a billboard row is a show row with no value column", function()
  local layout = require("ratio/board_layout")
  local lines = layout.lines("large", { { "[item=coal]  40", nil, "{}  {}" }, { "Heading" }, { "Label", "5" } }, {}, nil)
  eq(lines[1][1], "[item=coal]  40")
  eq(lines[1][2], nil)
  eq(lines[1][3], "show")
  eq(lines[2][3], "heading")
  eq(lines[3][3], "show")
end)

---------------------------------------------------------------------------
-- Scenario guides, run tick by tick from the script in each guide
---------------------------------------------------------------------------
local DOCS_DIR = (debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]*$") or ".") .. "/../docs/scenarios/"
local function guide_script(name, nth)
  local f = assert(io.open(DOCS_DIR .. name, "r"))
  local text = f:read("*a")
  f:close()
  local src
  local k = 0
  for block in text:gmatch("```ratio\n(.-)```") do
    k = k + 1
    if k == (nth or 1) then src = block break end
  end
  assert(src, "no ratio block in " .. name)
  return src
end

test("scenario backup steam: on below low, held until above high", function()
  local run = runner(guide_script("backup-steam.md"))
  local steps = { { 50, nil }, { 19, 1 }, { 50, 1 }, { 79, 1 }, { 81, nil }, { 50, nil }, { 10, 1 } }
  for i, st in ipairs(steps) do
    local r = run({ [V("A")] = st[1] })
    eq(r[V("S")], st[2], "step " .. i .. ", charge " .. st[1])
  end
end)

test("scenario nuclear fuel saver: one cell, only when empty and steam is low", function()
  local run = runner(guide_script("nuclear-fuel-saver.md"))
  local steam = "fluid/steam/normal"
  local cell = I("uranium-fuel-cell")
  local r = run({ [V("T")] = 600 }, { [steam] = 40000 })
  eq(r[V("F")], nil, "store full: no refuel")
  eq(r[V("S")], 1, "stack size 1 always")
  r = run({ [V("T")] = 600 }, { [steam] = 10000 })
  eq(r[V("F")], 1, "empty and low: refuel")
  local _, _, ctx
  r, _, ctx = run({ [cell] = 1, [V("T")] = 600 }, { [steam] = 10000 })
  eq(r[V("F")], nil, "a cell is burning: stop")
  r, _, ctx = run({ [cell] = 1, [V("T")] = 600 }, { [steam] = 10000 })
  local loaded
  for _, sh in ipairs(ctx.shows) do if sh[1] == "Cells loaded" then loaded = sh[2] end end
  eq(loaded, "1", "one cell counted")
end)

test("scenario aquilo heating: latch on the tower temperature, fuel warnings", function()
  local run = runner(guide_script("aquilo-heating.md"))
  local coal = I("coal")
  local r, _, ctx = run({ [V("T")] = 300, [coal] = 5 }, { [coal] = 500 })
  eq(r[V("H")], nil, "warm: no feed")
  eq(ctx.warn, false)
  r = run({ [V("T")] = 90 }, { [coal] = 500 })
  eq(r[V("H")], 1, "below low: feed")
  r = run({ [V("T")] = 200, [coal] = 5 }, { [coal] = 500 })
  eq(r[V("H")], 1, "between the marks: keep feeding")
  r = run({ [V("T")] = 260, [coal] = 5 }, { [coal] = 500 })
  eq(r[V("H")], nil, "above high: stop")
  r, _, ctx = run({ [V("T")] = 40 }, { [coal] = 10 })
  eq(#ctx.alerts > 0, true, "near freezing: alert and low-fuel warning")
end)

test("scenario belt throughput meter: a full turbo belt reads 3,600 a minute", function()
  local run = runner(guide_script("belt-throughput-meter.md"))
  local r
  for _ = 1, 3700 do r = run({ [I("iron-plate")] = 1 }) end
  local got = r[V("R")] or 0
  eq(got >= 3590 and got <= 3600, true, "R = " .. got)
end)

test("scenario ore depletion: alarm only after a full window, below the mark", function()
  local run = runner(guide_script("ore-depletion-forecast.md"))
  local ore, r, ctx = 1000
  r, _, ctx = run({})                        -- the first tick reads 0: the reading arrives a tick late
  for t = 1, 37000 do
    if t % 120 == 0 then ore = ore - 1 end
    r, _, ctx = run({ [I("iron-ore")] = ore })
    if t == 600 then
      for _, sh in ipairs(ctx.shows) do
        if sh[1] == "Mined per minute" then error("pace shown before the window is full: " .. tostring(sh[2])) end
      end
    end
    if t == 30000 then eq(r[V("D")], nil, "still measuring at 500 s") end
  end
  eq(r[V("D")], 1, "settled, about 4 min left: alarm")
  local minutes, hours
  for _, sh in ipairs(ctx.shows) do
    if sh[1] == "Minutes left" then minutes = sh[2] end
    if sh[1] == "Hours left" then hours = sh[2] end
  end
  eq(hours, nil, "under 2 h: no hours line")
  eq(minutes ~= nil, true, "under 2 h: minutes shown")
end)

test("scenario station priority: emptier chests, higher priority", function()
  local run = runner(guide_script("station-priority-by-need.md"))
  eq(run({})[V("P")], 255, "empty")
  eq(run({ [I("iron-plate")] = 19200 })[V("P")], nil, "full: 0")
  eq(run({ [I("iron-plate")] = 9600 })[V("P")], 128, "half")
  eq(run({ [I("iron-plate")] = 99999 })[V("P")], nil, "over capacity: 0")
end)

test("scenario outpost resupply: opens when low, unloads only what's missing, sends the train back", function()
  local run = runner(guide_script("outpost-resupply.md"))
  local ammo, packs, walls = I("piercing-rounds-magazine"), I("repair-pack"), I("stone-wall")
  local fine = { [ammo] = 400, [packs] = 100, [walls] = 200 }
  local r, g = run(fine, {})
  eq(r[V("E")], nil, "all stocked: closed")
  r, g = run({ [ammo] = 100, [packs] = 100, [walls] = 200 }, {})
  eq(r[V("E")], 1, "ammo below half: open")
  r, g = run({ [ammo] = 300, [packs] = 100, [walls] = 200 }, {})
  eq(r[V("E")], 1, "above half but still short: stays open")
  r, g = run({ [ammo] = 300, [packs] = 100, [walls] = 200 }, { [V("T")] = 5, [ammo] = 1000, [walls] = 500 })
  eq(g[ammo], 1, "unloads ammo")
  eq(g[walls], nil, "walls are not missing")
  eq(g[V("S")], 16, "stack size capped at the hand")
  eq(r["virtual/signal-check/normal"], nil, "not done yet")
  for _ = 1, 125 do r, g = run(fine, { [V("T")] = 5, [ammo] = 900, [walls] = 500 }) end
  eq(r["virtual/signal-check/normal"], 1, "topped up: send the train")
  eq(r[V("E")], nil, "and close")
end)

test("scenario quality sorter: keep under the cap, legendary always, the rest to recycling", function()
  local run = runner(guide_script("quality-sorter.md"))
  local q = "quality-module-3"
  local r, g = run({ [I(q, "rare")] = 50, [I(q, "epic")] = 3 },
                   { [I(q)] = 10, [I(q, "uncommon")] = 4, [I(q, "rare")] = 5, [I(q, "epic")] = 2, [I(q, "legendary")] = 1 })
  eq(r, { [I(q, "epic")] = 1, [I(q, "legendary")] = 1 }, "kept: epic under the cap, legendary")
  eq(g, { [I(q)] = 1, [I(q, "uncommon")] = 1, [I(q, "rare")] = 1 }, "recycled: the rest")
end)

test("scenario scrap overflow: dumps over the cap, down to the margin, never holmium", function()
  local run = runner(guide_script("fulgora-scrap-overflow.md"))
  local fuel, holmium = I("solid-fuel"), I("holmium-ore")
  local r = run({ [fuel] = 3900, [holmium] = 5000 })
  eq(r[fuel], nil, "under the cap")
  eq(r[holmium], nil, "holmium is never dumped")
  r = run({ [fuel] = 4100, [holmium] = 5000 })
  eq(r[fuel], 1, "over the cap: dump")
  r = run({ [fuel] = 3700, [holmium] = 5000 })
  eq(r[fuel], 1, "inside the margin: keep dumping")
  r = run({ [fuel] = 3500, [holmium] = 5000 })
  eq(r[fuel], nil, "past the margin: stop")
end)

test("scenario one-assembler mall: picks the most short share, requests its ingredients, holds it", function()
  local run, env = runner(guide_script("one-assembler-mall.md"))
  local stock = { [I("transport-belt")] = 400, [I("underground-belt")] = 100, [I("splitter")] = 50,
    [I("inserter")] = 50, [I("fast-inserter")] = 100, [I("electric-mining-drill")] = 40 }
  env.logistics = { exists = true, contents = stock, robots = 0, idle_robots = 0 }
  run()
  local r, g = run()
  eq(r, { [I("inserter")] = 1 }, "inserter: 75% short beats drills: 20%")
  eq(g, { [I("electronic-circuit")] = 10, [I("iron-gear-wheel")] = 10, [I("iron-plate")] = 10 }, "ten crafts' ingredients")
  stock[I("electric-mining-drill")] = 0
  r = run()
  eq(r, { [I("inserter")] = 1 }, "stays on inserters until they're done")
  stock[I("inserter")] = 200
  run()
  r = run()
  eq(r, { [I("electric-mining-drill")] = 1 }, "then the drills")
end)

test("scenario asteroid crusher control: collectors take what's short; the crusher loads the commonest quality", function()
  local run = runner(guide_script("asteroid-crusher-control.md", 1))
  local m, c, o = I("metallic-asteroid-chunk"), I("carbonic-asteroid-chunk"), I("oxide-asteroid-chunk")
  local _, g = run({ [m] = 300, [c] = 50 })
  eq(g, { [c] = 1, [o] = 1 }, "metallic is stocked")
  local crush = runner(guide_script("asteroid-crusher-control.md", 2))
  local r
  r, g = crush({ [m] = 10, [I("metallic-asteroid-chunk", "rare")] = 30, [c] = 99 })
  r, g = crush({ [m] = 10, [I("metallic-asteroid-chunk", "rare")] = 30, [c] = 99 })
  eq(g, { [I("metallic-asteroid-chunk", "rare")] = 1 }, "inserter filter: rare")
  eq(r, { ["recipe/metallic-asteroid-crushing/rare"] = 1 }, "recipe: rare crushing")
end)

test("scene scripts match their guides", function()
  for key, doc in pairs({ backup_steam = "backup-steam.md", nuclear = "nuclear-fuel-saver.md", aquilo = "aquilo-heating.md",
      belt = "belt-throughput-meter.md", ore = "ore-depletion-forecast.md", priority = "station-priority-by-need.md",
      outpost = "outpost-resupply.md", sorter = "quality-sorter.md", scrap = "fulgora-scrap-overflow.md",
      mall = "one-assembler-mall.md", eggs = "egg-burner.md", balance = "steered-belt-split.md", drain = "steered-belt-merge.md",
      cargo = "two-way-cargo.md" }) do
    eq(scene_scripts[key], guide_script(doc), key .. " against " .. doc)
  end
  eq(scene_scripts.crusher, guide_script("asteroid-crusher-control.md", 2), "crusher against its guide")
  for key, nth in pairs({ overgrowth_gleba = 1, overgrowth_platform = 2, overgrowth_nauvis = 3, overgrowth_burner = 4 }) do
    eq(scene_scripts[key], guide_script("overgrowth-soil.md", nth), key .. " against overgrowth-soil.md")
  end
end)

---------------------------------------------------------------------------
-- Game alerts (spec 16): one alert per combinator, kept up, beeps
---------------------------------------------------------------------------
local game_alerts = require("ratio/game_alerts")

-- A combinator record with a mock entity, and the calls game_alerts makes.
local function alert_rig(on)
  local calls = {}
  game_alerts.api = {
    raise = function(host, icon, message) calls[#calls + 1] = { "raise", icon.name, message } end,
    beep = function() calls[#calls + 1] = { "beep" } end,
  }
  storage = { combinators = {} }
  local rec = { entity = { valid = true }, game_alerts = on or nil }
  storage.combinators[7] = rec
  return rec, calls
end

local DOT = game_alerts.SEPARATOR

test("game alerts: one message, alert lines first, duplicates once", function()
  local m, icon, loud = game_alerts.build({ { "warn", "W1" }, { "alert", "A1" }, { "warn", "W1" }, { "alert", "A2" } })
  eq(m, "A1" .. DOT .. "A2" .. DOT .. "W1")
  eq(icon.name, "signal-alert")
  eq(loud, { A1 = true, A2 = true })
  m, icon = game_alerts.build({ { "warn", "low" } })
  eq(m, "low")
  eq(icon.name, "signal-info")
  eq(game_alerts.build({}), nil)
end)

test("game alerts: off costs nothing and raises nothing", function()
  local rec, calls = alert_rig(false)
  game_alerts.update(rec, 7, 100, { { "alert", "A" } })
  eq(#calls, 0)
  eq(rec.game_alert, nil)
end)

test("game alerts: raise and beep once, refresh, let go", function()
  local rec, calls = alert_rig(true)
  game_alerts.update(rec, 7, 100, { { "alert", "A" } })
  eq(calls, { { "raise", "signal-alert", "A" }, { "beep" } })
  game_alerts.update(rec, 7, 101, { { "alert", "A" } })
  eq(#calls, 2, "same lines next run: nothing")
  game_alerts.refresh(399)
  eq(#calls, 2, "refresh before 300 ticks")
  game_alerts.refresh(400)
  eq(calls[3], { "raise", "signal-alert", "A" }, "refresh at 300 ticks")
  game_alerts.update(rec, 7, 410, {})
  eq(rec.game_alert, nil)
  eq(storage.game_alert_hosts[7], nil)
  game_alerts.refresh(800)
  eq(#calls, 3, "no refresh once cleared")
end)

test("game alerts: a warn is silent; a new line changes the message at once", function()
  local rec, calls = alert_rig(true)
  game_alerts.update(rec, 7, 0, { { "warn", "W" } })
  eq(calls, { { "raise", "signal-info", "W" } })
  game_alerts.update(rec, 7, 5, { { "warn", "W" }, { "alert", "A" } })
  eq(calls[2], { "raise", "signal-alert", "A" .. DOT .. "W" })
  eq(calls[3], { "beep" })
  eq(#calls, 3)
end)

test("game alerts: a line back within 10 s does not beep again", function()
  local rec, calls = alert_rig(true)
  game_alerts.update(rec, 7, 0, { { "alert", "A" } })
  game_alerts.update(rec, 7, 60, {})
  game_alerts.update(rec, 7, 120, { { "alert", "A" } })
  eq(calls, { { "raise", "signal-alert", "A" }, { "beep" }, { "raise", "signal-alert", "A" } }, "back after 1 s: raised, silent")
  game_alerts.update(rec, 7, 180, {})
  game_alerts.update(rec, 7, 780, { { "alert", "A" } })
  eq(calls[#calls], { "beep" }, "back after 10 s: beeps")
end)

test("game alerts: switching off stops the refresh", function()
  local rec, calls = alert_rig(true)
  game_alerts.update(rec, 7, 0, { { "alert", "A" } })
  game_alerts.set(rec, 7, false)
  eq(rec.game_alert, nil)
  game_alerts.refresh(1000)
  eq(#calls, 2)
  game_alerts.set(rec, 7, true)
  eq(rec.last_run, nil, "switching on forces a run")
end)

test("game alerts: lines from a real program", function()
  local rec, calls = alert_rig(true)
  local run = runner('alert "Iron low" when red_in[#iron-ore] < 100\nwarn "Copper low" when red_in[#copper-ore] < 100')
  local _, _, ctx = run({ ["item/iron-ore/normal"] = 50, ["item/copper-ore/normal"] = 50 }, {}, 0)
  game_alerts.update(rec, 7, 0, ctx.alerts)
  eq(calls, { { "raise", "signal-alert", "Iron low" .. DOT .. "Copper low" }, { "beep" } })
  _, _, ctx = run({ ["item/iron-ore/normal"] = 500, ["item/copper-ore/normal"] = 500 }, {}, 1)
  game_alerts.update(rec, 7, 1, ctx.alerts)
  eq(rec.game_alert, nil)
  storage = nil
end)

---------------------------------------------------------------------------
-- spoiling(d) (spec 17): stacks in the wired chests due within d
---------------------------------------------------------------------------
test("spoiling: counts the stacks due within the window", function()
  local run, env = runner('let soon = spoiling(2min)\nout red soon\nshow "eggs" soon[#pentapod-egg]')
  -- env.spoiling: { key, tick the stack spoils, count }
  env.spoiling = {
    { I("pentapod-egg"), 1000, 20 },            -- due in 1000 ticks: inside 2 min (7200)
    { I("pentapod-egg"), 9000, 20 },            -- due in 9000 ticks: outside
    { I("pentapod-egg", "rare"), 500, 3 },      -- rare eggs are a separate signal
    { I("pentapod-egg"), 7200, 5 },             -- exactly 2 min: inside
  }
  local r = run({}, {}, 0)
  eq(r, { [I("pentapod-egg")] = 25, [I("pentapod-egg", "rare")] = 3 })
  r = run({}, {}, 1900)                         -- later, the 9000 stack is inside too
  eq(r, { [I("pentapod-egg")] = 45, [I("pentapod-egg", "rare")] = 3 })
end)

test("spoiling: no chest wired gives nothing", function()
  local run = runner('out red #E = 1 when spoiling(2min)[#pentapod-egg] > 0')
  local r = run({}, {}, 0)
  eq(r, {})
end)

test("spoiling: needs one Duration", function()
  has(compiler.format_error(compile_error("let s = spoiling(5)")), "needs a Duration")
  has(compiler.format_error(compile_error("let s = spoiling(2min, 1s)")), "takes 1 argument")
end)

test("spoiling: a live read, so the program is not pure", function()
  eq(compile('out red #E = 1 when spoiling(1min)[#pentapod-egg] > 0').pure, false)
end)

test("spoiling: a script that already names something spoiling keeps compiling", function()
  local run = runner('let spoiling = red_in[#spoilage]\nout #A = spoiling')
  local r = run({ [I("spoilage")] = 7 }, {}, 0)
  eq(r, { [V("A")] = 7 })
  has(compiler.format_error(compile_error('let spoiling = 1\nlet x = spoiling(1min)')), "not a function")
end)

test("wagon: reads the wagon standing over the wired reader", function()
  local run, env = runner([[
out red wagon.contents
out green #E = wagon.exists
out green #F = wagon.free
out green #S = wagon.size
out green #P = wagon.place
out green #C = wagon.cars
out green #T = wagon.at_station
out green #L = wagon.fluid
]])
  local r, g = run()
  eq(r, {}, "no reader: empty contents")
  eq(g, {}, "no reader: every field 0 or false")
  env.wagon = {
    exists = true, contents = { [I("iron-plate")] = 1000, [I("iron-plate", "rare")] = 50 },
    free = 29, size = 40, fluid = false, place = 2, cars = 5, at_station = true,
  }
  r, g = run()
  eq(r, { [I("iron-plate")] = 1000, [I("iron-plate", "rare")] = 50 }, "contents keep quality")
  eq(g, { [V("E")] = 1, [V("F")] = 29, [V("S")] = 40, [V("P")] = 2, [V("C")] = 5, [V("T")] = 1 })
  env.wagon = nil
  r, g = run()
  eq(r, {}, "the wagon left")
  eq(g, {}, "the wagon left")
end)

test("wagon: a fluid wagon's fluid under its fluid signal", function()
  local run, env = runner("out red wagon.contents\nout green #L = wagon.fluid\nout green #F = wagon.free")
  env.wagon = { exists = true, contents = { ["fluid/water/normal"] = 25000 }, free = 25000, size = 50000, fluid = true, place = 4, cars = 5 }
  local r, g = run()
  eq(r, { ["fluid/water/normal"] = 25000 })
  eq(g, { [V("L")] = 1, [V("F")] = 25000 })
end)

test("wagon: indexing its contents, and the unloading example", function()
  local run, env = runner([[
let mine = sum(wagon.contents)
out green {#signal-1: mine}
let fullest = max(green_in)
out red #U = 1 when wagon.exists and mine >= fullest - 200
show "plates" wagon.contents[#iron-plate]
]])
  env.wagon = { exists = true, contents = { [I("iron-plate")] = 900 } }
  local r, g, ctx = run({}, { [V("1")] = 900, [V("2")] = 1000 })
  eq(g, { [V("1")] = 900 })
  eq(r, { [V("U")] = 1 }, "within 200 of the fullest")
  eq(ctx.shows[1][2], "900")
  r = run({}, { [V("1")] = 900, [V("2")] = 1200 })
  eq(r, {}, "more than 200 below the fullest")
end)

test("wagon: two readers wired read none and warn", function()
  local run, env = runner("out #E = wagon.exists\nout #F = wagon.free")
  env.wagon = { exists = true, free = 3 }
  env.wagon_many = true
  local r, _, ctx = run()
  eq(r, {})
  eq(#ctx.alerts, 1, "warned once, though read twice")
  eq(ctx.alerts[1][1], "warn")
  eq(ctx.alerts[1][2], "More than one wagon reader is wired")
end)

test("wagon: errors, purity and old scripts", function()
  has(compile_error("let x = wagon").msg, "is a record")
  has(compile_error("let x = wagon.foo").msg, "has no field")
  has(compile_error("const x = wagon.free").msg, "cannot use 'wagon'")
  eq(compile("out #E = wagon.exists").pure, false)
  local run = runner('let wagon = red_in[#iron-plate]\nout #A = wagon')
  eq(run({ [I("iron-plate")] = 3 }, {}, 0), { [V("A")] = 3 })
end)

test("wagon: the unloading scene keeps four wagons level on a shared belt", function()
  -- Four wagons, six inserters each at 4 items a tick, onto one belt that
  -- takes 1 item a tick; upstream wagons (4, then 3...) get the belt first.
  local runs, envs, load = {}, {}, { 2000, 1000, 2000, 500 }
  for i = 1, 4 do
    runs[i], envs[i] = runner(scene_scripts.unload)
    envs[i].wagon = { exists = true, place = i + 1, contents = { [I("iron-plate")] = load[i] } }
  end
  local green, on, spread = {}, { false, false, false, false }, 0
  for tick = 0, 20000 do
    local g = {}
    for i = 1, 4 do
      envs[i].wagon.contents[I("iron-plate")] = load[i]
      local r, out = runs[i]({}, green, tick)
      on[i] = (r or {})[V("U")] == 1
      for k, v in pairs(out or {}) do g[k] = (g[k] or 0) + v end
    end
    green = g
    local room = 1
    for i = 4, 1, -1 do
      if on[i] and room > 0 and load[i] > 0 then
        load[i], room = load[i] - 1, room - 1
      end
    end
    if tick > 4000 then
      spread = math.max(spread, math.max(load[1], load[2], load[3], load[4]) - math.min(load[1], load[2], load[3], load[4]))
    end
  end
  eq(load, { 0, 0, 0, 0 }, "all empty")
  if spread > 220 then error("wagons drifted apart by " .. spread) end
end)

test("wagon: two-way cargo unloads what is not on the list, then loads the list", function()
  local run, env = runner(scene_scripts.cargo)
  env.wagon = { exists = true, contents = { [I("holmium-plate")] = 100, [I("rail")] = 60, [I("stone")] = 5 } }
  local _, g
  for tick = 0, 70 do _, g = run({}, {}, tick) end
  -- Unload first: the most to take off is the holmium plate, all 100 of it.
  eq(g, { [I("holmium-plate")] = 1, [V("U")] = 1, [V("S")] = 100 }, "unload the holmium")
  env.wagon.contents = { [I("rail")] = 60 }
  _, g = run({}, {})
  eq(g, { [I("rail")] = 1, [V("U")] = 1, [V("S")] = 10 }, "unload the 10 rails over the list")
  env.wagon.contents = { [I("rail")] = 50 }
  _, g = run({}, {})
  eq(g, { [I("repair-pack")] = 1, [V("L")] = 1, [V("S")] = 20 }, "load the most short: 20 repair packs")
  env.wagon.contents = { [I("rail")] = 50, [I("big-electric-pole")] = 10, [I("repair-pack")] = 20 }
  local r
  for _ = 1, 61 do r, g = run({}, {}) end
  eq(g, {}, "nothing to move")
  eq(r, { [V("D")] = 1 }, "done after a second")
  env.wagon = nil
  r, g = run({}, {})
  eq(r, {}, "the train left")
end)

test("overgrowth: ask when a batch is ready and Nauvis has the eggs, stop when loaded, land, then wait for the eggs to be used", function()
  local run, env = runner(scene_scripts.overgrowth_gleba)
  local stock = { [I("artificial-yumako-soil")] = 100, [I("yumako-seed")] = 250, [I("spoilage")] = 2499 }
  env.logistics = { exists = true, contents = stock, robots = 0, idle_robots = 0 }
  local nauvis = { [V("N")] = 500 }
  local r, g = run(nauvis, {}, 0)
  eq(r, {}, "spoilage one short: gathering")
  eq(g, {})
  stock[I("spoilage")] = 2500
  r, g = run({ [V("N")] = 499 }, {})
  eq(r, {}, "a batch is ready but Nauvis has 499 fresh eggs: wait")
  r, g = run(nauvis, {})
  eq(r, { [V("F")] = 500 }, "Nauvis has 500: ask for 500")
  r, g = run({ [V("E")] = 300 }, {})
  eq(r, { [V("F")] = 500 }, "300 on board: still asking")
  r, g = run({ [V("E")] = 500 }, {})
  eq(r, {}, "500 on board: stop asking")
  eq(g, { [I("biter-egg")] = 500 }, "the landing pad asks for them")
  r, g = run({}, {})
  eq(g, { [I("biter-egg")] = 500 }, "dropped but not landed: keep the pad's request")
  stock[I("biter-egg")] = 500
  r, g = run(nauvis, {})
  eq(r, {}, "landed")
  eq(g, {}, "landed: the pad's request ends")
  stock[I("biter-egg")] = 0
  r, g = run(nauvis, { [I("biter-egg")] = 40 })
  eq(r, {}, "eggs still in the requester chest: don't ask again")
  r, g = run(nauvis, {})
  eq(r, { [V("F")] = 500 }, "all used and another batch ready: ask again")
  r, g = run({ [V("E")] = 500 }, {})
  stock[I("biter-egg")] = 500
  r, g = run(nauvis, {})
  eq(r, {}, "second batch landed")
  -- The requester chest topped itself up with the next batch: it still counts.
  stock[I("biter-egg")] = 0
  stock[I("artificial-yumako-soil")], stock[I("yumako-seed")], stock[I("spoilage")] = 0, 0, 0
  r, g = run(nauvis, { [I("artificial-yumako-soil")] = 100, [I("yumako-seed")] = 250, [I("spoilage")] = 2500 })
  eq(r, { [V("F")] = 500 }, "a batch in the requester chest counts")
end)

test("overgrowth Nauvis: burn eggs that won't last 20 min, report the fresh normal ones", function()
  local run, env = runner(scene_scripts.overgrowth_nauvis)
  local egg, legendary = I("biter-egg"), "item/biter-egg/legendary"
  -- Spoil ticks from tick 0: 5 min, 15 min and 28 min left; a legendary stack at 10 min.
  env.spoiling = { { egg, 5 * 3600, 100 }, { egg, 15 * 3600, 100 }, { egg, 28 * 3600, 30 }, { legendary, 10 * 3600, 20 } }
  local r, g = run({ [egg] = 230, [legendary] = 20 }, {}, 0)
  eq(g, { [egg] = 1, [legendary] = 1, [V("S")] = 220, [V("E")] = 1 }, "old eggs of each quality: filter them, take all 220 due")
  eq(r, {}, "still burning: no fresh count for Gleba yet, the silo could take an old egg")
  env.spoiling = { { egg, 28 * 3600, 30 } }
  r, g = run({ [egg] = 30 }, {})
  eq(g, {}, "only fresh eggs left: stop burning")
  eq(r, { [V("N")] = 30 })
  local spoilage = I("spoilage")
  r, g = run({ [egg] = 30, [spoilage] = 7 }, {})
  eq(g, { [spoilage] = 1, [V("S")] = 7, [V("E")] = 1 }, "spoilage goes at once, with no egg due")
  eq(r, { [V("N")] = 30 }, "spoilage doesn't hold back the fresh count")
end)

test("overgrowth platform: request what Gleba asks for, answer with what is on board, time the trip", function()
  local run, env = runner(scene_scripts.overgrowth_platform)
  local function at(where) return { here = where, exists = true, at = where, destination = "", moving = false, progress = 0, speed = 0 } end
  env.space = at(L("nauvis"))
  local r = run({ [V("F")] = 500 }, { [I("biter-egg")] = 200 }, 0)
  eq(r, { [I("biter-egg")] = 500, [V("E")] = 200 }, "loading: no G while Gleba still asks")
  r = run({}, { [I("biter-egg")] = 500 }, 0)
  eq(r, { [V("E")] = 500, [V("G")] = 1 }, "loaded and Gleba has dropped F: go")
  for tick = 1, 60 do r = run({}, {}, tick) end
  eq(r, {}, "nothing asked, nothing on board")
  -- Leave Nauvis at tick 61, arrive at Gleba at tick 661: a 10 s trip.
  env.space = { here = "", exists = true, at = "", destination = L("gleba"), moving = true, progress = 0.5, speed = 1 }
  for tick = 61, 660 do run({}, {}, tick) end
  env.space = at(L("gleba"))
  local ctx
  run({}, {}, 661)
  r, _, ctx = run({}, {}, 662)   -- a mem shows its new value a tick later
  eq(ctx.shows[3][2], "0.17", "10 s is 0.17 min")
end)

test("a Bundle shows its signal count, singular for one", function()
  eq(runtime.show({}, "Bundle"), "0 signals")
  eq(runtime.show({ [I("iron-plate")] = 5 }, "Bundle"), "1 signal")
  eq(runtime.show({ [I("iron-plate")] = 5, [I("coal")] = 2 }, "Bundle"), "2 signals")
end)

-- Spec 19.2: functions written in the script.
local function run_once(src, red)
  local run = runner(src)
  return (run(red, {}, 0))
end
test("fn: one line, called twice with different arguments", function()
  local run = runner('fn full(chest, item) = 100 * chest[item] / 50\nshow "Iron" full(red_in, #iron-plate)\nshow "Copper" full(red_in, #copper-plate)\nout #W = 1 when full(red_in, #iron-plate) > 40')
  local r, _, ctx = run({ [I("iron-plate")] = 25, [I("copper-plate")] = 10 }, {}, 0)
  eq(ctx.shows[1][2], "50")
  eq(ctx.shows[2][2], "20")
  eq(r, { [V("W")] = 1 })
end)

test("fn: a block with lets and return; two calls keep their lets apart", function()
  local src = table.concat({
    "fn owed(before, inflow, outflow, share, slack):",
    "    let want = before + inflow * share - outflow",
    "    let capped = clamp(want, -slack, slack)",
    "    return capped",
    "out #A = owed(red_in[#A], red_in[#B], red_in[#C], 2, 100)",
    "out #B = owed(1, 1, 1, 1, 1) + owed(0, 10, 0, 1, 5)",
  }, "\n")
  local r = run_once(src, { [V("A")] = 5, [V("B")] = 10, [V("C")] = 3 })
  eq(r, { [V("A")] = 22, [V("B")] = 6 })
end)

test("fn: generic over Number, Rate and Bundle", function()
  local run = runner('fn twice(x) = x * 2\nshow "n" twice(4)\nshow "r" twice(3/s)\nout red twice(red_in)')
  local r, _, ctx = run({ [I("coal")] = 7 }, {}, 0)
  eq(ctx.shows[1][2], "8")
  eq(ctx.shows[2][2], "6/s")
  eq(r, { [I("coal")] = 14 })
end)

test("fn: an argument used twice is computed once", function()
  -- delta is a temporal call: computed once, it has one history; twice would give a wrong answer.
  local run = runner('fn sq(x) = x * x\nout #A = sq(delta(red_in[#A]))')
  run({ [V("A")] = 1 }, {}, 0)
  local r = run({ [V("A")] = 4 }, {}, 1)
  eq(r, { [V("A")] = 9 })
  eq(compile('fn sq(x) = x * x\nout #A = sq(delta(red_in[#A]))').sites, 1)
end)

test("fn: an argument holding `it` keeps the caller's entry inside the function's own where", function()
  -- above(b, lim): the entries of b over lim. Called from each, lim is the caller's it.
  local run = runner('fn above(b, lim) = b where it > lim\nout red red_in each count(above(red_in, it))')
  local r = run({ [V("A")] = 1, [V("B")] = 2, [V("C")] = 3 }, {}, 0)
  eq(r, { [V("A")] = 2, [V("B")] = 1 })
end)

test("fn: called inside where, each and by bodies", function()
  local run = runner('fn big(v) = v > 10\nout red red_in where big(it)')
  local r = run({ [V("A")] = 5, [V("B")] = 20 }, {}, 0)
  eq(r, { [V("B")] = 20 })
end)

test("fn: a const and an every period may call a function", function()
  local run = runner('fn twice(x) = x * 2\nconst k = twice(5)\nevery twice(30t):\n    out #K = k')
  local r = run({}, {}, 0)
  eq(r, { [V("K")] = 10 })
end)

test("fn: functions may call each other in any order, and use consts and game data", function()
  local src = 'const per = 2\nfn outer(x) = inner(x) + per\nfn inner(y) = y * #iron-plate.stack\nout #A = outer(1)'
  eq(run_once(src, {}), { [V("A")] = 102 })
end)

test("fn: rule-breaking bodies are refused at the definition", function()
  local function err(src, want, line)
    local e = compile_error(src)
    has(e.msg, want)
    if line then eq(e.line, line) end
  end
  err('fn f(x) = x + red_in[#A]\nout #A = f(1)', "can't read red_in: pass it in", 1)
  err('let a = 1\nfn f(x) = x + a', "can't read the let 'a'")
  err('mem m = 0\nfn f(x) = x + m', "can't read the mem 'm'")
  err('fn f(x) = x + tick', "can't read tick")
  err('fn f(x) = held(x, 1s)', "can't use held: compute it outside")
  err('fn f(x) = x + random(5)', "can't use random")
  err('fn f(x) = wagon.free + x', "can't read wagon")
  err('fn f(x) = logistics.contents[x]', "can't read logistics")
  err('fn f(x) = x + it', "can't read it: pass it in")
  err('fn f(x) = x + spoiling(1min)[#coal]', "can't use spoiling")
  -- it inside the function's own where is fine:
  compile('fn pos(b) = b where it > 0\nout red pos(red_in)')
end)

test("fn: names must be new", function()
  has(compile_error('fn max(a) = a').msg, "built-in name")
  has(compile_error('fn f(a) = a\nfn f(b) = b').msg, "already defined on line 1")
  has(compile_error('let f = 1\nfn f(a) = a').msg, "already declared on line 1")
  has(compile_error('fn f(a, a) = a').msg, "already a parameter")
  has(compile_error('let x = 1\nfn f(x) = x').msg, "already declared")
  has(compile_error('fn f(sum) = 1').msg, "built-in name")
  has(compile_error('fn f(a):\n    let a = 2\n    return a').msg, "already a parameter")
  has(compile_error('fn g(a) = a\nfn f(g) = g').msg, "name of a function")
end)

test("fn: calls are counted, and functions can't call themselves", function()
  has(compile_error('fn pid(a, b, c, d, e, f) = a\nout #A = pid(1, 2, 3, 4, 5)').msg, "pid takes 6 arguments, got 5")
  has(compile_error('fn one(a) = a\nout #A = one(1, 2)').msg, "one takes 1 argument, got 2")
  has(compile_error('fn one(a) = a\nout #A = one(x: 1)').msg, "takes no named arguments")
  has(compile_error('fn f(a) = f(a)').msg, "fn f calls itself")
  has(compile_error('fn a(x) = b(x)\nfn b(x) = c(x)\nfn c(x) = a(x)').msg, "calls itself through")
  has(compile_error('fn f(a) = a\nout #A = f').msg, "is a function; call it")
  has(compile_error('fn f() = 1').msg, "at least one parameter")
end)

test("fn: block rules", function()
  has(compile_error('fn f(a):\n    let b = a\n    return b\n    let c = 1').msg, "return must be the last line")
  has(compile_error('fn f(a):\n    let b = a').msg, "must end with a return line")
  has(compile_error('fn f(a):\n    show "x" a\n    return a').msg, "only let lines and one return")
  has(compile_error('when true:\n    fn f(a) = a').msg, "top level")
end)

test("fn: an error in the body names both places; an error in the argument doesn't", function()
  local e = compile_error('fn full(chest, item) = chest[item]\n\nout #A = full(3, #coal)')
  eq(e.line, 3)
  has(e.msg, "line 1 in full, called on line 3:")
  has(e.msg, "Bundle")
  e = compile_error('fn twice(x) = x * 2\nout #A = twice(#coal + 1)')
  eq(e.line, 2)
  eq(e.msg:find("in twice", 1, true), nil)
end)

test("fn: a cap on how far calls inside calls expand", function()
  local lines = { "fn f0(x) = x + x" }
  for i = 1, 14 do lines[#lines + 1] = string.format("fn f%d(x) = f%d(x) + f%d(x + 1)", i, i - 1, i - 1) end
  lines[#lines + 1] = "out #A = f14(1)"
  has(compile_error(table.concat(lines, "\n")).msg, "functions expand to more than 5000 nodes")
end)

test("fn: unused functions are checked and warned about", function()
  local prog = compile('fn f(a) = a * 2\nout #A = 1')
  eq(#prog.warnings, 1)
  has(prog.warnings[1], "fn f is never used")
  eq(prog.fns[1].name, "f")
  eq(prog.fns[1].params, { "a" })
  has(compile_error('fn f(a) = a + red_in[#A]').msg, "can't read red_in")
end)

test("fn: old scripts that use fn and return as names keep compiling", function()
  eq(run_once('let fn = 3\nlet return = 4\nout #A = fn + return', {}), { [V("A")] = 7 })
  local run = runner('mem fn = 0\nfn += 1\nout #A = fn')
  run({}, {}, 0)
  local r = run({}, {}, 1)
  eq(r, { [V("A")] = 1 })
end)

test("fn: a program of pure functions stays pure", function()
  eq(compile('fn twice(x) = x * 2\nout red twice(red_in)').pure, true)
end)

test("a line that ends too early is reported on that line, not the next", function()
  local e = compile_error('let x = 1 +\nshow "a" 1')
  eq({ e.line, e.col }, { 1, 12 })
  has(e.msg, "found the end of the line")
  e = compile_error('let x = 1 +   -- a note\n\nshow "a" 1')
  eq({ e.line, e.col }, { 1, 12 })
  e = compile_error('show "a" 1\nlet x = (1 +\n  2) *')
  eq({ e.line, e.col }, { 3, 7 })
end)

-- Spec 19.3: integral, the running total over time.
test("integral: a Number adds x times seconds, the same however often it runs", function()
  local run = runner('out #A = round(integral(red_in[#A]))')
  local r
  for tick = 0, 119 do r = run({ [V("A")] = 30 }, {}, tick) end
  eq(r, { [V("A")] = 60 }, "30 for 2 s")
  run = runner('let t = 0\nevery 1s:\n    let s = integral(red_in[#A])\nout #A = round(s)')
  for tick = 0, 119 do r = run({ [V("A")] = 30 }, {}, tick) end
  eq(r, { [V("A")] = 60 }, "the same inside every 1s")
end)

test("integral: a Rate gives the amount that passed", function()
  local run = runner('out #A = round(integral(10/s))')
  local r
  for tick = 0, 599 do r = run({}, {}, tick) end
  eq(r, { [V("A")] = 100 })
end)

test("integral: limits stop windup", function()
  local run = runner('out #A = round(integral(red_in[#A], -5, 5))')
  local r
  for tick = 0, 599 do r = run({ [V("A")] = 60 }, {}, tick) end
  eq(r, { [V("A")] = 5 }, "held at hi")
  for tick = 600, 605 do r = run({ [V("A")] = -60 }, {}, tick) end
  eq(r, { [V("A")] = -1 }, "six ticks of -1 from 5: no excess stored above the limit")
end)

test("integral: a Bundle, entry by entry", function()
  local run = runner('out red integral(red_in) each round(it)')
  local r
  for tick = 0, 59 do r = run({ [I("coal")] = 6, [I("iron-plate")] = 12 }, {}, tick) end
  eq(r, { [I("coal")] = 6, [I("iron-plate")] = 12 })
end)

test("integral: a Bool counts the seconds it was true", function()
  local run = runner('out #A = round(integral(red_in[#A] > 0))')
  local r
  for tick = 0, 179 do r = run({ [V("A")] = (tick < 120) and 1 or 0 }, {}, tick) end
  eq(r, { [V("A")] = 2 })
end)

test("integral: rules", function()
  has(compile_error('let x = integral(5s)').msg, "Number or a Rate")
  has(compile_error('let x = integral(1, 2)').msg, "1 argument, or 3")
  has(compile_error('let x = integral(1, 2s, 3)').msg, "needs a Number")
  has(compile_error('out red red_in where integral(it) > 0').msg, "cannot be used inside where")
  has(compile_error('fn f(x) = integral(x)').msg, "can't use integral")
  eq(compile('let x = integral(1)\nout #A = x').sites, 1)
  eq(compile('let x = integral(1)\nout #A = x').pure, false)
end)

test("integral: a script that already names something integral keeps compiling", function()
  eq(run_once('let integral = 4\nout #A = integral', {}), { [V("A")] = 4 })
end)

test("fn: the PID example from the spec", function()
  local src = table.concat({
    "fn pid(err, total, change, kp, ki, kd) = kp * err + ki * total + kd * change",
    "let e = 80 - red_in[#T]",
    "out #F = clamp(pid(e, integral(e, -500, 500), delta(e), 0.5, 0.01, 0.1), 0, 100)",
  }, "\n")
  local run = runner(src)
  local r = run({ [V("T")] = 60 }, {}, 0)
  eq(r, { [V("F")] = 10 }, "0.5*20 + 0.01*20/60, and delta is 0 on the first run")
end)

-- Spec 19.5: signal_of.
test("signal_of: numbers, letters past 9, and none outside the range", function()
  local run = runner('out red {signal_of("signal-", red_in[#N]): 5}')
  eq(run({ [V("N")] = 3 }, {}, 0), { [V("3")] = 5 }, "3")
  eq(run({}, {}, 1), { [V("0")] = 5 }, "0")
  eq(run({ [V("N")] = 10 }, {}, 2), { [V("A")] = 5 }, "10 is A")
  eq(run({ [V("N")] = 35 }, {}, 3), { [V("Z")] = 5 }, "35 is Z")
  eq(run({ [V("N")] = 36 }, {}, 4), {}, "36 is none")
  eq(run({ [V("N")] = -1 }, {}, 5), {}, "negative is none")
end)

test("signal_of: other prefixes, kinds and fractions", function()
  local run = runner('show "m" signal_of("speed-module-", red_in[#N])\nshow "v" signal_of("virtual:signal-", 4)\nshow "f" signal_of("signal-", red_in[#N] / 4)\nshow "x" signal_of("speed-module-", 9)')
  local _, _, ctx = run({ [V("N")] = 2 }, {}, 0)
  eq(ctx.shows[1][2], "speed-module-2")
  eq(ctx.shows[2][2], "signal-4")
  eq(ctx.shows[3][2], "none", "2 / 4 is not a whole number")
  eq(ctx.shows[4][2], "none", "no such item")
end)

test("signal_of: rules", function()
  has(compile_error('let p = 1\nlet s = signal_of(p, 1)').msg, "prefix in quotes")
  has(compile_error('let s = signal_of("signal-")').msg, "takes 2 arguments")
  has(compile_error('let s = signal_of("signal-", 2s)').msg, "needs a Number")
  has(compile_error('let s = signal_of("", 2)').msg, "prefix is empty")
  has(compile_error('let s = max("a", 1)').msg, "the prefix of signal_of")
end)

test("signal_of: allowed in a function, and an old name keeps working", function()
  eq(run_once('fn place_signal(n) = signal_of("signal-", n)\nout red {place_signal(12): 1}', {}), { [V("C")] = 1 })
  eq(run_once('fn tagged(p, n) = signal_of(p, n)\nout red {tagged("signal-", 11): 1}', {}), { [V("B")] = 1 }, "prefix passed to a function")
  eq(run_once('let signal_of = 2\nout #A = signal_of', {}), { [V("A")] = 2 })
  eq(compile('out red {signal_of("signal-", red_in[#N]): 1}').pure, true)
end)

-- Spec 19.6: window statistics.
test("max_over, min_over, avg_over: a short window forgets old values", function()
  local run = runner('let v = red_in[#A]\nout #H = max_over(v, 1s)\nout #L = min_over(v, 1s)\nout #M = round(avg_over(v, 1s))')
  local r
  for tick = 0, 29 do r = run({ [V("A")] = 10 }, {}, tick) end
  for tick = 30, 59 do r = run({ [V("A")] = 30 }, {}, tick) end
  eq(r, { [V("H")] = 30, [V("L")] = 10, [V("M")] = 20 }, "half a second of each")
  for tick = 60, 125 do r = run({ [V("A")] = 30 }, {}, tick) end
  eq(r, { [V("H")] = 30, [V("L")] = 30, [V("M")] = 30 }, "the 10s are more than 1s old")
end)

test("max_over: an hour window keeps the peak, in one-minute steps", function()
  local run = runner('out #H = max_over(red_in[#A], 1h)')
  local r = run({ [V("A")] = 500 }, {}, 0)
  eq(r, { [V("H")] = 500 })
  r = run({ [V("A")] = 100 }, {}, 3600 * 30)
  eq(r, { [V("H")] = 500 }, "30 min later the peak is still there")
  r = run({ [V("A")] = 100 }, {}, 3600 * 61)
  eq(r, { [V("H")] = 100 }, "61 min later it has gone")
end)

test("window statistics keep their type, and run once per sample inside every", function()
  local run = runner('every 1s:\n    let peak = max_over(red_in[#A], 10s)\nshow "peak" peak\nshow "slow" max_over(2/s, 1min)')
  local _, _, ctx
  for tick = 0, 299 do _, _, ctx = run({ [V("A")] = tick }, {}, tick) end
  eq(ctx.shows[2][2], "2/s")
  local p = tonumber(ctx.shows[1][2])
  assert(p >= 240 and p <= 299, "the peak is a sampled value from the last 10 s: " .. tostring(p))
end)

test("window statistics: rules", function()
  has(compile_error('let m = max_over(red_in, 1h)').msg, "take one value first")
  has(compile_error('let m = max_over(true, 1h)').msg, "single Number")
  has(compile_error('let m = max_over(1, red_in[#W] * 1s)').msg, "must be a constant Duration")
  has(compile_error('let m = max_over(1, 0.5s)').msg, "between 1s and 1h")
  has(compile_error('let m = avg_over(1, 2h)').msg, "between 1s and 1h")
  has(compile_error('let m = min_over(1, 5)').msg, "needs a Duration")
  has(compile_error('out red red_in where max_over(it, 1h) > 0').msg, "cannot be used inside where")
  has(compile_error('fn f(x) = max_over(x, 1h)').msg, "can't use max_over")
  eq(compile('const w = 10min\nout #A = max_over(red_in[#A], w)').sites, 1)
  eq(run_once('let max_over = 3\nout #A = max_over', {}), { [V("A")] = 3 })
end)

test("daylight: the record reads the surface", function()
  local run, env = runner([[
out green #D = daylight.darkness * 100
out green #N = daylight.night
out green #S = daylight.solar * 100
out green #U = daylight.until_dusk in s
out green #W = daylight.until_dawn in s
out green #L = daylight.day_length in min]])
  local _, g = run()
  eq(g, {}, "no surface: zeros")
  env.daylight = { darkness = 0.6, night = true, solar = 0.25, until_dusk = 0, until_dawn = 1200, day_length = 25200 }
  _, g = run()
  eq(g, { [V("D")] = 60, [V("N")] = 1, [V("S")] = 25, [V("W")] = 20, [V("L")] = 7 })
end)

test("daylight: rules", function()
  has(compile_error('out #A = daylight.sun').msg, "has no field 'sun'")
  has(compile_error('fn f(x) = x + daylight.solar').msg, "daylight")
  has(compile_error('const c = daylight.solar').msg, "cannot use 'daylight'")
  eq(compile('out #A = daylight.solar').pure, false)
  eq(run_once('let daylight = 3\nout #A = daylight', {}), { [V("A")] = 3 })
end)

test("daylight: computed from the surface as the probe measured it", function()
  local dl = require("ratio/daylight")
  local function nauvis(d, extra)
    local s = { daytime = d, darkness = 0, dusk = 0.25, evening = 0.45, morning = 0.55, dawn = 0.75,
      ticks_per_day = 25200, solar_peak = 1 }
    for k, v in pairs(extra or {}) do s[k] = v end
    local r = dl.compute(s)
    r.solar = math.floor(r.solar * 1e6 + 0.5) / 1e6
    return r
  end
  local r = nauvis(0.1)
  eq({ r.solar, r.until_dusk, r.until_dawn, r.day_length, r.night }, { 1, 3780, 0, 25200, false }, "day")
  r = nauvis(0.35, { darkness = 0.5 })
  eq({ r.solar, r.until_dusk, r.until_dawn, r.night }, { 0.5, 0, 5040, true }, "getting dark")
  r = nauvis(0.5, { darkness = 0.85 })
  eq({ r.solar, r.until_dawn }, { 0, 1260 }, "night")
  r = nauvis(0.6, { darkness = 0.75 })
  eq({ r.solar, r.until_dusk, r.until_dawn }, { 0.25, 16380, 0 }, "getting light")
  r = nauvis(0.9)
  eq({ r.solar, r.until_dusk }, { 1, 8820 }, "after dawn")
  r = nauvis(0.5, { darkness = 0.85, solar_peak = 4 })
  eq(r.solar, 0, "Vulcanus at night")
  r = nauvis(0.425, { solar_peak = 4 })
  eq(r.solar, 0.5, "Vulcanus late evening")
  r = nauvis(0.5, { always_day = true, darkness = 0 })
  eq({ r.solar, r.night, r.until_dusk, r.until_dawn }, { 1, false, 0, 0 }, "always day")
  r = nauvis(0.1, { frozen = true })
  eq({ r.solar, r.until_dusk }, { 1, 0 }, "frozen")
  r = nauvis(0.5, { platform = true, solar_peak = 3, darkness = 0.85 })
  eq({ r.solar, r.darkness, r.night, r.day_length, r.until_dusk }, { 3, 0, false, 0, 0 }, "platform")
end)

print(string.format("%d passed, %d failed", passed, failed))
return failed
