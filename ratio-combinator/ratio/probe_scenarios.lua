-- /ratio-probe scenarios: answers the "Check in game" questions of the planned
-- scenario guides (_research/scenario-ideas.md) in one run, and writes them to
-- script-output/ratio-probe-scenarios.txt.
--
-- Everything is built by script, away from the player:
--   on a lab surface "ratio-scenario-probe":
--     belt      a turbo belt fed and emptied by script at full speed; one piece in
--               Pulse mode. Do the pulses count every item? (guide 3)
--     boiler    an inserter filling a boiler that has no water. How much fuel does
--               an inserter put in a boiler? That sets the run-on time. (guide 1)
--     reactor   an inserter with hand size 1 feeding a nuclear reactor; what the
--               reactor sends, and on which tick the cell shows. (guide 2)
--     drills    two drills on one patch: "this miner" and "entire patch". (guide 8)
--     assembler recipe set by a wire signal, switched mid-craft. Where do the
--               ingredients go, and what do W and F send? (guide 10)
--     priority  two stops of one name with priorities from #P; swapped while the
--               train drives. Does it re-route? What range is kept? (guide 4)
--     depot     a train whose only other stop is disabled by a circuit. (guide 5)
--   on Aquilo (planet surface, far from the spawn):
--     heating   one heating tower with fuel (what it sends) and one without fuel
--               at 400 degrees, heating an inserter (how fast it cools, when the
--               inserter freezes). (guide 9)
-- /ratio-probe scenarios clear deletes the lab surface and the Aquilo rig.
local M = {}

local W = defines.wire_connector_id
local D = defines.direction
local SURFACE = "ratio-scenario-probe"
local RUN_TICKS = 60 * 75
local AQUILO_AREA = { { -3020, -3020 }, { -2990, -2995 } }

local function line(v)
  local ok, s = pcall(function() return serpent.line(v, { comment = false, sortkeys = true, nocode = true }) end)
  return ok and s or tostring(v)
end

