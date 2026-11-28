-- /ratio-buildtest space: test stations for milestone 6 (spec 13.5).
--   Platform "Ratio test" over Nauvis: a hub with Read contents, Set requests
--     and Send to platform, sending on red and reading green, and a Ratio
--     combinator running example 5. There are no thrusters: trips are
--     simulated by script (/ratio-buildtest travel) and rocket deliveries
--     too (/ratio-buildtest deliver).
--   Fulgora: six sorted chests, a void loop (filter inserters -> belt ->
--     recycler) and a scrap recycler, run by a Ratio combinator with example 8.
-- /ratio-buildtest report writes everything to
-- script-output/ratio-buildtest-space.txt.
local entity = require("ratio/entity")
local examples = require("ratio/examples")
local space = require("ratio/space")

local M = {}

local W = defines.wire_connector_id
local D = defines.direction
local PLATFORM_NAME = "Ratio test"
local TRIP_TICKS = 60 * 60
local HIGH = 4000 -- example 8's const high

local function note(t, s) t.notes[#t.notes + 1] = s end

local function wire(t, a, a_id, c, c_id, what)
  local ok = pcall(function()
    if not a.get_wire_connector(a_id, true).connect_to(c.get_wire_connector(c_id, true), false, defines.wire_origin.player) then
      error("connect_to refused")
    end
  end)
  if not ok then note(t, "could not wire " .. what) end
end

local function insert(t, inv, name, count, what)
  local got = inv.insert({ name = name, count = count })
  if got < count then note(t, what .. ": only " .. got .. " of " .. count .. " " .. name .. " fitted") end
end

---------------------------------------------------------------------------
-- Platform, example 5
---------------------------------------------------------------------------
local function build_platform(t, player)
  for _, p in pairs(player.force.platforms) do
    if p.valid and p.name == PLATFORM_NAME then p.destroy() end
  end
  pcall(function() player.force.unlock_space_platforms() end)
  local p = player.force.create_space_platform({ name = PLATFORM_NAME, planet = "nauvis", starter_pack = "space-platform-starter-pack" })
  if not p then error("create_space_platform returned nil") end
  local hub = p.apply_starter_pack(true)
  if not hub then error("apply_starter_pack returned no hub") end
  t.platform, t.hub = p, hub
  -- The platform has no turrets; asteroids are cleared by script on a trip.
  hub.destructible = false

  local s, hx, hy = p.surface, math.floor(hub.position.x), math.floor(hub.position.y)
  local tiles = {}
  for x = hx - 4, hx + 4 do
    for y = hy + 4, hy + 7 do tiles[#tiles + 1] = { name = "space-platform-foundation", position = { x, y } } end
  end
  s.set_tiles(tiles)

  local cb = hub.get_or_create_control_behavior()
  cb.read_contents = true
  cb.set_requests = true
  cb.send_to_platform = true
  -- Contents out on red only, requests in from green only (new in 2.1).
  if not pcall(function() cb.output_networks = { red = true, green = false } end) then
    note(t, "could not limit the hub's output to red")
  end
  if not pcall(function() cb.input_networks = { red = false, green = true } end) then
    note(t, "could not limit the hub's input to green")
  end

  local host = s.create_entity({ name = entity.HOST, position = { hx + 0.5, hy + 6 }, force = player.force })
  if not host then error("could not place the Ratio combinator on the platform") end
  entity.register(host, examples.platform)
  t.platform_ratio = host
  wire(t, hub, W.circuit_red, host, W.combinator_input_red, "hub red to the combinator input")
  wire(t, host, W.combinator_output_green, hub, W.circuit_green, "combinator green output to the hub")

  -- Half the ammo reserve: not armed, so no departure signal yet.
  local inv = hub.get_inventory(defines.inventory.hub_main)
  insert(t, inv, "piercing-rounds-magazine", 1000, "hub")
  insert(t, inv, "explosive-rocket", 200, "hub")
end

---------------------------------------------------------------------------
-- Fulgora, example 8
---------------------------------------------------------------------------
local FW, FH = 26, 18
local SORTED = {
  { "iron-plate", 4500 },        -- over, recycles into itself
  { "steel-plate", 4200 },       -- over, recycles into itself
  { "iron-gear-wheel", 4600 },   -- over, recycles into plates
  { "advanced-circuit", 4300 },  -- over, recycles into other items
  { "copper-cable", 1000 },      -- room
  { "concrete", 2000 },          -- room
}

-- A fresh game has not discovered Fulgora: without this the player sees a
-- black screen there.
local function reveal_fulgora(force, s)
  pcall(function() force.unlock_space_location("fulgora") end)
  force.chart(s, { { -64, -64 }, { 64, 64 } })
end

local function fulgora_surface(t, force)
  local planet = game.planets["fulgora"]
  if not planet then error("there is no planet called fulgora") end
  local s = planet.surface or planet.create_surface()
  s.request_to_generate_chunks({ 0, 0 }, 3)
  s.force_generate_chunk_requests()
  reveal_fulgora(force, s)
  return s
end

-- Inserters only feed a recycler items whose recycling recipe the force has,
-- and a fresh game has not researched recycling.
local function unlock_recycling(t, force)
  local names = { "scrap-recycling" }
  for _, it in ipairs(SORTED) do names[#names + 1] = it[1] .. "-recycling" end
  local unlocked = {}
  for _, n in ipairs(names) do
    local r = force.recipes[n]
    if not r then
      note(t, "there is no recipe " .. n)
    elseif not r.enabled then
      r.enabled = true
      unlocked[#unlocked + 1] = n
    end
  end
  if #unlocked > 0 then note(t, "unlocked the recipes " .. table.concat(unlocked, ", ") .. " for your force") end
end

local function build_fulgora(t, player)
  unlock_recycling(t, player.force)
  local s = fulgora_surface(t, player.force)
  local o = { x = -13, y = -9 }
  t.fulgora, t.fulgora_area = s, { { o.x, o.y }, { o.x + FW, o.y + FH } }
  local force = player.force
  local ents = {}
  t.fulgora_ents = ents

  for _, e in ipairs(s.find_entities_filtered({ area = t.fulgora_area })) do
    if e.valid and e.type ~= "resource" and e.type ~= "character" then e.destroy() end
  end
  local tiles = {}
  for x = o.x, o.x + FW - 1 do
    for y = o.y, o.y + FH - 1 do tiles[#tiles + 1] = { name = "refined-concrete", position = { x, y } } end
  end
  s.set_tiles(tiles)

  local function place(name, x, y, dir)
    local e = s.create_entity({ name = name, position = { o.x + x, o.y + y }, force = force, direction = dir, create_build_effect_smoke = false })
    if not e then error("could not place " .. name .. " at " .. x .. ", " .. y .. " on Fulgora") end
    ents[#ents + 1] = e
    return e
  end
  -- An inserter at (x, y) moving from (x, y - 1) to (x, y + 1) or, with
  -- east = true, from (x - 1, y) to (x + 1, y). The facing is read back from
  -- pickup_position, as /ratio-buildtest does.
  local function inserter(x, y, east)
    local e = place("fast-inserter", x, y, D.north)
    local picks_north = e.pickup_position.y < e.position.y
    if east then
      e.direction = picks_north and D.west or D.east
    else
      e.direction = picks_north and D.north or D.south
    end
    return e
  end

  -- Power.
  local eei = place("electric-energy-interface", 16, 10)
  pcall(function()
    eei.electric_buffer_size = 1e12
    eei.power_production = 1e9
  end)
  place("substation", 12, 9)
  for _, p in ipairs({ { 22.5, 13.5 }, { 1.5, 9.5 } }) do
    if not pcall(place, "lightning-rod", p[1], p[2]) then note(t, "could not place a lightning rod on Fulgora; storms may damage the station") end
  end

  -- Void loop: sorted chests -> filter inserters -> belt -> recycler -> chest.
  local chests, filters = {}, {}
  for i, it in ipairs(SORTED) do
    local x = 1.5 + 2 * i
    local c = place("steel-chest", x, 3.5)
    insert(t, c.get_inventory(defines.inventory.chest), it[1], it[2], "sorted chest")
    chests[i] = c
    local ins = inserter(x, 4.5)
    pcall(function()
      ins.use_filters = true
      ins.inserter_filter_mode = "whitelist"
    end)
    local ok = pcall(function() ins.get_or_create_control_behavior().circuit_set_filters = true end)
    if not ok then note(t, "could not switch on 'Set filters' for void inserter " .. i) end
    filters[i] = ins
  end
  for x = 3, 16 do place("transport-belt", x + 0.5, 5.5, D.east) end
  inserter(17.5, 5.5, true)
  local void = place("recycler", 19, 6, D.north)
  place("steel-chest", 18.5, 3.5) -- the recycler's output, in front of it
  t.sorted, t.void_filters, t.void_recycler = chests, filters, void

  -- Scrap: chest -> inserter (enabled by #signal-S) -> recycler -> chest.
  local scrap = place("steel-chest", 3.5, 13.5)
  insert(t, scrap.get_inventory(defines.inventory.chest), "scrap", 2000, "scrap chest")
  local feed = inserter(4.5, 13.5, true)
  local ok = pcall(function()
    local cb = feed.get_or_create_control_behavior()
    cb.circuit_enable_disable = true
    cb.circuit_condition = { first_signal = { type = "virtual", name = "signal-S" }, comparator = ">", constant = 0 }
  end)
  if not ok then note(t, "could not give the scrap inserter its #signal-S > 0 condition") end
  local scrapper = place("recycler", 6, 14, D.north)
  local scrap_out = place("steel-chest", 5.5, 11.5)
  t.scrap_feed, t.scrap_recycler, t.scrap_out = feed, scrapper, scrap_out

  -- The combinator.
  local r = place(entity.HOST, 8.5, 9, D.north)
  entity.register(r, examples.scrap)
  t.fulgora_ratio = r
  for i = 1, #chests - 1 do
    wire(t, chests[i], W.circuit_red, chests[i + 1], W.circuit_red, "sorted chests " .. i .. " and " .. (i + 1))
    wire(t, filters[i], W.circuit_red, filters[i + 1], W.circuit_red, "void inserters " .. i .. " and " .. (i + 1))
  end
  wire(t, chests[3], W.circuit_red, r, W.combinator_input_red, "sorted chests to the combinator")
  wire(t, r, W.combinator_output_red, filters[3], W.circuit_red, "combinator red output to the void inserters")
  wire(t, r, W.combinator_output_green, feed, W.circuit_green, "combinator green output to the scrap inserter")
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
function M.build(player)
  if not script.active_mods["space-age"] then
    player.print("[Ratio] /ratio-buildtest space needs Space Age.")
    return
  end
  if storage.space_test then M.clear(player, true) end
  local t = { notes = {}, reports = 0 }
  storage.space_test = t
  pcall(function() helpers.write_file("ratio-buildtest-space.txt", "", false) end)
  local ok, err = pcall(build_platform, t, player)
  if not ok then note(t, "PLATFORM STOPPED: " .. tostring(err)) end
  ok, err = pcall(build_fulgora, t, player)
  if not ok then note(t, "FULGORA STOPPED: " .. tostring(err)) end
  player.print("[Ratio] Built the platform '" .. PLATFORM_NAME .. "' over Nauvis (example 5) and a scrap station on Fulgora (example 8).")
  player.print("[Ratio] /ratio-buildtest goto fulgora | nauvis moves you; the platform is in remote view. /ratio-buildtest travel, deliver, fill and report run the tests.")
  for _, n in ipairs(t.notes) do player.print("[Ratio]   " .. n) end
end

function M.clear(player, quiet)
  local t = storage.space_test
  if not t then
    if not quiet then player.print("[Ratio] There are no space test stations to remove.") end
    return
  end
  if t.platform and t.platform.valid then t.platform.destroy() end
  for _, e in ipairs(t.fulgora_ents or {}) do
    if e.valid then e.destroy() end
  end
  storage.space_test = nil
  if not quiet then player.print("[Ratio] Removed the space test stations. The platform is deleted after a short delay.") end
end

-- Moves the character, not just the view: in remote view, player.teleport
-- moves only the camera, so leave remote view first.
function M.move(player, where)
  local s, pos
  if where == "fulgora" then
    s = game.planets["fulgora"] and game.planets["fulgora"].surface
    if not s then
      player.print("[Ratio] Fulgora has no surface yet; run /ratio-buildtest space first.")
      return
    end
    reveal_fulgora(player.force, s)
    pos = { 0, 11 }
  else
    s = game.surfaces["nauvis"]
    pos = { 0, 0 }
  end
  if player.controller_type == defines.controllers.remote then pcall(function() player.exit_remote_view() end) end
  if not player.character then
    player.print("[Ratio] You have no character to move (controller: " .. tostring(player.controller_type) .. ").")
    return
  end
  pos = s.find_non_colliding_position("character", pos, 50, 0.5) or pos
  local ok = player.teleport(pos, s)
  local now = player.character and player.character.surface.name or "?"
  player.print("[Ratio] Teleport to " .. s.name .. ": " .. tostring(ok) .. "; your character is on " .. now .. ".")
end

-- A simulated trip to the other planet: the platform is paused and moved
-- along the connection by script, since it has no thrusters.
function M.travel(player)
  local t = storage.space_test
  local p = t and t.platform
  if not (p and p.valid) then
    player.print("[Ratio] There is no test platform; run /ratio-buildtest space first.")
    return
  end
  if t.trip then
    player.print("[Ratio] The platform is already travelling.")
    return
  end
  local from = p.space_location and p.space_location.name
  if from ~= "nauvis" and from ~= "vulcanus" then
    player.print("[Ratio] The platform must be stopped at Nauvis or Vulcanus.")
    return
  end
  local to = from == "nauvis" and "vulcanus" or "nauvis"
  p.paused = true
  p.space_connection = "nauvis-vulcanus"
  t.trip = { to = to, forward = to == "vulcanus", start = game.tick }
  player.print("[Ratio] Platform leaving " .. from .. " for " .. to .. "; the trip takes " .. (TRIP_TICKS / 60) .. " s.")
end

function M.tick()
  local t = storage.space_test
  local trip = t and t.trip
  if not trip then return end
  local p = t.platform
  if not (p and p.valid) then
    t.trip = nil
    return
  end
  local f = (game.tick - trip.start) / TRIP_TICKS
  if f >= 1 then
    p.space_location = trip.to
    p.speed = 0
    p.paused = false
    t.trip = nil
    game.print("[Ratio] Test platform arrived at " .. trip.to .. ".")
    return
  end
  p.distance = trip.forward and f or (1 - f)
  p.speed = 15000 / TRIP_TICKS
  -- No turrets: remove asteroids before they reach the platform.
  for _, a in ipairs(p.surface.find_entities_filtered({ type = "asteroid" })) do
    if a.valid then a.destroy() end
  end
end

-- A simulated rocket delivery: everything the hub requests, put in the hub.
function M.deliver(player)
  local t = storage.space_test
  local hub = t and t.hub
  if not (hub and hub.valid) then
    player.print("[Ratio] There is no test platform; run /ratio-buildtest space first.")
    return
  end
  local inv = hub.get_inventory(defines.inventory.hub_main)
  local point = hub.get_requester_point()
  local parts = {}
  for _, f in ipairs(point and point.filters or {}) do
    local have = inv.get_item_count({ name = f.name, quality = f.quality })
    local need = (f.count or 0) - have
    if need > 0 then
      local got = inv.insert({ name = f.name, quality = f.quality, count = need })
      parts[#parts + 1] = got .. " " .. f.name
    end
  end
  player.print("[Ratio] Delivered to the hub: " .. (#parts > 0 and table.concat(parts, ", ") or "nothing was requested"))
end

-- Fill every sorted chest that has room up to just over the high mark, so
-- everything is full once the void loop is done.
function M.fill(player)
  local t = storage.space_test
  if not (t and t.sorted) then
    player.print("[Ratio] There is no Fulgora station; run /ratio-buildtest space first.")
    return
  end
  for i, c in ipairs(t.sorted) do
    if c.valid then
      local inv = c.get_inventory(defines.inventory.chest)
      local name = SORTED[i][1]
      local need = HIGH + 100 - inv.get_item_count(name)
      if need > 0 then inv.insert({ name = name, count = need }) end
    end
  end
  player.print("[Ratio] Sorted chests filled to at least " .. (HIGH + 100) .. ".")
end

---------------------------------------------------------------------------
-- Report
---------------------------------------------------------------------------
local function line(v)
  local ok, s = pcall(function() return serpent.line(v, { comment = false, sortkeys = true, nocode = true }) end)
  return ok and s or tostring(v)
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

local function name_of(tbl, value)
  for k, v in pairs(tbl) do if v == value then return k end end
  return tostring(value)
end

local function ratio_state(L, label, host)
  local rec = host and host.valid and storage.combinators[host.unit_number]
  if not rec then
    L[#L + 1] = label .. ": missing"
    return
  end
  local shows, alerts = {}, {}
  for _, s in ipairs(rec.shows or {}) do shows[#shows + 1] = s[1] .. " = " .. s[2] end
  for _, a in ipairs(rec.alerts or {}) do alerts[#alerts + 1] = a[2] end
  L[#L + 1] = label .. ": status " .. tostring(rec.status) .. (rec.error and (", error " .. rec.error) or "") .. ", ops " .. tostring(rec.last_ops)
  L[#L + 1] = "  shows: " .. table.concat(shows, "; ")
  L[#L + 1] = "  alerts: " .. table.concat(alerts, "; ")
  L[#L + 1] = "  red out: " .. line(rec.last_out.red)
  L[#L + 1] = "  green out: " .. line(rec.last_out.green)
end

function M.report(player)
  local t = storage.space_test
  if not t then
    player.print("[Ratio] There are no space test stations; run /ratio-buildtest space first.")
    return
  end
  t.reports = (t.reports or 0) + 1
  local L = { "======== Report " .. t.reports .. ", game tick " .. game.tick .. " ========" }
  local function try(label, f)
    local ok, v = pcall(f)
    L[#L + 1] = label .. ": " .. (ok and (type(v) == "string" and v or line(v)) or ("ERROR " .. tostring(v)))
  end
  L[#L + 1] = ""
  L[#L + 1] = "== Platform (example 5) =="
  local p, hub = t.platform, t.hub
  if p and p.valid and hub and hub.valid then
    try("platform", function()
      local conn = p.space_connection
      return {
        state = name_of(defines.space_platform_state, p.state), paused = p.paused, location = p.space_location and p.space_location.name,
        last_visited = p.last_visited_space_location and p.last_visited_space_location.name,
        connection = conn and conn.name, distance = p.distance, speed = p.speed, trip = t.trip and t.trip.to,
      }
    end)
    try("space.read", function() return space.read(p.surface) end)
    try("hub settings", function()
      local cb = hub.get_control_behavior()
      return { read_contents = cb.read_contents, set_requests = cb.set_requests, send_to_platform = cb.send_to_platform, input_networks = cb.input_networks, output_networks = cb.output_networks }
    end)
    try("hub sections", function()
      local out = {}
      for _, s in ipairs(hub.get_logistic_sections().sections) do
        local f = {}
        for _, x in ipairs(s.filters or {}) do
          if x.value then f[#f + 1] = x.value.name .. "@" .. (x.value.quality or "normal") .. ">=" .. tostring(x.min) end
        end
        out[#out + 1] = "#" .. s.index .. " " .. name_of(defines.logistic_section_type, s.type) .. " [" .. table.concat(f, ", ") .. "]"
      end
      return table.concat(out, " | ")
    end)
    try("hub requests", function()
      local out = {}
      for _, f in ipairs(hub.get_requester_point().filters or {}) do out[#out + 1] = f.name .. "@" .. (f.quality or "normal") .. "=" .. tostring(f.count) end
      return table.concat(out, ", ")
    end)
    try("hub contents", function() return hub.get_inventory(defines.inventory.hub_main).get_contents() end)
    try("hub red wire", function() return signals_of(hub, W.circuit_red) end)
    try("hub green wire", function() return signals_of(hub, W.circuit_green) end)
    ratio_state(L, "platform combinator", t.platform_ratio)
  else
    L[#L + 1] = "no platform"
  end
  L[#L + 1] = ""
  L[#L + 1] = "== Fulgora (example 8) =="
  if t.sorted then
    for i, c in ipairs(t.sorted) do
      if c.valid then L[#L + 1] = "sorted " .. SORTED[i][1] .. ": " .. c.get_inventory(defines.inventory.chest).get_item_count(SORTED[i][1]) end
    end
    for i, ins in ipairs(t.void_filters) do
      if ins.valid then
        try("void inserter " .. i .. " (" .. SORTED[i][1] .. ") filters", function()
          local f = {}
          for k = 1, ins.filter_slot_count do
            local x = ins.get_filter(k)
            if x then f[#f + 1] = x.name or line(x) end
          end
          return table.concat(f, ", ")
        end)
      end
    end
    try("void recycler", function() return { status = name_of(defines.entity_status, t.void_recycler.status), crafted = t.void_recycler.products_finished } end)
    try("scrap inserter", function() return { status = name_of(defines.entity_status, t.scrap_feed.status), disabled = t.scrap_feed.get_control_behavior().disabled } end)
    try("scrap recycler", function() return { status = name_of(defines.entity_status, t.scrap_recycler.status), crafted = t.scrap_recycler.products_finished } end)
    try("scrap output", function() return t.scrap_out.get_inventory(defines.inventory.chest).get_contents() end)
    ratio_state(L, "Fulgora combinator", t.fulgora_ratio)
  else
    L[#L + 1] = "no Fulgora station"
  end
  L[#L + 1] = ""
  L[#L + 1] = "Build notes: " .. table.concat(t.notes, "; ")
  local text = table.concat(L, "\n")
  log("\n" .. text)
  local written = pcall(function() helpers.write_file("ratio-buildtest-space.txt", text .. "\n\n", true) end)
  player.print("[Ratio] Report " .. t.reports .. " " .. (written and "added to script-output/ratio-buildtest-space.txt" or "in factorio-current.log"))
end

return M
