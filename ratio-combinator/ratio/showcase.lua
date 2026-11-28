-- /ratio-showcase: builds six small scenes for README screenshots, to the
-- player's right, on concrete with stone-brick borders. Power comes from an
-- electric energy interface and substations sitting on the borders.
-- /ratio-showcase clear removes the entities; the tiles stay.
--
-- Grid: 3 columns x 2 rows of 30 x 16 cells, 2-tile borders.
--   Top:    Ratio builds Ratio | Gleba harvest | Cracking
--   Bottom: Train limit        | Clock lamps   | Pick (mall)
-- Everything the build could not do goes to script-output/ratio-showcase.txt.
local entity = require("ratio/entity")
local library = require("ratio/library")

local M = {}

local CW, CH, B = 30, 16, 2          -- cell width, cell height, border
local COLS, ROWS = 3, 2
local WIDTH = COLS * CW + (COLS + 1) * B
local HEIGHT = ROWS * CH + (ROWS + 1) * B
local W = defines.wire_connector_id
local D = defines.direction

local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true }
local KEEP = { character = true, resource = true }

local LIB = {}
for _, e in ipairs(library) do LIB[e.name] = e.source end

-- The user's own script: build Ratio combinators below 10, stop at 50.
local BUILDER = [==[
-- Ratio builds Ratio: make combinators below 10 in the chest, stop at 50.
-- Red input: the output chest, read contents.
-- Output: #ratio-combinator = 1 while building.
-- Assembler: enable when "Ratio combinator > 0".
input chest = red_in

let n     = chest[#ratio-combinator]
let build = latch(on: n < 10, off: n >= 50)

out #ratio-combinator = 1 when build
show "In chest" n
show "Building" build
]==]

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function note(b, s) b.notes[#b.notes + 1] = s end

local function opposite(d)
  if d == D.north then return D.south elseif d == D.south then return D.north
  elseif d == D.east then return D.west end
  return D.east
end

-- (cx, cy): the cell; (x, y): an entity centre relative to the cell's top-left.
local function at(b, cell, x, y)
  return { b.o.x + B + cell[1] * (CW + B) + x, b.o.y + B + cell[2] * (CH + B) + y }
end

local function place_abs(b, name, pos, direction, extra)
  local spec = { name = name, position = pos, force = b.force, direction = direction, create_build_effect_smoke = false }
  for k, v in pairs(extra or {}) do spec[k] = v end
  local e = b.surface.create_entity(spec)
  if not e then error("could not place " .. name .. " at " .. pos[1] .. ", " .. pos[2]) end
  b.ents[#b.ents + 1] = e
  return e
end

local function place(b, cell, name, x, y, direction, extra)
  return place_abs(b, name, at(b, cell, x, y), direction, extra)
end

-- A fast inserter at (x, y) taking from (fx, fy); its facing is read from the
-- placed entity rather than assumed.
local function inserter(b, cell, x, y, fx, fy)
  local e = place(b, cell, "fast-inserter", x, y, D.north)
  local picks_north_when_north = e.pickup_position.y < e.position.y
  local side
  if math.abs(fx - x) > math.abs(fy - y) then side = (fx < x) and D.west or D.east
  else side = (fy < y) and D.north or D.south end
  e.direction = picks_north_when_north and side or opposite(side)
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

local function fill(b, e, items)
  local inv = e.get_inventory(defines.inventory.chest)
  for _, it in ipairs(items) do
    local got = inv.insert({ name = it[1], count = it[2] })
    if got < it[2] then note(b, e.name .. ": only " .. got .. " of " .. it[2] .. " " .. it[1] .. " fitted") end
  end
end

local function ratio(b, cell, x, y, source)
  local host = place(b, cell, entity.HOST, x, y, D.north)
  entity.register(host, source)
  return host
end

local function item(name) return { type = "item", name = name } end
local function virtual(c) return { type = "virtual", name = "signal-" .. c } end

-- Enable/disable on a circuit condition (assemblers, pumps, lamps).
local function enable_when(b, e, signal, comparator, constant, what)
  local ok = pcall(function()
    local cb = e.get_or_create_control_behavior()
    cb.circuit_enable_disable = true
    cb.circuit_condition = { first_signal = signal, comparator = comparator, constant = constant }
  end)
  if not ok then note(b, "could not set the circuit condition on " .. what) end
end

local function set_recipe(b, e, name)
  if not pcall(function() e.set_recipe(name) end) then note(b, "could not set the recipe " .. name) end
end

---------------------------------------------------------------------------
-- Ground and power
---------------------------------------------------------------------------
local function is_border(b, x, y)
  local rx, ry = x - b.o.x, y - b.o.y
  return (rx % (CW + B)) < B or (ry % (CH + B)) < B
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
  local water, tiles = {}, {}
  for x = b.o.x, b.o.x + WIDTH - 1 do
    for y = b.o.y, b.o.y + HEIGHT - 1 do
      local is_water = false
      pcall(function() is_water = b.surface.get_tile(x, y).collides_with("water_tile") end)
      if is_water then water[#water + 1] = { name = "landfill", position = { x, y } } end
      tiles[#tiles + 1] = { name = is_border(b, x, y) and "stone-path" or "concrete", position = { x, y } }
    end
  end
  if #water > 0 then b.surface.set_tiles(water) end
  b.surface.set_tiles(tiles)
  note(b, "ground: removed " .. removed .. " trees, rocks and cliffs; landfilled " .. #water .. " water tiles")
end

-- Substations sit on the horizontal border rows, 16 tiles apart; rows are 18
-- apart. A substation supplies 9 tiles each way, so every cell is covered.
local function power(b)
  local rows = {}
  for r = 0, ROWS do
    local row = {}
    for x = 1, WIDTH - 1, 16 do
      row[#row + 1] = place_abs(b, "substation", { b.o.x + x, b.o.y + r * (CH + B) + 1 })
    end
    rows[#rows + 1] = row
  end
  local eei = place_abs(b, "electric-energy-interface", { b.o.x + 9, b.o.y + 1 })
  pcall(function()
    eei.electric_buffer_size = 1e12
    eei.power_production = 1e9
  end)
  local function link(p, q)
    pcall(function()
      local a, c = p.get_wire_connector(W.pole_copper, true), q.get_wire_connector(W.pole_copper, true)
      if not a.is_connected_to(c) then a.connect_to(c, false) end
    end)
  end
  for r, row in ipairs(rows) do
    for i = 2, #row do link(row[i - 1], row[i]) end
    if rows[r + 1] then for i = 1, #row do link(row[i], rows[r + 1][i]) end end
  end
end

---------------------------------------------------------------------------
-- Scenes
---------------------------------------------------------------------------
-- 1. Ratio builds Ratio: supply chest -> assembler -> output chest -> Ratio -> assembler.
local function builder(b)
  local c = { 0, 0 }
  local supply = place(b, c, "steel-chest", 5.5, 8.5)
  fill(b, supply, { { "arithmetic-combinator", 100 }, { "decider-combinator", 100 }, { "advanced-circuit", 500 } })
  inserter(b, c, 6.5, 8.5, 5.5, 8.5)
  local am = place(b, c, "assembling-machine-2", 8.5, 8.5)
  set_recipe(b, am, entity.HOST)
  inserter(b, c, 10.5, 8.5, 8.5, 8.5)
  local out = place(b, c, "steel-chest", 11.5, 8.5)
  fill(b, out, { { entity.HOST, 6 } })
  local r = ratio(b, c, 15.5, 9, BUILDER)
  wire(b, out, W.circuit_red, r, W.combinator_input_red, "builder chest to its combinator")
  wire(b, r, W.combinator_output_green, am, W.circuit_green, "builder combinator to its assembler")
  enable_when(b, am, item(entity.HOST), ">", 0, "the builder assembler")
  return r
end

-- 2. Gleba: a row of buffer chests and a tower for each fruit.
local function gleba(b)
  local c = { 1, 0 }
  local r = ratio(b, c, 21.5, 8, LIB.gleba)
  local rows = {
    { fruit = "yumako", tower_y = 3.5, chest_y = 3.5, amount = 300 },     -- 1,500: below low, harvesting
    { fruit = "jellynut", tower_y = 12.5, chest_y = 12.5, amount = 1000 }, -- 5,000: between low and high
  }
  for _, row in ipairs(rows) do
    local prev
    for i = 0, 4 do
      local chest = place(b, c, "buffer-chest", 3.5 + i, row.chest_y)
      fill(b, chest, { { row.fruit, row.amount } })
      if prev then wire(b, prev, W.circuit_red, chest, W.circuit_red, row.fruit .. " buffer chain")
      else wire(b, chest, W.circuit_red, r, W.combinator_input_red, row.fruit .. " buffers to the Gleba combinator") end
      prev = chest
    end
    inserter(b, c, 8.5, row.chest_y, 9.5, row.tower_y)          -- tower -> last chest
    local tower = place(b, c, "agricultural-tower", 10.5, row.tower_y)
    wire(b, r, W.combinator_output_green, tower, W.circuit_green, "Gleba combinator to the " .. row.fruit .. " tower")
    local ok = pcall(function()
      local cb = tower.get_or_create_control_behavior()
      cb.enable_harvesting_condition = true
      cb.harvesting_condition = { first_signal = item(row.fruit), comparator = ">", constant = 0 }
    end)
    if not ok then note(b, "could not set the harvesting condition on the " .. row.fruit .. " tower") end
  end
  return r
end

-- 3. Cracking: heavy, light and gas tanks; pumps into cracking plants.
local function cracking(b)
  local c = { 2, 0 }
  local r = ratio(b, c, 19.5, 8, LIB.cracking)
  local tanks = {
    { "heavy-oil", 2.5, 21250, "heavy-oil-cracking", "H" },   -- 85%: crack heavy
    { "light-oil", 7.5, 12500, "light-oil-cracking", "L" },   -- 50%: wait
    { "petroleum-gas", 12.5, 12500 },
  }
  local prev
  for _, t in ipairs(tanks) do
    local tank = place(b, c, "storage-tank", 4.5, t[2])
    pcall(function() tank.insert_fluid({ name = t[1], amount = t[3] }) end)
    if prev then wire(b, prev, W.circuit_red, tank, W.circuit_red, "tank chain")
    else wire(b, tank, W.circuit_red, r, W.combinator_input_red, "tanks to the cracking combinator") end
    prev = tank
    if t[4] then
      local pump = place(b, c, "pump", 7, t[2], D.east)
      wire(b, r, W.combinator_output_green, pump, W.circuit_green, t[1] .. " pump")
      enable_when(b, pump, virtual(t[5]), ">", 0, "the " .. t[1] .. " pump")
      local plant = place(b, c, "chemical-plant", 9.5, t[2], D.east)
      set_recipe(b, plant, t[4])
    end
  end
  return r
end

-- 4. Train limit: a rail, a stop with a parked train, and loading chests.
local function train(b)
  local c = { 0, 1 }
  local base = at(b, c, 0, 0)
  local ry = math.floor(base[2] + 9)
  -- Find the rail grid's parity from the first rail.
  local rx0
  for _, dx in ipairs({ 1, 2 }) do
    for _, dy in ipairs({ 0, 1 }) do
      if not rx0 and b.surface.can_place_entity({ name = "straight-rail", position = { base[1] + dx, ry + dy }, direction = D.east, force = b.force }) then
        rx0, ry = base[1] + dx, ry + dy
      end
    end
  end
  if not rx0 then
    note(b, "could not place the rail")
    return
  end
  for k = 0, 13 do
    pcall(function() place_abs(b, "straight-rail", { rx0 + 2 * k, ry }, D.east) end)
  end
  -- The stop: try both sides of the rail and both facings.
  local stop
  for _, cand in ipairs({ { 0, 2, D.east }, { 0, -2, D.west }, { 1, 2, D.east }, { 1, -2, D.west }, { 0, 2, D.west }, { 0, -2, D.east } }) do
    local pos = { rx0 + 22 + cand[1], ry + cand[2] }
    if not stop and b.surface.can_place_entity({ name = "train-stop", position = pos, direction = cand[3], force = b.force }) then
      stop = place_abs(b, "train-stop", pos, cand[3])
    end
  end
  if not stop then note(b, "could not place the train stop") end
  pcall(function() stop.backer_name = "Iron ore pickup" end)

  -- A parked train: locomotive at the stop, two wagons behind.
  local front = (stop and stop.position.x or rx0 + 22) - 3
  local cars = { { "locomotive", front }, { "cargo-wagon", front - 7 }, { "cargo-wagon", front - 14 } }
  for _, car in ipairs(cars) do
    local ok = pcall(function()
      local e = place_abs(b, car[1], { car[2], ry }, D.east)
      if car[1] == "locomotive" then
        e.get_inventory(defines.inventory.fuel).insert({ name = "nuclear-fuel", count = 1 })
      end
    end)
    if not ok then note(b, "could not place the " .. car[1]) end
  end

  -- Loading chests north of the rail, chained to the combinator.
  local r = ratio(b, c, 27.5, 3, (LIB.trainlimit:gsub("const wagons    = 4", "const wagons    = 2")))
  local prev
  for i = 0, 5 do
    local x = rx0 - base[1] + 6.5 + i * 2
    local chest = place(b, c, "steel-chest", x, ry - base[2] - 2.5)
    fill(b, chest, { { "iron-ore", 1500 } })        -- 9,000 in all: room for 2 trains of 4,000
    inserter(b, c, x, ry - base[2] - 1.5, x, ry - base[2] - 2.5)
    if prev then wire(b, prev, W.circuit_red, chest, W.circuit_red, "loading chest chain")
    else wire(b, chest, W.circuit_red, r, W.combinator_input_red, "loading chests to the train limit combinator") end
    prev = chest
  end
  if stop then
    wire(b, r, W.combinator_output_red, stop, W.circuit_red, "train limit combinator to the stop")
    local ok = pcall(function()
      local cb = stop.get_or_create_control_behavior()
      cb.set_trains_limit = true
      cb.trains_limit_signal = virtual("L")
    end)
    if not ok then note(b, "could not switch the stop to Set trains limit") end
  end
  return r
end

-- 5. Clock: a bar of 10 lamps that fills every 2 seconds, plus #P and #S lamps.
local function clock(b)
  local c = { 1, 1 }
  local src = LIB.clock:gsub("const period = 10s", "const period = 2s"):gsub("const on_for = 2s", "const on_for = 1s")
  local r = ratio(b, c, 22.5, 8, src)
  local prev = r
  local prev_id = W.combinator_output_green
  local function lamp(x, y, signal, constant, colour)
    local l = place(b, c, "small-lamp", x, y)
    wire(b, prev, prev_id, l, W.circuit_green, "clock lamps")
    prev, prev_id = l, W.circuit_green
    enable_when(b, l, signal, ">", constant, "a clock lamp")
    if not pcall(function() l.always_on = true end) then note(b, "could not set the clock lamps to Always on; they light only at night") end
    if not pcall(function() l.color = colour end) then note(b, "could not colour the clock lamps") end
    return l
  end
  for i = 0, 9 do
    local t = i / 9
    lamp(6.5 + i, 6.5, virtual("T"), i * 12 - 1, { r = t, g = 1 - t * 0.6, b = 0.2 })
  end
  lamp(6.5, 10.5, virtual("P"), 0, { r = 1, g = 1, b = 1 })
  lamp(8.5, 10.5, virtual("S"), 0, { r = 0.3, g = 0.6, b = 1 })
  return r
end

-- 6. Pick: one assembler makes whichever item is furthest below its target.
local function pick(b)
  local c = { 2, 1 }
  local supply = place(b, c, "steel-chest", 5.5, 8.5)
  fill(b, supply, { { "iron-plate", 2000 }, { "iron-gear-wheel", 1000 }, { "electronic-circuit", 1000 },
                    { "copper-cable", 1000 }, { "copper-plate", 500 } })
  inserter(b, c, 6.5, 8.5, 5.5, 8.5)
  local am = place(b, c, "assembling-machine-2", 8.5, 8.5)
  if not pcall(function() am.get_or_create_control_behavior().circuit_set_recipe = true end) then
    note(b, "could not switch the pick assembler to Set recipe")
  end
  inserter(b, c, 10.5, 8.5, 8.5, 8.5)
  local out = place(b, c, "steel-chest", 11.5, 8.5)
  -- Inserters half short, pipes 30% short, the rest full: it picks inserters.
  fill(b, out, { { "transport-belt", 400 }, { "inserter", 100 }, { "small-electric-pole", 200 },
                 { "pipe", 140 }, { "iron-gear-wheel", 500 } })
  local r = ratio(b, c, 15.5, 9, LIB.pick)
  wire(b, out, W.circuit_red, r, W.combinator_input_red, "mall chest to the pick combinator")
  wire(b, r, W.combinator_output_red, am, W.circuit_red, "pick combinator to its assembler")
  return r
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
local RECIPES = { entity.HOST, "heavy-oil-cracking", "light-oil-cracking", "inserter", "transport-belt",
                  "small-electric-pole", "pipe", "iron-gear-wheel" }

function M.build(player, give_kit)
  if storage.showcase and #storage.showcase.ents > 0 then
    player.print("[Ratio] A showcase already exists. Run /ratio-showcase clear first.")
    return
  end
  if player.surface.platform then
    player.print("[Ratio] Build the showcase on a planet, not on a space platform.")
    return
  end
  local o = { x = math.floor(player.position.x) + 4, y = math.floor(player.position.y) - math.floor(HEIGHT / 2) }
  local b = {
    player = player, surface = player.surface, force = player.force, o = o,
    area = { { o.x, o.y }, { o.x + WIDTH, o.y + HEIGHT } }, ents = {}, notes = {},
  }
  local blocking = 0
  for _, e in ipairs(b.surface.find_entities_filtered({ area = b.area })) do
    if not (NATURAL[e.type] or KEEP[e.type]) then blocking = blocking + 1 end
  end
  if blocking > 0 then
    player.print("[Ratio] " .. blocking .. " built entities are in the " .. WIDTH .. " x " .. HEIGHT ..
      " area to your right. Move somewhere clear and try again.")
    return
  end
  storage.showcase = { ents = b.ents, surface = b.surface, area = b.area }

  for _, name in ipairs(RECIPES) do
    pcall(function() b.force.recipes[name].enabled = true end)
  end
  local scenes = {
    { "ground", prepare_ground }, { "power", power }, { "Ratio builds Ratio", builder }, { "Gleba", gleba },
    { "cracking", cracking }, { "train limit", train }, { "clock", clock }, { "pick", pick },
  }
  for _, s in ipairs(scenes) do
    local ok, err = pcall(s[2], b)
    if not ok then note(b, s[1] .. " stopped: " .. tostring(err)) end
  end

  if give_kit then give_kit(player) end
  pcall(function() player.game_view_settings.show_entity_info = true end)   -- alt-mode on

  local lines = { "Ratio showcase, built at tick " .. game.tick .. " with " .. #b.ents .. " entities.",
                  "Origin " .. o.x .. ", " .. o.y .. "; " .. WIDTH .. " x " .. HEIGHT .. " tiles." }
  if #b.notes <= 1 then lines[#lines + 1] = "Everything was built." end
  for _, n in ipairs(b.notes) do lines[#lines + 1] = n end
  pcall(function() helpers.write_file("ratio-showcase.txt", table.concat(lines, "\n") .. "\n", false) end)

  player.print("[Ratio] Showcase built to your right: " .. #b.ents .. " entities in a " .. WIDTH .. " x " .. HEIGHT .. " area. Alt-mode is on.")
  player.print("[Ratio] Top: Ratio builds Ratio, Gleba, cracking. Bottom: train limit, clock lamps, pick (mall).")
  if #b.notes > 1 then player.print("[Ratio] " .. (#b.notes - 1) .. " things need a look; see script-output/ratio-showcase.txt.") end
end

function M.clear(player)
  local t = storage.showcase
  if not t then
    player.print("[Ratio] There is no showcase to remove.")
    return
  end
  local n = 0
  for _, e in ipairs(t.ents) do
    if e.valid then
      e.destroy()
      n = n + 1
    end
  end
  storage.showcase = nil
  player.print("[Ratio] Removed " .. n .. " showcase entities. The concrete stays.")
end

return M