local function add(t, s) t.lines[#t.lines + 1] = "[" .. (game.tick - t.t0) .. "] " .. s end

local function try(t, label, f)
  local ok, v = pcall(f)
  if not ok then add(t, label .. ": ERROR " .. tostring(v)) end
  return ok, v
end

local function name_of(tbl, value)
  for k, v in pairs(tbl) do if v == value then return k end end
  return tostring(value)
end

local function signals_of(e, id)
  local net = e.get_circuit_network(id or W.circuit_red)
  if not net then return "no network" end
  local out = {}
  for _, s in ipairs(net.signals or {}) do
    out[#out + 1] = (s.signal.type or "item") .. ":" .. s.signal.name ..
      ((s.signal.quality and s.signal.quality ~= "normal") and ("@" .. s.signal.quality) or "") .. "=" .. s.count
  end
  table.sort(out)
  return #out > 0 and table.concat(out, " ") or "(none)"
end

local function sum_signals(e, id)
  local net = e.get_circuit_network(id or W.circuit_red)
  local n = 0
  if net then for _, s in ipairs(net.signals or {}) do n = n + s.count end end
  return n
end

local function count_inv(e, inv_id)
  local inv = e.get_inventory(inv_id)
  return inv and inv.get_item_count() or "no inventory"
end

local function contents(e, inv_id)
  local inv = e.get_inventory(inv_id)
  if not inv then return "none" end
  local out = {}
  for _, c in ipairs(inv.get_contents()) do out[#out + 1] = c.name .. "=" .. c.count end
  table.sort(out)
  return #out > 0 and table.concat(out, " ") or "empty"
end

local function place(t, s, spec)
  spec.force = spec.force or t.force
  spec.create_build_effect_smoke = false
  local e = s.create_entity(spec)
  if not e then error("could not place " .. spec.name .. " at " .. spec.position[1] .. ", " .. spec.position[2]) end
  t.ents[#t.ents + 1] = e
  return e
end

local function wire(a, b, id)
  id = id or W.circuit_red
  if not a.get_wire_connector(id, true).connect_to(b.get_wire_connector(id, true), false, defines.wire_origin.player) then
    error("could not wire " .. a.name .. " to " .. b.name)
  end
end

local function cc_set(cc, slot, sigtype, name, value)
  local cb = cc.get_or_create_control_behavior()
  local sec = cb.get_section(1) or cb.add_section()
  if value then
    sec.set_slot(slot, { value = { type = sigtype, name = name, quality = "normal" }, min = value })
  else
    sec.clear_slot(slot)
  end
end

-- An inserter at pos moving items from `from` to `to`. The facing is found by
-- trying one and checking where its hand drops; the convention goes in the report.
local function inserter(t, s, name, pos, to)
  local e = place(t, s, { name = name, position = pos, direction = D.north })
  local function dist(p) return (p.x - to.position.x) ^ 2 + (p.y - to.position.y) ^ 2 end
  local best_dir, best = D.north, dist(e.drop_position)
  for _, dir in ipairs({ D.east, D.south, D.west }) do
    e.direction = dir
    local d = dist(e.drop_position)
    if d < best then best_dir, best = dir, d end
  end
  e.direction = best_dir
  if not t.inserter_note then
    t.inserter_note = true
    add(t, "inserter facing: to drop toward " .. line({ dx = to.position.x - pos[1], dy = to.position.y - pos[2] }) ..
      " the direction is " .. name_of(D, best_dir) .. " (pickup " .. line(e.pickup_position) .. ", drop " .. line(e.drop_position) .. ")")
  end
  return e
end

---------------------------------------------------------------------------
-- The lab surface
---------------------------------------------------------------------------
local function lab_surface(t)
  local s = game.surfaces[SURFACE] or game.create_surface(SURFACE)
  s.peaceful_mode = true
  s.always_day = true
  s.request_to_generate_chunks({ 60, 30 }, 4)
  s.force_generate_chunk_requests()
  local area = { { -12, -12 }, { 140, 70 } }
  for _, e in pairs(s.find_entities_filtered({ area = area })) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  s.destroy_decoratives({ area = area })
  local tiles = {}
  for x = area[1][1], area[2][1] - 1 do
    for y = area[1][2], area[2][2] - 1 do tiles[#tiles + 1] = { name = "lab-dark-1", position = { x, y } } end
  end
  s.set_tiles(tiles)
  -- Power: an energy interface and a row of substations covering y -9..9.
  local eei = place(t, s, { name = "electric-energy-interface", position = { -6, 0 } })
  eei.electric_buffer_size = 1e12
  eei.power_production = 1e9
  local prev
  for x = -2, 94, 16 do
    local sub = place(t, s, { name = "substation", position = { x, 0 } })
    if prev then
      prev.get_wire_connector(W.pole_copper, true).connect_to(sub.get_wire_connector(W.pole_copper, true), false)
    end
    prev = sub
  end
  t.surface = s
  return s
end

---------------------------------------------------------------------------
-- Belt: are pulses counted at full turbo speed?
---------------------------------------------------------------------------
local BELT_FROM, BELT_TO, BELT_Y, BELT_READ = 2, 30, 6, 16
local function build_belt(t, s)
  local b = { pieces = {} }
  for x = BELT_FROM, BELT_TO do
    b.pieces[#b.pieces + 1] = place(t, s, { name = "turbo-transport-belt", position = { x + 0.5, BELT_Y + 0.5 }, direction = D.east })
  end
  local reader = b.pieces[BELT_READ - BELT_FROM + 1]
  local cb = reader.get_or_create_control_behavior()
  cb.read_contents = true
  cb.read_contents_mode = defines.control_behavior.transport_belt.content_read_mode.pulse
  local cc = place(t, s, { name = "constant-combinator", position = { BELT_READ + 0.5, BELT_Y + 2.5 } })
  wire(reader, cc)
  b.reader, b.cc = reader, cc
  b.pulses, b.sunk = 0, 0
  t.belt = b
  add(t, "belt: turbo belt x " .. BELT_FROM .. ".." .. BELT_TO .. ", piece " .. BELT_READ .. " in Pulse mode")
end

local function tick_belt(t, dt)
  local b = t.belt
  if not b or dt > 1500 then return end
  local first, last = b.pieces[1], b.pieces[#b.pieces]
  for lane = 1, 2 do
    local tl = first.get_transport_line(lane)
    if tl.can_insert_at_back() then tl.insert_at_back({ name = "iron-plate", count = 1 }) end
    local out = last.get_transport_line(lane)
    local n = out.get_item_count()
    if n > 0 then
      b.sunk_total = (b.sunk_total or 0) + n
      if dt >= 300 and dt < 1500 then b.sunk = b.sunk + n end
      out.clear()
    end
  end
  if dt >= 300 and dt < 1500 then b.pulses = b.pulses + sum_signals(b.cc) end
  if dt == 1499 then
    add(t, "belt, ticks 300-1500 (20 s, belt full): pulses counted " .. b.pulses .. ", items that reached the end " .. b.sunk ..
      " (" .. string.format("%.1f", b.sunk / 20) .. "/s; a turbo belt carries 60/s)")
  end
end

---------------------------------------------------------------------------
-- Boiler: how much fuel does an inserter put in?
---------------------------------------------------------------------------
local function build_boiler(t, s)
  local boiler = place(t, s, { name = "boiler", position = { 36.5, 5 }, direction = D.north })
  local chest = place(t, s, { name = "steel-chest", position = { 36.5, 7.5 } })
  chest.insert({ name = "coal", count = 200 })
  local ins = inserter(t, s, "fast-inserter", { 36.5, 6.5 }, boiler)
  local chest2 = place(t, s, { name = "steel-chest", position = { 40.5, 7.5 } })
  chest2.insert({ name = "solid-fuel", count = 100 })
  local boiler2 = place(t, s, { name = "boiler", position = { 40.5, 5 }, direction = D.north })
  inserter(t, s, "bulk-inserter", { 40.5, 6.5 }, boiler2)
  t.boiler = { coal = boiler, fuel = boiler2, ins = ins }
  add(t, "boiler: two boilers without water (they never burn); a fast inserter loads coal, a bulk inserter solid fuel")
end

---------------------------------------------------------------------------
-- Reactor: what it sends, and when an inserted cell shows
---------------------------------------------------------------------------
local function build_reactor(t, s)
  local reactor = place(t, s, { name = "nuclear-reactor", position = { 50.5, 9.5 } })
  local chest = place(t, s, { name = "steel-chest", position = { 50.5, 5.5 } })
  chest.insert({ name = "uranium-fuel-cell", count = 5 })
  local ins = inserter(t, s, "fast-inserter", { 50.5, 6.5 }, reactor)
  ins.inserter_stack_size_override = 1
  local cc = place(t, s, { name = "constant-combinator", position = { 54.5, 6.5 } })
  wire(reactor, cc)
  local cb = reactor.get_or_create_control_behavior()
  try(t, "reactor read_fuel", function() cb.read_fuel = true end)
  try(t, "reactor read_temperature", function() cb.read_temperature = true end)
  t.reactor = { e = reactor, ins = ins, cc = cc, last = nil }
  add(t, "reactor: control behavior " .. line({
    read_fuel = cb.read_fuel, read_temperature = cb.read_temperature,
    temperature_signal = cb.temperature_signal and cb.temperature_signal.name }))
end

local function tick_reactor(t, dt)
  local r = t.reactor
  if not r then return end
  local burning = "none"
  pcall(function() burning = r.e.burner.currently_burning and r.e.burner.currently_burning.name.name or "none" end)
  local state = line({
    fuel_slot = count_inv(r.e, defines.inventory.fuel), burning = burning,
    hand = r.ins.held_stack.valid_for_read and r.ins.held_stack.count or 0,
    wire = signals_of(r.cc), temp = math.floor(r.e.temperature),
  })
  -- Every change in the first 20 s, then once every 5 s.
  if state ~= r.last and dt < 1200 or dt % 300 == 0 then add(t, "reactor " .. state) end
  r.last = state
end

---------------------------------------------------------------------------
-- Drills: this miner against entire patch
---------------------------------------------------------------------------
local function build_drills(t, s)
  for x = 56, 67 do
    for y = 3, 10 do s.create_entity({ name = "iron-ore", position = { x + 0.5, y + 0.5 }, amount = 3000 }) end
  end
  local mode = defines.control_behavior.mining_drill.resource_read_mode
  local drills = {}
  for i, spec in ipairs({ { 58.5, "this_miner" }, { 64.5, "entire_patch" } }) do
    local d = place(t, s, { name = "electric-mining-drill", position = { spec[1], 6.5 }, direction = D.north })
    place(t, s, { name = "steel-chest", position = { d.drop_position.x, d.drop_position.y } })
    local cc = place(t, s, { name = "constant-combinator", position = { spec[1], 9.5 } })
    wire(d, cc)
    local cb = d.get_or_create_control_behavior()
    cb.circuit_read_resources = true
    cb.resource_read_mode = mode[spec[2]]
    drills[i] = { e = d, cc = cc, label = spec[2] }
  end
  t.drills = drills
  add(t, "drills: ore 3000 a tile, 12 x 8 tiles; electric drills, one per read mode")
end

local function tick_drills(t, dt)
  if not t.drills or dt % 300 ~= 0 then return end
  local parts = {}
  for _, d in ipairs(t.drills) do parts[#parts + 1] = d.label .. ": " .. signals_of(d.cc) end
  add(t, "drills " .. table.concat(parts, " | "))
end

---------------------------------------------------------------------------
-- Assembler: recipe from a wire, switched mid-craft
---------------------------------------------------------------------------
local function build_assembler(t, s)
  local am = place(t, s, { name = "assembling-machine-2", position = { 74.5, 6.5 } })
  local set_cc = place(t, s, { name = "constant-combinator", position = { 77.5, 5.5 } })
  local read_cc = place(t, s, { name = "constant-combinator", position = { 77.5, 7.5 } })
  wire(am, set_cc, W.circuit_red)
  wire(am, read_cc, W.circuit_green)
  local cb = am.get_or_create_control_behavior()
  cb.circuit_set_recipe = true
  try(t, "assembler circuit_read_working", function() cb.circuit_read_working = true end)
  try(t, "assembler circuit_read_recipe_finished", function() cb.circuit_read_recipe_finished = true end)
  cc_set(set_cc, 1, "recipe", "iron-gear-wheel", 1)
  t.asm = { e = am, set_cc = set_cc, read_cc = read_cc }
  add(t, "assembler: assembling machine 2, recipe from a recipe signal on red; its own outputs read on green")
end

local function asm_state(a)
  local r = a.e.get_recipe()
  local dump = "n/a"
  pcall(function() dump = contents(a.e, defines.inventory.assembling_machine_dump) .. " / trash " .. contents(a.e, defines.inventory.crafter_trash) end)
  local ground = 0
  for _, it in ipairs(a.e.surface.find_entities_filtered({ type = "item-entity", position = a.e.position, radius = 4 })) do
    ground = ground + it.stack.count
  end
  return line({
    recipe = r and r.name or "none", progress = math.floor(a.e.crafting_progress * 100) / 100,
    input = contents(a.e, defines.inventory.crafter_input),
    output = contents(a.e, defines.inventory.crafter_output),
    dump = dump, on_ground = ground, green = signals_of(a.read_cc, W.circuit_green),
  })
end

local function tick_assembler(t, dt)
  local a = t.asm
  if not a then return end
  if dt == 3 and not a.e.get_recipe() then
    add(t, "assembler: a recipe signal did not set the recipe; trying an item signal")
    cc_set(a.set_cc, 1, "item", "iron-gear-wheel", 1)
    a.item_signals = true
  end
  if dt == 10 then
    add(t, "assembler: put 3 iron plates in (one gear, then one plate left mid-way)")
    a.e.get_inventory(defines.inventory.crafter_input).insert({ name = "iron-plate", count = 3 })
  end
  if dt == 40 then
    add(t, "assembler: 4 more plates, then the recipe switches to copper cable 20 ticks into the next craft")
    a.e.get_inventory(defines.inventory.crafter_input).insert({ name = "iron-plate", count = 4 })
  end
  if a.switch_at == nil and dt > 40 and a.e.crafting_progress > 0.2 then
    a.switch_at = dt
    add(t, "assembler: switching now, " .. asm_state(a))
    cc_set(a.set_cc, 1, a.item_signals and "item" or "recipe", "copper-cable", 1)
  end
  local state = asm_state(a)
  if dt < 200 and state ~= a.last then add(t, "assembler " .. state) end
  a.last = state
end

---------------------------------------------------------------------------
-- Trains: priority and a disabled stop
---------------------------------------------------------------------------
local RAILS = 64

local function find_layout(t, s, base)
  local tr = {}
  for _, dx in ipairs({ 0, 1 }) do
    for _, dy in ipairs({ 0, 1 }) do
      if not tr.x0 and s.can_place_entity({ name = "straight-rail", position = { base.x + dx, base.y + dy }, direction = D.east, force = t.force }) then
        tr.x0, tr.y0 = base.x + dx, base.y + dy
      end
    end
  end
  if not tr.x0 then error("could not place a rail") end
  local tmp = {}
  for k = 18, 22 do
    tmp[#tmp + 1] = s.create_entity({ name = "straight-rail", position = { tr.x0 + 2 * k, tr.y0 }, direction = D.east, force = t.force })
  end
  for _, c in ipairs({ { 0, 2, D.east }, { 0, -2, D.west }, { 1, 2, D.east }, { 1, -2, D.west },
                       { 0, 2, D.west }, { 0, -2, D.east }, { 1, 2, D.west }, { 1, -2, D.east } }) do
    if not tr.dir and s.can_place_entity({ name = "train-stop", position = { tr.x0 + 40 + c[1], tr.y0 + c[2] }, direction = c[3], force = t.force }) then
      tr.dx, tr.dy, tr.dir = c[1], c[2], c[3]
    end
  end
  for _, r in ipairs(tmp) do if r and r.valid then r.destroy() end end
  if not tr.dir then error("could not place a train stop beside the rail") end
  tr.east = tr.dir == D.east
  return tr
end

-- x along the track from its upstream end.
local function X(tr, rel) return tr.east and (tr.x0 + rel) or (tr.x0 + 2 * (RAILS - 1) - rel) end

local function track(t, s, tr, y)
  for k = 0, RAILS - 1 do place(t, s, { name = "straight-rail", position = { tr.x0 + 2 * k, y }, direction = D.east }) end
end

local function stop(t, s, tr, y, rel, name)
  local e = place(t, s, { name = "train-stop", position = { X(tr, rel) + tr.dx, y + tr.dy }, direction = tr.dir })
  e.backer_name = name
  local cc = place(t, s, { name = "constant-combinator", position = { X(tr, rel) + tr.dx, y + tr.dy + (tr.dy > 0 and 2 or -2) } })
  wire(e, cc)
  return e, cc
end

local function loco(t, s, tr, y, rel)
  local e = place(t, s, { name = "locomotive", position = { X(tr, rel), y }, direction = tr.dir })
  e.get_inventory(defines.inventory.fuel).insert({ name = "nuclear-fuel", count = 1 })
  return e.train
end

local function wait_time(ticks) return { { type = "time", compare_type = "or", ticks = ticks } } end

local function build_trains(t, s)
  local tr = find_layout(t, s, { x = 0, y = 30 })
  add(t, "trains: stops face " .. name_of(D, tr.dir))
  local y1, y2 = tr.y0, tr.y0 + 14

  -- Priority: A near, B far, one name. B starts higher; swapped while driving.
  track(t, s, tr, y1)
  local a, a_cc = stop(t, s, tr, y1, 50, "Ratio need")
  local b, b_cc = stop(t, s, tr, y1, 110, "Ratio need")
  for _, p in ipairs({ { a, a_cc, 10 }, { b, b_cc, 200 } }) do
    local cb = p[1].get_or_create_control_behavior()
    try(t, "stop set_priority", function() cb.set_priority = true end)
    cc_set(p[2], 1, "virtual", "signal-P", p[3])
  end
  local cb = a.get_control_behavior()
  add(t, "priority: stop control " .. line({ set_priority = cb.set_priority, priority_signal = cb.priority_signal and cb.priority_signal.name }))
  local train = loco(t, s, tr, y1, 8)
  train.schedule = { current = 1, records = { { station = "Ratio need", wait_conditions = wait_time(36000) } } }
  train.manual_mode = true   -- sent at tick 10, once both stops have read their priority
  t.prio = { a = a, b = b, a_cc = a_cc, b_cc = b_cc, train = train }

  -- Depot: the outpost is disabled until E > 0.
  track(t, s, tr, y2)
  local depot = stop(t, s, tr, y2, 20, "Ratio depot")
  local outpost, o_cc = stop(t, s, tr, y2, 110, "Ratio outpost")
  local ocb = outpost.get_or_create_control_behavior()
  ocb.circuit_enable_disable = true
  ocb.circuit_condition = { first_signal = { type = "virtual", name = "signal-E" }, comparator = ">", constant = 0 }
  local t2 = loco(t, s, tr, y2, 4)
  t2.schedule = { current = 1, records = {
    { station = "Ratio depot", wait_conditions = wait_time(180) },
    { station = "Ratio outpost", wait_conditions = wait_time(300) },
  } }
  t2.manual_mode = false
  t.depot = { depot = depot, outpost = outpost, o_cc = o_cc, train = t2 }
end

local function train_state(tr)
  if not (tr and tr.valid) then return "train gone" end
  local info = { state = name_of(defines.train_state, tr.state), speed = math.floor(tr.speed * 100) / 100 }
  pcall(function() info.x = math.floor(tr.front_stock.position.x) end)
  pcall(function() if tr.station then info.at = tr.station.backer_name .. "@" .. math.floor(tr.station.position.x) end end)
  pcall(function() if tr.path_end_stop then info.to = tr.path_end_stop.backer_name .. "@" .. math.floor(tr.path_end_stop.position.x) end end)
  return line(info)
end

local function prio_of(e)
  local ok, v = pcall(function() return e.train_stop_priority end)
  return ok and v or "n/a"
end

local function tick_trains(t, dt)
  local p, d = t.prio, t.depot
  if p then
    if dt == 10 then
      add(t, "priority: sending the train; A@" .. math.floor(p.a.position.x) .. " = " .. prio_of(p.a) .. ", B@" .. math.floor(p.b.position.x) .. " = " .. prio_of(p.b))
      p.train.manual_mode = false
    end
    if dt == 40 then
      add(t, "priority: before the swap A@" .. math.floor(p.a.position.x) .. " = " .. prio_of(p.a) ..
        ", B@" .. math.floor(p.b.position.x) .. " = " .. prio_of(p.b) .. "; train " .. train_state(p.train))
      cc_set(p.a_cc, 1, "virtual", "signal-P", 200)
      cc_set(p.b_cc, 1, "virtual", "signal-P", 10)
      add(t, "priority: swapped, A 200 and B 10")
    end
    if dt == 2400 then cc_set(p.a_cc, 1, "virtual", "signal-P", 300) end
    if dt == 2410 then
      add(t, "priority: A sent P = 300, stop reads " .. prio_of(p.a))
      cc_set(p.a_cc, 1, "virtual", "signal-P", -5)
    end
    if dt == 2420 then add(t, "priority: A sent P = -5, stop reads " .. prio_of(p.a)) end
    if (dt % 30 == 0 or dt == 11 or dt == 12) and dt <= 1800 then add(t, "priority train " .. train_state(p.train)) end
  end
  if d then
    if dt == 1500 then
      cc_set(d.o_cc, 1, "virtual", "signal-E", 1)
      add(t, "depot: outpost enabled (E = 1)")
    end
    if dt % 60 == 0 then add(t, "depot train " .. train_state(d.train)) end
  end
end

---------------------------------------------------------------------------
-- Aquilo: heating towers
---------------------------------------------------------------------------
local function build_aquilo(t)
  local planet = game.planets["aquilo"]
  if not planet then error("there is no planet aquilo") end
  local s = planet.surface or planet.create_surface()
  local x0, y0 = AQUILO_AREA[1][1], AQUILO_AREA[1][2]
  s.request_to_generate_chunks({ x0 + 15, y0 + 12 }, 1)
  s.force_generate_chunk_requests()
  for _, e in pairs(s.find_entities_filtered({ area = AQUILO_AREA })) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  local tiles = {}
  for x = AQUILO_AREA[1][1], AQUILO_AREA[2][1] - 1 do
    for y = AQUILO_AREA[1][2], AQUILO_AREA[2][2] - 1 do tiles[#tiles + 1] = { name = "concrete", position = { x, y } } end
  end
  s.set_tiles(tiles)
  local function at(dx, dy) return { x0 + dx, y0 + dy } end
  local eei = place(t, s, { name = "electric-energy-interface", position = at(2, 2) })
  eei.electric_buffer_size = 1e12
  eei.power_production = 1e9
  local sub1 = place(t, s, { name = "substation", position = at(15, 12) })
  local sub2 = place(t, s, { name = "substation", position = at(5, 6) })
  sub1.get_wire_connector(W.pole_copper, true).connect_to(sub2.get_wire_connector(W.pole_copper, true), false)

  -- Tower 1: burning coal; what does it send?
  local fueled = place(t, s, { name = "heating-tower", position = at(6.5, 14.5) })
  fueled.get_inventory(defines.inventory.fuel).insert({ name = "coal", count = 50 })
  local cc1 = place(t, s, { name = "constant-combinator", position = at(9.5, 13.5) })
  wire(fueled, cc1)
  local cb = fueled.get_or_create_control_behavior()
  try(t, "heating tower read_fuel", function() cb.read_fuel = true end)
  try(t, "heating tower read_temperature", function() cb.read_temperature = true end)

  -- Tower 2: no fuel, set to 400 degrees, heat pipes to an inserter moving coal between chests.
  local cold = place(t, s, { name = "heating-tower", position = at(16.5, 18.5) })
  local ok, err = pcall(function() cold.temperature = 400 end)
  if not ok then add(t, "aquilo: could not set the tower's temperature: " .. tostring(err)) end
  local pipes = {}
  for k = 0, 4 do pipes[k + 1] = place(t, s, { name = "heat-pipe", position = at(18.5 + k, 18.5) }) end
  local src = place(t, s, { name = "steel-chest", position = at(23.5, 17.5) })
  src.insert({ name = "coal", count = 200 })
  local dst = place(t, s, { name = "steel-chest", position = at(23.5, 19.5) })
  local ins = inserter(t, s, "fast-inserter", { x0 + 23.5, y0 + 18.5 }, dst)
  t.aquilo = { fueled = fueled, cc1 = cc1, cold = cold, pipe = pipes[#pipes], pipes = pipes, ins = ins, dst = dst }
  add(t, "aquilo: tower 1 with 5 coal (wired); tower 2 without fuel at 400 C, 5 heat pipes, an inserter moving coal beside the last pipe")
end

local FREEZE_STEPS = { [900] = 100, [1500] = 50, [2100] = 30, [2700] = 20, [3300] = 10, [3900] = 0 }
local function tick_aquilo(t, dt)
  local a = t.aquilo
  local step = a and FREEZE_STEPS[dt]
  if step then
    pcall(function()
      a.cold.temperature = step
      for _, p in ipairs(a.pipes) do p.temperature = step end
    end)
    add(t, "aquilo: tower 2 and its pipes set to " .. step .. " C")
  end
  if not a or (dt % 120 ~= 0 and not (dt < 600 and dt % 30 == 0)) then return end
  local frozen = "n/a"
  pcall(function() frozen = tostring(a.ins.frozen) end)
  add(t, "aquilo " .. line({
    tower1_wire = signals_of(a.cc1), tower1_temp = math.floor(a.fueled.temperature), tower1_fuel = count_inv(a.fueled, defines.inventory.fuel),
    tower2_temp = math.floor(a.cold.temperature * 10) / 10, pipe_temp = math.floor(a.pipe.temperature * 10) / 10,
    inserter_frozen = frozen, moved = a.dst.get_item_count("coal"),
  }))
end

---------------------------------------------------------------------------
-- Run
---------------------------------------------------------------------------
local function boiler_report(t)
  local b = t.boiler
  if not b then return end
  add(t, "boiler: coal in the boiler " .. count_inv(b.coal, defines.inventory.fuel) ..
    ", solid fuel in the second boiler " .. count_inv(b.fuel, defines.inventory.fuel))
end

local function finish(t)
  add(t, "--- end ---")
  boiler_report(t)
  t.done = true
  local text = table.concat(t.lines, "\n")
  log("\n" .. text)
  local written = pcall(function() helpers.write_file("ratio-probe-scenarios.txt", text .. "\n", false) end)
  local player = game.get_player(t.player_index)
  if player then
    player.print("[Ratio] Scenario probe done: " .. (written and "script-output/ratio-probe-scenarios.txt" or "see factorio-current.log") ..
      ". /ratio-probe scenarios clear removes the test rigs.")
  end
end

function M.tick()
  local t = storage.scenario_probe
  if not t or t.done then return end
  local dt = game.tick - t.t0
  for _, f in ipairs({ tick_belt, tick_reactor, tick_drills, tick_assembler, tick_trains, tick_aquilo }) do
    local ok, err = pcall(f, t, dt)
    if not ok and not t.tick_errors then
      t.tick_errors = true
      add(t, "TICK ERROR: " .. tostring(err))
    end
  end
  if dt == 600 or dt == 1800 then boiler_report(t) end
  if dt >= RUN_TICKS then
    local ok, err = pcall(finish, t)
    if not ok then
      t.done = true
      pcall(function() helpers.write_file("ratio-probe-scenarios.txt", table.concat(t.lines, "\n") .. "\nFINISH ERROR: " .. tostring(err), false) end)
    end
  end
end

function M.start(player)
  local old = storage.scenario_probe
  if old and not old.done then return player.print("[Ratio] The scenario probe is already running.") end
  if old then M.clear(player, true, true) end
  local t = { player_index = player.index, t0 = game.tick, lines = {}, ents = {}, force = player.force }
  t.lines[1] = "Ratio scenario probe, game tick " .. game.tick .. ", mod " .. tostring(script.active_mods["ratio-combinator"]) ..
    ", game " .. tostring(script.active_mods["base"])
  t.lines[2] = "Times in [ ] are ticks since the start."
  storage.scenario_probe = t
  local ok, s = try(t, "lab surface", function() return lab_surface(t) end)
  if ok then
    for _, step in ipairs({ { "belt", build_belt }, { "boiler", build_boiler }, { "reactor", build_reactor },
                            { "drills", build_drills }, { "assembler", build_assembler }, { "trains", build_trains } }) do
      try(t, "BUILD " .. step[1], function() step[2](t, s) end)
    end
  end
  try(t, "BUILD aquilo", function() build_aquilo(t) end)
  player.print("[Ratio] Scenario probe running for " .. (RUN_TICKS / 60) ..
    " s on its own surfaces. Keep the game unpaused; the report goes to script-output/ratio-probe-scenarios.txt.")
end

function M.clear(player, quiet, keep_surface)
  local t = storage.scenario_probe
  local n = 0
  if t then
    for _, e in ipairs(t.ents) do
      if e.valid then
        e.destroy()
        n = n + 1
      end
    end
  end
  storage.scenario_probe = nil
  if game.surfaces[SURFACE] and not keep_surface then game.delete_surface(SURFACE) end
  if not quiet then player.print("[Ratio] Removed the scenario probe (" .. n .. " entities) and its lab surface.") end
end

return M
