-- /ratio-probe space: answers the milestone 6 questions the API docs leave
-- open (spec 13.6, still to test 1-3) and writes them to
-- script-output/ratio-probe-space.txt.
--   1. What the hub's set_requests does with wire signals, and whether a hub
--      accepts an extra manual logistic section.
--   2. What the silo's read_launched / launched_signal put on the wire.
--   3. The direction rule for platform.destination and platform.progress,
--      read through ratio/space.lua (the code programs use) and through a
--      Ratio combinator on the platform.
-- It builds a platform over the player's planet and a powered silo next to
-- the player, then runs for up to MAX_TICKS, driven from on_tick.
local entity = require("ratio/entity")
local space = require("ratio/space")

local M = {}

local W = defines.wire_connector_id
local MAX_TICKS = 60 * 75
local PLATFORM_NAME = "Ratio probe"

local PROGRAM = table.concat({
  'show "here" here',
  'show "exists" platform.exists',
  'show "at" platform.at',
  'show "destination" platform.destination',
  'show "moving" platform.moving',
  'show "progress" platform.progress',
  'show "speed" platform.speed',
}, "\n")

local function line(v)
  local ok, s = pcall(function() return serpent.line(v, { comment = false, sortkeys = true, nocode = true }) end)
  return ok and s or tostring(v)
end

