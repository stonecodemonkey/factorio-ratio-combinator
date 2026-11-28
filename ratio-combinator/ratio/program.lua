-- Compiling and running each combinator's Ratio program (spec 2.2, 2.7, 3.4).
local wires = require("ratio/wires")
local compiler = require("ratio/compiler")
local runtime = require("ratio/runtime")
local resolver = require("ratio/resolver")

local M = {}

-- unit_number -> { source, prog, err }. Compiled programs are functions, which
-- storage cannot hold, so this cache is rebuilt after every load (spec 3.4).
local cache = {}

local function same(a, b)
  if not a then return false end
  for k, v in pairs(a) do
    if b[k] ~= v then return false end
  end
  for k in pairs(b) do
    if a[k] == nil then return false end
  end
  return true
end

-- Compile the record's source if it changed. Keeps mem cells whose name and
-- type are unchanged and drops the rest (spec 2.5).
function M.compiled(unit, rec)
  local c = cache[unit]
  if c and c.source == rec.source then return c end
  local prog, err = compiler.compile(rec.source or "", resolver)
  c = { source = rec.source, prog = prog, err = compiler.format_error(err) }
  cache[unit] = c
  rec.mem = rec.mem or {}
  if prog then
    local old = rec.mem_sigs or {}
    for name in pairs(rec.mem) do
      if prog.mem_sigs[name] == nil or prog.mem_sigs[name] ~= old[name] then rec.mem[name] = nil end
    end
    rec.mem_sigs = prog.mem_sigs
  end
  return c
end

function M.forget(unit)
  cache[unit] = nil
end

local function read(host, colour, ctx)
  local arr = wires.read(host, colour)
  local map = {}
  for i = 1, #arr do
    local s = arr[i]
    map[wires.key(s.signal)] = s.count
  end
  ctx.ops = ctx.ops + #arr
  return map
end

local function seed_for(unit)
  local s = (unit * 2654435761 + 12345) % 4294967296
  if s < 1000 then s = s + 1000 end -- seeds 0-341 all behave alike (LuaRandomGenerator docs)
  return s
end

-- Run one combinator for this tick. Returns the ops it used.
function M.run(rec, unit, budget)
  local c = M.compiled(unit, rec)
  if not c.prog then
    rec.status = "error"
    rec.error = c.err
    return 0
  end
  rec.error = nil

  local host = rec.entity
  local ctx = {
    ops = 0, budget = budget, tick = game.tick, state = rec.mem,
    shows = {}, alerts = {}, warn = false,
    watch = (storage.watched and storage.watched[unit]) and {} or nil,
  }
  ctx.red = read(host, "red", ctx)
  ctx.green = read(host, "green", ctx)
  ctx.rand = function(n)
    if not rec.rng then rec.rng = game.create_random_generator(seed_for(unit)) end
    return rec.rng(1, n)
  end

  local committed = c.prog.run(ctx)
  rec.last_ops = ctx.ops
  if ctx.watch and #ctx.watch > 0 then rec.watch = ctx.watch end
  if not committed then
    rec.status = "over_budget" -- outputs and state hold (spec 2.8)
    return ctx.ops
  end
  rec.status = (ctx.warn or #ctx.alerts > 0) and "warn" or "ok"
  rec.shows = ctx.shows
  rec.alerts = ctx.alerts

  for _, colour in ipairs({ "red", "green" }) do
    local signals, map = runtime.emit(colour == "red" and ctx.out_red or ctx.out_green)
    if not same(rec.last_out[colour], map) then
      local helper = rec["out_" .. colour]
      if helper and helper.valid then
        wires.write(helper, signals)
        rec.last_out[colour] = map
      end
    end
  end
  return ctx.ops
end

-- The compiled program for an editor's live-values panel, or nil.
function M.program(unit)
  local c = cache[unit]
  return c and c.prog
end

function M.estimate(unit)
  local c = cache[unit]
  return c and c.prog and c.prog.estimate
end

return M
