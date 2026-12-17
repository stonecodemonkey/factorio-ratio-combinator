-- Compiling and running each combinator's Ratio program (spec 2.2, 2.7, 3.4).
local wires = require("ratio/wires")
local compiler = require("ratio/compiler")
local runtime = require("ratio/runtime")
local resolver = require("ratio/resolver")
local space = require("ratio/space")
local trains = require("ratio/trains")
local game_alerts = require("ratio/game_alerts")
local wagon_reader = require("ratio/wagon_reader")
local daylight = require("ratio/daylight")

local M = {}

-- Output writes and skipped runs since load, for /ratio-loadtest.
M.writes = 0
M.skipped = 0

-- unit_number -> { source, prog, err }. Compiled programs are functions, which
-- storage cannot hold, so this cache is rebuilt after every load (spec 3.4).
local cache = {}

local BOARD_OPTS = { board = true }

-- The compiler options for a record: a billboard refuses out (spec 14.3).
function M.compile_opts(rec)
  return rec.kind == "board" and BOARD_OPTS or nil
end

-- Compile the record's source if it changed. Keeps mem cells whose name and
-- type are unchanged and drops the rest (spec 2.5).
function M.compiled(unit, rec)
  local c = cache[unit]
  if c and c.source == rec.source then return c end
  local prog, err = compiler.compile(rec.source or "", resolver, M.compile_opts(rec))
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

-- Signal key strings, cached by type, name and quality: building them by
-- concatenation for every input signal every tick is a hot spot (milestone 7).
local KEY = {}
local function key_of(id)
  local t, name, q = id.type or "item", id.name, id.quality or "normal"
  local a = KEY[t]
  if not a then a = {}; KEY[t] = a end
  local b = a[name]
  if not b then b = {}; a[name] = b end
  local k = b[q]
  if not k then
    k = t .. "/" .. name .. "/" .. q
    b[q] = k
  end
  return k
end

-- SignalIDs for get_signal, cached by key.
local SIGID = {}
local function sigid(key)
  local s = SIGID[key]
  if not s then
    local t, name, q = runtime.parse(key)
    s = { type = t, name = name, quality = q }
    SIGID[key] = s
  end
  return s
end

