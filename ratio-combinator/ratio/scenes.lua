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
