-- /ratio-scene overgrowth: the overgrowth soil guide, run as a whole loop.
-- Gleba: a Ratio combinator running scene_scripts.overgrowth_gleba (batch 5,
-- so 50 eggs an order), in a roboport's logistic network with a storage chest
-- holding soil, seeds and spoilage for two batches, a requester chest feeding
-- one assembling machine 3 set to overgrowth yumako soil, a radar in universe
-- mode on the biter-egg channel, and a landing pad set to Set requests.
-- A platform over Gleba: a radar on the same channel, a Ratio combinator
-- running scene_scripts.overgrowth_platform, the hub reading its requests from
-- red and sending its contents on green, and a schedule: wait at Gleba until
-- E = 0, with a "Fetch eggs" interrupt (F > 0) to Nauvis until all requests
-- are satisfied.
-- Simulated, because a test platform has no thrusters and Nauvis has no
-- silo: the trip (TRAVEL ticks, then space_location is set) and the rocket
-- from Nauvis (the hub gets what it asks for SUPPLY ticks after arriving).
-- The rest is the game: the radars, the interrupt, the cargo pod to the pad,
-- the robots and the assembler.
-- Expected: two orders, ten soils made, then Gathering with no third order.
-- Writes script-output/ratio-scene-overgrowth.txt. TEST SAVES ONLY.
local entity = require("ratio/entity")
local scripts = require("ratio/scene_scripts")

local M = {}

local W = defines.wire_connector_id
local D = defines.direction
local LOG_FILE = "ratio-scene-overgrowth.txt"
local AT = { x = 300, y = 300 }             -- the site on Gleba
local PLATFORM_NAME = "Ratio overgrowth scene"
local BATCH = 5                              -- crafts per order in the scene
local CHANNEL = { type = "item", name = "biter-egg" }
local TRAVEL = 600                           -- ticks a scripted trip takes
local SUPPLY = 180                           -- ticks before Nauvis "launches" the eggs
local QUIET = 1800                           -- ticks of Gathering after the last soil before the end
local TIMEOUT = 60 * 60 * 20
local SOIL = "overgrowth-yumako-soil"

