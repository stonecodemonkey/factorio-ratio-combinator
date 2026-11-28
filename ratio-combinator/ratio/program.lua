-- Compiling and running each combinator's Ratio program (spec 2.2, 2.7, 3.4).
local wires = require("ratio/wires")
local compiler = require("ratio/compiler")
local runtime = require("ratio/runtime")
local resolver = require("ratio/resolver")
local space = require("ratio/space")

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

function M.reset_state(rec)
  rec.hidden = {}
  rec.held = {}
  rec.state_source = nil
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

-- The rocket silo wired directly to the input connector (spec 7.6).
local INPUTS = { defines.wire_connector_id.combinator_input_red, defines.wire_connector_id.combinator_input_green }
local SILO_RECHECK = 60

local function find_silo(host)
  for _, id in ipairs(INPUTS) do
    local conn = host.get_wire_connector(id, false)
    if conn then
      for _, c in pairs(conn.real_connections) do
        local owner = c.target and c.target.owner
        if owner and owner.valid and owner.type == "rocket-silo" then return owner end
      end
    end
  end
end

local function silo_reader(rec, host)
  return function(field)
    local tick = game.tick
    local s = rec.silo
    if not rec.silo_tick or tick - rec.silo_tick >= SILO_RECHECK or (s and not s.valid) then
      s = find_silo(host)
      rec.silo, rec.silo_tick = s, tick
    end
    if not (s and s.valid) then return false end
    if field == "exists" then return true end
    return s.rocket_silo_status == defines.rocket_silo_status.rocket_ready
  end
end

-- The logistic network covering the combinator, looked up once a second (spec 7.2).
local NETWORK_RECHECK = 60
local function network(rec, host)
  local tick = game.tick
  local net = rec.net
  if not rec.net_tick or tick - rec.net_tick >= NETWORK_RECHECK or (net and not net.valid) then
    net = host.surface.find_logistic_network_by_position(host.position, host.force)
    rec.net, rec.net_tick = net, tick
  end
  if net and net.valid then return net end
end

local function logistics_reader(rec, host)
  return function(field)
    local net = network(rec, host)
    if field == "exists" then return net ~= nil end
    if not net then return nil end
    if field == "robots" then return net.all_logistic_robots end
    if field == "idle_robots" then return net.available_logistic_robots end
    if field == "contents" then
      local b = {}
      for _, c in ipairs(net.get_contents()) do
        local k = "item/" .. c.name .. "/" .. (c.quality or "normal")
        b[k] = (b[k] or 0) + c.count
      end
      return b
    end
  end
end

-- Production statistics of this surface, per tick (spec 7.4). get_flow_count
-- with one_minute precision gives a per-minute value for items and fluids.
local function flow_reader(host)
  local stats = {}
  return function(key, category)
    local t, name, q = runtime.parse(key)
    if t ~= "item" and t ~= "fluid" then return 0 end
    local s = stats[t]
    if not s then
      if t == "item" then
        s = host.force.get_item_production_statistics(host.surface)
      else
        s = host.force.get_fluid_production_statistics(host.surface)
      end
      stats[t] = s
    end
    local id = t == "item" and { name = name, quality = q } or name
    local ok, v = pcall(s.get_flow_count, {
      name = id, category = category, precision_index = defines.flow_precision_index.one_minute,
    })
    if not ok or type(v) ~= "number" then return 0 end
    return v / 3600
  end
end

-- The highest quality the force has unlocked, checked once a second (spec 7.5).
local function best_quality_reader(rec, host)
  return function()
    local tick = game.tick
    if rec.bq and rec.bq_tick and tick - rec.bq_tick < 60 then return rec.bq end
    local best = "normal"
    local q = prototypes.quality["normal"]
    while q do
      if host.force.is_quality_unlocked(q) then best = q.name end
      q = q.next
    end
    rec.bq, rec.bq_tick = best, tick
    return best
  end
end

-- `here` and `platform` (spec 7.6), read once per run when first used.
local function space_reader(host)
  local v
  return function(field)
    if not v then v = space.read(host.surface) end
    return v[field]
  end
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
    ops = 0, budget = budget, tick = game.tick, state = rec.mem, unit = unit,
    shows = {}, alerts = {}, warn = false,
    watch = (storage.watched and storage.watched[unit]) and {} or nil,
  }
  -- Temporal and every-block state belongs to one version of the source: an
  -- edit starts it afresh (spec 2.5). The compile cache is rebuilt after every
  -- load, so the check compares with the source the state was made for.
  if rec.hidden == nil or rec.state_source ~= rec.source then
    M.reset_state(rec)
    rec.state_source = rec.source
  end
  runtime.prepare_state(ctx, rec.hidden, rec.held)
  ctx.red = read(host, "red", ctx)
  ctx.green = read(host, "green", ctx)
  ctx.rand = function(n)
    if not rec.rng then rec.rng = game.create_random_generator(seed_for(unit)) end
    return rec.rng(1, n)
  end
  local p = c.prog
  if p.uses_silo then ctx.silo = silo_reader(rec, host) end
  if p.uses_logistics then ctx.logistics = logistics_reader(rec, host) end
  if p.uses_flow then ctx.flow = flow_reader(host) end
  if p.uses_best_quality then ctx.best_quality = best_quality_reader(rec, host) end
  if p.uses_space then ctx.space = space_reader(host) end

  local committed = c.prog.run(ctx)
  rec.last_ops = ctx.ops
  if ctx.watch and #ctx.watch > 0 then rec.watch = ctx.watch end
  if not committed then
    rec.status = "over_budget" -- outputs and state hold (spec 2.8)
    return ctx.ops
  end
  runtime.commit_state(ctx, rec.hidden, rec.held)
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

function M.warnings(unit)
  local c = cache[unit]
  return (c and c.prog and c.prog.warnings) or {}
end

function M.estimate(unit)
  local c = cache[unit]
  return c and c.prog and c.prog.estimate
end

return M
