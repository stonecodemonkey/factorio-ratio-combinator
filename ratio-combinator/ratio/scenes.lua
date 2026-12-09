-- /ratio-scene <name>: builds the setup from one scenario guide to the
-- player's right, on concrete with a stone-path border, powered by an
-- electric energy interface, ready for its screenshot.
-- /ratio-scene clear removes the entities; the tiles stay.
-- Problems go to script-output/ratio-scene.txt.
local entity = require("ratio/entity")
local scripts = require("ratio/scene_scripts")

local M = {}

local W = defines.wire_connector_id
local D = defines.direction
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true }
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
function M.shots(player)
  local t = storage.scene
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
  table.sort(list)
  return list
end

function M.build(player, name)
  local scene = SCENES[name]
  if not scene then
    player.print("[Ratio] Unknown scene '" .. tostring(name) .. "'. Scenes: " .. table.concat(M.names(), ", ") .. ".")
    return
  end
  if storage.scene and #storage.scene.ents > 0 then
    player.print("[Ratio] A scene already exists. Run /ratio-scene clear first.")
    return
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
  pcall(function() player.game_view_settings.show_entity_info = true end)   -- alt-mode on

  local lines = { scene.title .. ", built at tick " .. game.tick .. " with " .. #b.ents .. " entities." }
  if #b.notes == 0 then lines[#lines + 1] = "Everything was built." end
  for _, n in ipairs(b.notes) do lines[#lines + 1] = n end
  pcall(function() helpers.write_file("ratio-scene.txt", table.concat(lines, "\n") .. "\n", false) end)

  player.print("[Ratio] " .. scene.title .. " built to your right. Alt-mode is on.")
  if summary then player.print("[Ratio] " .. summary) end
  if #b.notes > 0 then player.print("[Ratio] " .. #b.notes .. " things need a look; see script-output/ratio-scene.txt.") end
end

function M.clear(player)
  local t = storage.scene
  if not t then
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