local function add(t, s) t.lines[#t.lines + 1] = "[" .. (game.tick - t.t0) .. "] " .. s end

local function try(t, label, f)
  local ok, v = pcall(f)
  add(t, label .. ": " .. (ok and line(v) or ("ERROR " .. tostring(v))))
  return ok, v
end

local function name_of(tbl, value)
  for k, v in pairs(tbl) do if v == value then return k end end
  return tostring(value)
end

local function signals_of(e, id)
  local net = e.get_circuit_network(id)
  if not net then return "no network" end
  local out = {}
  for _, s in ipairs(net.signals or {}) do
    out[#out + 1] = (s.signal.type or "item") .. ":" .. s.signal.name .. (s.signal.quality and ("@" .. s.signal.quality) or "") .. "=" .. s.count
  end
  table.sort(out)
  return table.concat(out, " ")
end

local function sections_of(e)
  local secs = e.get_logistic_sections()
  if not secs then return "no logistic sections" end
  local out = {}
  for _, s in ipairs(secs.sections) do
    local f = {}
    for _, x in ipairs(s.filters or {}) do
      if x.value then f[#f + 1] = (x.value.name or "?") .. "@" .. (x.value.quality or "normal") .. ">=" .. tostring(x.min) end
    end
    out[#out + 1] = string.format("#%d %s active=%s [%s]", s.index, name_of(defines.logistic_section_type, s.type), tostring(s.active), table.concat(f, ", "))
  end
  return #out .. " section(s): " .. table.concat(out, " | ")
end

local function requester_filters(e)
  local p = e.get_requester_point()
  if not p then return "no requester point" end
  local out = {}
  for _, f in ipairs(p.filters or {}) do
    out[#out + 1] = (f.name or "?") .. "@" .. (f.quality or "normal") .. "=" .. tostring(f.count)
  end
  return "requester point: " .. table.concat(out, ", ")
end

local function hub_report(t, label)
  local hub = t.hub
  try(t, label .. " hub sections", function() return sections_of(hub) end)
  try(t, label .. " hub requests", function() return requester_filters(hub) end)
  try(t, label .. " hub red wire", function() return signals_of(hub, W.circuit_red) end)
end

local function platform_report(t, label)
  local p = t.platform
  try(t, label .. " platform", function()
    local conn = p.space_connection
    return {
      state = name_of(defines.space_platform_state, p.state), paused = p.paused,
      space_location = p.space_location and p.space_location.name,
      last_visited = p.last_visited_space_location and p.last_visited_space_location.name,
      connection = conn and (conn.name .. " " .. conn.from.name .. "->" .. conn.to.name),
      distance = p.distance, speed = p.speed,
    }
  end)
  try(t, label .. " space.read", function() return space.read(p.surface) end)
  try(t, label .. " trip rule", function() return { space.trip(p) } end)
  local rec = t.ratio and t.ratio.valid and storage.combinators[t.ratio.unit_number]
  if rec then
    local shows = {}
    for _, s in ipairs(rec.shows or {}) do shows[#shows + 1] = s[1] .. "=" .. s[2] end
    add(t, label .. " Ratio shows: " .. table.concat(shows, ", ") .. (rec.error and (" ERROR " .. rec.error) or ""))
  end
  try(t, label .. " hub red wire", function() return signals_of(t.hub, W.circuit_red) end)
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
local function make_platform(t, player)
  for _, p in pairs(player.force.platforms) do
    if p.valid and p.name == PLATFORM_NAME then p.destroy() end
  end
  pcall(function() player.force.unlock_space_platforms() end)
  local planet = player.surface.planet and player.surface.planet.name or "nauvis"
  local p = player.force.create_space_platform({ name = PLATFORM_NAME, planet = planet, starter_pack = "space-platform-starter-pack" })
  if not p then error("create_space_platform returned nil") end
  t.platform = p
  local hub = p.apply_starter_pack(true)
  if not hub then error("apply_starter_pack returned no hub") end
  t.hub = hub
  add(t, "platform '" .. p.name .. "' over " .. planet .. ", hub at " .. line(hub.position))

  -- A strip of foundation south of the hub for the probe's combinators.
  local s, hx, hy = p.surface, math.floor(hub.position.x), math.floor(hub.position.y)
  local tiles = {}
  for x = hx - 4, hx + 4 do
    for y = hy + 4, hy + 7 do tiles[#tiles + 1] = { name = "space-platform-foundation", position = { x, y } } end
  end
  s.set_tiles(tiles)

  local cb = hub.get_or_create_control_behavior()
  try(t, "hub control behavior defaults", function()
    return {
      read_contents = cb.read_contents, set_requests = cb.set_requests, send_to_platform = cb.send_to_platform,
      read_moving_from = cb.read_moving_from, read_moving_to = cb.read_moving_to, read_speed = cb.read_speed,
      speed_signal = cb.speed_signal, read_damage_taken = cb.read_damage_taken, damage_taken_signal = cb.damage_taken_signal,
      read_empty_slots = cb.read_empty_slots, empty_slots_signal = cb.empty_slots_signal,
    }
  end)
  hub_report(t, "before set_requests,")

  local cc = s.create_entity({ name = "constant-combinator", position = { hx - 1.5, hy + 5.5 }, force = player.force })
  if not cc then error("could not place the constant combinator on the platform") end
  t.cc = cc
  local sec = cc.get_or_create_control_behavior().get_section(1)
  sec.set_slot(1, { value = { type = "item", name = "iron-plate", quality = "normal" }, min = 100 })
  sec.set_slot(2, { value = { type = "item", name = "copper-plate", quality = "rare" }, min = 50 })
  sec.set_slot(3, { value = { type = "virtual", name = "signal-A", quality = "normal" }, min = 5 })
  local wired = cc.get_wire_connector(W.circuit_red, true).connect_to(hub.get_wire_connector(W.circuit_red, true), false)
  add(t, "constant combinator (iron-plate 100, copper-plate@rare 50, signal-A 5) wired red to the hub: " .. tostring(wired))

  cb.set_requests = true
  cb.read_contents = true
  pcall(function() cb.read_moving_from = true end)
  pcall(function() cb.read_moving_to = true end)
  pcall(function() cb.read_speed = true end)
  add(t, "hub: set_requests, read_contents, read_moving_from, read_moving_to, read_speed switched on")

  local host = s.create_entity({ name = entity.HOST, position = { hx + 1.5, hy + 6 }, force = player.force })
  if host then
    entity.register(host, PROGRAM)
    t.ratio = host
    add(t, "Ratio combinator on the platform showing here and platform.*")
  else
    add(t, "could not place a Ratio combinator on the platform")
  end
end

local function make_silo(t, player)
  local s = player.surface
  local ox, oy = math.floor(player.position.x) + 12, math.floor(player.position.y)
  local area = { { ox - 9, oy - 6 }, { ox + 6, oy + 6 } }
  for _, e in ipairs(s.find_entities_filtered({ area = area, type = { "tree", "simple-entity", "cliff", "fish", "item-entity", "corpse" } })) do
    if e.valid then e.destroy() end
  end
  for _, e in ipairs(s.find_entities_filtered({ area = area, force = player.force })) do
    if e.valid and e.type ~= "character" then
      add(t, "removing an old probe entity: " .. e.name)
      e.destroy()
    end
  end
  local tiles = {}
  for x = ox - 9, ox + 5 do
    for y = oy - 6, oy + 5 do tiles[#tiles + 1] = { name = "refined-concrete", position = { x, y } } end
  end
  s.set_tiles(tiles)
  local function place(name, x, y)
    local e = s.create_entity({ name = name, position = { x, y }, force = player.force })
    if not e then error("could not place " .. name) end
    return e
  end
  local silo = place("rocket-silo", ox + 0.5, oy + 0.5)
  local sub = place("substation", ox - 6, oy)
  local eei = place("electric-energy-interface", ox - 6, oy + 3)
  pcall(function()
    eei.electric_buffer_size = 1e12
    eei.power_production = 1e9
  end)
  local cc = place("constant-combinator", ox - 6.5, oy - 2.5)
  local wired = cc.get_wire_connector(W.circuit_red, true).connect_to(silo.get_wire_connector(W.circuit_red, true), false)
  t.silo, t.silo_extra = silo, { sub, eei, cc }
  add(t, "silo at " .. line(silo.position) .. " on " .. s.name .. ", powered, red wire to an empty constant combinator: " .. tostring(wired))

  local cb = silo.get_or_create_control_behavior()
  try(t, "silo control behavior defaults", function()
    return { read_mode = name_of(defines.control_behavior.rocket_silo.read_mode, cb.read_mode), read_launched = cb.read_launched, launched_signal = cb.launched_signal }
  end)
  cb.read_launched = true
  add(t, "silo: read_launched switched on, launched_signal left at its default")
  local ok = pcall(function() silo.rocket_parts = 50 end)
  add(t, "silo.rocket_parts = 50: " .. tostring(ok) .. ", status " .. name_of(defines.rocket_silo_status, silo.rocket_silo_status))
end

function M.start(player)
  if storage.space_probe then
    player.print("[Ratio] The space probe is already running.")
    return
  end
  if not script.active_mods["space-age"] then
    player.print("[Ratio] /ratio-probe space needs Space Age.")
    return
  end
  local t = { player_index = player.index, t0 = game.tick, lines = {}, silo_status = nil, silo_wire = nil }
  t.lines[1] = "Ratio space probe, game tick " .. game.tick .. ", mod " .. tostring(script.active_mods["ratio-combinator"])
  t.lines[2] = "Times in [ ] are ticks since the start."
  storage.space_probe = t
  local ok, err = pcall(make_platform, t, player)
  if not ok then add(t, "PLATFORM SETUP FAILED: " .. tostring(err)) end
  ok, err = pcall(make_silo, t, player)
  if not ok then add(t, "SILO SETUP FAILED: " .. tostring(err)) end
  player.print("[Ratio] Space probe running for up to " .. (MAX_TICKS / 60) .. " s. Keep the game unpaused; the report goes to script-output/ratio-probe-space.txt.")
end

---------------------------------------------------------------------------
-- Steps
---------------------------------------------------------------------------
local function hub_steps(t, dt)
  if not (t.hub and t.hub.valid) then return end
  if dt == 60 then
    hub_report(t, "1 s after set_requests,")
    t.cc.get_control_behavior().get_section(1).set_slot(1, { value = { type = "item", name = "iron-plate", quality = "normal" }, min = 200 })
    add(t, "constant combinator: iron-plate changed to 200")
  elseif dt == 120 then
    hub_report(t, "after the change to 200,")
    local secs = t.hub.get_logistic_sections()
    local ok, s = pcall(function() return secs.add_section() end)
    add(t, "add_section on the hub: " .. (ok and (s and ("section #" .. s.index .. " " .. name_of(defines.logistic_section_type, s.type)) or "nil") or ("ERROR " .. tostring(s))))
    if ok and s then
      t.extra_section = s.index
      try(t, "set_slot in the new section (steel-plate 30)", function()
        s.set_slot(1, { value = { type = "item", name = "steel-plate", quality = "normal" }, min = 30 })
        return true
      end)
    end
  elseif dt == 180 then
    hub_report(t, "with the extra section,")
    if t.extra_section then
      try(t, "remove the extra section", function() return t.hub.get_logistic_sections().remove_section(t.extra_section) end)
    end
    t.cc.get_control_behavior().get_section(1).clear_slot(1)
    add(t, "constant combinator: iron-plate removed")
  elseif dt == 240 then
    hub_report(t, "after removing iron-plate,")
  end
end

local function travel_steps(t, dt)
  local p = t.platform
  if not (p and p.valid) then return end
  if dt == 300 then
    platform_report(t, "stopped over the planet,")
    try(t, "pause and set space_connection nauvis-vulcanus", function()
      p.paused = true
      p.space_connection = "nauvis-vulcanus"
      return true
    end)
  elseif dt == 302 then
    platform_report(t, "connection set,")
    try(t, "set distance 0.25 and speed 10", function()
      p.distance = 0.25
      p.speed = 10
      return true
    end)
  elseif dt == 304 then
    platform_report(t, "forward at 0.25,")
  elseif dt == 360 then
    platform_report(t, "forward, 1 s later,")
    try(t, "set space_location vulcanus", function()
      p.space_location = "vulcanus"
      return true
    end)
  elseif dt == 362 then
    platform_report(t, "at vulcanus,")
    try(t, "set space_connection nauvis-vulcanus, distance 0.25", function()
      p.space_connection = "nauvis-vulcanus"
      p.distance = 0.25
      return true
    end)
  elseif dt == 364 then
    platform_report(t, "backward at 0.25 (from vulcanus),")
  elseif dt == 420 then
    platform_report(t, "backward, 1 s later,")
    try(t, "set space_location nauvis, unpause", function()
      p.space_location = "nauvis"
      p.paused = false
      return true
    end)
  elseif dt == 422 then
    platform_report(t, "back over nauvis,")
  end
end

local function silo_steps(t, dt)
  local silo = t.silo
  if not (silo and silo.valid) then return end
  local status = name_of(defines.rocket_silo_status, silo.rocket_silo_status)
  if status ~= t.silo_status then
    add(t, "silo status: " .. status)
    t.silo_status = status
  end
  local wire = signals_of(silo, W.circuit_red)
  if wire ~= t.silo_wire then
    add(t, "silo red wire: " .. (wire == "" and "(empty)" or wire))
    t.silo_wire = wire
  end
  if status == "rocket_ready" and not t.launch_tried then
    t.launch_tried = true
    try(t, "insert 10 iron-plate into the rocket", function()
      return silo.get_inventory(defines.inventory.rocket_silo_rocket).insert({ name = "iron-plate", count = 10 })
    end)
    local ok, r = try(t, "launch_rocket to the probe platform", function()
      return silo.launch_rocket({ type = defines.cargo_destination.space_platform, space_platform = t.platform })
    end)
    if not (ok and r) then
      ok, r = try(t, "launch_rocket()", function() return silo.launch_rocket() end)
    end
    if ok and r then t.launched_at = dt end
  end
  if t.launched_at and dt == t.launched_at + 900 and not t.orbital then
    t.orbital = true
    try(t, "silo read_mode = orbital_requests", function()
      silo.get_control_behavior().read_mode = defines.control_behavior.rocket_silo.read_mode.orbital_requests
      return true
    end)
  end
end

local function finish(t)
  local player = game.get_player(t.player_index)
  if t.hub and t.hub.valid then hub_report(t, "at the end,") end
  if t.platform and t.platform.valid then
    try(t, "platform cargo at the end", function()
      local inv = t.hub.get_inventory(defines.inventory.hub_main)
      return inv and inv.get_contents()
    end)
  end
  local text = table.concat(t.lines, "\n")
  log("\n" .. text)
  local written = pcall(function() helpers.write_file("ratio-probe-space.txt", text, false) end)
  storage.space_probe = nil
  if player then
    player.print("[Ratio] Space probe done: " .. (written and "script-output/ratio-probe-space.txt" or "see factorio-current.log")
      .. ". The platform '" .. PLATFORM_NAME .. "' and the silo stay for you to look at.")
  end
end

function M.tick()
  local t = storage.space_probe
  if not t then return end
  local dt = game.tick - t.t0
  t.errors = t.errors or {}
  for name, step in pairs({ hub = hub_steps, travel = travel_steps, silo = silo_steps }) do
    local ok, err = pcall(step, t, dt)
    if not ok and not t.errors[name] then
      t.errors[name] = true -- report each step's first error only
      add(t, name .. " STEP ERROR: " .. tostring(err))
    end
  end
  if dt >= MAX_TICKS or (t.launched_at and dt >= t.launched_at + 1200 and dt >= 480) then finish(t) end
end

return M
