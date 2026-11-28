-- /ratio-buildtest: builds a small, powered, stocked test factory for the
-- milestone 5 checks (spec 13.6) next to the player. /ratio-buildtest clear
-- removes what it built.
--
-- Stations (positions are tile offsets from the top-left corner):
--   A  production line: plates -> gear assembler -> gear buffer, and a second
--      assembler making inserters that drains a circuit buffer; the buffers
--      feed a Ratio combinator running example 6 (bottleneck).
--   B  logistic network: roboport with robots and a stocked storage chest.
--   C  mall: mall chest -> Ratio (example 10) -> assembler recipe (red) and
--      requester chest requests (green); robots deliver the ingredients.
--   D  upcycler: quality ingredients and modules -> Ratio (example 7) ->
--      assembler recipe.
--   E  a Ratio combinator showing the game-data read-outs (example gamedata).
local entity = require("ratio/entity")
local examples = require("ratio/examples")

local M = {}

local WIDTH, HEIGHT = 44, 30
local W = defines.wire_connector_id
local D = defines.direction

-- Entities that may be cleared away; anything else in the area stops the build.
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true }
local KEEP = { character = true, resource = true }

local function opposite(d)
  if d == D.north then return D.south elseif d == D.south then return D.north
  elseif d == D.east then return D.west end
  return D.east
end

local function new_build(player)
  local o = { x = math.floor(player.position.x) + 3, y = math.floor(player.position.y) - math.floor(HEIGHT / 2) }
  return {
    player = player, surface = player.surface, force = player.force, o = o,
    area = { { o.x, o.y }, { o.x + WIDTH, o.y + HEIGHT } },
    ents = {}, notes = {},
  }
end

