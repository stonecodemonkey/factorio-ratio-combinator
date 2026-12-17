-- /ratio-scene <name>: builds the setup from one scenario guide to the
-- player's right, on concrete with a stone-path border, powered by an
-- electric energy interface, ready for its screenshot.
-- /ratio-scene clear removes the entities; the tiles stay.
-- Problems go to script-output/ratio-scene.txt.
local entity = require("ratio/entity")
local scripts = require("ratio/scene_scripts")
local crusher = require("ratio/scene_crusher")
local balance = require("ratio/scene_balance")
local unload = require("ratio/scene_unload")
local cargo = require("ratio/scene_cargo")
local overgrowth = require("ratio/scene_overgrowth")
local game_alerts = require("ratio/game_alerts")
local probe_eggburn = require("ratio/probe_eggburn")

local M = {}

local W = defines.wire_connector_id
local D = defines.direction
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true, plant = true }
local KEEP = { character = true, resource = true }

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function note(b, s) b.notes[#b.notes + 1] = s end

local function place(b, name, x, y, direction)
  local e = b.surface.create_entity({
    name = name, position = { b.o.x + x, b.o.y + y }, force = b.force,
    direction = direction or D.north, create_build_effect_smoke = false,
  })
  if not e then error("could not place " .. name .. " at " .. x .. ", " .. y) end
  b.ents[#b.ents + 1] = e
  return e
end

local function wire(b, a, a_id, c, c_id, what)
  local ok = pcall(function()
    if not a.get_wire_connector(a_id, true).connect_to(c.get_wire_connector(c_id, true), false, defines.wire_origin.player) then
      error("refused")
    end
  end)
  if not ok then note(b, "could not wire " .. what) end
end

local function copper(a, c)
  pcall(function()
    local p, q = a.get_wire_connector(W.pole_copper, true), c.get_wire_connector(W.pole_copper, true)
    if not p.is_connected_to(q) then p.connect_to(q, false) end
  end)
end

local function fill(b, e, items)
  local inv = e.get_inventory(defines.inventory.chest)
  for _, it in ipairs(items) do
    local got = inv.insert({ name = it[1], count = it[2] })
    if got < it[2] then note(b, e.name .. ": only " .. got .. " of " .. it[2] .. " " .. it[1] .. " fitted") end
  end
end

local function virtual(c) return { type = "virtual", name = "signal-" .. c } end

-- Clears the area, paves it and powers it. Substations every 16 tiles along
-- the middle row cover a strip 18 tiles high.
local function ground(b)
  for _, e in ipairs(b.surface.find_entities_filtered({ area = b.area })) do
    if NATURAL[e.type] and e.valid then e.destroy() end
  end
  b.surface.destroy_decoratives({ area = b.area })
  local water, tiles = {}, {}
  for x = 0, b.w - 1 do
    for y = 0, b.h - 1 do
      local tx, ty = b.o.x + x, b.o.y + y
      local is_water = false
      pcall(function() is_water = b.surface.get_tile(tx, ty).collides_with("water_tile") end)
      if is_water then water[#water + 1] = { name = "landfill", position = { tx, ty } } end
      local border = x == 0 or y == 0 or x == b.w - 1 or y == b.h - 1
      tiles[#tiles + 1] = { name = border and "stone-path" or "concrete", position = { tx, ty } }
    end
  end
  if #water > 0 then b.surface.set_tiles(water) end
  b.surface.set_tiles(tiles)
  if b.own_power then return end

  local eei = place(b, "electric-energy-interface", 2, 2)
  pcall(function()
    eei.electric_buffer_size = 1e12
    eei.power_production = 1e9
  end)
  local prev = eei
  for x = 3, b.w - 3, 16 do
    local sub = place(b, "substation", x, math.floor(b.h / 2))
    copper(prev, sub)
    prev = sub
  end
end

---------------------------------------------------------------------------
-- Scenes
---------------------------------------------------------------------------
local SCENES = {}

-- Logistics stock alarms: a roboport with robots, storage chests stocked so
-- that iron is low and processing units are high, the Ratio combinator with
-- the guide's script, and two programmable speakers on its red output.
SCENES.alarms = {
  w = 30, h = 14,
  title = "Logistics stock alarms",
  build = function(b)
    local port = place(b, "roboport", 7, 7)
    pcall(function()
      port.get_inventory(defines.inventory.roboport_robot).insert({ name = "logistic-robot", count = 10 })
    end)

    -- 3,000 iron (low: under 5,000), 6,000 copper and 2,000 steel (fine),
    -- 2,500 processing units (high: over 2,000).
    local stock = {
      { "iron-plate", 3000 }, { "copper-plate", 3000 }, { "copper-plate", 3000 },
      { "steel-plate", 2000 }, { "processing-unit", 2500 },
    }
    for i, it in ipairs(stock) do
      fill(b, place(b, "storage-chest", 11.5 + i, 7.5), { it })
    end

    local r = place(b, entity.HOST, 22.5, 8)
    entity.register(r, scripts.alarms)

    local speakers = {
      { y = 5.5, signal = "L", message = "Stock low", icon = { type = "item", name = "iron-plate" } },
      { y = 10.5, signal = "H", message = "Stock high", icon = { type = "item", name = "processing-unit" } },
    }
    local prev, prev_id = r, W.combinator_output_red
    for _, s in ipairs(speakers) do
      local sp = place(b, "programmable-speaker", 26.5, s.y)
      wire(b, prev, prev_id, sp, W.circuit_red, "the combinator to the " .. s.message .. " speaker")
      prev, prev_id = sp, W.circuit_red
      local ok, err = pcall(function()
        sp.get_or_create_control_behavior().circuit_condition =
          { first_signal = virtual(s.signal), comparator = ">", constant = 0 }
      end)
      if not ok then note(b, s.message .. " speaker: could not set the condition: " .. tostring(err)) end
      ok, err = pcall(function()
        sp.alert_parameters = { show_alert = true, show_on_map = true, icon_signal_id = s.icon, alert_message = s.message }
      end)
      if not ok then note(b, s.message .. " speaker: could not set the alert: " .. tostring(err)) end
      ok, err = pcall(function()
        local p = sp.parameters
        p.playback_mode = "global"
        sp.parameters = p
      end)
      if not ok then note(b, s.message .. " speaker: could not make it play globally: " .. tostring(err)) end
    end
    return "Roboport with 10 robots, 5 storage chests (3,000 iron: low; 2,500 processing units: high), " ..
      "the alarm combinator and two speakers. Both alarms sound after 30 seconds."
  end,
}

-- Game alerts (spec 16): five Ratio combinators in a row, each with a sign
-- of what it shows. 1: an alert the player switches with a constant
-- combinator. 2: two alerts and a warn at once, with rich-text icons. 3: an
-- alert on for 20 s of every 40 s. 4: an alert that flickers (1 s of every
-- 3 s). 5: game alerts off, alert always on. Plus an empty combinator for
-- the paste test.
local GAME_ALERT_SCRIPTS = {
  { on = true, label = "1 switch", source = 'alert "Switch: iron plates low" when red_in[#signal-A] > 0' },
  { on = true, label = "2 joined", source = table.concat({
    'alert "[item=iron-ore] Iron ore low" when true',
    'alert "[item=coal] Coal low" when true',
    'warn "[item=copper-ore] Copper ore getting low" when true',
  }, "\n") },
  { on = true, label = "3 timer", source = 'alert "Timer: on 20 s of every 40 s" when tick % 2400 < 1200\nshow "seconds into the cycle" (tick % 2400) / 60' },
  { on = true, label = "4 flicker", source = 'alert "Flicker: on 1 s of every 3 s" when tick % 180 < 60' },
  { on = false, label = "5 off", source = 'alert "Game alerts off: you should not see this one" when true' },
}

SCENES.gamealerts = {
  w = 34, h = 12,
  title = "Game alerts",
  build = function(b)
    for i, s in ipairs(GAME_ALERT_SCRIPTS) do
      local x = 2.5 + i * 5
      local r = place(b, entity.HOST, x, 6)
      local rec = entity.register(r, s.source)
      if s.on then game_alerts.set(rec, r.unit_number, true) end
      if i == 1 then
        local cc = place(b, "constant-combinator", x, 9.5)
        local cb = cc.get_or_create_control_behavior()
        cb.get_section(1).set_slot(1, { value = { type = "virtual", name = "signal-A", quality = "normal" }, min = 1 })
        cb.enabled = false
        wire(b, cc, W.circuit_red, r, W.combinator_input_red, "the switch to combinator 1")
      end
      b.ents[#b.ents + 1] = rendering.draw_text({ text = s.label, surface = b.surface, target = { b.o.x + x - 1.5, b.o.y + 3 }, color = { 1, 1, 1 }, scale = 1.5 })
    end
    -- Built by script, so no build event registers it: do it here.
    entity.register(place(b, entity.HOST, 32.5, 6), "")
    return "Combinators 1-4 have game alerts on, 5 has them off, the last one is empty (for the paste test). " ..
      "Combinator 1's constant combinator is the switch: turn it on for an alert."
  end,
}

-- Stuck train alarm: two tracks with a train stuck on each, a radar, the
-- Ratio combinator with the guide's script and a programmable speaker.
--   Top track:    a parked train holds the block past a signal, so the
--                 second train waits at the signal.
--   Bottom track: the stop is on a separate piece of track: no path.
-- Placements follow /ratio-probe trains: straight rails on odd tiles, a stop
-- 2 tiles to the right of an eastbound track, signals at the rail end's own
-- outgoing-signal location.
SCENES.trains = {
  w = 90, h = 34,
  title = "Stuck train alarm",
  own_power = true,          -- the usual power row would cross the tracks
  build = function(b)
    local function odd(v) v = math.floor(v); return (v % 2 == 0) and v + 1 or v end
    local x0, ty, by = odd(b.o.x + 4), odd(b.o.y + 7), odd(b.o.y + 17)
    local function abs_place(name, x, y, dir)
      local e = b.surface.create_entity({ name = name, position = { x, y }, direction = dir or D.north,
        force = b.force, create_build_effect_smoke = false })
      if not e then error("could not place " .. name .. " at " .. x .. ", " .. y) end
      b.ents[#b.ents + 1] = e
      return e
    end
    local function rails(y, from, to)
      for k = from, to do abs_place("straight-rail", x0 + 2 * k, y, D.east) end
    end
    local function loco(x, y)
      local e = abs_place("locomotive", x, y, D.east)
      e.get_inventory(defines.inventory.fuel).insert({ name = "nuclear-fuel", count = 1 })
      abs_place("cargo-wagon", x - 7, y, D.east)
      return e.train
    end
    local function send(train, station)
      train.schedule = { current = 1, records = { { station = station,
        wait_conditions = { { type = "time", compare_type = "or", ticks = 36000 } } } } }
      train.manual_mode = false
    end

    -- Top track: stuck at a signal.
    rails(ty, 0, 40)
    local stop = abs_place("train-stop", x0 + 76, ty + 2, D.east)
    stop.backer_name = "Iron pickup"
    local rail = b.surface.find_entities_filtered({ name = "straight-rail", position = { x0 + 40, ty } })[1]
    for _, rd in ipairs({ defines.rail_direction.front, defines.rail_direction.back }) do
      local e = rail.get_rail_end(rd)
      if e.location.direction == D.east then
        local loc = e.out_signal_location
        abs_place("rail-signal", loc.position.x, loc.position.y, loc.direction)
      end
    end
    loco(x0 + 62, ty)                                   -- parked, manual
    send(loco(x0 + 20, ty), "Iron pickup")

    -- Bottom track: no path.
    rails(by, 0, 15)
    rails(by, 25, 40)
    local island = abs_place("train-stop", x0 + 76, by + 2, D.east)
    island.backer_name = "Copper drop"
    send(loco(x0 + 20, by), "Copper drop")

    -- The combinator, its speaker and a radar, with power.
    local r = place(b, entity.HOST, 30.5, 27)
    entity.register(r, scripts.trains)
    local sp = place(b, "programmable-speaker", 35.5, 27.5)
    wire(b, r, W.combinator_output_red, sp, W.circuit_red, "the combinator to the speaker")
    local ok, err = pcall(function()
      sp.get_or_create_control_behavior().circuit_condition = { first_signal = virtual("T"), comparator = ">", constant = 0 }
      sp.alert_parameters = { show_alert = true, show_on_map = true,
        icon_signal_id = { type = "item", name = "locomotive" }, alert_message = "Train stuck" }
      local p = sp.parameters
      p.playback_mode = "global"
      sp.parameters = p
    end)
    if not ok then note(b, "speaker settings: " .. tostring(err)) end
    place(b, "radar", 40.5, 27.5)
    place(b, "substation", 34, 30)
    local eei = place(b, "electric-energy-interface", 26, 30)
    pcall(function()
      eei.electric_buffer_size = 1e9
      eei.power_production = 1e7
    end)
    return "A train stuck at a signal (top), one with no path (bottom), the alarm combinator and a speaker. " ..
      "The alarm sounds after 1 minute; open the combinator to see the stuck-trains list."
  end,
}

-- Ratio billboard screens (spec 14.4, milestone B3): every case on one strip.
--   Top row:    the spec 14.3 example (medium), ten lines on seven rows with "+4 more" and a
--               cut label (large), exactly twelve rows in every colour (extra-large).
--   Bottom row: a program the board refuses (medium), an empty program (medium), and far to
--               the right a board outside the substations' reach, so its screen stays dark.
-- /ratio-scene shots takes screenshots by day and night and lists every board's rows.
SCENES.billboard = {
  w = 50, h = 24,
  title = "Ratio billboard screens",
  own_power = true,
  build = function(b)
    local force = b.force
    local tech = force.technologies["ratio-combinator"]
    if tech and not tech.researched then tech.researched = true end

    local eei = place(b, "electric-energy-interface", 2, 2)
    pcall(function()
      eei.electric_buffer_size = 1e12
      eei.power_production = 1e9
    end)
    -- Each substation powers 18 x 18 tiles: x 1 to 19 and 19 to 37, y 7 to 25.
    local s1 = place(b, "substation", 10, 16)
    local s2 = place(b, "substation", 28, 16)
    copper(eei, s1)
    copper(s1, s2)

    local boards = {
      { "ratio-billboard-medium", 5.5, 11.5, scripts.billboard_example, "the spec 14.3 example" },
      { "ratio-billboard-large", 16, 11.5, scripts.billboard_more, "ten lines, +4 more" },
      { "ratio-billboard-xl", 30, 11.5, scripts.billboard_full, "twelve rows" },
      { "ratio-billboard-medium", 5.5, 20.5, scripts.billboard_error, "a refused program" },
      { "ratio-billboard-medium", 13.5, 20.5, "", "an empty program" },
      { "ratio-billboard-medium", 45.5, 20.5, scripts.billboard_example, "no power" },
    }
    storage.scene.boards = {}
    for _, spec in ipairs(boards) do
      local e = place(b, spec[1], spec[2], spec[3])
      entity.register(e, spec[4])
      storage.scene.boards[#storage.scene.boards + 1] = { entity = e, what = spec[5] }
    end
    -- The example's inputs: 12,400 iron plates and 300 coal (coal low), no water.
    for _, i in ipairs({ 1, 6 }) do
      local board = storage.scene.boards[i].entity
      local cc = place(b, "constant-combinator", board.position.x - b.o.x, 13.5)
      local ok, err = pcall(function()
        local section = cc.get_or_create_control_behavior().get_section(1) or cc.get_control_behavior().add_section()
        section.set_slot(1, { value = { type = "item", name = "iron-plate", quality = "normal", comparator = "=" }, min = 12400 })
        section.set_slot(2, { value = { type = "item", name = "coal", quality = "normal", comparator = "=" }, min = 300 })
      end)
      if not ok then note(b, "constant combinator: " .. tostring(err)) end
      wire(b, cc, W.circuit_red, board, W.circuit_red, "the constant combinator to the board")
    end
    return "Six boards: top row example, +4 more, twelve rows; bottom row error, empty, and one " ..
      "far right with no power. Wait a second, then /ratio-scene shots."
  end,
}

-- Screenshots of the billboard scene by day and night, and every board's rows as drawn.
-- An inserter at (x, y) dropping into `to`: the facing is found by trying each
-- direction and keeping the one whose drop position is nearest the target.
local function inserter_into(b, name, x, y, to)
  local e = place(b, name, x, y)
  local function dist(p) return (p.x - to.position.x) ^ 2 + (p.y - to.position.y) ^ 2 end
  local best_dir, best = D.north, dist(e.drop_position)
  for _, dir in ipairs({ D.east, D.south, D.west }) do
    e.direction = dir
    local d = dist(e.drop_position)
    if d < best then best_dir, best = dir, d end
  end
  e.direction = best_dir
  return e
end

local function enable_on(b, e, letter, what)
  local ok, err = pcall(function()
    local cb = e.get_or_create_control_behavior()
    cb.circuit_enable_disable = true
    cb.circuit_condition = { first_signal = virtual(letter), comparator = ">", constant = 0 }
  end)
  if not ok then note(b, what .. ": could not set the enable condition: " .. tostring(err)) end
end

-- Egg burner (spec 17), on Gleba: a steel chest with three full stacks of
-- pentapod eggs (hatching in 60 s, 200 s and 900 s), a fast inserter set to
-- spoiled-first and enabled on E > 0, a heating tower, and the Ratio
-- combinator reading the chest. The 60 s stack is inside the 2 min window at
-- once and the 200 s stack enters it after 80 s: two short burns, then the
-- inserter stops with the fresh stack still in the chest.
SCENES.eggs = {
  w = 18, h = 10,
  title = "Egg burner",
  planet = "gleba",
  build = function(b)
    local chest = place(b, "steel-chest", 5.5, 5.5)
    local inv = chest.get_inventory(defines.inventory.chest)
    for slot, secs in ipairs({ 900, 60, 200 }) do
      inv[slot].set_stack({ name = "pentapod-egg", count = 20 })
      inv[slot].spoil_tick = game.tick + secs * 60
    end
    local tower = place(b, "heating-tower", 8.5, 5.5)
    local ins = inserter_into(b, "fast-inserter", 6.5, 5.5, tower)
    local ok, err = pcall(function() ins.inserter_spoil_priority = "spoiled-first" end)
    if not ok then note(b, "inserter: could not set spoiled-first: " .. tostring(err)) end
    enable_on(b, ins, "E", "burner inserter")
    local r = place(b, entity.HOST, 5.5, 8)
    entity.register(r, scripts.eggs)
    wire(b, chest, W.circuit_red, r, W.combinator_input_red, "the chest to the combinator")
    wire(b, r, W.combinator_output_red, ins, W.circuit_red, "the combinator to the inserter")
    b.center = { 7, 6 }
    return "A chest with three stacks of 20 eggs, hatching in 60 s, 200 s and 900 s. The inserter should burn the 60 s stack at once, " ..
      "the 200 s stack after about 80 s, and leave the fresh stack."
  end,
}

-- Backup steam: solar panels and accumulators, a boiler with two steam engines
-- on water from an infinity pipe, a fuel chest and inserter, two radars as the
-- load, and the Ratio combinator. Its own power network; the accumulators
-- start at 15%, so the backup is on.
SCENES.steam = {
  w = 34, h = 20, own_power = true,
  title = "Backup steam",
  build = function(b)
    local poles = {}
    for _, p in ipairs({ { 6.5, 6.5 }, { 12.5, 6.5 }, { 14.5, 12.5 }, { 17.5, 16.5 }, { 23.5, 8.5 }, { 24.5, 13.5 } }) do
      local pole = place(b, "medium-electric-pole", p[1], p[2])
      if #poles > 0 then copper(poles[#poles], pole) end
      poles[#poles + 1] = pole
    end
    for _, p in ipairs({ { 3.5, 4.5 }, { 6.5, 4.5 }, { 9.5, 4.5 } }) do
      place(b, "solar-panel", p[1], p[2])
    end
    local accs = {}
    for i, x in ipairs({ 3, 5, 7, 9 }) do
      accs[i] = place(b, "accumulator", x, 8)
      pcall(function() accs[i].energy = 0.15 * 5e6 end)
    end
    local boiler = place(b, "boiler", 20.5, 14, D.north)
    place(b, "steam-engine", 20.5, 10.5, D.north)
    place(b, "steam-engine", 20.5, 5.5, D.north)
    local water = place(b, "infinity-pipe", 18.5, 14.5)
    local ok, err = pcall(function()
      water.set_infinity_pipe_filter({ name = "water", percentage = 1, temperature = 15, mode = "at-least" })
    end)
    if not ok then note(b, "infinity pipe: " .. tostring(err)) end
    local chest = place(b, "iron-chest", 20.5, 16.5)
    fill(b, chest, { { "coal", 100 } })
    local feed = inserter_into(b, "inserter", 20.5, 15.5, boiler)
    enable_on(b, feed, "S", "fuel inserter")
    place(b, "radar", 27.5, 5.5)
    place(b, "radar", 27.5, 9.5)
    local r = place(b, entity.HOST, 16.5, 12)
    entity.register(r, scripts.backup_steam)
    wire(b, accs[4], W.circuit_red, r, W.combinator_input_red, "the accumulator to the combinator")
    wire(b, r, W.combinator_output_red, feed, W.circuit_red, "the combinator to the fuel inserter")
    ok, err = pcall(function() accs[4].get_or_create_control_behavior().read_charge = true end)
    if not ok then note(b, "accumulator: " .. tostring(err)) end
    b.center = { 16, 10 }
    return "3 solar panels, 4 accumulators at 15%, a boiler with 2 steam engines, 2 radars as the load. The backup should be on."
  end,
}

-- Nuclear fuel saver: a reactor with a cell chest and inserter, a spent-cell
-- inserter and chest, two storage tanks at 20% steam, and the Ratio combinator.
-- With the steam low and the reactor empty, it loads one cell.
SCENES.nuclear = {
  w = 28, h = 16,
  title = "Nuclear fuel saver",
  build = function(b)
    local reactor = place(b, "nuclear-reactor", 8.5, 9.5)
    local cells = place(b, "iron-chest", 8.5, 5.5)
    fill(b, cells, { { "uranium-fuel-cell", 10 } })
    local feed = inserter_into(b, "fast-inserter", 8.5, 6.5, reactor)
    enable_on(b, feed, "F", "cell inserter")
    pcall(function() feed.get_or_create_control_behavior().circuit_set_stack_size = true end)
    local spent = place(b, "iron-chest", 13.5, 9.5)
    inserter_into(b, "fast-inserter", 12.5, 9.5, spent)
    local tanks = {}
    for i, y in ipairs({ 5.5, 10.5 }) do
      tanks[i] = place(b, "storage-tank", 22.5, y)
      local ok, err = pcall(function() tanks[i].insert_fluid({ name = "steam", amount = 5000, temperature = 500 }) end)
      if not ok then note(b, "tank: " .. tostring(err)) end
    end
    wire(b, tanks[1], W.circuit_green, tanks[2], W.circuit_green, "the two tanks")
    local r = place(b, entity.HOST, 17.5, 13)
    entity.register(r, scripts.nuclear)
    wire(b, reactor, W.circuit_red, r, W.combinator_input_red, "the reactor to the combinator")
    wire(b, tanks[2], W.circuit_green, r, W.combinator_input_green, "the tanks to the combinator")
    wire(b, r, W.combinator_output_red, feed, W.circuit_red, "the combinator to the cell inserter")
    local ok, err = pcall(function()
      local cb = reactor.get_or_create_control_behavior()
      cb.read_fuel = true
      cb.read_temperature = true
    end)
    if not ok then note(b, "reactor: " .. tostring(err)) end
    b.center = { 14, 8 }
    return "A reactor, 10 cells, two tanks at 20% steam. The combinator should load one cell."
  end,
}

-- Aquilo heating: a heating tower at 90 C with heat pipes to a few inserters,
-- a fuel chest with 40 coal (under the reserve) and its inserter, and the
-- Ratio combinator. Builds on any surface; only Aquilo freezes.
SCENES.aquilo = {
  w = 26, h = 16,
  title = "Aquilo heating",
  build = function(b)
    local tower = place(b, "heating-tower", 8.5, 8.5)
    pcall(function() tower.temperature = 90 end)
    for x = 10.5, 17.5 do place(b, "heat-pipe", x, 8.5) end
    for _, x in ipairs({ 12.5, 15.5 }) do
      place(b, "iron-chest", x, 6.5)
      place(b, "inserter", x, 7.5, D.north)
    end
    -- Fuel from the left: the tower's picture is taller than its 3 x 3 tiles
    -- and hides an inserter on its top edge.
    local chest = place(b, "iron-chest", 5.5, 8.5)
    fill(b, chest, { { "coal", 40 } })
    local feed = inserter_into(b, "inserter", 6.5, 8.5, tower)
    enable_on(b, feed, "H", "fuel inserter")
    local r = place(b, entity.HOST, 13.5, 12)
    entity.register(r, scripts.aquilo)
    wire(b, tower, W.circuit_red, r, W.combinator_input_red, "the tower to the combinator")
    wire(b, chest, W.circuit_green, r, W.combinator_input_green, "the chest to the combinator")
    wire(b, r, W.combinator_output_red, feed, W.circuit_red, "the combinator to the fuel inserter")
    local ok, err = pcall(function()
      local cb = tower.get_or_create_control_behavior()
      cb.read_fuel = true
      cb.read_temperature = true
    end)
    if not ok then note(b, "heating tower: " .. tostring(err)) end
    b.center = { 13, 8 }
    return "A heating tower at 90 C, heat pipes, 40 coal in the chest. The combinator should feed it and warn that the chest is low."
  end,
}

-- Belt throughput meter: an infinity chest and a loader feed a turbo belt at
-- full speed, a second loader empties it into a voiding infinity chest; one
-- belt piece in Pulse mode feeds the Ratio combinator.
SCENES.belt = {
  w = 30, h = 12,
  title = "Belt throughput meter",
  build = function(b)
    local src = place(b, "infinity-chest", 3.5, 4.5)
    local ok, err = pcall(function()
      src.set_infinity_container_filter(1, { name = "iron-plate", count = 100, mode = "exactly" })
    end)
    if not ok then note(b, "source chest: " .. tostring(err)) end
    local ok1, e1 = pcall(function()
      local l = b.surface.create_entity({ name = "turbo-loader", position = { b.o.x + 5, b.o.y + 4.5 }, direction = D.east,
        type = "output", force = b.force, create_build_effect_smoke = false })
      b.ents[#b.ents + 1] = l
    end)
    if not ok1 then note(b, "source loader: " .. tostring(e1)) end
    local belts = {}
    for x = 6, 24 do belts[#belts + 1] = place(b, "turbo-transport-belt", x + 0.5, 4.5, D.east) end
    local ok2, e2 = pcall(function()
      local l = b.surface.create_entity({ name = "turbo-loader", position = { b.o.x + 26, b.o.y + 4.5 }, direction = D.east,
        type = "input", force = b.force, create_build_effect_smoke = false })
      b.ents[#b.ents + 1] = l
    end)
    if not ok2 then note(b, "sink loader: " .. tostring(e2)) end
    local sink = place(b, "infinity-chest", 27.5, 4.5)
    pcall(function() sink.remove_unfiltered_items = true end)
    local reader = belts[9]
    ok, err = pcall(function()
      local cb = reader.get_or_create_control_behavior()
      cb.read_contents = true
      cb.read_contents_mode = defines.control_behavior.transport_belt.content_read_mode.pulse
    end)
    if not ok then note(b, "belt reader: " .. tostring(err)) end
    local r = place(b, entity.HOST, 14.5, 8)
    entity.register(r, scripts.belt)
    wire(b, reader, W.circuit_red, r, W.combinator_input_red, "the belt piece to the combinator")
    b.center = { 15, 6 }
    return "A turbo belt at full speed, one piece in Pulse mode. After a minute the combinator should read about 3,600 a minute."
  end,
}

-- Steered belt split: a turbo belt split three ways by two splitters in a
-- staircase, each steered by its own Ratio combinator. A loader from an
-- infinity chest feeds it; loaders into deleting infinity chests empty the
-- three outputs. No power needed.
local function pulse_reader(b, belt)
  local ok, err = pcall(function()
    local cb = belt.get_or_create_control_behavior()
    cb.read_contents = true
    cb.read_contents_mode = defines.control_behavior.transport_belt.content_read_mode.pulse
  end)
  if not ok then note(b, "belt reader: " .. tostring(err)) end
end

-- merge: steer the input side with the merge script (Steered belt merge).
local function steered(b, splitter, red_belt, green_belt, share, x, y, what, merge)
  local side = merge and "input" or "output"
  local ok, err = pcall(function()
    local cb = splitter.get_or_create_control_behavior()
    cb["set_" .. side .. "_side"] = true
    cb[side .. "_left_condition"] = { first_signal = virtual("L"), comparator = ">", constant = 0 }
    cb[side .. "_right_condition"] = { first_signal = virtual("R"), comparator = ">", constant = 0 }
  end)
  if not ok then note(b, what .. " splitter: " .. tostring(err)) end
  pulse_reader(b, red_belt)
  pulse_reader(b, green_belt)
  local r = place(b, entity.HOST, x, y)
  local src = merge and scripts.drain or scripts.balance
  entity.register(r, (src:gsub("const share = [%d/%.]+", "const share = " .. share, 1)))
  wire(b, red_belt, W.circuit_red, r, W.combinator_input_red, what .. ": red belt to the combinator")
  wire(b, green_belt, W.circuit_green, r, W.combinator_input_green, what .. ": green belt to the combinator")
  wire(b, r, W.combinator_output_red, splitter, W.circuit_red, what .. ": the combinator to the splitter")
end

SCENES.split = {
  w = 13, h = 22, own_power = true,
  title = "Steered belt split",
  build = function(b)
    local X = 3
    local function belts(x, from, to)
      local list = {}
      for y = from, to, -1 do list[y] = place(b, "turbo-transport-belt", x + 0.5, y + 0.5) end
      return list
    end
    local src = place(b, "infinity-chest", X + 0.5, 19.5)
    pcall(function() src.set_infinity_container_filter(1, { name = "iron-plate", count = 100, mode = "exactly" }) end)
    local ok, err = pcall(function()
      b.ents[#b.ents + 1] = b.surface.create_entity({ name = "turbo-loader", position = { b.o.x + X + 0.5, b.o.y + 18 },
        direction = D.north, type = "output", force = b.force, create_build_effect_smoke = false })
    end)
    if not ok then note(b, "source loader: " .. tostring(err)) end
    local input = belts(X, 16, 14)
    local s1 = place(b, "turbo-splitter", X + 1, 13.5)
    local o1 = belts(X, 12, 4)
    local mid = belts(X + 1, 12, 12)
    local s2 = place(b, "turbo-splitter", X + 2, 11.5)
    local o2 = belts(X + 1, 10, 4)
    local o3 = belts(X + 2, 10, 4)
    for k = 0, 2 do
      local ok2, err2 = pcall(function()
        b.ents[#b.ents + 1] = b.surface.create_entity({ name = "turbo-loader", position = { b.o.x + X + k + 0.5, b.o.y + 3 },
          direction = D.north, type = "input", force = b.force, create_build_effect_smoke = false })
      end)
      if not ok2 then note(b, "sink loader: " .. tostring(err2)) end
      local sink = place(b, "infinity-chest", X + k + 0.5, 1.5)
      pcall(function() sink.remove_unfiltered_items = true end)
    end
    steered(b, s1, o1[12], input[14], "1/3", X + 4.5, 14, "first splitter")
    steered(b, s2, o2[10], mid[12], "1/2", X + 5.5, 12, "second splitter")
    b.center = { 6, 11 }
    return "A full turbo belt split three ways. After a minute both combinators should show a measured share close to their target: 33.3% and 50%."
  end,
}

-- Steered belt merge: three full turbo belts (iron, copper, stone) merged onto
-- one by two splitters in a staircase, each steering its input side with its
-- own Ratio combinator, so each source gives a third. Loaders from infinity
-- chests feed them; a loader into a deleting infinity chest empties the
-- output. No power needed.
SCENES.merge = {
  w = 13, h = 22, own_power = true,
  title = "Steered belt merge",
  build = function(b)
    local X = 3
    local function belts(x, from, to)
      local list = {}
      for y = from, to, -1 do list[y] = place(b, "turbo-transport-belt", x + 0.5, y + 0.5) end
      return list
    end
    local function loader(x, y, kind)
      local ok, err = pcall(function()
        b.ents[#b.ents + 1] = b.surface.create_entity({ name = "turbo-loader", position = { b.o.x + x + 0.5, b.o.y + y },
          direction = D.north, type = kind, force = b.force, create_build_effect_smoke = false })
      end)
      if not ok then note(b, kind .. " loader: " .. tostring(err)) end
    end
    local feeds = {}
    for k, item in ipairs({ "iron-plate", "copper-plate", "stone" }) do
      local x = X + k - 1
      local chest = place(b, "infinity-chest", x + 0.5, 19.5)
      pcall(function() chest.set_infinity_container_filter(1, { name = item, count = 100, mode = "exactly" }) end)
      loader(x, 18, "output")
      feeds[k] = belts(x, 16, k == 3 and 11 or 14)
    end
    local m1 = place(b, "turbo-splitter", X + 1, 13.5)
    local mid = belts(X + 1, 12, 11)
    local m2 = place(b, "turbo-splitter", X + 2, 10.5)
    local out = belts(X + 2, 9, 4)
    loader(X + 2, 3, "input")
    local sink = place(b, "infinity-chest", X + 2.5, 1.5)
    pcall(function() sink.remove_unfiltered_items = true end)
    steered(b, m1, feeds[1][14], mid[12], "1/2", X + 4.5, 14, "first splitter", true)
    steered(b, m2, mid[11], out[9], "2/3", X + 5.5, 11, "second splitter", true)
    b.center = { 6, 11 }
    return "Three full turbo belts merged onto one. After a minute the combinators should show measured shares close to 50% and 66.7%, so each source gives a third."
  end,
}

-- Ore depletion forecast: a small iron patch, two electric drills into chests,
-- one drill reading the entire patch, the Ratio combinator and a speaker.
SCENES.ore = {
  w = 26, h = 14,
  title = "Ore depletion forecast",
  build = function(b)
    for x = 3, 12 do
      for y = 3, 9 do
        b.surface.create_entity({ name = "iron-ore", position = { b.o.x + x + 0.5, b.o.y + y + 0.5 }, amount = 60 })
      end
    end
    local drills = {}
    for i, x in ipairs({ 5.5, 10.5 }) do
      drills[i] = place(b, "electric-mining-drill", x, 6.5, D.north)
      local dp = drills[i].drop_position
      place(b, "iron-chest", dp.x - b.o.x, dp.y - b.o.y)
    end
    local ok, err = pcall(function()
      local cb = drills[2].get_or_create_control_behavior()
      cb.circuit_read_resources = true
      cb.resource_read_mode = defines.control_behavior.mining_drill.resource_read_mode.entire_patch
    end)
    if not ok then note(b, "drill reading: " .. tostring(err)) end
    local r = place(b, entity.HOST, 16.5, 7)
    entity.register(r, scripts.ore)
    wire(b, drills[2], W.circuit_red, r, W.combinator_input_red, "the drill to the combinator")
    local sp = place(b, "programmable-speaker", 20.5, 7.5)
    wire(b, r, W.combinator_output_red, sp, W.circuit_red, "the combinator to the speaker")
    pcall(function()
      sp.get_or_create_control_behavior().circuit_condition = { first_signal = virtual("D"), comparator = ">", constant = 0 }
      sp.alert_parameters = { show_alert = true, show_on_map = true,
        icon_signal_id = { type = "item", name = "iron-ore" }, alert_message = "Iron patch running out" }
    end)
    b.center = { 13, 7 }
    return "A 70-tile iron patch with 60 ore a tile and two drills. It runs out in about 70 minutes; the alarm sounds after the 10-minute window."
  end,
}

-- Rails for the train scenes: an eastbound straight track on odd tiles, as in
-- the stuck-train scene. Returns helpers in absolute coordinates.
local function track(b, y_rel, length)
  local function odd(v) v = math.floor(v); return (v % 2 == 0) and v + 1 or v end
  local x0, y = odd(b.o.x + 4), odd(b.o.y + y_rel)
  local function abs_place(name, x, yy, dir)
    local e = b.surface.create_entity({ name = name, position = { x, yy }, direction = dir or D.north,
      force = b.force, create_build_effect_smoke = false })
    if not e then error("could not place " .. name .. " at " .. x .. ", " .. yy) end
    b.ents[#b.ents + 1] = e
    return e
  end
  for k = 0, length do abs_place("straight-rail", x0 + 2 * k, y, D.east) end
  local t = { x0 = x0, y = y, place = abs_place }
  function t.stop(rel, name)
    local s = abs_place("train-stop", x0 + rel, y + 2, D.east)
    s.backer_name = name
    return s
  end
  function t.train(rel, wagon_items)
    local loco = abs_place("locomotive", x0 + rel, y, D.east)
    loco.get_inventory(defines.inventory.fuel).insert({ name = "nuclear-fuel", count = 1 })
    local wagon = abs_place("cargo-wagon", x0 + rel - 7, y, D.east)
    for _, it in ipairs(wagon_items or {}) do wagon.insert({ name = it[1], count = it[2] }) end
    return loco.train
  end
  return t
end

-- Station priority by need: three stops named "Iron drop" along one track,
-- each with a chest filled to a different level and its own combinator; a
-- train sent to "Iron drop" goes to the emptiest, the far one.
SCENES.priority = {
  w = 100, h = 20, own_power = true,
  title = "Station priority by need",
  build = function(b)
    local t = track(b, 7, 46)
    local fills = { { 30, 4320 }, { 56, 2400 }, { 82, 240 } }     -- per chest: 90%, 50%, 5%
    local eei = place(b, "electric-energy-interface", 2, 16)
    pcall(function() eei.electric_buffer_size = 1e9; eei.power_production = 1e7 end)
    -- A row of substations 15 tiles apart (their wire reach is 18) covers the
    -- whole scene: each powers 9 tiles either side, y 6 to 24.
    local prev = eei
    for x = 5, b.w - 5, 15 do
      local sub = place(b, "substation", x, 15)
      copper(prev, sub)
      prev = sub
    end
    for _, f in ipairs(fills) do
      local stop = t.stop(f[1], "Iron drop")
      local cx = stop.position.x - b.o.x
      local chests = {}
      for k = 1, 4 do
        chests[k] = t.place("steel-chest", stop.position.x + 1.5 + k, t.y + 2.5)
        fill(b, chests[k], { { "iron-plate", f[2] } })
        if k > 1 then wire(b, chests[k - 1], W.circuit_red, chests[k], W.circuit_red, "the station's chests") end
      end
      local r = place(b, entity.HOST, cx + 8.5, 11)
      entity.register(r, scripts.priority)
      wire(b, chests[4], W.circuit_red, r, W.combinator_input_red, "the chests to their combinator")
      wire(b, r, W.combinator_output_red, stop, W.circuit_red, "a combinator to its stop")
      pcall(function() stop.get_or_create_control_behavior().set_priority = true end)
    end
    local train = t.train(10)
    train.schedule = { current = 1, records = { { station = "Iron drop",
      wait_conditions = { { type = "time", compare_type = "or", ticks = 36000 } } } } }
    b.trains = { train }
    b.center = { 50, 9 }
    return "Three stops named Iron drop, 4 chests each at 90%, 50% and 5%. The train should drive past the first two to the emptiest."
  end,
}

-- Outpost resupply: a depot and two outposts named "Outpost supply" on one
-- track. The first outpost is stocked (closed), the second short of ammo
-- (open). The supply train goes past the first and unloads only ammo.
SCENES.outpost = {
  w = 100, h = 22, own_power = true,
  title = "Outpost resupply",
  build = function(b)
    local t = track(b, 7, 46)
    t.stop(20, "Supply depot")
    local eei = place(b, "electric-energy-interface", 2, 18)
    pcall(function() eei.electric_buffer_size = 1e9; eei.power_production = 1e7 end)
    -- A row of substations 15 tiles apart (their wire reach is 18) covers the
    -- whole scene: each powers 9 tiles either side, y 7 to 25.
    local prev = eei
    for x = 5, b.w - 5, 15 do
      local sub = place(b, "substation", x, 16)
      copper(prev, sub)
      prev = sub
    end
    local stocks = {
      { 52, { { "piercing-rounds-magazine", 400 }, { "repair-pack", 100 }, { "stone-wall", 200 } } },
      { 86, { { "piercing-rounds-magazine", 60 }, { "repair-pack", 100 }, { "stone-wall", 200 } } },
    }
    for _, o in ipairs(stocks) do
      local stop = t.stop(o[1], "Outpost supply")
      local sx = stop.position.x - b.o.x
      -- The wagon stops 7 tiles behind the locomotive, whose front is at the stop.
      local wx = stop.position.x - 10 + 0.5
      local chest = t.place("steel-chest", wx, t.y + 2.5)
      fill(b, chest, o[2])
      local ins = t.place("bulk-inserter", wx, t.y + 1.5)
      local function dist(p) return (p.x - chest.position.x) ^ 2 + (p.y - chest.position.y) ^ 2 end
      local best_dir, best = D.north, dist(ins.drop_position)
      for _, dir in ipairs({ D.east, D.south, D.west }) do
        ins.direction = dir
        if dist(ins.drop_position) < best then best_dir, best = dir, dist(ins.drop_position) end
      end
      ins.direction = best_dir
      pcall(function()
        local cb = ins.get_or_create_control_behavior()
        cb.circuit_set_filters = true
        cb.circuit_set_stack_size = true
        cb.circuit_enable_disable = true
        cb.circuit_condition = { first_signal = virtual("I"), comparator = ">", constant = 0 }
      end)
      local r = place(b, entity.HOST, sx + 4.5, 12)
      entity.register(r, scripts.outpost)
      wire(b, chest, W.circuit_red, r, W.combinator_input_red, "an outpost chest to its combinator")
      wire(b, stop, W.circuit_green, r, W.combinator_input_green, "a stop to its combinator's input")
      wire(b, r, W.combinator_output_red, stop, W.circuit_red, "a combinator to its stop")
      wire(b, r, W.combinator_output_green, ins, W.circuit_green, "a combinator to its inserter")
      pcall(function()
        local cb = stop.get_or_create_control_behavior()
        cb.read_from_train = true
        cb.read_stopped_train = true
        cb.circuit_enable_disable = true
        cb.circuit_condition = { first_signal = virtual("E"), comparator = ">", constant = 0 }
      end)
    end
    local train = t.train(18, { { "piercing-rounds-magazine", 1000 }, { "repair-pack", 200 }, { "stone-wall", 400 } })
    train.schedule = { current = 1, records = {
      { station = "Outpost supply", wait_conditions = { { type = "circuit", compare_type = "or",
        condition = { first_signal = { type = "virtual", name = "signal-check" }, comparator = ">", constant = 0 } } } },
    } }
    b.trains = { train }
    b.center = { 60, 9 }
    return "A depot and two outposts. The first is stocked and closed; the second is short of ammo. The train should pass the first, unload 340 ammo at the second and get check."
  end,
}

local function unlock(b, names)
  for _, n in ipairs(names) do
    local r = b.force.recipes[n]
    if r and not r.enabled then r.enabled = true end
    if not r then note(b, "no recipe " .. n) end
  end
end

local function set_filters(b, e, what)
  local ok, err = pcall(function() e.get_or_create_control_behavior().circuit_set_filters = true end)
  if not ok then note(b, what .. ": " .. tostring(err)) end
end

-- Quality sorter: a buffer chest of quality module 2s in every quality, a kept
-- chest already holding 50 rare (at the cap), the kept and recycler inserters,
-- a recycler dropping into a chest, and the Ratio combinator.
SCENES.sorter = {
  w = 24, h = 14,
  title = "Quality sorter",
  build = function(b)
    unlock(b, { "quality-module-2-recycling" })
    local buffer = place(b, "steel-chest", 10.5, 6.5)
    for _, q in ipairs({ { "normal", 30 }, { "uncommon", 10 }, { "rare", 6 }, { "epic", 3 }, { "legendary", 1 } }) do
      buffer.insert({ name = "quality-module-2", count = q[2], quality = q[1] })
    end
    local kept = place(b, "steel-chest", 12.5, 6.5)
    kept.insert({ name = "quality-module-2", count = 50, quality = "rare" })
    local keep_ins = inserter_into(b, "fast-inserter", 11.5, 6.5, kept)
    local recycler = place(b, "recycler", 8, 6, D.north)
    local rec_ins = inserter_into(b, "fast-inserter", 9.5, 6.5, recycler)
    place(b, "steel-chest", 7.5, 3.5)
    set_filters(b, keep_ins, "kept inserter")
    set_filters(b, rec_ins, "recycler inserter")
    local r = place(b, entity.HOST, 11.5, 10)
    entity.register(r, scripts.sorter)
    wire(b, kept, W.circuit_red, r, W.combinator_input_red, "the kept chest to the combinator")
    wire(b, buffer, W.circuit_green, r, W.combinator_input_green, "the buffer to the combinator")
    wire(b, r, W.combinator_output_red, keep_ins, W.circuit_red, "the combinator to the kept inserter")
    wire(b, r, W.combinator_output_green, rec_ins, W.circuit_green, "the combinator to the recycler inserter")
    b.center = { 11, 7 }
    return "A buffer of quality module 2s; rare is at its cap. Epic and legendary should go to the kept chest, the rest to the recycler."
  end,
}

-- Fulgora scrap overflow: three storage chests (solid fuel over the cap, ice
-- under it, holmium over it but kept), overflow inserters onto a belt to a
-- void recycler, and the Ratio combinator. The void loop's return inserter is
-- left out of the scene.
SCENES.scrap = {
  w = 30, h = 24,
  title = "Fulgora scrap overflow",
  build = function(b)
    unlock(b, { "solid-fuel-recycling", "ice-recycling", "holmium-ore-recycling" })
    -- A steel chest holds 48 stacks of 50, so each product gets two chests.
    local stock = { { 4.5, "solid-fuel", 4200 }, { 8.5, "ice", 2000 }, { 12.5, "holmium-ore", 4500 } }
    local chests, inserters = {}, {}
    for i, c in ipairs(stock) do
      local first = math.min(c[3], 2400)
      local pair = { place(b, "steel-chest", c[1], 5.5), place(b, "steel-chest", c[1] + 1, 5.5) }
      fill(b, pair[1], { { c[2], first } })
      if c[3] > first then fill(b, pair[2], { { c[2], c[3] - first } }) end
      for _, ch in ipairs(pair) do
        if #chests > 0 then wire(b, chests[#chests], W.circuit_red, ch, W.circuit_red, "the storage chests") end
        chests[#chests + 1] = ch
      end
      local ins = place(b, "fast-inserter", c[1], 6.5)
      local function dist(p) return (p.y - (b.o.y + 7.5)) ^ 2 + (p.x - (b.o.x + c[1])) ^ 2 end
      local best_dir, best = D.north, dist(ins.drop_position)
      for _, dir in ipairs({ D.east, D.south, D.west }) do
        ins.direction = dir
        if dist(ins.drop_position) < best then best_dir, best = dir, dist(ins.drop_position) end
      end
      ins.direction = best_dir
      set_filters(b, ins, c[2] .. " overflow inserter")
      inserters[i] = ins
    end
    for x = 4, 18 do place(b, "fast-transport-belt", x + 0.5, 7.5, D.east) end
    local recycler = place(b, "recycler", 21, 8, D.north)
    inserter_into(b, "fast-inserter", 19.5, 7.5, recycler)
    place(b, "steel-chest", 20.5, 5.5)
    local r = place(b, entity.HOST, 8.5, 11)
    entity.register(r, scripts.scrap)
    wire(b, chests[1], W.circuit_red, r, W.combinator_input_red, "the chests to the combinator")
    for i, ins in ipairs(inserters) do
      wire(b, r, W.combinator_output_red, ins, W.circuit_red, "the combinator to overflow inserter " .. i)
    end
    b.center = { 13, 7 }
    return "Solid fuel (4,200) is over the 4,000 cap; ice is under; holmium is over but kept. Only the solid fuel inserter should move, until 3,600."
  end,
}

-- One-assembler mall: a roboport with robots, storage chests with ingredients
-- and some finished items, an assembler with its requester chest, output
-- inserter and passive provider chest, and the Ratio combinator.
SCENES.mall = {
  w = 30, h = 16,
  title = "One-assembler mall",
  build = function(b)
    -- An assembler ignores a signal for a recipe the force hasn't unlocked,
    -- and a fresh Space Age save has only the transport belt of these.
    unlock(b, { "transport-belt", "underground-belt", "splitter", "inserter", "fast-inserter", "electric-mining-drill" })
    local port = place(b, "roboport", 6, 8)
    pcall(function()
      port.get_inventory(defines.inventory.roboport_robot).insert({ name = "logistic-robot", count = 20 })
      port.get_inventory(defines.inventory.roboport_material).insert({ name = "repair-pack", count = 10 })
    end)
    local stock = {
      { "iron-plate", 2000 }, { "iron-gear-wheel", 1000 }, { "electronic-circuit", 1000 },
      { "transport-belt", 400 }, { "inserter", 50 }, { "underground-belt", 100 }, { "splitter", 50 },
      { "fast-inserter", 100 }, { "electric-mining-drill", 40 },
    }
    for i, it in ipairs(stock) do
      fill(b, place(b, "storage-chest", 9.5 + i, 4.5), { it })
    end
    local am = place(b, "assembling-machine-2", 16.5, 10.5)
    local req = place(b, "requester-chest", 13.5, 10.5)
    inserter_into(b, "fast-inserter", 14.5, 10.5, am)
    local out_chest = place(b, "passive-provider-chest", 19.5, 10.5)
    inserter_into(b, "fast-inserter", 18.5, 10.5, out_chest)
    local ok, err = pcall(function() am.get_or_create_control_behavior().circuit_set_recipe = true end)
    if not ok then note(b, "assembler set recipe: " .. tostring(err)) end
    ok, err = pcall(function()
      req.get_or_create_control_behavior().set_requests = true
    end)
    if not ok then note(b, "requester set requests: " .. tostring(err)) end
    ok, err = pcall(function() req.get_requester_point().trash_not_requested = true end)
    if not ok then note(b, "requester trash unrequested: " .. tostring(err)) end
    local r = place(b, entity.HOST, 16.5, 14)
    entity.register(r, scripts.mall)
    wire(b, r, W.combinator_output_red, am, W.circuit_red, "the combinator to the assembler")
    wire(b, r, W.combinator_output_green, req, W.circuit_green, "the combinator to the requester chest")
    b.check = am
    b.center = { 15, 8 }
    return "Inserters are 75% short, drills 20%. The assembler should make inserters (check its recipe: set from an item signal), then drills."
  end,
}

-- Ratio without power (a portal request: "make it work without power").
-- Four islands 22 tiles apart, so no substation reaches the next one:
--   powered  an energy interface and a substation
--   no pole  nothing
--   low      an interface giving about a tenth of what the island draws
--   cut      powered, then its interface is removed 2 s after building
-- Each has a Ratio combinator counting ticks onto #N (read by an off constant
-- combinator on its red output), a vanilla arithmetic combinator counting #A in a loop
-- fed 1 by a constant combinator, and a billboard counting ticks.
-- /ratio-scene report (run it twice, a few seconds apart) lists what each one did.
local POWER_CASES = {
  { key = "powered", what = "powered", production = 1e9 },
  { key = "nopole", what = "no pole" },
  { key = "low", what = "low power (a tenth)", production = 30 },   -- J a tick; the island draws about 280
  { key = "cut", what = "power cut 2 s after building", production = 1e9, cut = true },
}

SCENES.power = {
  w = 90, h = 18, own_power = true,
  title = "Ratio without power",
  build = function(b)
    local tech = b.force.technologies["ratio-combinator"]
    if tech and not tech.researched then tech.researched = true end
    storage.scene.power = {}
    local cut
    for i, case in ipairs(POWER_CASES) do
      local cx = 11 + (i - 1) * 22
      local row = { what = case.what }
      if case.production then
        local eei = place(b, "electric-energy-interface", cx - 3, 7)
        pcall(function()
          eei.electric_buffer_size = case.production >= 1e6 and 1e12 or case.production * 2
          eei.power_production = case.production
        end)
        place(b, "substation", cx, 7)   -- reaches y -2 to 16: the board at 14.5 too
        if case.cut then cut = eei end
      end

      -- Vanilla: A + 0 -> A, output looped to input on green, fed A = 1 on red: counts ticks.
      local feed = place(b, "constant-combinator", cx - 4.5, 9.5)
      local ok, err = pcall(function()
        local section = feed.get_or_create_control_behavior().get_section(1) or feed.get_control_behavior().add_section()
        section.set_slot(1, { value = { type = "virtual", name = "signal-A", quality = "normal", comparator = "=" }, min = 1 })
      end)
      if not ok then note(b, case.key .. ": feed: " .. tostring(err)) end
      local arith = place(b, "arithmetic-combinator", cx - 2.5, 10)
      ok, err = pcall(function()
        arith.get_or_create_control_behavior().parameters = {
          first_signal = virtual("A"), second_constant = 0, operation = "+", output_signal = virtual("A"),
        }
      end)
      if not ok then note(b, case.key .. ": arithmetic: " .. tostring(err)) end
      wire(b, feed, W.circuit_red, arith, W.combinator_input_red, case.key .. ": feed to arithmetic")
      wire(b, arith, W.combinator_output_green, arith, W.combinator_input_green, case.key .. ": arithmetic loop")

      local r = place(b, entity.HOST, cx + 0.5, 10)
      entity.register(r, scripts.power_counter)
      local reader = place(b, "constant-combinator", cx + 2.5, 9.5)
      pcall(function() reader.get_or_create_control_behavior().enabled = false end)
      wire(b, r, W.combinator_output_red, reader, W.circuit_red, case.key .. ": Ratio output to reader")

      local board = place(b, "ratio-billboard-medium", cx + 0.5, 14.5)
      entity.register(board, scripts.power_board)

      row.ratio, row.arith, row.board = r, arith, board
      storage.scene.power[i] = row
    end
    b.cut = cut
    b.center = { 45, 9 }
    return "Four cases left to right: powered, no pole, low power, cut after 2 s. " ..
      "Wait 5 s, then /ratio-scene report; again a few seconds later."
  end,
}

local function power_report(player)
  local t = storage.scene
  local lines = { "", "Ratio without power, tick " .. game.tick .. ":" }
  local function counter(e, id, sig)
    local v
    pcall(function()
      local net = e.get_circuit_network(id)
      v = net and net.get_signal(virtual(sig)) or nil
    end)
    return v
  end
  local function status_name(e)
    if not e.valid then return "gone" end
    for k, v in pairs(defines.entity_status) do
      if v == e.status then return k end
    end
    return tostring(e.status)
  end
  for _, row in ipairs(t.power) do
    local prev = row.last or {}
    local now = { tick = game.tick }
    local rec = entity.get(row.ratio)
    now.n = counter(row.ratio, W.combinator_output_red, "N")
    now.a = counter(row.arith, W.combinator_output_green, "A")
    local brec = entity.get(row.board)
    local sc = brec and brec.screen
    now.b = sc and sc.rows and sc.rows[1] and sc.rows[1].value_text
    local function num(x) return x and tonumber((tostring(x):gsub("[^%d%-]", ""))) end
    local function delta(k)
      if prev.tick and num(now[k]) and num(prev[k]) then
        return string.format(" (+%d in %d ticks)", num(now[k]) - num(prev[k]), now.tick - prev.tick)
      end
      return ""
    end
    lines[#lines + 1] = "  " .. row.what .. ":"
    lines[#lines + 1] = string.format("    Ratio combinator: status %s, energy %.0f J, program %s, #N %s%s",
      status_name(row.ratio), row.ratio.valid and row.ratio.energy or 0, rec and tostring(rec.status) or "?", tostring(now.n), delta("n"))
    lines[#lines + 1] = string.format("    vanilla arithmetic: status %s, energy %.0f J, #A %s%s",
      status_name(row.arith), row.arith.valid and row.arith.energy or 0, tostring(now.a), delta("a"))
    lines[#lines + 1] = string.format("    billboard: status %s, screen %s, shows %s",
      status_name(row.board), sc and (sc.visible and "visible" or "hidden") or "not drawn", tostring(now.b))
    row.last = now
  end
  pcall(function() helpers.write_file("ratio-scene.txt", table.concat(lines, "\n") .. "\n", true) end)
  player.print("[Ratio] Power report written to script-output/ratio-scene.txt.")
end

function M.shots(player)
  if crusher.exists() then return crusher.shots(player) end
  local t = storage.scene
  if t and t.center then
    local c = t.center
    for _, zoom in ipairs({ 1, 2 }) do
      game.take_screenshot({
        surface = t.surface, position = c, resolution = { 1600, 900 }, zoom = zoom, daytime = 0,
        path = string.format("ratio-scene/%s-zoom-%d.png", t.name, zoom),
        anti_alias = true, force_render = true, hide_clouds = true, show_entity_info = true,
      })
    end
    -- The whole scene at zoom 1 (32 pixels a tile), one tile of margin.
    local w = t.whole
    if w then
      game.take_screenshot({
        surface = t.surface, position = { w[1], w[2] }, resolution = { (w[3] + 2) * 32, (w[4] + 2) * 32 }, zoom = 1, daytime = 0,
        path = string.format("ratio-scene/%s-whole.png", t.name),
        anti_alias = true, force_render = true, hide_clouds = true, show_entity_info = true,
      })
    end
    player.print("[Ratio] " .. (w and 3 or 2) .. " screenshots to script-output/ratio-scene/.")
    return
  end
  if not (t and t.boards) then
    player.print("[Ratio] Build the billboard scene first: /ratio-scene billboard.")
    return
  end
  local first = t.boards[1].entity
  if not first.valid then
    player.print("[Ratio] The scene's boards are gone. /ratio-scene clear, then build it again.")
    return
  end
  local cx, cy = first.position.x + 19.5, first.position.y - 1
  local list = {
    { "day", 0, 1, cx, cy }, { "night", 0.5, 1, cx, cy },
    { "day", 0, 2, first.position.x + 6, first.position.y - 2 },
    { "night", 0.5, 2, first.position.x + 6, first.position.y - 2 },
  }
  for _, s in ipairs(list) do
    game.take_screenshot({
      surface = first.surface, position = { s[4], s[5] }, resolution = { 1600, 900 }, zoom = s[3], daytime = s[2],
      path = string.format("ratio-scene/billboard-%s-zoom-%d.png", s[1], s[3]),
      anti_alias = true, force_render = true, hide_clouds = true, show_entity_info = true,
    })
  end
  local lines = { "Billboard rows at tick " .. game.tick .. ":" }
  for i, bd in ipairs(t.boards) do
    local e = bd.entity
    local rec = e.valid and entity.get(e)
    lines[#lines + 1] = string.format("%d. %s (%s): %s", i, e.valid and e.name or "gone", bd.what,
      rec and ("status " .. tostring(rec.status) .. ", entity status " .. tostring(e.status)) or "not registered")
    local sc = rec and rec.screen
    if not sc then
      lines[#lines + 1] = "   no screen"
    else
      lines[#lines + 1] = "   " .. sc.n .. " rows, " .. (sc.visible and "visible" or "hidden")
      for r = 1, sc.n do
        local row = sc.rows[r]
        local label = row.label and row.label.valid
        lines[#lines + 1] = string.format("   %2d %-45s %s%s", r, tostring(row.label_text), tostring(row.value_text or ""),
          label and "" or "  (label object missing)")
      end
    end
  end
  pcall(function() helpers.write_file("ratio-scene.txt", table.concat(lines, "\n") .. "\n", true) end)
  player.print("[Ratio] 4 screenshots to script-output/ratio-scene/, rows to ratio-scene.txt.")
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
function M.names()
  local list = {}
  for name in pairs(SCENES) do list[#list + 1] = name end
  list[#list + 1] = "crusher"
  list[#list + 1] = "balance"
  list[#list + 1] = "drain"
  list[#list + 1] = "unload"
  list[#list + 1] = "cargo"
  list[#list + 1] = "overgrowth"
  table.sort(list)
  return list
end

function M.build(player, name)
  if name == "crusher" then return crusher.build(player) end
  if name == "balance" or name == "drain" then return balance.build(player, name) end
  if name == "unload" then return unload.build(player) end
  if name == "cargo" then return cargo.build(player) end
  if name == "overgrowth" then return overgrowth.build(player) end
  local scene = SCENES[name]
  if not scene then
    player.print("[Ratio] Unknown scene '" .. tostring(name) .. "'. Scenes: " .. table.concat(M.names(), ", ") .. ".")
    return
  end
  if storage.scene and #storage.scene.ents > 0 then
    player.print("[Ratio] A scene already exists. Run /ratio-scene clear first.")
    return
  end
  if scene.planet and player.surface.name ~= scene.planet then
    -- Test saves: move the player there (only Gleba so far).
    local ok, why = probe_eggburn.go_to_gleba(player)
    if not ok then
      player.print("[Ratio] This scene is built on " .. scene.planet .. ", and moving you there failed: " .. why .. ".")
      return
    end
    player.print("[Ratio] Moved you to " .. scene.planet .. ".")
  end
  if player.surface.platform then
    player.print("[Ratio] Build scenes on a planet, not on a space platform.")
    return
  end
  local o = { x = math.floor(player.position.x) + 4, y = math.floor(player.position.y) - math.floor(scene.h / 2) }
  local b = {
    surface = player.surface, force = player.force, o = o, w = scene.w, h = scene.h,
    area = { { o.x, o.y }, { o.x + scene.w, o.y + scene.h } }, ents = {}, notes = {},
    own_power = scene.own_power,
  }
  local blocking = 0
  for _, e in ipairs(b.surface.find_entities_filtered({ area = b.area })) do
    if not (NATURAL[e.type] or KEEP[e.type]) then blocking = blocking + 1 end
  end
  if blocking > 0 then
    player.print("[Ratio] " .. blocking .. " built entities are in the " .. scene.w .. " x " .. scene.h ..
      " area to your right. Move somewhere clear and try again.")
    return
  end
  storage.scene = { ents = b.ents }

  local summary
  local ok, err = pcall(ground, b)
  if not ok then note(b, "ground and power stopped: " .. tostring(err)) end
  ok, err = pcall(function() summary = scene.build(b) end)
  if not ok then note(b, scene.title .. " stopped: " .. tostring(err)) end
  -- b.trains are set to automatic by M.tick. It waits 2 s, so the combinators have sent
  -- their signals (a stop's priority, an enable condition) before a train
  -- picks its stop: it picks once, when it leaves.
  if b.trains or b.check or b.cut then
    storage.scene.start = { tick = game.tick + 120, trains = b.trains or {}, check = b.check, cut = b.cut }
  end
  if b.center then
    storage.scene.center = { b.o.x + b.center[1], b.o.y + b.center[2] }
    storage.scene.surface = b.surface
    storage.scene.name = name
    storage.scene.whole = { b.o.x + b.w / 2, b.o.y + b.h / 2, b.w, b.h }
  end
  pcall(function() player.game_view_settings.show_entity_info = true end)   -- alt-mode on

  local lines = { scene.title .. ", built at tick " .. game.tick .. " with " .. #b.ents .. " entities." }
  if #b.notes == 0 then lines[#lines + 1] = "Everything was built." end
  for _, n in ipairs(b.notes) do lines[#lines + 1] = n end
  pcall(function() helpers.write_file("ratio-scene.txt", table.concat(lines, "\n") .. "\n", true) end)

  player.print("[Ratio] " .. scene.title .. " built to your right. Alt-mode is on.")
  if summary then player.print("[Ratio] " .. summary) end
  if #b.notes > 0 then player.print("[Ratio] " .. #b.notes .. " things need a look; see script-output/ratio-scene.txt.") end
end

-- Called after every tick while a scene has trains waiting to start.
function M.tick()
  local s = storage.scene.start
  if game.tick < s.tick then return end
  for _, train in ipairs(s.trains) do
    if train.valid then train.manual_mode = false end
  end
  -- b.cut: the power scene's "cut" island loses its energy interface.
  if s.cut and s.cut.valid then
    s.cut.destroy()
    pcall(function() helpers.write_file("ratio-scene.txt", "Power cut at tick " .. game.tick .. ".\n", true) end)
  end
  -- b.check: log what a machine sees on its wires and the recipe it has.
  local e = s.check
  if e and e.valid then
    local lines = { "2 s after building, " .. e.name .. " at " .. e.position.x .. ", " .. e.position.y .. ":" }
    pcall(function() lines[#lines + 1] = "  powered: " .. tostring(e.energy > 0) .. ", status " .. tostring(e.status) end)
    pcall(function()
      local recipe, quality = e.get_recipe()
      lines[#lines + 1] = "  recipe: " .. (recipe and recipe.name or "none") .. (quality and (" @" .. quality.name) or "")
    end)
    pcall(function() lines[#lines + 1] = "  set recipe on: " .. tostring(e.get_control_behavior().circuit_set_recipe) end)
    for _, wire_id in ipairs({ defines.wire_connector_id.circuit_red, defines.wire_connector_id.circuit_green }) do
      pcall(function()
        local net = e.get_circuit_network(wire_id)
        local parts = {}
        for _, sg in ipairs(net and net.signals or {}) do
          parts[#parts + 1] = (sg.signal.type or "item") .. ":" .. sg.signal.name .. "=" .. sg.count
        end
        lines[#lines + 1] = "  " .. (wire_id == defines.wire_connector_id.circuit_red and "red" or "green") ..
          (net and (": " .. (#parts > 0 and table.concat(parts, ", ") or "(nothing)")) or ": no wire")
      end)
    end
    pcall(function() helpers.write_file("ratio-scene.txt", table.concat(lines, "\n") .. "\n", true) end)
  end
  storage.scene.start = nil
end

function M.report(player)
  if storage.scene and storage.scene.power then return power_report(player) end
  crusher.report(player)
end

function M.clear(player)
  local had_crusher = crusher.exists()
  if had_crusher then crusher.clear(player) end
  local had_balance = balance.exists()
  if had_balance then balance.clear(player) end
  local had_unload = unload.exists()
  if had_unload then unload.clear(player) end
  local had_cargo = cargo.exists()
  if had_cargo then cargo.clear(player) end
  local had_overgrowth = overgrowth.exists()
  if had_overgrowth then overgrowth.clear(player) end
  local t = storage.scene
  if not t then
    if had_crusher or had_balance or had_unload or had_cargo or had_overgrowth then return end
    player.print("[Ratio] There is no scene to remove.")
    return
  end
  local n = 0
  for _, e in ipairs(t.ents) do
    if e.valid then
      e.destroy()
      n = n + 1
    end
  end
  storage.scene = nil
  player.print("[Ratio] Removed " .. n .. " scene entities. The concrete stays.")
end

return M
