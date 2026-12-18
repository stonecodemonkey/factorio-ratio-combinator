-- /ratio-scene overgrowth: the overgrowth soil guide, run as a whole loop.
-- Gleba: a Ratio combinator running scene_scripts.overgrowth_gleba (batch 5,
-- so 50 eggs an order), in a roboport's logistic network with a storage chest
-- holding soil, seeds and spoilage for two batches, a requester chest feeding
-- one assembling machine 3 set to overgrowth yumako soil, a radar in universe
-- mode on the biter-egg channel, and a landing pad set to Set requests. The
-- requester chest is also an egg burner's chest (scene_scripts.overgrowth_burner,
-- margin 2 min): a Spoiled first inserter into a heating tower, so eggs that
-- wait too long burn instead of hatching.
-- A shuttle platform whose home is Nauvis: a radar on the same channel, a
-- Ratio combinator running scene_scripts.overgrowth_platform, the hub reading
-- its requests from red and sending its contents on green, and a schedule of
-- two stops: Nauvis until G > 0 (the script's go: eggs on board and Gleba has
-- confirmed the order), and Gleba until the hub holds no biter eggs.
-- Nauvis: the egg burner (scene_scripts.overgrowth_nauvis, margin 20 min):
-- a passive provider chest of biter eggs, a bulk inserter set to Spoiled
-- first into a heating tower, and a radar on the same channel carrying N,
-- the fresh eggs, to Gleba. It starts with 100 eggs 5 min from hatching, 100
-- at 15 min and 30 fresh ones (28 min left), below the 50 an order needs.
-- Simulated, because a test platform has no thrusters and Nauvis has no
-- silo or spawners: the trip (TRAVEL ticks, then space_location is set), the
-- rocket (SUPPLY ticks after the platform arrives, the eggs it asks for move
-- from the Nauvis chest to the hub with their freshness), and the spawners
-- (5 fresh eggs into the chest every 10 s).
-- The rest is the game: the radars, the schedule, the cargo pod to the pad,
-- the robots, the assembler, the burner inserter and the heating tower.
-- Expected: two orders, each only once Nauvis reports 50 fresh eggs, ten
-- soils made, the old eggs burned, every egg sent with 20 min or more left,
-- then Gathering with no third order.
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
local MARGIN = 20 * 3600                     -- the Nauvis script's margin, in ticks
local EGG_LIFE = 30 * 3600                   -- biter eggs spoil in 30 min
local SPAWN = 600                            -- ticks between simulated spawner outputs
local START_EGGS = { { 100, 5 }, { 100, 15 }, { 30, 28 } }   -- count, minutes left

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

  -- The egg burner on the requester chest: its own combinator, a Spoiled
  -- first inserter and a heating tower.
  x, y = at(7.5, 6.5); t.gleba_tower = place(t, s, "heating-tower", x, y)
  x, y = at(9.5, 6.5); local burner = inserter_toward(t, s, x, y, { at(7.5, 6.5) })
  ok, err = pcall(function()
    burner.inserter_spoil_priority = "spoiled-first"
    burner.inserter_stack_size_override = 1
    local cb = burner.get_or_create_control_behavior()
    cb.circuit_enable_disable = true
    cb.circuit_condition = { first_signal = sig("E"), comparator = ">", constant = 0 }
  end)
  if not ok then note(t, "Gleba burner inserter: " .. tostring(err)) end
  x, y = at(8.5, 3); t.gleba_burner = place(t, s, entity.HOST, x, y, D.north)
  entity.register(t.gleba_burner, scripts.overgrowth_burner)
  wire(t, t.requester, W.circuit_red, t.gleba_burner, W.combinator_input_red, "the requester chest to the Gleba burner")
  wire(t, t.gleba_burner, W.combinator_output_red, burner, W.circuit_red, "the Gleba burner to its inserter")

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

