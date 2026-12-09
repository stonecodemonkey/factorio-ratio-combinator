-- Behaviour tests for the AI request set (requests.json). Each test drives a script
-- tick by tick with the mod's own compiler and runtime, against the tests' mock
-- resolver, and checks what a player would see: the outputs, alerts and show values.
-- Inputs are held for a few ticks before a check, so a script one tick slower than
-- the library's still passes: the tests judge behaviour, not exact timing.
--
-- evaluate(id, source, board) -> true, or false and the first failure.
local compiler = require("ratio/compiler")
local runtime = require("ratio/runtime")
local mock = require("mock_resolver")

local function I(n, q) return "item/" .. n .. "/" .. (q or "normal") end
local function F(n) return "fluid/" .. n .. "/normal" end
local function V(c) return "virtual/signal-" .. c .. "/normal" end

local function runner(prog)
  local state, hidden, held = {}, {}, {}
  local env = { tick = -1 }
  local function run(red, green)
    env.tick = env.tick + 1
    local ctx = {
      ops = 0, budget = 1e9, tick = env.tick, state = state, unit = 0,
      shows = {}, alerts = {}, warn = false, red = red or {}, green = green or {},
      rand = function(n) return n end,
      silo = function() return false end,
      flow = function() return 0 end,
      logistics = function() end,
      trains = function() end,
      best_quality = function() return "legendary" end,
      space = function() end,
    }
    runtime.prepare_state(ctx, hidden, held)
    if not prog.run(ctx) then error("the run failed (over budget?)") end
    runtime.commit_state(ctx, hidden, held)
    local _, r = runtime.emit(ctx.out_red)
    local _, g = runtime.emit(ctx.out_green)
    return r or {}, g or {}, ctx
  end
  return run
end

-- Run n ticks with the same inputs; return the last tick's results.
local function hold(run, n, red, green)
  local r, g, ctx
  for _ = 1, n do r, g, ctx = run(red, green) end
  return r, g, ctx
end

-- Red and green outputs together, as a building wired with either colour would see them.
local function merged(r, g)
  local m = {}
  for k, v in pairs(r) do m[k] = v end
  for k, v in pairs(g) do if m[k] == nil then m[k] = v end end
  return m
end