-- The connectors a program reads: a combinator's input connector, or a billboard's one
-- circuit connector (a lamp's; spec 14.3).
local W = defines.wire_connector_id
local HOST_IN = { red = W.combinator_input_red, green = W.combinator_input_green }
local BOARD_IN = { red = W.circuit_red, green = W.circuit_green }
local function inputs(rec)
  return rec.kind == "board" and BOARD_IN or HOST_IN
end
M.inputs = inputs

-- Only the signals the program indexes with literals (compiler read_red /
-- read_green): one get_signal each instead of the whole wire (milestone 7).
local function read_keys(host, id, keys, ctx)
  local map = {}
  for i = 1, #keys do
    local k = keys[i]
    local v = host.get_signal(sigid(k), id)
    if v and v ~= 0 then map[k] = v end
  end
  ctx.ops = ctx.ops + #keys
  return map
end

local function read(host, id, ctx)
  local arr = host.get_signals(id) or {}
  local map = {}
  for i = 1, #arr do
    local s = arr[i]
    map[key_of(s.signal)] = s.count
  end
  ctx.ops = ctx.ops + #arr
  return map
end

local function same_keys(a, b)
  local n = 0
  for k in pairs(a) do
    if b[k] == nil then return false end
    n = n + 1
  end
  for _ in pairs(b) do n = n - 1 end
  return n == 0
end

-- Write one colour's output to its helper. When only values changed, set
-- just those slots; otherwise rewrite the sections and remember where each
-- signal sits (milestone 7).
local function write_output(rec, colour, helper, map)
  local last = rec.last_out[colour]
  rec.slot_of = rec.slot_of or {}
  local slots = rec.slot_of[colour]
  if last and slots and same_keys(last, map) then
    for k, v in pairs(map) do
      if last[k] ~= v then
        wires.set_slot(helper, slots[k], sigid(k), v)
        M.writes = M.writes + 1
      end
    end
  else
    local signals, keys = runtime.emit_signals(map)
    wires.write(helper, signals)
    M.writes = M.writes + 1
    slots = {}
    for i, k in ipairs(keys) do slots[k] = i end
    rec.slot_of[colour] = slots
  end
  rec.last_out[colour] = map
end

-- The rocket silo wired directly to the input connector (spec 7.6).
local SILO_RECHECK = 60

local function find_silo(host, ids)
  for _, id in ipairs({ ids.red, ids.green }) do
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
      s = find_silo(host, inputs(rec))
      rec.silo, rec.silo_tick = s, tick
    end
    if not (s and s.valid) then return false end
    if field == "exists" then return true end
    return s.rocket_silo_status == defines.rocket_silo_status.rocket_ready
  end
end

-- Spec 17: the chests wired directly to the input, and the spoil tick of
-- every stack in them. The slots are walked at most once a second (a 48-slot
-- steel chest costs about 12 us) and kept in rec.spoil_snap; each query then
-- counts the stacks due within its window.
local SPOIL_RECHECK = 60
local SPOIL_TYPES = { container = true, ["logistic-container"] = true }

local function find_containers(host, ids)
  local found, seen = {}, {}
  for _, id in ipairs({ ids.red, ids.green }) do
    local conn = host.get_wire_connector(id, false)
    if conn then
      for _, c in pairs(conn.real_connections) do
        local owner = c.target and c.target.owner
        if owner and owner.valid and SPOIL_TYPES[owner.type] and not seen[owner.unit_number] then
          seen[owner.unit_number] = true
          found[#found + 1] = owner
        end
      end
    end
  end
  return found
end

local function spoiling_reader(rec, host)
  return function(within)
    local tick = game.tick
    local snap, walked = rec.spoil_snap, 0
    if not snap or tick - snap.tick >= SPOIL_RECHECK then
      snap = { tick = tick, stacks = {} }
      for _, chest in ipairs(find_containers(host, inputs(rec))) do
        local inv = chest.get_inventory(defines.inventory.chest)
        if inv then
          for i = 1, #inv do
            local st = inv[i]
            if st.valid_for_read then
              local due = st.spoil_tick
              if due > 0 then
                snap.stacks[#snap.stacks + 1] = { "item/" .. st.name .. "/" .. st.quality.name, due, st.count }
              end
            end
          end
          walked = walked + #inv
        end
      end
      rec.spoil_snap = snap
    end
    local out = {}
    for _, s in ipairs(snap.stacks) do
      if s[2] - tick <= within then out[s[1]] = (out[s[1]] or 0) + s[3] end
    end
    return out, walked + #snap.stacks
  end
end

-- Spec 18: the wagon reader wired directly to the input, looked up once a
-- second like the silo. Each tick the wagon over it is found once (about
-- 2 us), and its contents are read once, the first time a run asks.
local WAGON_RECHECK = 60

local function find_readers(host, ids)
  local found, seen = nil, {}
  local n = 0
  for _, id in ipairs({ ids.red, ids.green }) do
    local conn = host.get_wire_connector(id, false)
    if conn then
      for _, c in pairs(conn.real_connections) do
        local owner = c.target and c.target.owner
        if owner and owner.valid and owner.name == wagon_reader.NAME and not seen[owner.unit_number] then
          seen[owner.unit_number] = true
          n = n + 1
          found = owner
        end
      end
    end
  end
  return found, n
end

local function wagon_contents(w)
  local out, n = {}, 0
  if w.type == "fluid-wagon" then
    for name, amount in pairs(w.get_fluid_contents()) do
      local v = math.floor(amount)
      if v ~= 0 then
        out["fluid/" .. name .. "/normal"] = v
        n = n + 1
      end
    end
    return out, n
  end
  local inv = w.get_inventory(defines.inventory.cargo_wagon)
  if not inv then return out, 0 end
  for _, it in ipairs(inv.get_contents()) do
    local key = "item/" .. it.name .. "/" .. (it.quality or "normal")
    out[key] = (out[key] or 0) + it.count
    n = n + 1
  end
  return out, n
end

local function fluid_total(w)
  local t = 0
  for _, amount in pairs(w.get_fluid_contents()) do t = t + amount end
  return t
end

local function wagon_reader_fn(rec, host)
  local memo_tick, memo
  return function(field)
    local tick = game.tick
    local r = rec.wagon_reader
    if not rec.wagon_reader_tick or tick - rec.wagon_reader_tick >= WAGON_RECHECK or (r and not r.valid) then
      local n
      r, n = find_readers(host, inputs(rec))
      rec.wagon_reader, rec.wagon_reader_many, rec.wagon_reader_tick = r, n > 1, tick
    end
    local many = rec.wagon_reader_many
    if many or not (r and r.valid) then return nil, 0, many end
    if memo_tick ~= tick then
      memo_tick, memo = tick, { wagon = wagon_reader.wagon_over(r) }
    end
    local w = memo.wagon
    if not (w and w.valid) then return nil, 0 end
    if field == "exists" then return true end
    if field == "contents" then
      if not memo.contents then memo.contents, memo.n = wagon_contents(w) end
      return memo.contents, memo.n
    end
    local fluid = w.type == "fluid-wagon"
    if field == "fluid" then return fluid end
    if field == "place" or field == "cars" then
      local cars = w.train.carriages
      if field == "cars" then return #cars end
      for i, c in ipairs(cars) do
        if c == w then return i end
      end
      return 0
    end
    if field == "at_station" then return w.train.state == defines.train_state.wait_station end
    if fluid then
      local cap = w.prototype.fluid_capacity or 0
      if field == "size" then return cap end
      return math.max(0, math.floor(cap - fluid_total(w)))
    end
    local inv = w.get_inventory(defines.inventory.cargo_wagon)
    if not inv then return 0 end
    if field == "size" then return inv.get_bar() - 1 end
    return inv.count_empty_stacks(false, false)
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

-- logistics.contents. A big network holds hundreds of item kinds, and reading
-- them all is far dearer than its ops show (a Gleba base lost 9 ms a tick to it,
-- Dec 15, 2026). So:
-- - A program that only names items (logistics.contents[#spoilage]) asks for
--   those counts alone, as a wire read only with literals is read signal by signal.
-- - A full read happens at most once a tick for each network, and every
--   combinator in that network shares it. All programs run in one on_tick loop
--   and none of them changes a network, so each sees the same counts it would
--   have read itself. Bundles are never changed in place, so sharing is safe.
-- The cache lives outside storage: after a load it is simply read again.
local full_cache = { tick = -1, nets = {} }
local function full_contents(net)
  local tick = game.tick
  if full_cache.tick ~= tick then
    full_cache.tick = tick
    full_cache.nets = {}
  end
  local id = net.network_id
  local hit = full_cache.nets[id]
  if not hit then
    local b, n = {}, 0
    for _, c in ipairs(net.get_contents()) do
      local k = key_of({ type = "item", name = c.name, quality = c.quality })
      if not b[k] then n = n + 1 end
      b[k] = (b[k] or 0) + c.count
    end
    hit = { b = b, n = n }
    full_cache.nets[id] = hit
  end
  return hit.b, hit.n
end

-- Item specs for get_item_count, cached by key; nil for a key that is not an item.
local ITEMQ = {}
local function item_spec(key)
  local s = ITEMQ[key]
  if s == nil then
    local t, name, q = runtime.parse(key)
    s = (t == "item") and { name = name, quality = q } or false
    ITEMQ[key] = s
  end
  return s or nil
end

-- Named reads are shared the same way: each item's count is asked for at most once a
-- tick for each network, and every combinator naming it gets that count (a Gleba base
-- asked for yumako mash 38 times a tick, Dec 16, 2026).
local named_cache = { tick = -1, nets = {} }
local function named_contents(net, keys)
  local tick = game.tick
  if named_cache.tick ~= tick then
    named_cache.tick = tick
    named_cache.nets = {}
  end
  local id = net.network_id
  local counts = named_cache.nets[id]
  if not counts then
    counts = {}
    named_cache.nets[id] = counts
  end
  local b = {}
  for i = 1, #keys do
    local k = keys[i]
    local v = counts[k]
    if v == nil then
      local spec = item_spec(k)
      v = spec and net.get_item_count(spec) or 0
      counts[k] = v
    end
    if v ~= 0 then b[k] = v end
  end
  return b, #keys
end

local function logistics_reader(rec, host, how)
  local memo_tick, memo_b, memo_n
  return function(field)
    local net = network(rec, host)
    if field == "exists" then return net ~= nil end
    if not net then return nil end
    if field == "robots" then return net.all_logistic_robots end
    if field == "idle_robots" then return net.available_logistic_robots end
    if field == "contents" then
      -- Read once per run, however often the program uses it.
      local tick = game.tick
      if memo_tick ~= tick then
        if type(how) == "table" then
          memo_b, memo_n = named_contents(net, how)
        else
          memo_b, memo_n = full_contents(net)
        end
        memo_tick = tick
      end
      return memo_b, memo_n
    end
  end
end

-- The trains record for this combinator's surface and force (ratio/trains.lua).
local function trains_reader(host)
  return function(field, group)
    return trains.read(host.surface, host.force, field, group)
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
    if not (s and s.valid) then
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
  local v, at
  return function(field)
    local t = game.tick
    if at ~= t then v, at = space.read(host.surface), t end
    return v[field]
  end
end

local function daylight_reader(host)
  return function(field) return daylight.read(host.surface)[field] end
end

local function seed_for(unit)
  local s = (unit * 2654435761 + 12345) % 4294967296
  if s < 1000 then s = s + 1000 end -- seeds 0-341 all behave alike (LuaRandomGenerator docs)
  return s
end

local COLOURS = { "red", "green" }

-- One wire, as the compiler says the program reads it.
local function read_wire(host, id, how, ctx)
  if how == "full" then return read(host, id, ctx) end
  local ok, map = pcall(read_keys, host, id, how, ctx)
  if ok then return map end
  -- get_signal failed (no network on the connector): read the whole wire.
  local full = read(host, id, ctx)
  map = {}
  for _, k in ipairs(how) do map[k] = full[k] end
  return map
end

-- Run one combinator for this tick. Returns the ops it used.
-- A pure program whose input wires did not change since its last run would
-- compute the same outputs, shows and alerts: skip it. get_signals_changed
-- may say true when nothing changed (wires added, networks merged), never
-- false when something did. An open editor always runs, for live values,
-- and so does a combinator whose helper was just replaced (last_out reset).
local function can_skip(rec, p, host, tick, unit)
  if not p.pure or not rec.last_run or rec.last_run_source ~= rec.source then return false end
  if rec.status ~= "ok" and rec.status ~= "warn" then return false end
  if rec.kind ~= "board" and not (rec.last_out.red and rec.last_out.green) then return false end
  if storage.watched and storage.watched[unit] then return false end
  local since = rec.last_run - 1
  local ids = inputs(rec)
  if p.read_red and host.get_signals_changed(ids.red, since) ~= false then return false end
  if p.read_green and host.get_signals_changed(ids.green, since) ~= false then return false end
  return true
end

-- /ratio-probe cost sets this to time a run's phases (setup, inputs, program, commit,
-- outputs); nil otherwise, and then each check below is one nil test.
M.timer = nil

function M.run(rec, unit, budget, tick)
  local T = M.timer
  if T then T.begin(rec, unit) end
  local c = M.compiled(unit, rec)
  if not c.prog then
    rec.status = "error"
    rec.error = c.err
    if rec.game_alert then game_alerts.stop(rec, unit) end
    if T then T.done() end
    return 0
  end
  rec.error = nil

  local host = rec.entity
  local p = c.prog
  tick = tick or game.tick
  if can_skip(rec, p, host, tick, unit) then
    M.skipped = M.skipped + 1
    if T then T.done(true) end
    return 0
  end
  -- The functions a run calls into the game, made once per compiled program:
  -- building them every run was a large share of the garbage (milestone 7).
  local fns = c.fns
  if not fns then
    fns = {
      rand = function(n)
        if not rec.rng then rec.rng = game.create_random_generator(seed_for(unit)) end
        return rec.rng(1, n)
      end,
      silo = p.uses_silo and silo_reader(rec, host) or nil,
      logistics = p.uses_logistics and logistics_reader(rec, host, p.read_logistics) or nil,
      flow = p.uses_flow and flow_reader(host) or nil,
      best_quality = p.uses_best_quality and best_quality_reader(rec, host) or nil,
      space = p.uses_space and space_reader(host) or nil,
      trains = p.uses_trains and trains_reader(host) or nil,
      spoiling = p.uses_spoiling and spoiling_reader(rec, host) or nil,
      wagon = p.uses_wagon and wagon_reader_fn(rec, host) or nil,
      daylight = p.uses_daylight and daylight_reader(host) or nil,
    }
    c.fns = fns
  end
  local ctx = {
    ops = 0, budget = budget, tick = tick, state = rec.mem, unit = unit,
    shows = {}, alerts = {}, warn = false,
    watch = (storage.watched and storage.watched[unit]) and {} or nil,
    rand = fns.rand, silo = fns.silo, logistics = fns.logistics, flow = fns.flow,
    best_quality = fns.best_quality, space = fns.space, trains = fns.trains, spoiling = fns.spoiling,
    wagon = fns.wagon, daylight = fns.daylight,
  }
  -- Temporal and every-block state belongs to one version of the source: an
  -- edit starts it afresh (spec 2.5). The compile cache is rebuilt after every
  -- load, so the check compares with the source the state was made for.
  if rec.hidden == nil or rec.state_source ~= rec.source then
    M.reset_state(rec)
    rec.state_source = rec.source
  end
  runtime.prepare_state(ctx, rec.hidden, rec.held)
  if T then T.mark(2) end

  -- Inputs (spec 8.3: reading costs the signals read). A wire the program
  -- never reads is skipped, a wire it only indexes with literals is read
  -- signal by signal, and a program that reads inputs only inside every
  -- blocks reads them only on the runs where a block fires.
  local need = true
  if p.inputs_in_every_only then
    need = false
    for b, period in ipairs(p.periods) do
      if runtime.fire(ctx, b, period) then
        need = true
        break
      end
    end
  end
  local ids = inputs(rec)
  ctx.red = (need and p.read_red) and read_wire(host, ids.red, p.read_red, ctx) or {}
  ctx.green = (need and p.read_green) and read_wire(host, ids.green, p.read_green, ctx) or {}

  if T then T.mark(3) end
  local committed = c.prog.run(ctx)
  if T then T.mark(4) end
  rec.last_ops = ctx.ops
  rec.last_run, rec.last_run_source = tick, rec.source
  if ctx.watch and #ctx.watch > 0 then rec.watch, rec.watch_source = ctx.watch, rec.source end
  if not committed then
    rec.status = "over_budget" -- outputs and state hold (spec 2.8)
    if T then T.done() end
    return ctx.ops
  end
  runtime.commit_state(ctx, rec.hidden, rec.held)
  rec.status = (ctx.warn or #ctx.alerts > 0) and "warn" or "ok"
  rec.shows = ctx.shows
  rec.alerts = ctx.alerts
  if rec.game_alerts or rec.game_alert then game_alerts.update(rec, unit, tick, ctx.alerts) end

  -- A billboard has no output wires (spec 14.3).
  if rec.kind == "board" then
    if T then T.done() end
    return ctx.ops
  end
  if T then T.mark(5) end
  for i = 1, 2 do
    local colour = COLOURS[i]
    local out = i == 1 and ctx.out_red or ctx.out_green
    if not runtime.emit_same(out, rec.last_out[colour]) then
      local helper = rec["out_" .. colour]
      if helper and helper.valid then write_output(rec, colour, helper, runtime.emit_map(out)) end
    end
  end
  if T then T.done() end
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

-- For the tests.
M._named_contents = named_contents

return M