local function build_nauvis(t)
  local s = game.planets.nauvis.surface
  t.nauvis = s
  local ox, oy = AT.x, AT.y
  clear_ground(s, { { ox, oy }, { ox + 22, oy + 14 } })
  local function at(x, y) return ox + x, oy + y end
  local x, y
  power(t, s, at(6, 4))
  x, y = at(10.5, 4.5); t.egg_chest = place(t, s, "passive-provider-chest", x, y)
  x, y = at(10.5, 7.5); t.tower = place(t, s, "heating-tower", x, y)
  x, y = at(10.5, 5.5); local burner = inserter_toward(t, s, x, y, { at(10.5, 7.5) })
  local ok, err = pcall(function()
    burner.inserter_spoil_priority = "spoiled-first"
    burner.use_filters = true                    -- the script sets them: due eggs, then spoilage
    burner.inserter_filter_mode = "whitelist"
    local cb = burner.get_or_create_control_behavior()
    cb.circuit_enable_disable = true
    cb.circuit_condition = { first_signal = sig("E"), comparator = ">", constant = 0 }
    cb.circuit_set_filters = true
    cb.circuit_set_stack_size = true             -- signal S: every egg that is due
  end)
  if not ok then note(t, "burner inserter: " .. tostring(err)) end
  x, y = at(13.5, 4); t.nauvis_combinator = place(t, s, entity.HOST, x, y, D.north)
  entity.register(t.nauvis_combinator, scripts.overgrowth_nauvis)
  x, y = at(13.5, 8.5); t.radar_n = radar(t, s, x, y)
  wire(t, t.egg_chest, W.circuit_red, t.nauvis_combinator, W.combinator_input_red, "the egg chest to the Nauvis combinator")
  wire(t, t.nauvis_combinator, W.combinator_output_green, burner, W.circuit_green, "the Nauvis combinator to the burner inserter")
  wire(t, t.nauvis_combinator, W.combinator_output_red, t.radar_n, W.circuit_red, "the Nauvis combinator to its radar")
  for _, e in ipairs(START_EGGS) do
    t.egg_chest.insert({ name = "biter-egg", count = e[1], spoil_percent = 1 - e[2] / 30 })
  end
  t.next_spawn = game.tick + SPAWN
end

local function build_platform(t)
  local p = t.force.create_space_platform({ name = PLATFORM_NAME, planet = "nauvis", starter_pack = "space-platform-starter-pack" })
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
    sch.add_record({ station = "nauvis", wait_conditions = {
      { type = "circuit", condition = { first_signal = sig("G"), comparator = ">", constant = 0 } } } })
    sch.add_record({ station = "gleba", wait_conditions = {
      { type = "item_count", condition = { first_signal = { type = "item", name = "biter-egg" }, comparator = "=", constant = 0 } } } })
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
    asks = 0, made = 0, last = "", last_nauvis = "", bad_asks = 0, sent_min = nil, spawned = 0 }
  storage.overgrowth_scene = t
  for _, name in ipairs({ "gleba", "nauvis" }) do pcall(function() player.force.unlock_space_location(name) end) end
  pcall(function() player.force.recipes[SOIL].enabled = true end)
  local ok, err = pcall(build_gleba, t)
  if not ok then note(t, "Gleba build stopped: " .. tostring(err)) end
  ok, err = pcall(build_nauvis, t)
  if not ok then note(t, "Nauvis build stopped: " .. tostring(err)) end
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