local function show_bundle(b)
  local parts = {}
  for k, v in pairs(b) do parts[#parts + 1] = k:gsub("/normal$", "") .. "=" .. tostring(v) end
  table.sort(parts)
  return "{" .. table.concat(parts, ", ") .. "}"
end

local function expect(actual, expected, what)
  for k, v in pairs(expected) do
    if actual[k] ~= v then error(what .. ": expected " .. show_bundle(expected) .. ", got " .. show_bundle(actual), 0) end
  end
  for k in pairs(actual) do
    if expected[k] == nil then error(what .. ": expected " .. show_bundle(expected) .. ", got " .. show_bundle(actual), 0) end
  end
end

local function check(cond, what) if not cond then error(what, 0) end end

-- Show values arrive formatted ("500", "12.50", "60.00/s"). A shown Rate counts per minute.
local function show_values(ctx)
  local vals = {}
  for _, s in ipairs(ctx.shows) do
    local text = s[2]
    if type(text) == "string" then
      local n = tonumber(text)
      if n then
        vals[#vals + 1] = n
      else
        local r = text:match("^(%-?[%d.]+)/s$")
        if r then vals[#vals + 1] = tonumber(r) * 60 end
      end
    end
  end
  return vals
end

local function shows_value(ctx, want, tol)
  for _, v in ipairs(show_values(ctx)) do
    if math.abs(v - want) <= (tol or 0) then return true end
  end
  return false
end

local function labels(ctx)
  local t = {}
  for _, s in ipairs(ctx.shows) do t[#t + 1] = s[1] end
  return table.concat(t, "\n")
end

local T = {}

T["backup-steam"] = function(run)
  local on = { [V("A")] = 1 }
  for _, step in ipairs({ { 50, {} }, { 15, on }, { 50, on }, { 89, on }, { 90, {} }, { 50, {} }, { 10, on } }) do
    expect(merged(hold(run, 5, { [V("A")] = step[1] })), step[2], "charge " .. step[1] .. "%")
  end
end

T["train-limit"] = function(run)
  for _, step in ipairs({ { 0, 2 }, { 20000, 2 }, { 42000, 1 }, { 46000, 0 }, { 48000, 0 } }) do
    local want = step[2] > 0 and { [V("L")] = step[2] } or {}
    expect(merged(hold(run, 5, { [I("iron-plate")] = step[1], [I("coal")] = 3 })), want, step[1] .. " plates")
  end
end

T["cracking"] = function(run)
  local function tanks(h, l) return { [F("heavy-oil")] = h, [F("light-oil")] = l, [F("petroleum-gas")] = 10000 } end
  local H, L = V("H"), V("L")
  for _, step in ipairs({
    { 10000, 10000, {} },
    { 25000, 10000, { [H] = 1 } },
    { 10000, 25000, { [H] = 1, [L] = 1 } },
    { 4000, 10000, { [L] = 1 } },
    { 10000, 4000, {} },
    { 10000, 19000, {} },
  }) do
    expect(merged(hold(run, 5, tanks(step[1], step[2]))), step[3], "heavy " .. step[1] .. ", light " .. step[2])
  end
end

T["plates-board"] = function(run)
  local _, _, ctx = hold(run, 5, { [I("iron-plate")] = 500, [I("copper-plate")] = 2345, [I("steel-plate")] = 321 })
  for _, v in ipairs({ 500, 2345, 321 }) do check(shows_value(ctx, v), "no show line has the value " .. v) end
  local text = labels(ctx)
  for _, item in ipairs({ "iron-plate", "copper-plate", "steel-plate" }) do
    check(text:find("[item=" .. item, 1, true), "no [item=" .. item .. "] icon in the labels")
  end
  check(#ctx.alerts > 0, "no alert with 500 iron plates")
  _, _, ctx = hold(run, 5, { [I("iron-plate")] = 1500, [I("copper-plate")] = 2345, [I("steel-plate")] = 321 })
  check(#ctx.alerts == 0, "an alert with 1500 iron plates")
end

T["top-up"] = function(run)
  local r, g = hold(run, 5, { [I("inserter")] = 50, [I("fast-inserter")] = 100, [I("transport-belt")] = 500, [I("coal")] = 7 })
  expect(g, { [I("inserter")] = 150 }, "green output")
  expect(r, {}, "red output")
  r, g = hold(run, 5, { [I("coal")] = 7 })
  expect(g, { [I("inserter")] = 200, [I("fast-inserter")] = 100, [I("transport-belt")] = 400 }, "green output, empty chest")
end

T["clock"] = function(run)
  local pulses = {}
  for tick = 0, 5399 do
    local out = merged(run())
    if next(out) then
      expect(out, { [V("P")] = 1 }, "tick " .. tick)
      pulses[#pulses + 1] = tick
    end
  end
  check(#pulses >= 2, "only " .. #pulses .. " pulses in 90 s")
  for i = 2, #pulses do
    check(pulses[i] - pulses[i - 1] == 1800, "pulses at ticks " .. pulses[i - 1] .. " and " .. pulses[i] .. ", not 1800 apart")
  end
end

T["arrivals"] = function(run)
  local function C(n) return n > 0 and { [V("C")] = n } or {} end
  local R = { [V("R")] = 1 }
  expect(merged(hold(run, 5, {})), C(0), "empty station")
  expect(merged(hold(run, 10, { [V("T")] = 123 })), C(1), "first train stopped")
  expect(merged(hold(run, 10, {})), C(1), "first train left")
  expect(merged(hold(run, 10, { [V("T")] = 456 })), C(2), "second train")
  expect(merged(hold(run, 5, { [V("T")] = 456 }, R)), C(0), "reset on R")
  expect(merged(hold(run, 5, { [V("T")] = 456 })), C(0), "after the reset, same train still there")
  hold(run, 5, {})
  expect(merged(hold(run, 5, { [V("T")] = 789 })), C(1), "third train")
end

T["debounce"] = function(run)
  local A = { [V("A")] = 1 }
  local D = { [V("D")] = 1 }
  expect(merged(hold(run, 10, {})), {}, "A off")
  expect(merged(hold(run, 280, A)), {}, "A on for 4.7 s")
  expect(merged(hold(run, 30, A)), D, "A on for 5.2 s")
  expect(merged(hold(run, 2, {})), {}, "A back to 0")
  hold(run, 200, A)
  hold(run, 1, {})
  expect(merged(hold(run, 200, A)), {}, "a 1-tick break restarts the 5 s")
  expect(merged(hold(run, 120, A)), D, "5 s after the break")
end

T["most-needed"] = function(run)
  local function chest(i, c, s) return { [I("iron-plate")] = i, [I("copper-plate")] = c, [I("steel-plate")] = s, [I("coal")] = 999 } end
  expect(merged(hold(run, 5, chest(100, 350, 100))), { [I("iron-plate")] = 1 }, "iron 75% short")
  expect(merged(hold(run, 5, chest(400, 100, 90))), { [I("copper-plate")] = 1 }, "copper 75% short, steel 10%")
  expect(merged(hold(run, 5, chest(500, 400, 20))), { [I("steel-plate")] = 1 }, "only steel short")
  expect(merged(hold(run, 5, chest(400, 500, 100))), {}, "all at target")
end

T["legendary-board"] = function(run)
  local _, _, ctx = hold(run, 5, {
    [I("speed-module-3", "legendary")] = 4, [I("quality-module-3", "legendary")] = 2,
    [I("iron-plate", "legendary")] = 10, [I("iron-plate")] = 500, [I("speed-module-3")] = 7,
    [I("speed-module-3", "epic")] = 3,
  })
  check(shows_value(ctx, 16), "no show line with the legendary total, 16")
  check(shows_value(ctx, 4), "no show line with 4 legendary speed module 3")
  check(shows_value(ctx, 2), "no show line with 2 legendary quality module 3")
end

T["drain-rate"] = function(run)
  local n = 100000
  local r, g, ctx
  for _ = 1, 600 do r, g, ctx = run({ [I("electronic-circuit")] = n }) end
  local still = merged(r, g)[V("R")] or 0
  check(math.abs(still) <= 1, "R is " .. still .. " while the chest is unchanged")
  for _ = 1, 4000 do
    n = n - 1
    r, g, ctx = run({ [I("electronic-circuit")] = n })
  end
  local R = merged(r, g)[V("R")] or 0
  check(math.abs(R - 3600) <= 72, "R is " .. R .. " while draining 3,600 a minute")
  check(shows_value(ctx, 3600, 72), "no show line near 3,600")
end

T["asteroids"] = function(run)
  local M, C, O = I("metallic-asteroid-chunk"), I("carbonic-asteroid-chunk"), I("oxide-asteroid-chunk")
  expect(merged(hold(run, 5, { [M] = 100, [C] = 600, [I("iron-plate")] = 50 })), { [M] = 1, [O] = 1 }, "metallic 100, carbonic 600, oxide 0")
  expect(merged(hold(run, 5, { [M] = 500, [C] = 499, [O] = 2000 })), { [C] = 1 }, "metallic 500, carbonic 499, oxide 2000")
end

T["chest-full"] = function(run)
  local W = { [V("W")] = 1 }
  local r, g, ctx = hold(run, 5, { [I("iron-plate")] = 4000 })
  expect(merged(r, g), {}, "40 of 48 slots")
  check(#ctx.alerts == 0, "a warning at 40 of 48 slots")
  r, g, ctx = hold(run, 5, { [I("iron-plate")] = 4400 })
  expect(merged(r, g), W, "44 of 48 slots")
  check(#ctx.alerts > 0, "no warning at 44 of 48 slots")
  r, g, ctx = hold(run, 5, { [I("iron-plate")] = 3001, [I("coal")] = 650 })
  expect(merged(r, g), W, "31 slots of plates and 13 of coal")
end

T["power-alarm"] = function(run)
  local X = { [V("X")] = 1 }
  local function A(n) return { [V("A")] = n } end
  local r, g, ctx = hold(run, 1780, A(5))
  expect(merged(r, g), {}, "5% for 29.7 s")
  check(#ctx.alerts == 0, "alert before 30 s")
  r, g, ctx = hold(run, 40, A(5))
  expect(merged(r, g), X, "5% for 30.3 s")
  check(#ctx.alerts > 0, "no alert after 30 s")
  r, g, ctx = hold(run, 2, A(10))
  expect(merged(r, g), {}, "back at 10%")
  check(#ctx.alerts == 0, "alert at 10%")
end

T["toggle"] = function(run)
  local B = { [V("B")] = 1 }
  local O = { [V("O")] = 1 }
  expect(merged(hold(run, 5, nil, {})), {}, "starts off")
  expect(merged(hold(run, 20, nil, B)), O, "first press, held")
  expect(merged(hold(run, 10, nil, {})), O, "released: stays on")
  expect(merged(hold(run, 20, nil, B)), {}, "second press, held")
  expect(merged(hold(run, 10, nil, {})), {}, "released: stays off")
  expect(merged(hold(run, 3, nil, B)), O, "third press")
end

local M = {}

function M.evaluate(id, source, board)
  local test = T[id]
  if not test then return false, "no behaviour test for " .. id end
  local prog, err = compiler.compile(source, mock, board and { board = true } or nil)
  if not prog then
    return false, (("does not compile against the mock: " .. compiler.format_error(err)):gsub("[\128-\255]", "?"))
  end
  local ok, msg = pcall(test, runner(prog))
  if ok then return true end
  return false, (tostring(msg):gsub("[\128-\255]", "?"))  -- a cut-off UTF-8 character would break the caller
end

M.ids = {}
for id in pairs(T) do M.ids[#M.ids + 1] = id end
table.sort(M.ids)

return M
