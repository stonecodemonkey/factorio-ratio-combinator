-- /ratio-selftest: builds a small rig next to the player and answers the
-- milestone 1 "test in game" questions from spec section 13.6.
-- Results go to chat, the log, and script-output/ratio-selftest.txt.
local entity = require("ratio/entity")
local wires = require("ratio/wires")

local M = {}

local W = defines.wire_connector_id
local COPY = "out red red_in\nout green green_in"
local SETTLE_TICKS = 10
local MEASURE_TICKS = 8
local BIG_TARGET = 1500

local function vsig(name) return { type = "virtual", name = name } end

local function find(signals, name)
  if not signals then return nil end
  for _, s in pairs(signals) do
    if s.signal.name == name then return s.count end
  end
end

local function count(signals)
  return signals and #signals or 0
end

local function status_name(e)
  if not (e and e.valid) then return "invalid" end
  local s = e.status
  if not s then return "none" end
  for k, v in pairs(defines.entity_status) do
    if v == s then return k end
  end
  return tostring(s)
end

local function wire(a, a_id, b, b_id)
  a.get_wire_connector(a_id, true).connect_to(b.get_wire_connector(b_id, true), false, defines.wire_origin.player)
end

local function place(t, name, x, y, raise)
  local e = t.surface.create_entity({
    name = name,
    position = { t.o.x + x, t.o.y + y },
    force = t.force,
    raise_built = raise or false,
    create_build_effect_smoke = false,
  })
  if not e then error("could not place " .. name .. " at offset (" .. x .. ", " .. y .. ")") end
  t.ents[#t.ents + 1] = e
  return e
end

-- Arithmetic combinator overflow cases: input signal, operation, constant, label.
local OPS = {
  { "signal-A", "+", 1, "A + 1          (A = 2147483647)" },
  { "signal-A", "*", 2, "A * 2" },
  { "signal-A", "/", 0, "A / 0" },
  { "signal-A", "%", 0, "A % 0" },
  { "signal-C", "-", 1, "C - 1          (C = -2147483648)" },
  { "signal-C", "/", -1, "C / -1" },
  { "signal-B", ">>", 1, "B >> 1         (B = -8)" },
  { "signal-A", "<<", 1, "A << 1" },
  { "signal-B", "<<", 33, "B << 33" },
  { "signal-A", "^", 2, "A ^ 2" },
}

local function big_signal_list()
  local qualities = {}
  for name, q in pairs(prototypes.quality) do
    local hidden = false
    pcall(function() hidden = q.hidden end)
    if not hidden then qualities[#qualities + 1] = name end
  end
  local list = {}
  for name, item in pairs(prototypes.item) do
    local hidden = false
    pcall(function() hidden = item.hidden end)
    if not hidden and not name:find("^parameter%-") then
      for _, q in ipairs(qualities) do
        list[#list + 1] = { signal = { type = "item", name = name, quality = q }, count = #list + 1 }
        if #list >= BIG_TARGET then return list end
      end
    end
  end
  return list
end

local function build_rig(t)
  -- Power for the vanilla combinators: two substations, each fed by an energy interface.
  -- Substations sit between rows 2 and 3; their 18 x 18 supply areas cover all three rows.
  for _, x in ipairs({ 6, 18 }) do
    place(t, "substation", x, 6)
    local eei = place(t, "electric-energy-interface", x, 12)
    pcall(function()
      eei.electric_buffer_size = 1e12
      eei.power_production = 1e9
      eei.energy = 1e12
    end)
  end

  -- Row 1, latency: S (script-driven source) -> Ratio R and vanilla V (each + 0).
  t.S = place(t, "constant-combinator", 0.5, 0.5)
  t.R = place(t, entity.HOST, 2.5, 0, true)
  entity.get(t.R).source = COPY
  entity.get(t.R).budget = 1e9 -- the rig measures the engine, not the op budget
  t.V = place(t, "arithmetic-combinator", 4.5, 0)
  t.PV = place(t, "constant-combinator", 6.5, 0.5) -- gives V's output its own network to read
  wire(t.S, W.circuit_red, t.R, W.combinator_input_red)
  wire(t.S, W.circuit_red, t.V, W.combinator_input_red)
  wire(t.V, W.combinator_output_red, t.PV, W.circuit_red)
  t.V.get_or_create_control_behavior().parameters = {
    first_signal = vsig("signal-each"),
    second_constant = 0,
    operation = "+",
    output_signal = vsig("signal-each"),
  }
  local s_cb = t.S.get_or_create_control_behavior()
  if s_cb.sections_count == 0 then s_cb.add_section() end

  -- Row 2, overflow: C feeds one vanilla arithmetic combinator per case.
  t.C = place(t, "constant-combinator", 0.5, 4.5)
  wires.write(t.C, {
    { signal = vsig("signal-A"), count = 2147483647 },
    { signal = vsig("signal-B"), count = -8 },
    { signal = vsig("signal-C"), count = -2147483648 },
  })
  t.ops = {}
  for i, op in ipairs(OPS) do
    local v = place(t, "arithmetic-combinator", 0.5 + 2 * i, 4)
    wire(t.C, W.circuit_red, v, W.combinator_input_red)
    v.get_or_create_control_behavior().parameters = {
      first_signal = vsig(op[1]),
      second_constant = op[3],
      operation = op[2],
      output_signal = vsig("signal-Z"),
    }
    t.ops[i] = v
  end

  -- Row 3, big output: BIG holds ~1500 signals -> Ratio R2 must spill across sections.
  t.BIG = place(t, "constant-combinator", 0.5, 8.5)
  local list = big_signal_list()
  t.big_written = #list
  local ok, err = pcall(wires.write, t.BIG, list)
  if not ok then t.errors[#t.errors + 1] = "writing the big source failed: " .. tostring(err) end
  t.R2 = place(t, entity.HOST, 2.5, 8, true)
  entity.get(t.R2).source = COPY
  entity.get(t.R2).budget = 1e9 -- copying ~1500 signals costs ~3000 ops, above the default budget
  wire(t.BIG, W.circuit_red, t.R2, W.combinator_input_red)

  -- Ghost with tags, revived by script: does the source arrive through the build event?
  local ghost = t.surface.create_entity({
    name = "entity-ghost",
    inner_name = entity.HOST,
    position = { t.o.x + 8.5, t.o.y + 8 },
    force = t.force,
    tags = { ratio_source = "selftest-tag" },
  })
  if ghost then
    local ok2, _, revived = pcall(ghost.revive, { raise_revive = true })
    if ok2 and revived then
      t.revived = revived
      t.ents[#t.ents + 1] = revived
    else
      t.errors[#t.errors + 1] = "ghost revive failed"
    end
  else
    t.errors[#t.errors + 1] = "could not place a ghost"
  end
end

function M.start(player, keep)
  if storage.selftest then
    player.print("[Ratio] A self-test is already running.")
    return
  end
  local surface = player.surface
  if surface.platform then
    player.print("[Ratio] Run the self-test on a planet, not on a space platform.")
    return
  end
  local o = { x = math.floor(player.position.x) + 3, y = math.floor(player.position.y) - 6 }
  local area = { { o.x - 1, o.y - 2 }, { o.x + 24, o.y + 17 } }
  if surface.count_entities_filtered({ area = area, type = "character", invert = true }) > 0 then
    player.print("[Ratio] Need an empty area about 25 x 19 tiles to your right. Move somewhere clear and try again.")
    return
  end

  local t = {
    player_index = player.index, keep = keep, surface = surface, force = player.force, o = o,
    ents = {}, rows = {}, errors = {}, phase = "settle", t0 = game.tick + SETTLE_TICKS,
  }
  storage.selftest = t
  local ok, err = pcall(build_rig, t)
  if not ok then
    player.print("[Ratio] Self-test setup failed: " .. tostring(err))
    M.cleanup(t)
    storage.selftest = nil
    return
  end
  player.print("[Ratio] Self-test rig built. Measuring for " .. (SETTLE_TICKS + MEASURE_TICKS) .. " ticks...")
end

function M.cleanup(t)
  for _, e in pairs(t.ents) do
    if e.valid then e.destroy() end
  end
end

local function first_nonzero(rows, field)
  for _, r in ipairs(rows) do
    if r[field] ~= 0 then return r.d end
  end
  return nil
end

local function finish(t)
  local L = {}
  local function add(s) L[#L + 1] = s end
  local versions = script.active_mods
  add("Ratio combinator self-test, game tick " .. game.tick)
  add("Factorio base " .. tostring(versions.base) .. ", space-age " .. tostring(versions["space-age"]) .. ", mod " .. tostring(versions["ratio-combinator"]))
  add("")

  add("== 1. Latency (spec 2.2) ==")
  add("Tick d=0: the script sets A=1 on source S with set_slot, before any program runs.")
  add("Columns are what each probe saw at the START of our on_tick handler on tick d.")
  add("  d  R.get_signals(in)  R in-network.signals  R output  vanilla V output")
  for _, r in ipairs(t.rows) do
    add(string.format("  %d  %17d  %20d  %8d  %16d", r.d, r.r_in, r.r_net, r.r_out, r.v_out))
  end
  local fi, fn, fo, fv = first_nonzero(t.rows, "r_in"), first_nonzero(t.rows, "r_net"),
    first_nonzero(t.rows, "r_out"), first_nonzero(t.rows, "v_out")
  add("First tick seen: R input (get_signals) d=" .. tostring(fi) .. ", R input (network.signals) d=" .. tostring(fn)
    .. ", R output d=" .. tostring(fo) .. ", vanilla output d=" .. tostring(fv))
  if fo and fv then
    add("RESULT latency: Ratio output appears " .. (fo - fv) .. " tick(s) after the vanilla combinator's (0 = same as vanilla).")
  else
    add("RESULT latency: inconclusive (a probe never saw the signal). Vanilla V status: " .. status_name(t.V))
  end
  add("RESULT set_slot on a constant combinator: " .. (fi and "works in this game" or "NO SIGNAL SEEN"))
  add("")

  add("== 2. Vanilla arithmetic overflow (spec 2.4, 2.8) ==")
  add("Power status of the first case combinator: " .. status_name(t.ops[1]))
  for i, op in ipairs(OPS) do
    local v = t.ops[i]
    local value = nil
    pcall(function() value = v.get_control_behavior().get_signal_last_tick(vsig("signal-Z")) end)
    add(string.format("  %-34s = %s", op[4], value == nil and "absent (0)" or tostring(value)))
  end
  add("")

  add("== 3. Output size and spilling (spec 2.4) ==")
  local max_count = "unavailable"
  pcall(function() max_count = tostring(prototypes.utility_constants.max_logistic_filter_count) end)
  add("utility_constants.max_logistic_filter_count = " .. max_count .. " (mod uses " .. wires.section_size() .. ")")
  local big_seen = count(t.BIG.get_signals(W.circuit_red))
  local r2_out = count(t.R2.get_signals(W.combinator_output_red))
  local rec2 = entity.get(t.R2)
  local sections = "?"
  if rec2 and rec2.out_red and rec2.out_red.valid then
    sections = tostring(rec2.out_red.get_control_behavior().sections_count)
  end
  add("Signals written to source BIG: " .. t.big_written .. ", seen on BIG's wire: " .. big_seen)
  add("Signals on R2's red output: " .. r2_out .. " (helper sections used: " .. sections .. ", status "
    .. tostring(rec2 and rec2.status) .. ", ops last tick " .. tostring(rec2 and rec2.last_ops) .. ")")
  add("RESULT spilling: " .. ((r2_out == big_seen and big_seen > 0) and "all signals copied" or "MISMATCH"))
  add("")

  add("== 4. Tags through a revived ghost (spec 3.3) ==")
  local rrec = t.revived and entity.get(t.revived)
  add("RESULT script_raised_revive tags: " .. (rrec and rrec.source == "selftest-tag" and "source arrived" or
    ("NOT received (record " .. (rrec and ("source='" .. tostring(rrec.source) .. "'") or "missing") .. ")")))
  add("")

  add("== 5. Lua environment (spec 3.5) ==")
  add("RESULT pcall: " .. type(pcall) .. ", load: " .. type(load) .. ", xpcall: " .. type(xpcall))
  add("")

  add("== Errors ==")
  if #t.errors == 0 then add("none") else for _, e in ipairs(t.errors) do add(e) end end

  local text = table.concat(L, "\n")
  log("\n" .. text)
  local written = pcall(function() helpers.write_file("ratio-selftest.txt", text, false) end)
  local player = game.get_player(t.player_index)
  if player then
    for _, line in ipairs(L) do
      if line:find("^RESULT") then player.print("[Ratio] " .. line) end
    end
    player.print("[Ratio] Full report " .. (written and "written to script-output/ratio-selftest.txt" or "in factorio-current.log"))
  end

  if not t.keep then M.cleanup(t) end
  storage.selftest = nil
end

-- Called at the start of every on_tick, before any program runs.
function M.before(tick)
  local t = storage.selftest
  if not t then return end
  if t.phase == "settle" then
    if tick < t.t0 then return end
    t.phase = "measure"
  end
  local d = tick - t.t0
  t.rows[#t.rows + 1] = {
    d = d,
    r_in = find(t.R.get_signals(W.combinator_input_red), "signal-A") or 0,
    r_net = (function()
      local net = t.R.get_circuit_network(W.combinator_input_red)
      return net and find(net.signals, "signal-A") or 0
    end)(),
    r_out = find(t.R.get_signals(W.combinator_output_red), "signal-A") or 0,
    v_out = find(t.PV.get_signals(W.circuit_red), "signal-A") or 0,
  }
  if d == 0 then
    t.S.get_control_behavior().get_section(1).set_slot(1, {
      value = { type = "virtual", name = "signal-A", quality = "normal", comparator = "=" },
      min = 1,
    })
  end
  if d >= MEASURE_TICKS then finish(t) end
end

return M