-- The stacks of biter eggs in an inventory, as minutes left, and the least.
local function ages(inv)
  local parts, least = {}, nil
  for i = 1, #inv do
    local st = inv[i]
    if st.valid_for_read and st.name == "biter-egg" then
      local left = (st.spoil_tick - game.tick) / 3600
      parts[#parts + 1] = string.format("%d@%.1fmin", st.count, left)
      if not least or left < least then least = left end
    end
  end
  return #parts > 0 and table.concat(parts, " ") or "none", least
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
  local chest_ages, least = "?", nil
  pcall(function() chest_ages, least = ages(t.egg_chest.get_inventory(defines.inventory.chest)) end)
  local fresh_chest = least == nil or least >= MARGIN / 3600 - 0.1
  local fresh_sent = t.sent_min ~= nil and t.sent_min >= MARGIN / 3600
  local passed = t.made == want and t.asks == 2 and t.bad_asks == 0 and fresh_chest and fresh_sent
  add(t, string.format("%s: %d orders (2 expected), %d asked before Nauvis had 50 fresh (0 expected), %d soil made (%d expected); freshest-first check: least time left on an egg sent %s min (20 or more expected); Nauvis chest now %s (%s); eggs left on Gleba: pad %d, network %s, requester %d, assembler %d",
    passed and "PASS" or "FAIL", t.asks, t.bad_asks, t.made, want, t.sent_min and string.format("%.1f", t.sent_min) or "none",
    chest_ages, fresh_chest and "nothing under 20 min" or "SOME UNDER 20 MIN", count(t.pad, "biter-egg"), tostring(network_eggs(t)),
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

  -- The scripted spawners: 5 fresh eggs into the Nauvis chest every 10 s.
  if t.egg_chest and t.egg_chest.valid and now >= t.next_spawn then
    t.egg_chest.insert({ name = "biter-egg", count = 5 })
    t.spawned = t.spawned + 5
    t.next_spawn = now + SPAWN
  end

  -- The scripted rocket: the eggs the hub asks for move from the Nauvis chest,
  -- freshest stacks first as the burner has left them, keeping their freshness.
  local wanted = signal_on(t.radar_p, W.circuit_red, sig("F"))
  local have = count(t.hub, "biter-egg")
  if here == "nauvis" and wanted > have then
    if not t.supply then
      t.supply = now + SUPPLY
    elseif now >= t.supply then
      local inv = t.egg_chest.get_inventory(defines.inventory.chest)
      local need, moved, least = wanted - have, 0, nil
      for i = 1, #inv do
        local st = inv[i]
        if need > 0 and st.valid_for_read and st.name == "biter-egg" and st.quality.name == "normal" then
          local n = math.min(need, st.count)
          local pct, left = st.spoil_percent, (st.spoil_tick - now) / 3600
          t.hub.insert({ name = "biter-egg", count = n, spoil_percent = pct })
          st.count = st.count - n
          need, moved = need - n, moved + n
          if not least or left < least then least = left end
        end
      end
      if least and (not t.sent_min or least < t.sent_min) then t.sent_min = least end
      add(t, string.format("Nauvis rocket: %d biter eggs from the Nauvis chest to the hub (asked %d), least time left %s min (scripted rocket)",
        moved, wanted - have, least and string.format("%.1f", least) or "-"))
      t.supply = nil
    end
  else
    t.supply = nil
  end

  -- Gleba's step, from what its combinator sends.
  local f = signal_on(t.radar_g, W.circuit_red, sig("F"))
  local pad_req = signal_on(t.pad, W.circuit_green, { type = "item", name = "biter-egg" })
  local step = f > 0 and "Asked" or (pad_req > 0 and "Sent" or "Gathering")
  local n_seen = signal_on(t.radar_g, W.circuit_red, sig("N"))
  if step == "Asked" and t.step ~= "Asked" then
    t.asks = t.asks + 1
    -- The combinator decided on last tick's wires: N then was at most what it is now plus a spawn.
    if n_seen < BATCH * 10 then t.bad_asks = t.bad_asks + 1 end
    add(t, string.format("order %d: Gleba asks with N = %d fresh eggs on Nauvis", t.asks, n_seen))
  end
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
  if now % 600 == 0 and t.egg_chest and t.egg_chest.valid then
    local chest = ages(t.egg_chest.get_inventory(defines.inventory.chest))
    local nline = string.format("Nauvis chest %s | N on Gleba's radar %d | Nauvis tower holds %d | Gleba requester chest %s, Gleba tower holds %d",
      chest, n_seen, count(t.tower, "biter-egg"),
      (ages(t.requester.get_inventory(defines.inventory.chest))), count(t.gleba_tower, "biter-egg"))
    if nline ~= t.last_nauvis then add(t, nline); t.last_nauvis = nline end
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
