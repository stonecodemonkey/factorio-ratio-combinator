-- /ratio-scene cargo: the two-way cargo guide (spec 18, the wagon reader).
-- One straight track with two stations: "Landing pad" at the east end and
-- "Outpost" at the west end, and a two-way train (a locomotive at each end,
-- one cargo wagon) that shuttles between them. It starts at the pad carrying
-- products back from the outpost and 5 stone that don't belong.
-- Each station: a wagon reader under where the wagon stops, an unloading
-- bulk inserter (wagon to chest) and a loading one (chest to wagon), a steel
-- chest for what comes off, an infinity chest of what goes on, and a Ratio
-- combinator running scene_scripts.cargo with the station's send list. The
-- schedule waits at each stop until D > 0.
-- Logs every arrival and departure with the wagon's contents, checks that the
-- wagon left with exactly its send list, and stops after RUNS departures.
-- Writes script-output/ratio-scene-cargo.txt. TEST SAVES ONLY.
local entity = require("ratio/entity")
local scripts = require("ratio/scene_scripts")
local wagon_reader = require("ratio/wagon_reader")

local M = {}

local LABELS = { ["Landing pad"] = true, Outpost = true }
local LABEL_PATTERN = "^$"

local W = defines.wire_connector_id
local D = defines.direction
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true, plant = true }
local KEEP = { character = true, resource = true }
local LOG_FILE = "ratio-scene-cargo.txt"
local WIDTH, HEIGHT = 80, 22
local RUNS = 5               -- departures logged: pad, outpost, pad, outpost, pad
local TIMEOUT = 60 * 60 * 12

local PAD_SEND = { { "rail", 50 }, { "big-electric-pole", 10 }, { "repair-pack", 20 } }
local OUTPOST_SEND = { { "holmium-plate", 100 }, { "superconductor", 20 } }
local START = { { "holmium-plate", 100 }, { "superconductor", 20 }, { "stone", 5 } }