local function note(t, s) t.notes[#t.notes + 1] = s end
local function add(t, s) t.lines[#t.lines + 1] = string.format("[%6.1f s] ", (game.tick - t.t0) / 60) .. s end

local function sig(name) return { type = "virtual", name = "signal-" .. name } end

local function place(t, s, name, x, y, direction)
  local e = s.create_entity({ name = name, position = { x, y }, direction = direction or D.north, force = t.force,
    create_build_effect_smoke = false })
  if not e then error("could not place " .. name .. " at " .. x .. ", " .. y .. " on " .. s.name) end
  t.ents[#t.ents + 1] = e
  return e
end

local function wire(t, a, a_id, c, c_id, what)
  local ok = pcall(function()
    if not a.get_wire_connector(a_id, true).connect_to(c.get_wire_connector(c_id, true), false, defines.wire_origin.player) then
      error("refused")
    end
  end)
  if not ok then note(t, "could not wire " .. what) end
end

local function power(t, s, x, y)
  local eei = place(t, s, "electric-energy-interface", x, y)
  pcall(function()
    eei.electric_buffer_size = 1e10
    eei.power_production = 1e8
  end)
  local sub = place(t, s, "substation", x, y + 3)
  pcall(function() eei.get_wire_connector(W.pole_copper, true).connect_to(sub.get_wire_connector(W.pole_copper, true), false) end)
  return sub
end

-- An inserter at (x, y) whose drop position is nearest `to`.
local function inserter_toward(t, s, x, y, to)
  local e = place(t, s, "bulk-inserter", x, y)
  local best, best_d = D.north, math.huge
  for _, dir in ipairs({ D.north, D.east, D.south, D.west }) do
    e.direction = dir
    local d = (e.drop_position.x - to[1]) ^ 2 + (e.drop_position.y - to[2]) ^ 2
    if d < best_d then best, best_d = dir, d end
  end
  e.direction = best
  return e
end

local function radar(t, s, x, y)
  local r = place(t, s, "radar", x, y)
  local ok, err = pcall(function()
    local cb = r.get_or_create_control_behavior()
    cb.mode = defines.control_behavior.radar.mode.universe
    cb.universe_channel = CHANNEL
  end)
  if not ok then note(t, s.name .. " radar: " .. tostring(err)) end
  return r
end

local function gleba_script()
  local src, n = scripts.overgrowth_gleba:gsub("const batch = 50 ", "const batch = " .. BATCH .. " ", 1)
  if n ~= 1 then error("the Gleba script has no batch line") end
  return src
end

local function clear_ground(s, area)
  s.request_to_generate_chunks({ (area[1][1] + area[2][1]) / 2, (area[1][2] + area[2][2]) / 2 }, 2)
  s.force_generate_chunk_requests()
  for _, e in ipairs(s.find_entities_filtered({ area = { { area[1][1] - 40, area[1][2] - 40 }, { area[2][1] + 40, area[2][2] + 40 } }, force = "enemy" })) do
    e.destroy()
  end
  for _, e in ipairs(s.find_entities_filtered({ area = area })) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  s.destroy_decoratives({ area = area })
  local tiles = {}
  for x = area[1][1], area[2][1] - 1 do
    for y = area[1][2], area[2][2] - 1 do tiles[#tiles + 1] = { name = "refined-concrete", position = { x, y } } end
  end
  s.set_tiles(tiles)
end

local function build_gleba(t)
  local s = game.planets.gleba.surface or game.planets.gleba.create_surface()
  t.gleba = s
  pcall(function() s.peaceful_mode = true end)
  for _, pad in ipairs(s.find_entities_filtered({ name = "cargo-landing-pad" })) do
    error("Gleba already has a landing pad at " .. pad.position.x .. ", " .. pad.position.y ..
      ". Remove it first (/ratio-probe overgrowth clear removes the probe's)")
  end
  local ox, oy = AT.x, AT.y
  clear_ground(s, { { ox, oy - 8 }, { ox + 30, oy + 16 } })
  local function at(x, y) return ox + x, oy + y end

  -- Crafting: requester chest -> inserter -> assembler -> inserter -> chest.
  local x, y
  power(t, s, at(6, 9))
  x, y = at(10.5, 6.5); t.requester = place(t, s, "requester-chest", x, y)
  x, y = at(10.5, 9.5); t.assembler = place(t, s, "assembling-machine-3", x, y)
  x, y = at(10.5, 7.5); inserter_toward(t, s, x, y, { at(10.5, 9.5) })
  x, y = at(10.5, 12.5); t.out_chest = place(t, s, "steel-chest", x, y)
  x, y = at(10.5, 11.5); inserter_toward(t, s, x, y, { at(10.5, 12.5) })
  local ok, err = pcall(function() t.assembler.set_recipe(SOIL) end)
  if not ok then note(t, "assembler recipe: " .. tostring(err)) end
  ok, err = pcall(function()
    local sec = t.requester.get_logistic_sections().add_section()
    local i = 1
    for name, n in pairs({ ["artificial-yumako-soil"] = 2, ["yumako-seed"] = 5, ["biter-egg"] = 10, spoilage = 50 }) do
      sec.set_slot(i, { value = { type = "item", name = name, quality = "normal" }, min = n * BATCH })
      i = i + 1
    end
  end)
  if not ok then note(t, "requester requests: " .. tostring(err)) end
  ok, err = pcall(function()
    t.requester.get_or_create_control_behavior().read_contents = true
  end)
  if not ok then note(t, "requester read contents: " .. tostring(err)) end

  -- The network: a roboport with robots, and a storage chest of two batches.
  x, y = at(17, 11); place(t, s, "substation", x, y)
  x, y = at(22, 8); t.roboport = place(t, s, "roboport", x, y)
  t.roboport.insert({ name = "logistic-robot", count = 20 })
  x, y = at(21.5, 12.5); t.storage = place(t, s, "storage-chest", x, y)
  for name, n in pairs({ ["artificial-yumako-soil"] = 2, ["yumako-seed"] = 5, spoilage = 50 }) do
    t.storage.insert({ name = name, count = n * BATCH * 2 })
  end

  -- The Ratio combinator, the radar and the landing pad.
  x, y = at(13.5, 6); t.combinator = place(t, s, entity.HOST, x, y, D.north)
  entity.register(t.combinator, gleba_script())
  x, y = at(17.5, 6.5); t.radar_g = radar(t, s, x, y)
  x, y = at(14, -2); t.pad = place(t, s, "cargo-landing-pad", x, y)
  ok, err = pcall(function()
    local cb = t.pad.get_or_create_control_behavior()
    cb.set_requests = true
    cb.read_contents = false
  end)
  if not ok then note(t, "landing pad settings: " .. tostring(err)) end
  wire(t, t.radar_g, W.circuit_red, t.combinator, W.combinator_input_red, "Gleba radar to the combinator's input")
  wire(t, t.radar_g, W.circuit_red, t.combinator, W.combinator_output_red, "Gleba radar to the combinator's output")
  wire(t, t.requester, W.circuit_green, t.combinator, W.combinator_input_green, "the requester chest to the combinator")
  wire(t, t.combinator, W.combinator_output_green, t.pad, W.circuit_green, "the combinator to the landing pad")
end

local function build_platform(t)
  local p = t.force.create_space_platform({ name = PLATFORM_NAME, planet = "gleba", starter_pack = "space-platform-starter-pack" })
  if not p then error("create_space_platform returned nil") end
  t.platform = p
  local hub = p.apply_starter_pack(true)
  if not hub then error("apply_starter_pack returned no hub") end
  t.hub = hub
  local s = p.surface
  local hx, hy = math.floor(hub.position.x), math.floor(hub.position.y)
  local tiles = {}
  for x = hx - 10, hx + 10 do
    for y = hy + 3, hy + 10 do tiles[#tiles + 1] = { name = "space-platform-foundation", position = { x, y } } end
  end
  s.set_tiles(tiles)
  power(t, s, hx - 7, hy + 5)
  t.radar_p = radar(t, s, hx + 1.5, hy + 6.5)
  t.platform_combinator = place(t, s, entity.HOST, hx + 5.5, hy + 6, D.north)
  entity.register(t.platform_combinator, scripts.overgrowth_platform)
  local ok, err = pcall(function()
    local cb = hub.get_or_create_control_behavior()
    cb.set_requests = true
    cb.read_contents = true
    cb.send_to_platform = true
    cb.output_networks = { red = false, green = true }
    cb.input_networks = { red = true, green = false }
  end)
  if not ok then note(t, "hub settings: " .. tostring(err)) end
  wire(t, t.radar_p, W.circuit_red, hub, W.circuit_red, "the platform radar to the hub")
  wire(t, t.radar_p, W.circuit_red, t.platform_combinator, W.combinator_input_red, "the platform radar to the combinator's input")
  wire(t, t.radar_p, W.circuit_red, t.platform_combinator, W.combinator_output_red, "the platform radar to the combinator's output")
  wire(t, hub, W.circuit_green, t.platform_combinator, W.combinator_input_green, "the hub to the combinator")
  ok, err = pcall(function()
    local sch = p.get_schedule()
    sch.clear_records()
    sch.clear_interrupts()
    sch.add_record({ station = "gleba", wait_conditions = {
      { type = "circuit", condition = { first_signal = sig("E"), comparator = "=", constant = 0 } } } })
    sch.add_interrupt({
      name = "Fetch eggs",
      conditions = { { type = "circuit", condition = { first_signal = sig("F"), comparator = ">", constant = 0 } } },
      targets = { { station = "nauvis", wait_conditions = { { type = "all_requests_satisfied" } } } },
    })
    p.paused = false
  end)
  if not ok then note(t, "schedule: " .. tostring(err)) end
end

function M.exists() return storage.overgrowth_scene ~= nil end

function M.build(player)
  if storage.overgrowth_scene then
    player.print("[Ratio] An overgrowth scene already exists. Run /ratio-scene clear first.")
    return
  end
  local t = { player_index = player.index, t0 = game.tick, ents = {}, notes = {}, lines = {}, force = player.force,
    asks = 0, made = 0, last = "" }
  storage.overgrowth_scene = t
  for _, name in ipairs({ "gleba", "nauvis" }) do pcall(function() player.force.unlock_space_location(name) end) end
  pcall(function() player.force.recipes[SOIL].enabled = true end)
  local ok, err = pcall(build_gleba, t)
  if not ok then note(t, "Gleba build stopped: " .. tostring(err)) end
  ok, err = pcall(build_platform, t)
  if not ok then note(t, "platform build stopped: " .. tostring(err)) end
  add(t, string.format("Ratio overgrowth scene. Batch %d crafts = %d eggs an order; stock for 2 batches. Trips take %d s; Nauvis supplies after %d s.",
    BATCH, BATCH * 10, TRAVEL / 60, SUPPLY / 60))
  for _, n in ipairs(t.notes) do add(t, "NOTE " .. n) end
  pcall(function() player.game_view_settings.show_entity_info = true end)
  player.print(string.format("[Ratio] Overgrowth scene built on Gleba at [gps=%d,%d,gleba] and on the platform '%s'. It runs until two batches are made (a few minutes), then writes script-output/%s.",
    AT.x + 14, AT.y + 4, PLATFORM_NAME, LOG_FILE))
  if #t.notes > 0 then player.print("[Ratio] " .. #t.notes .. " problems: " .. t.notes[1]) end
end

local function signal_on(e, id, s)
  local ok, v = pcall(function()
    local net = e.get_circuit_network(id)
    return net and net.get_signal(s) or 0
  end)
  return ok and v or 0
end

local function count(e, name)
  if not (e and e.valid) then return 0 end
  local ok, v = pcall(function() return e.get_item_count(name) end)
  return ok and v or 0
end

local function network_eggs(t)
  local ok, v = pcall(function()
    local net = t.roboport.logistic_network
    return net and net.get_item_count("biter-egg") or 0
  end)
  return ok and v or "?"
end

local function destination(p)
  local ok, v = pcall(function()
    local sch = p.get_schedule()
    local recs = sch.get_records()
    local r = recs and recs[sch.current]
    return r and r.station
  end)
  return ok and v or nil
end

local function write(t)
  local lines = {}
  for _, l in ipairs(t.lines) do lines[#lines + 1] = l end
  pcall(function() helpers.write_file(LOG_FILE, table.concat(lines, "\n") .. "\n", false) end)
end

local function finish(t, why)
  t.done = true
  if why then add(t, why) end
  local want = BATCH * 2
  local passed = t.made == want and t.asks == 2
  add(t, string.format("%s: %d orders (2 expected), %d soil made (%d expected); eggs left: pad %d, network %s, requester %d, assembler %d",
    passed and "PASS" or "FAIL", t.asks, t.made, want, count(t.pad, "biter-egg"), tostring(network_eggs(t)),
    count(t.requester, "biter-egg"), count(t.assembler, "biter-egg")))
  write(t)
  local player = game.get_player(t.player_index)
  if player then player.print("[Ratio] Overgrowth scene done: script-output/" .. LOG_FILE .. ". /ratio-scene clear removes it.") end
end

local function tick_body(t)
  local now = game.tick
  local p = t.platform
  if not (p and p.valid) then return finish(t, "the platform is gone") end
  if now % 60 == 0 then
    pcall(function()
      for _, a in ipairs(p.surface.find_entities_filtered({ type = "asteroid" })) do a.destroy() end
    end)
    pcall(function() t.assembler.insert_fluid({ name = "water", amount = 1000 }) end)
  end
  if now % 30 ~= 0 then return end

  -- The scripted trip.
  local here = p.space_location and p.space_location.name
  local dest = destination(p)
  if here and dest and dest ~= here then
    if not t.travel then
      t.travel = { to = dest, at = now + TRAVEL }
      add(t, "platform leaves " .. here .. " for " .. dest .. " (scripted trip, " .. TRAVEL / 60 .. " s)")
    elseif now >= t.travel.at then
      local ok, err = pcall(function() p.space_location = t.travel.to end)
      add(t, "platform arrives at " .. t.travel.to .. (ok and "" or (": " .. tostring(err))))
      t.travel = nil
    end
  end

  -- The scripted rocket from Nauvis: the hub gets what Gleba asks for.
  local wanted = signal_on(t.radar_p, W.circuit_red, sig("F"))
  local have = count(t.hub, "biter-egg")
  if here == "nauvis" and wanted > have then
    if not t.supply then
      t.supply = now + SUPPLY
    elseif now >= t.supply then
      t.hub.insert({ name = "biter-egg", count = wanted - have })
      add(t, "Nauvis sends " .. (wanted - have) .. " biter eggs to the hub (scripted rocket)")
      t.supply = nil
    end
  else
    t.supply = nil
  end

  -- Gleba's step, from what its combinator sends.
  local f = signal_on(t.radar_g, W.circuit_red, sig("F"))
  local pad_req = signal_on(t.pad, W.circuit_green, { type = "item", name = "biter-egg" })
  local step = f > 0 and "Asked" or (pad_req > 0 and "Sent" or "Gathering")
  if step == "Asked" and t.step ~= "Asked" then t.asks = t.asks + 1 end
  t.step = step
  t.made = count(t.out_chest, SOIL) + count(t.assembler, SOIL)
  local line = string.format("Gleba %s (F %d, pad request %d) | platform %s at %s, heading %s, eggs on board %d, E %d | Gleba eggs: pad %d, network %s, requester %d, assembler %d | soil made %d",
    step, f, pad_req, (function() for k, v in pairs(defines.space_platform_state) do if v == p.state then return k end end end)() or "?",
    here or "-", dest or "-", have, signal_on(t.radar_g, W.circuit_red, sig("E")),
    count(t.pad, "biter-egg"), tostring(network_eggs(t)), count(t.requester, "biter-egg"), count(t.assembler, "biter-egg"), t.made)
  if line ~= t.last then
    add(t, line)
    t.last = line
  end

  if t.made >= BATCH * 2 and step == "Gathering" then
    t.quiet_since = t.quiet_since or now
    if now - t.quiet_since >= QUIET then return finish(t) end
  else
    t.quiet_since = nil
  end
  if now - t.t0 > TIMEOUT then return finish(t, "TIMEOUT after " .. (TIMEOUT / 3600) .. " min") end
  if now % 600 == 0 then write(t) end
end

function M.tick()
  local t = storage.overgrowth_scene
  if not t or t.done then return end
  local ok, err = pcall(tick_body, t)
  if not ok then
    finish(t, "tick error: " .. tostring(err))
    local player = game.get_player(t.player_index)
    if player then player.print("[Ratio] Overgrowth scene error: " .. tostring(err)) end
  end
end

function M.clear(player)
  local t = storage.overgrowth_scene
  storage.overgrowth_scene = nil
  local n = 0
  local ents = t and t.ents or {}
  for i = #ents, 1, -1 do
    local e = ents[i]
    if e.valid and e.destroy() then n = n + 1 end
  end
  if t and t.platform and t.platform.valid then pcall(function() t.platform.destroy() end) end
  player.print("[Ratio] Removed " .. n .. " overgrowth scene entities and its platform. The concrete stays.")
end

return M