local function note(b, s) b.notes[#b.notes + 1] = s end

local function abs_pos(b, x, y) return { b.o.x + x, b.o.y + y } end

-- x, y: the entity's centre, relative to the corner.
local function place(b, name, x, y, direction)
  local e = b.surface.create_entity({
    name = name, position = abs_pos(b, x, y), force = b.force, direction = direction,
    create_build_effect_smoke = false,
  })
  if not e then error("could not place " .. name .. " at " .. x .. ", " .. y) end
  b.ents[#b.ents + 1] = e
  return e
end

-- An inserter at (x, y) taking from the tile centre (fx, fy). Which way an
-- inserter's direction points (to its pickup or its drop side) is read from
-- the placed entity instead of assumed.
local function inserter(b, x, y, fx, fy)
  local e = place(b, "fast-inserter", x, y, D.north)
  local p = e.pickup_position
  local picks_north_when_north = p.y < e.position.y
  local side
  if math.abs(fx - x) > math.abs(fy - y) then
    side = (fx < x) and D.west or D.east
  else
    side = (fy < y) and D.north or D.south
  end
  e.direction = picks_north_when_north and side or opposite(side)
  return e
end

local function wire(b, a, a_id, c, c_id, what)
  local ok = pcall(function()
    local from = a.get_wire_connector(a_id, true)
    local to = c.get_wire_connector(c_id, true)
    if not from.connect_to(to, false, defines.wire_origin.player) then error("connect_to refused") end
  end)
  if not ok then note(b, "could not wire " .. what) end
end

local function fill(b, e, items)
  local inv = e.get_inventory(defines.inventory.chest)
  for _, it in ipairs(items) do
    local got = inv.insert({ name = it[1], count = it[2], quality = it[3] or "normal" })
    if got < it[2] then note(b, e.name .. ": only " .. got .. " of " .. it[2] .. " " .. it[1] .. " fitted") end
  end
end

local function ratio(b, x, y, example)
  local host = place(b, entity.HOST, x, y, D.north)
  entity.register(host, examples[example])
  return host
end

local function recipe(b, am, name)
  if not pcall(function() am.set_recipe(name) end) then note(b, "could not set the recipe " .. name) end
end

local function set_recipe_by_circuit(b, am, what)
  local ok = pcall(function() am.get_or_create_control_behavior().circuit_set_recipe = true end)
  if not ok then note(b, "could not switch on 'set recipe' for the " .. what .. " assembler") end
end

---------------------------------------------------------------------------
-- Preparing the ground
---------------------------------------------------------------------------
local function check_area(b)
  local blocking = 0
  for _, e in ipairs(b.surface.find_entities_filtered({ area = b.area })) do
    if not (NATURAL[e.type] or KEEP[e.type]) then blocking = blocking + 1 end
  end
  return blocking
end

local function prepare_ground(b)
  local removed = 0
  for _, e in ipairs(b.surface.find_entities_filtered({ area = b.area })) do
    if NATURAL[e.type] and e.valid then
      e.destroy()
      removed = removed + 1
    end
  end
  b.surface.destroy_decoratives({ area = b.area })
  local water, concrete = {}, {}
  for x = b.o.x, b.o.x + WIDTH - 1 do
    for y = b.o.y, b.o.y + HEIGHT - 1 do
      local tile = b.surface.get_tile(x, y)
      local is_water = false
      pcall(function() is_water = tile.collides_with("water_tile") end)
      if is_water then water[#water + 1] = { name = "landfill", position = { x, y } } end
      concrete[#concrete + 1] = { name = "refined-concrete", position = { x, y } }
    end
  end
  if #water > 0 then b.surface.set_tiles(water) end
  b.surface.set_tiles(concrete)
  note(b, "ground: removed " .. removed .. " cliffs, trees and rocks; landfilled " .. #water .. " water tiles; laid " .. #concrete .. " refined concrete")
end

---------------------------------------------------------------------------
-- Stations
---------------------------------------------------------------------------
local function power(b)
  local eei = place(b, "electric-energy-interface", 2, 2)
  pcall(function()
    eei.electric_buffer_size = 1e12
    eei.power_production = 1e9
  end)
  local subs = {}
  for _, p in ipairs({ { 6, 6 }, { 22, 6 }, { 38, 6 }, { 6, 22 }, { 22, 22 }, { 38, 22 } }) do
    subs[#subs + 1] = place(b, "substation", p[1], p[2])
  end
  -- Script-built poles may not connect on their own.
  local links = { { 1, 2 }, { 2, 3 }, { 4, 5 }, { 5, 6 }, { 1, 4 }, { 2, 5 }, { 3, 6 } }
  for _, l in ipairs(links) do
    pcall(function()
      local a = subs[l[1]].get_wire_connector(W.pole_copper, true)
      local c = subs[l[2]].get_wire_connector(W.pole_copper, true)
      if not a.is_connected_to(c) then a.connect_to(c, false) end
    end)
  end
end

-- A: production line and example 6.
local function production(b)
  local plates = place(b, "steel-chest", 2.5, 11.5)
  fill(b, plates, { { "iron-plate", 4800 } })
  inserter(b, 3.5, 11.5, 2.5, 11.5)
  local gear_am = place(b, "assembling-machine-2", 5.5, 11.5)
  recipe(b, gear_am, "iron-gear-wheel")
  inserter(b, 7.5, 11.5, 5.5, 11.5)
  local gears = place(b, "steel-chest", 8.5, 11.5)

  local mixed = place(b, "steel-chest", 2.5, 15.5)
  fill(b, mixed, { { "iron-gear-wheel", 1500 }, { "iron-plate", 1500 } })
  inserter(b, 3.5, 15.5, 2.5, 15.5)
  local ins_am = place(b, "assembling-machine-2", 5.5, 15.5)
  recipe(b, ins_am, "inserter")
  inserter(b, 7.5, 15.5, 5.5, 15.5)
  place(b, "steel-chest", 8.5, 15.5) -- finished inserters
  local circuits = place(b, "steel-chest", 5.5, 18.5)
  fill(b, circuits, { { "electronic-circuit", 2000 } })
  inserter(b, 5.5, 17.5, 5.5, 18.5)

  local r = ratio(b, 11.5, 12, "bottleneck")
  wire(b, circuits, W.circuit_green, gears, W.circuit_green, "circuit buffer to gear buffer")
  wire(b, gears, W.circuit_green, r, W.combinator_input_green, "buffers to the bottleneck combinator")
end

-- B: logistic network.
local function logistics(b)
  local port = place(b, "roboport", 22, 14)
  local robots = port.get_inventory(defines.inventory.roboport_robot)
  robots.insert({ name = "logistic-robot", count = 30 })
  robots.insert({ name = "construction-robot", count = 10 })
  local storage_chest = place(b, "storage-chest", 25.5, 13.5)
  fill(b, storage_chest, { { "iron-plate", 2000 }, { "iron-gear-wheel", 1000 }, { "electronic-circuit", 1000 } })
end

-- C: mall, example 10.
local function mall(b)
  local req = place(b, "requester-chest", 30.5, 4.5)
  -- LuaLogisticContainerControlBehavior.set_requests (new in 2.1): "true if
  -- this logistic container has its requests set by a circuit network".
  local ok = pcall(function() req.get_or_create_control_behavior().set_requests = true end)
  if not ok then
    note(b, "could not switch the requester chest (top right, left of the mall assembler) to 'Set requests'; open it and tick that box under Circuit network")
  end
  inserter(b, 31.5, 4.5, 30.5, 4.5)
  local am = place(b, "assembling-machine-2", 33.5, 4.5)
  set_recipe_by_circuit(b, am, "mall")
  inserter(b, 35.5, 4.5, 33.5, 4.5)
  local chest = place(b, "steel-chest", 36.5, 4.5)
  -- Everything at its target except belts (none) and inserters (half).
  fill(b, chest, {
    { "underground-belt", 100 }, { "splitter", 50 }, { "inserter", 100 }, { "fast-inserter", 100 },
    { "long-handed-inserter", 50 }, { "small-electric-pole", 200 }, { "medium-electric-pole", 100 },
    { "pipe", 200 }, { "pipe-to-ground", 50 }, { "assembling-machine-2", 20 },
  })
  local r = ratio(b, 33.5, 8, "mall")
  wire(b, chest, W.circuit_green, r, W.combinator_input_green, "mall chest to the mall combinator")
  wire(b, r, W.combinator_output_red, am, W.circuit_red, "mall combinator to its assembler")
  wire(b, r, W.combinator_output_green, req, W.circuit_green, "mall combinator to the requester chest")
end

-- D: upcycler, example 7.
local function upcycler(b)
  local stock = place(b, "steel-chest", 30.5, 19.5)
  fill(b, stock, {
    -- Speed module 3 also takes 1 tungsten carbide in Space Age (probed).
    { "speed-module-2", 20, "rare" }, { "advanced-circuit", 25, "rare" }, { "processing-unit", 25, "rare" }, { "tungsten-carbide", 5, "rare" },
    { "speed-module-2", 36, "uncommon" }, { "advanced-circuit", 45, "uncommon" }, { "processing-unit", 45, "uncommon" }, { "tungsten-carbide", 9, "uncommon" },
    { "speed-module-2", 16, "epic" }, { "advanced-circuit", 20, "epic" }, { "processing-unit", 20, "epic" }, { "tungsten-carbide", 4, "epic" },
  })
  local crafted = place(b, "steel-chest", 30.5, 21.5)
  fill(b, crafted, { { "speed-module-3", 3 }, { "speed-module-3", 2, "rare" }, { "speed-module-3", 10, "legendary" } })
  local r = ratio(b, 33.5, 20, "upcycle")
  local am = place(b, "assembling-machine-3", 37.5, 19.5)
  set_recipe_by_circuit(b, am, "upcycler")
  wire(b, stock, W.circuit_red, r, W.combinator_input_red, "ingredient chest to the upcycle combinator")
  wire(b, crafted, W.circuit_green, r, W.combinator_input_green, "module chest to the upcycle combinator")
  wire(b, r, W.combinator_output_red, am, W.circuit_red, "upcycle combinator to its assembler")
end

local KIT = {
  { entity.HOST, 10 }, { "constant-combinator", 10 }, { "small-lamp", 20 }, { "steel-chest", 10 },
  { "fast-inserter", 20 }, { "medium-electric-pole", 20 },
}

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
function M.build(player)
  if storage.buildtest and #storage.buildtest.ents > 0 then
    player.print("[Ratio] A test factory already exists. Run /ratio-buildtest clear first.")
    return
  end
  if player.surface.platform then
    player.print("[Ratio] Build the test factory on a planet, not on a space platform.")
    return
  end
  local b = new_build(player)
  local blocking = check_area(b)
  if blocking > 0 then
    player.print("[Ratio] " .. blocking .. " built entities are in the " .. WIDTH .. " x " .. HEIGHT ..
      " area to your right. Move somewhere clear and try again.")
    return
  end
  storage.buildtest = { ents = b.ents, surface = b.surface, area = b.area }
  local ok, err = pcall(function()
    prepare_ground(b)
    power(b)
    production(b)
    logistics(b)
    mall(b)
    upcycler(b)
    ratio(b, 12.5, 21, "gamedata")
  end)
  if not ok then
    player.print("[Ratio] Building the test factory stopped: " .. tostring(err))
    player.print("[Ratio] What was built is kept; /ratio-buildtest clear removes it.")
  end

  local missing = {}
  for _, it in ipairs(KIT) do
    local got = player.insert({ name = it[1], count = it[2] })
    if got < it[2] then missing[#missing + 1] = it[1] end
  end

  player.print("[Ratio] Test factory built to your right (" .. #b.ents .. " entities). Production starts now; the statistics need about a minute.")
  player.print("[Ratio] Top left: example 6 (bottleneck). Middle: roboport. Top right: example 10 (mall). Bottom right: example 7 (upcycle). Bottom middle: game-data read-outs.")
  player.print("[Ratio] Stand near the roboport and run /ratio-probe after a minute or two.")
  for _, n in ipairs(b.notes) do player.print("[Ratio]   " .. n) end
  if #missing > 0 then player.print("[Ratio] No room in your inventory for: " .. table.concat(missing, ", ")) end
end

function M.clear(player)
  local t = storage.buildtest
  if not t then
    player.print("[Ratio] There is no test factory to remove.")
    return
  end
  local n = 0
  for _, e in ipairs(t.ents) do
    if e.valid then
      e.destroy()
      n = n + 1
    end
  end
  -- Robots that were flying when their roboport went.
  if t.surface and t.surface.valid and t.area then
    for _, e in ipairs(t.surface.find_entities_filtered({ area = { { t.area[1][1] - 30, t.area[1][2] - 30 }, { t.area[2][1] + 30, t.area[2][2] + 30 } }, type = { "logistic-robot", "construction-robot" }, force = player.force })) do
      e.destroy()
      n = n + 1
    end
  end
  storage.buildtest = nil
  player.print("[Ratio] Removed " .. n .. " test factory entities. The concrete stays.")
end

return M