local function note(t, s) t.notes[#t.notes + 1] = s end
local function add(t, s) t.lines[#t.lines + 1] = string.format("[%6.1f s] ", (game.tick - t.t0) / 60) .. s end

local function place(t, name, x, y, direction, extra)
  local spec = { name = name, position = { x, y }, direction = direction or D.north, force = t.force,
    create_build_effect_smoke = false }
  for k, v in pairs(extra or {}) do spec[k] = v end
  local e = t.surface.create_entity(spec)
  if not e then error("could not place " .. name .. " at " .. x .. ", " .. y) end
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

local function copper(a, c)
  pcall(function()
    local p, q = a.get_wire_connector(W.pole_copper, true), c.get_wire_connector(W.pole_copper, true)
    if not p.is_connected_to(q) then p.connect_to(q, false) end
  end)
end

local function ground(surface, area)
  for _, e in ipairs(surface.find_entities_filtered({ area = area })) do
    if NATURAL[e.type] and e.valid then e.destroy() end
  end
  surface.destroy_decoratives({ area = area })
  local water, tiles = {}, {}
  for x = area[1][1], area[2][1] - 1 do
    for y = area[1][2], area[2][2] - 1 do
      local is_water = false
      pcall(function() is_water = surface.get_tile(x, y).collides_with("water_tile") end)
      if is_water then water[#water + 1] = { name = "landfill", position = { x, y } } end
      tiles[#tiles + 1] = { name = "concrete", position = { x, y } }
    end
  end
  if #water > 0 then surface.set_tiles(water) end
  surface.set_tiles(tiles)
end

-- The send list as Ratio source: {#rail: 50, ...}.
local function bundle_source(list)
  local parts = {}
  for _, it in ipairs(list) do parts[#parts + 1] = "#" .. it[1] .. ": " .. it[2] end
  return "{" .. table.concat(parts, ", ") .. "}"
end

local function script_for(list)
  local src, n = scripts.cargo:gsub("const send = %b{}", function() return "const send = " .. bundle_source(list) end, 1)
  if n ~= 1 then error("the cargo script has no send line") end
  return src
end

-- An inserter at (x, y) whose drop position is nearest `to`.
local function inserter_toward(t, x, y, to)
  local e = place(t, "bulk-inserter", x, y)
  local best, best_d = D.north, math.huge
  for _, dir in ipairs({ D.north, D.east, D.south, D.west }) do
    e.direction = dir
    local d = (e.drop_position.x - to[1]) ^ 2 + (e.drop_position.y - to[2]) ^ 2
    if d < best_d then best, best_d = dir, d end
  end
  e.direction = best
  return e
end

local function set_inserter(t, e, letter)
  -- Each setting on its own, so one refused key doesn't skip the rest: the
  -- enable condition matters most, or both inserters run at once.
  local cb = e.get_or_create_control_behavior()
  local settings = {
    { "enable/disable", function() cb.circuit_enable_disable = true end },
    { "condition", function()
      cb.circuit_condition = { first_signal = { type = "virtual", name = "signal-" .. letter }, comparator = ">", constant = 0 }
    end },
    { "set filters", function() cb.circuit_set_filters = true end },
    { "set stack size", function() cb.circuit_set_stack_size = true end },
    { "stack size signal", function() cb.circuit_stack_control_signal = { type = "virtual", name = "signal-S" } end },
  }
  for _, s in ipairs(settings) do
    local ok, err = pcall(s[2])
    if not ok then note(t, "inserter " .. letter .. ": " .. s[1] .. ": " .. tostring(err)) end
  end
  local ok, on = pcall(function() return cb.circuit_enable_disable and cb.circuit_condition.first_signal.name end)
  if not (ok and on == "signal-" .. letter) then note(t, "inserter " .. letter .. ": the enable condition did not stick") end
end

-- One station. side = -1 puts the inserters north of the track (the stop is
-- south of it), side = 1 puts them south. wx is where the wagon stops.
local function station(t, name, stop, wx, y, side, send)
  local st = { name = name, stop = stop, send = send }
  local plate = t.surface.create_entity({ name = wagon_reader.NAME, position = { wx, y }, force = t.force, raise_built = true })
  if plate and plate.valid then t.ents[#t.ents + 1] = plate else note(t, name .. ": the wagon reader was refused") end
  local iy, cyy = y + side * 1.5, y + side * 2.5
  -- The unloader takes from the wagon and drops into the out chest; the
  -- loader takes from the in chest and drops into the wagon.
  st.out_chest = place(t, "steel-chest", wx - 1.5, cyy)
  local unloader = inserter_toward(t, wx - 1.5, iy, { wx - 1.5, cyy })
  local source = place(t, "infinity-chest", wx + 1.5, cyy)
  for i, it in ipairs(send) do
    pcall(function() source.set_infinity_container_filter(i, { name = it[1], count = 200, mode = "exactly" }) end)
  end
  local loader = inserter_toward(t, wx + 1.5, iy, { wx + 1.5, y })
  set_inserter(t, unloader, "U")
  set_inserter(t, loader, "L")
  -- The combinator beside the chests, towards the stop's end of the wagon.
  local cx = wx - side * 6.5
  local r = place(t, entity.HOST, cx, y + side * 4, D.north)
  entity.register(r, script_for(send))
  st.combinator = r
  if plate and plate.valid then wire(t, plate, W.circuit_red, r, W.combinator_input_red, name .. ": the reader to the combinator") end
  wire(t, r, W.combinator_output_green, loader, W.circuit_green, name .. ": the combinator to the loader")
  wire(t, loader, W.circuit_green, unloader, W.circuit_green, name .. ": the loader to the unloader")
  wire(t, r, W.combinator_output_red, stop, W.circuit_red, name .. ": the combinator to the stop")
  -- Power for the two inserters.
  local sub = place(t, "substation", wx + side * 6, y + side * 6)
  local eei = place(t, "electric-energy-interface", wx + side * 9, y + side * 6)
  pcall(function()
    eei.electric_buffer_size = 1e10
    eei.power_production = 1e8
  end)
  copper(eei, sub)
  pcall(function()
    rendering.draw_text({ text = name, surface = t.surface, target = { wx - 3, y + side * 9 },
      color = { 1, 1, 1 }, scale = 2, alignment = "left" })
  end)
  return st
end

function M.exists() return storage.cargo_scene ~= nil end

function M.build(player)
  if storage.cargo_scene then
    player.print("[Ratio] A cargo scene already exists. Run /ratio-scene clear first.")
    return
  end
  if player.surface.platform then
    player.print("[Ratio] Build scenes on a planet, not on a space platform.")
    return
  end
  local o = { x = math.floor(player.position.x) + 4, y = math.floor(player.position.y) - math.floor(HEIGHT / 2) }
  local area = { { o.x, o.y }, { o.x + WIDTH, o.y + HEIGHT } }
  local blocking = 0
  for _, e in ipairs(player.surface.find_entities_filtered({ area = area })) do
    if not (NATURAL[e.type] or KEEP[e.type]) then blocking = blocking + 1 end
  end
  if blocking > 0 then
    player.print("[Ratio] " .. blocking .. " built entities are in the " .. WIDTH .. " x " .. HEIGHT ..
      " area to your right. Move somewhere clear and try again.")
    return
  end
  ground(player.surface, area)
  local t = { player_index = player.index, t0 = game.tick, ents = {}, notes = {}, lines = {}, departures = 0,
    surface = player.surface, force = player.force }
  storage.cargo_scene = t

  local ok, err = pcall(function()
    local function odd(v) v = math.floor(v); return (v % 2 == 0) and v + 1 or v end
    local x0, y = odd(o.x + 2), odd(o.y + 11)
    for k = 0, 37 do place(t, "straight-rail", x0 + 2 * k, y, D.east) end
    -- Eastbound trains stop on the south side, westbound on the north side.
    local pad_stop = place(t, "train-stop", x0 + 68, y + 2, D.east)
    pad_stop.backer_name = "Landing pad"
    local out_stop = place(t, "train-stop", x0 + 6, y - 2, D.west)
    out_stop.backer_name = "Outpost"
    -- The wagon stops 10 tiles behind the stop (probe, spec 18.5).
    local pad_wx = pad_stop.position.x - 10
    local out_wx = out_stop.position.x + 10
    t.pad = station(t, "Landing pad", pad_stop, pad_wx, y, -1, PAD_SEND)
    t.outpost = station(t, "Outpost", out_stop, out_wx, y, 1, OUTPOST_SEND)

    -- The train, at the pad: front locomotive east, the wagon, a locomotive facing west.
    local front = place(t, "locomotive", pad_wx + 7, y, D.east)
    local wagon = place(t, "cargo-wagon", pad_wx, y, D.east)
    local back = place(t, "locomotive", pad_wx - 7, y, D.west)
    for _, l in ipairs({ front, back }) do l.get_inventory(defines.inventory.fuel).insert({ name = "nuclear-fuel", count = 2 }) end
    for _, it in ipairs(START) do wagon.insert({ name = it[1], count = it[2] }) end
    t.wagon, t.train = wagon, front.train
    if #t.train.carriages ~= 3 then note(t, "the train has " .. #t.train.carriages .. " carriages, not 3") end
    local function until_done(station_name)
      return { station = station_name, wait_conditions = { { type = "circuit", compare_type = "or",
        condition = { first_signal = { type = "virtual", name = "signal-D" }, comparator = ">", constant = 0 } } } }
    end
    t.train.schedule = { current = 1, records = { until_done("Landing pad"), until_done("Outpost") } }
    t.start_at = game.tick + 120
  end)
  if not ok then note(t, "build stopped: " .. tostring(err)) end
  add(t, "Ratio cargo scene. Pad sends " .. bundle_source(PAD_SEND) .. "; the outpost sends " .. bundle_source(OUTPOST_SEND) ..
    "; the wagon starts at the pad with " .. bundle_source(START) .. ". Bulk inserter capacity bonus " .. tostring(player.force.bulk_inserter_capacity_bonus))
  pcall(function() player.game_view_settings.show_entity_info = true end)
  player.print("[Ratio] Cargo scene built to your right: a two-way train between Landing pad (east) and Outpost (west). " ..
    "It logs " .. RUNS .. " departures, then writes script-output/" .. LOG_FILE .. ".")
  if #t.notes > 0 then player.print("[Ratio] " .. #t.notes .. " problems: " .. t.notes[1]) end
end

local function contents_text(inv)
  local parts = {}
  for _, it in ipairs(inv and inv.get_contents() or {}) do
    parts[#parts + 1] = it.name .. (it.quality ~= "normal" and ("@" .. it.quality) or "") .. " " .. it.count
  end
  table.sort(parts)
  return #parts > 0 and table.concat(parts, ", ") or "empty"
end

local function wagon_inv(t) return t.wagon.valid and t.wagon.get_inventory(defines.inventory.cargo_wagon) end

-- True when the wagon holds exactly the list and nothing else.
local function exactly(inv, list)
  local want, n = {}, 0
  for _, it in ipairs(list) do want[it[1]] = it[2] end
  for _, it in ipairs(inv.get_contents()) do
    if want[it.name] ~= it.count or it.quality ~= "normal" then return false end
    n = n + 1
  end
  return n == #list
end

local function write(t)
  local lines = {}
  for _, l in ipairs(t.lines) do lines[#lines + 1] = l end
  if #t.notes > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Notes:"
    for _, n in ipairs(t.notes) do lines[#lines + 1] = "  " .. n end
  end
  pcall(function() helpers.write_file(LOG_FILE, table.concat(lines, "\n") .. "\n", false) end)
end

local function finish(t, why)
  t.done = true
  if why then note(t, why) end
  local passed = (t.passes or 0) == t.departures and t.departures > 0
  add(t, string.format("%s: %d of %d departures left with exactly their send list", passed and "PASS" or "FAIL",
    t.passes or 0, t.departures))
  write(t)
  local player = game.get_player(t.player_index)
  if player then player.print("[Ratio] Cargo scene done: script-output/" .. LOG_FILE .. ". /ratio-scene clear removes it.") end
end

local function tick_body(t)
  local train = t.train
  if not (train and train.valid) then return finish(t, "the train is gone") end
  if t.start_at and game.tick >= t.start_at then
    t.start_at = nil
    train.manual_mode = false
  end
  local at = train.state == defines.train_state.wait_station
  local stop = train.station
  if at and not t.waiting then
    t.waiting = { name = stop and stop.backer_name or "?", since = game.tick }
    add(t, "arrived at " .. t.waiting.name .. ": wagon holds " .. contents_text(wagon_inv(t)))
  elseif not at and t.waiting then
    local w = t.waiting
    t.waiting = nil
    local list = w.name == "Landing pad" and PAD_SEND or OUTPOST_SEND
    local st = w.name == "Landing pad" and t.pad or t.outpost
    local inv = wagon_inv(t)
    local ok = inv and exactly(inv, list)
    t.departures = t.departures + 1
    if ok then t.passes = (t.passes or 0) + 1 end
    add(t, string.format("left %s after %.1f s: wagon holds %s (%s); its unload chest holds %s",
      w.name, (game.tick - w.since) / 60, contents_text(inv), ok and "exactly the send list" or "NOT the send list",
      contents_text(st.out_chest.valid and st.out_chest.get_inventory(defines.inventory.chest))))
    if t.departures >= RUNS then return finish(t) end
  end
  if game.tick - t.t0 > TIMEOUT then return finish(t, "TIMEOUT after " .. (TIMEOUT / 3600) .. " min") end
  if game.tick % 600 == 0 then write(t) end
end

function M.tick()
  local t = storage.cargo_scene
  if not t or t.done then return end
  local ok, err = pcall(tick_body, t)
  if not ok then
    finish(t, "tick error: " .. tostring(err))
    local player = game.get_player(t.player_index)
    if player then player.print("[Ratio] Cargo scene error: " .. tostring(err)) end
  end
end

-- Labels this scene draws; clear also removes ones an older clear left behind.
local function is_label(text)
  return type(text) == "string" and (LABELS[text] or text:match(LABEL_PATTERN)) ~= nil
end

function M.clear(player)
  local t = storage.cargo_scene
  storage.cargo_scene = nil
  local n = 0
  -- Newest first: the trains go before the rails they stand on, which the
  -- game won't remove while a train is on them.
  local ents = t and t.ents or {}
  for i = #ents, 1, -1 do
    local e = ents[i]
    if e.valid and e.destroy() then n = n + 1 end
  end
  local labels = 0
  pcall(function()
    for _, obj in ipairs(rendering.get_all_objects(script.mod_name)) do
      if obj.valid and obj.type == "text" and is_label(obj.text) then
        obj.destroy()
        labels = labels + 1
      end
    end
  end)
  player.print("[Ratio] Removed " .. n .. " cargo scene entities and " .. labels .. " labels. The concrete stays.")
end

return M
