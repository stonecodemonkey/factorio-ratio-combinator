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

-- Returns a function(red, green, tick) -> red_out, green_out, ctx for one program
-- whose mem state persists between calls.
local function runner(src, budget)
  local prog = compile(src)
  local state = {}
  return function(red, green, tick)
    local ctx = {
      ops = 0, budget = budget or 1e9, tick = tick or 0, state = state,
      shows = {}, alerts = {}, warn = false, red = red or {}, green = green or {},
      rand = function(n) return n end,
    }
    if not prog.run(ctx) then return nil, nil, ctx end
    local _, r = runtime.emit(ctx.out_red)
    local _, g = runtime.emit(ctx.out_green)
    return r, g, ctx
  end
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
  local runnable = { copy = true, swap = true, shortfall = true, collections = true, stock = true, station = true }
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
  has(compile_error("let x = prev(1)").msg, "milestone 4")
  has(compile_error("every 1s:\n    out #A = 1").msg, "milestone 4")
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
