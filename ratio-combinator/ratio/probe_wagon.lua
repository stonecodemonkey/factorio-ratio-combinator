-- /ratio-probe wagon: what the wagon reader (spec 18) can rely on. Builds one
-- straight track to the player's right with a station, and a train of a
-- locomotive and four wagons: cargo (iron plate, with some rare), cargo
-- (copper plate, part full), fluid (water) and cargo (empty, with its red bar
-- set). The train drives to the station; while it moves and once it waits
-- there, the probe logs:
--   1. each carriage's position relative to the stop, and the gaps;
--   2. what a search by type finds at points along the track's centre line
--      (where a reader plate would lie) and beside it, every half tile;
--   3. each wagon's reads: contents with quality, slots, empty slots with and
--      without the bar, fluid contents and capacity, its place in the train,
--      the train's state and speed;
--   4. the cost of the search, the stand-still check and the contents read.
--   5. wagon reader plates (spec 18.2), placed by script with raise_built:
--      one under each wagon, one in the gap behind the locomotive, one under
--      the locomotive, one 3 tiles off the track and one 1 tile off its centre
--      line (the last two should be refused and spilled); what each reads.
--   6. the `wagon` built-in (spec 18.3): a Ratio combinator beside the plates
--      under wagons A, C (fluid) and D, and the gap plate, each wired to its
--      plate, and one wired to the plates under B and in the gap (two
--      readers: reads none and warns). Two seconds later it logs each one's
--      shows, alerts and red output.
-- Writes script-output/ratio-probe-wagon.txt. TEST SAVES ONLY.
local wagon_reader = require("ratio/wagon_reader")
local entity = require("ratio/entity")

local M = {}

local D = defines.direction
local LOG_FILE = "ratio-probe-wagon.txt"
local RAILS = 50                 -- straight rails, 2 tiles each
local STOP_REL = 80              -- the stop, in tiles from the upstream end
local TIMEOUT = 60 * 60
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true, plant = true }
local STOCK = { "locomotive", "cargo-wagon", "fluid-wagon", "artillery-wagon" }
local WAGONS = { "cargo-wagon", "fluid-wagon" }

local function add(t, s) t.lines[#t.lines + 1] = string.format("[%6.2f s] ", (game.tick - t.t0) / 60) .. s end
local function name_of(tbl, value)
  for k, v in pairs(tbl) do if v == value then return k end end
  return tostring(value)
end
local function r2(x) return math.floor(x * 100 + 0.5) / 100 end

local function place(t, spec)
  spec.force = spec.force or t.force
  spec.create_build_effect_smoke = false
  local e = t.surface.create_entity(spec)
  if not e then error("could not place " .. spec.name .. " at " .. spec.position[1] .. ", " .. spec.position[2]) end
  t.ents[#t.ents + 1] = e
  return e
end

-- x along the track, from its upstream end, whichever way trains run.
local function X(t, rel) return t.east and (t.x0 + rel) or (t.x0 + 2 * (RAILS - 1) - rel) end

-- Rail grid parity and a stop placement (as in probe_trains).
local function find_layout(t, base)
  for _, dx in ipairs({ 0, 1 }) do
    for _, dy in ipairs({ 0, 1 }) do
      if not t.x0 and t.surface.can_place_entity({ name = "straight-rail", position = { base.x + dx, base.y + dy }, direction = D.east, force = t.force }) then
        t.x0, t.y0 = base.x + dx, base.y + dy
      end
    end
  end
  if not t.x0 then error("could not place a rail") end
  local tmp = {}
  for k = 18, 22 do
    tmp[#tmp + 1] = t.surface.create_entity({ name = "straight-rail", position = { t.x0 + 2 * k, t.y0 }, direction = D.east, force = t.force })
  end
  for _, c in ipairs({ { 0, 2, D.east }, { 0, -2, D.west }, { 1, 2, D.east }, { 1, -2, D.west },
                       { 0, 2, D.west }, { 0, -2, D.east }, { 1, 2, D.west }, { 1, -2, D.east } }) do
    if not t.dir and t.surface.can_place_entity({ name = "train-stop", position = { t.x0 + 40 + c[1], t.y0 + c[2] }, direction = c[3], force = t.force }) then
      t.stop_dx, t.stop_dy, t.dir = c[1], c[2], c[3]
    end
  end
  for _, r in ipairs(tmp) do if r and r.valid then r.destroy() end end
  if not t.dir then error("could not place a train stop beside the rail") end
  t.east = t.dir == D.east
end

-- Along-track distance from the stop, positive towards the train's front.
local function along(t, pos)
  local d = pos.x - t.stop.position.x
  return t.east and d or -d
end

-- A search by area: it matches the carriages whose body covers the square
-- of half-width `half` around pos. (A search by position and radius matches
-- on the entity's centre point, not its body: the first run found wagons only
-- at their exact centres.)
local function stock_at(t, pos, half, types)
  local found = t.surface.find_entities_filtered({ type = types,
    area = { { pos[1] - half, pos[2] - half }, { pos[1] + half, pos[2] + half } } })
  local parts = {}
  for _, e in ipairs(found) do parts[#parts + 1] = (t.label[e.unit_number] or e.name) end
  table.sort(parts)
  return #parts > 0 and table.concat(parts, "+") or "-"
end

local function wagon_reads(t, w)
  local r = { t.label[w.unit_number] .. " (" .. w.type .. ")" }
  local train = w.train
  for i, c in ipairs(train.carriages) do
    if c == w then r[#r + 1] = "place " .. i .. " of " .. #train.carriages end
  end
  r[#r + 1] = "front_stock " .. (t.label[train.front_stock.unit_number] or "?")
  r[#r + 1] = "state " .. name_of(defines.train_state, train.state) .. ", speed " .. r2(train.speed)
  pcall(function() r[#r + 1] = "station " .. (train.station and train.station.backer_name or "none") end)
  if w.type == "cargo-wagon" then
    local inv = w.get_inventory(defines.inventory.cargo_wagon)
    local items = {}
    for _, it in ipairs(inv.get_contents()) do items[#items + 1] = it.name .. "@" .. tostring(it.quality) .. "=" .. it.count end
    r[#r + 1] = "contents {" .. table.concat(items, ", ") .. "}"
    r[#r + 1] = "slots " .. #inv
    pcall(function() r[#r + 1] = "bar " .. inv.get_bar() end)
    pcall(function() r[#r + 1] = "empty (default) " .. inv.count_empty_stacks() end)
    pcall(function() r[#r + 1] = "empty (include_bar=false) " .. inv.count_empty_stacks(false, false) end)
    pcall(function() r[#r + 1] = "empty (include_bar=true) " .. inv.count_empty_stacks(false, true) end)
    pcall(function() r[#r + 1] = "item count " .. inv.get_item_count() end)
  else
    pcall(function()
      local f = {}
      for name, n in pairs(w.get_fluid_contents()) do f[#f + 1] = name .. "=" .. r2(n) end
      r[#r + 1] = "get_fluid_contents {" .. table.concat(f, ", ") .. "}"
    end)
    pcall(function()
      local fb = w.fluidbox[1]
      r[#r + 1] = "fluidbox[1] " .. (fb and (fb.name .. " " .. r2(fb.amount) .. " temp " .. tostring(fb.temperature)) or "empty")
    end)
    pcall(function() r[#r + 1] = "capacity " .. w.fluidbox.get_capacity(1) end)
  end
  return table.concat(r, "; ")
end

local function profile(t, label, n, f)
  local p = helpers.create_profiler()
  for _ = 1, n do f() end
  p.stop()
  p.divide(n)
  t.prof[#t.prof + 1] = { label = label, p = p }
end

local function measure(t)
  add(t, "=== The train waits at the station ===")
  -- 1. Carriage positions relative to the stop.
  local list = {}
  for _, c in ipairs(t.train.carriages) do
    list[#list + 1] = { e = c, d = along(t, c.position) }
  end
  table.sort(list, function(a, b) return a.d > b.d end)
  for i, c in ipairs(list) do
    local proto = c.e.prototype
    local box = proto.collision_box
    add(t, string.format("%s: centre %.2f tiles from the stop (along track), %.2f across; collision box %s to %s; joint distance %s",
      t.label[c.e.unit_number], c.d, c.e.position.y - t.stop.position.y,
      r2(box.left_top.x) .. "," .. r2(box.left_top.y), r2(box.right_bottom.x) .. "," .. r2(box.right_bottom.y),
      tostring(proto.joint_distance)))
    if i > 1 then add(t, string.format("  gap centre to centre with the one ahead: %.2f", list[i - 1].d - c.d)) end
  end
  -- 2. Searches along the centre line and beside it.
  local track_y = t.wagons[1].position.y      -- the carriages' centre line
  local from, to = list[#list].d - 5, list[1].d + 4
  add(t, "Search by type at points along the track (distance from the stop; centre line, then 1, 2 and 3 tiles to the stop's side, then 1 tile to the other):")
  local side = t.stop_dy > 0 and 1 or -1
  for d = math.floor(from * 2) / 2, to, 0.5 do
    local x = t.east and (t.stop.position.x + d) or (t.stop.position.x - d)
    local cells = {}
    for _, dy in ipairs({ 0, side, 2 * side, 3 * side, -side }) do
      cells[#cells + 1] = stock_at(t, { x, track_y + dy }, 0.05, WAGONS)
    end
    add(t, string.format("  %6.1f: wagons at the point: centre %s | +1 %s | +2 %s | +3 %s | other side %s ; any stock within 0.5: %s",
      d, cells[1], cells[2], cells[3], cells[4], cells[5], stock_at(t, { x, track_y }, 0.5, STOCK)))
  end
  -- 3. Reads.
  for _, c in ipairs(t.train.carriages) do
    if c.type ~= "locomotive" then add(t, wagon_reads(t, c)) end
  end
  -- 4. Costs.
  t.prof = {}
  -- The game refuses calls whose result is thrown away, so each goes into sink.
  local w1 = t.wagons[1]
  local p1 = w1.position
  local box = { { p1.x - 0.05, p1.y - 0.05 }, { p1.x + 0.05, p1.y + 0.05 } }
  local sink
  profile(t, "search: find_entities_filtered{type=wagons, area 0.1 x 0.1}", 1000, function()
    sink = t.surface.find_entities_filtered({ type = WAGONS, area = box })
  end)
  profile(t, "stand-still check: valid, train, speed == 0", 1000, function()
    sink = w1.valid and w1.train and w1.train.speed == 0
  end)
  local inv = w1.get_inventory(defines.inventory.cargo_wagon)
  profile(t, "contents: get_contents() of wagon A (" .. #inv .. " slots, 2 kinds)", 1000, function() sink = inv.get_contents() end)
  local full = t.wagons[4].get_inventory(defines.inventory.cargo_wagon)
  profile(t, "contents: get_contents() of a full 40-slot wagon of 40 kinds (wagon D, refilled)", 1000, function() sink = full.get_contents() end)
  profile(t, "fluid: get_fluid_contents() of wagon C", 1000, function() sink = t.wagons[3].get_fluid_contents() end)
  profile(t, "empty slots: count_empty_stacks(false, true) of wagon A", 1000, function() sink = inv.count_empty_stacks(false, true) end)
  t.sink = sink and true
end

local function plates(t)
  add(t, "=== Wagon reader plates ===")
  local y = t.wagons[1].position.y
  local function at(d) return t.east and (t.stop.position.x + d) or (t.stop.position.x - d) end
  local spots = {}
  for i, w in ipairs(t.wagons) do spots[#spots + 1] = { "under wagon " .. string.char(64 + i), w.position.x, y } end
  spots[#spots + 1] = { "gap behind the locomotive (-7)", at(-7), y }
  spots[#spots + 1] = { "under the locomotive (-3)", at(-3), y }
  spots[#spots + 1] = { "3 tiles off the track, beside wagon B", t.wagons[2].position.x, y + 3 }
  spots[#spots + 1] = { "1 tile off the centre line, under wagon B", t.wagons[2].position.x, y + 1 }
  for _, s in ipairs(spots) do
    local ok, e = pcall(function()
      return t.surface.create_entity({ name = wagon_reader.NAME, position = { s[2], s[3] }, force = t.force, raise_built = true })
    end)
    if not ok then
      add(t, s[1] .. ": create_entity failed: " .. tostring(e))
    elseif not (e and e.valid) then
      add(t, s[1] .. ": refused (taken back up)")
    else
      t.ents[#t.ents + 1] = e
      local registered = storage.wagon_readers and storage.wagon_readers[e.unit_number] ~= nil
      local w = wagon_reader.wagon_over(e)
      add(t, string.format("%s: placed at %.1f,%.1f, registered %s, reads %s", s[1], e.position.x, e.position.y,
        tostring(registered), w and (t.label[w.unit_number] or w.name) or "nothing"))
    end
  end
  t.plate_at = t.plate_at or {}
  for _, e in ipairs(t.ents) do
    if e.valid and e.name == wagon_reader.NAME then t.plate_at[#t.plate_at + 1] = e end
  end
  local spilled = t.surface.count_entities_filtered({ name = "item-on-ground", area = t.area })
  add(t, "items on the ground in the probe area (refused plates spill here): " .. spilled)
end

local BUILTIN_SCRIPT = table.concat({
  'show "exists" wagon.exists',
  'show "items" sum(wagon.contents)',
  'show "iron" wagon.contents[#iron-plate]',
  'show "rare iron" wagon.contents[#iron-plate@rare]',
  'show "water" wagon.contents[#water]',
  'show "free" wagon.free',
  'show "size" wagon.size',
  'show "fluid" wagon.fluid',
  'show "place" wagon.place',
  'show "cars" wagon.cars',
  'show "at station" wagon.at_station',
  'out red wagon.contents',
}, "\n")

-- Section 6: Ratio combinators reading the plates through `wagon`.
local function combinators(t)
  add(t, "=== The wagon built-in ===")
  local W = defines.wire_connector_id
  -- The plates placed by section 5, in order: A, B, C, D, gap, loco.
  local P = t.plate_at
  local setups = {
    { "plate A", { P[1] } }, { "plate C (fluid)", { P[3] } }, { "plate D (40 kinds)", { P[4] } },
    { "gap plate", { P[5] } }, { "plates B and gap (two readers)", { P[2], P[5] } },
  }
  t.combis = {}
  for i, s in ipairs(setups) do
    local plate = s[2][1]
    local pos = { plate.position.x + (i == 5 and 3 or 0), plate.position.y - 5 }
    local r = t.surface.create_entity({ name = entity.HOST, position = pos, force = t.force })
    t.ents[#t.ents + 1] = r
    entity.register(r, BUILTIN_SCRIPT)
    local wired = 0
    for _, pl in ipairs(s[2]) do
      local ok = r.get_wire_connector(W.combinator_input_red, true).connect_to(pl.get_wire_connector(W.circuit_red, true), false)
      if ok then wired = wired + 1 end
    end
    add(t, s[1] .. ": combinator at " .. r2(pos[1]) .. "," .. r2(pos[2]) .. ", wired to " .. wired .. " plate(s)")
    t.combis[#t.combis + 1] = { s[1], r }
  end
  t.check_at = game.tick + 120
end

local function combinator_report(t)
  for _, c in ipairs(t.combis) do
    local rec = c[2].valid and entity.get(c[2])
    if not rec then
      add(t, c[1] .. ": combinator gone")
    else
      local shows = {}
      for _, sh in ipairs(rec.shows or {}) do shows[#shows + 1] = sh[1] .. "=" .. tostring(sh[2]) end
      local alerts = {}
      for _, a in ipairs(rec.alerts or {}) do alerts[#alerts + 1] = a[1] .. ": " .. a[2] end
      local out, n = {}, 0
      for k, v in pairs(rec.last_out and rec.last_out.red or {}) do
        n = n + 1
        if n <= 4 then out[#out + 1] = k .. "=" .. v end
      end
      add(t, string.format("%s: status %s, error %s\n    shows %s\n    alerts %s\n    red out %d signals: %s%s",
        c[1], tostring(rec.status), tostring(rec.error), table.concat(shows, ", "),
        #alerts > 0 and table.concat(alerts, "; ") or "none", n, table.concat(out, ", "), n > 4 and ", ..." or ""))
    end
  end
end

local function finish(t)
  local text = table.concat(t.lines, "\n")
  local ok = pcall(function()
    helpers.write_file(LOG_FILE, text .. "\nCosts (per call, average):\n", false)
    for _, pr in ipairs(t.prof or {}) do
      helpers.write_file(LOG_FILE, { "", "  " .. pr.label .. ": ", pr.p, "\n" }, true)
    end
  end)
  log("\n" .. text)
  storage.wagon_probe = nil
  local player = game.get_player(t.player_index)
  if player then
    player.print("[Ratio] Wagon probe done: " .. (ok and ("script-output/" .. LOG_FILE) or "see factorio-current.log")
      .. ". The track and train stay; /ratio-probe wagon clear removes them.")
  end
end

function M.start(player)
  if storage.wagon_probe then
    player.print("[Ratio] The wagon probe is already running.")
    return
  end
  if player.surface.platform then
    player.print("[Ratio] Run the wagon probe on a planet.")
    return
  end
  local t = { player_index = player.index, t0 = game.tick, lines = {}, ents = {}, label = {},
    surface = player.surface, force = player.force }
  local base = { x = math.floor(player.position.x) + 6, y = math.floor(player.position.y) + 4 }
  t.area = { { base.x - 2, base.y - 6 }, { base.x + 2 * RAILS + 4, base.y + 6 } }
  for _, e in ipairs(t.surface.find_entities_filtered({ area = t.area })) do
    if NATURAL[e.type] and e.valid then e.destroy() end
  end
  local water = {}
  for x = t.area[1][1], t.area[2][1] do
    for y = t.area[1][2], t.area[2][2] do
      local is_water = false
      pcall(function() is_water = t.surface.get_tile(x, y).collides_with("water_tile") end)
      if is_water then water[#water + 1] = { name = "landfill", position = { x, y } } end
    end
  end
  if #water > 0 then t.surface.set_tiles(water) end

  find_layout(t, base)
  t.y_track = t.y0
  for k = 0, RAILS - 1 do place(t, { name = "straight-rail", position = { t.x0 + 2 * k, t.y0 }, direction = D.east }) end
  t.stop = place(t, { name = "train-stop", position = { X(t, STOP_REL) + t.stop_dx, t.y0 + t.stop_dy }, direction = t.dir })
  t.stop.backer_name = "Ratio probe wagons"

  -- Locomotive in front, four wagons behind it, 7 tiles apart.
  local loco = place(t, { name = "locomotive", position = { X(t, 34), t.y0 }, direction = t.dir })
  loco.get_inventory(defines.inventory.fuel).insert({ name = "nuclear-fuel", count = 1 })
  t.label[loco.unit_number] = "loco"
  t.wagons = {}
  for i, name in ipairs({ "cargo-wagon", "cargo-wagon", "fluid-wagon", "cargo-wagon" }) do
    local w = place(t, { name = name, position = { X(t, 34 - 7 * i), t.y0 }, direction = t.dir })
    t.wagons[i] = w
    t.label[w.unit_number] = "wagon " .. string.char(64 + i)
  end
  local A = t.wagons[1].get_inventory(defines.inventory.cargo_wagon)
  A.insert({ name = "iron-plate", count = 1000 })
  pcall(function() A.insert({ name = "iron-plate", count = 50, quality = "rare" }) end)
  t.wagons[2].get_inventory(defines.inventory.cargo_wagon).insert({ name = "copper-plate", count = 1500 })
  pcall(function() t.wagons[3].insert_fluid({ name = "water", amount = 25000 }) end)
  local Dinv = t.wagons[4].get_inventory(defines.inventory.cargo_wagon)
  pcall(function() Dinv.set_bar(21) end)

  t.train = loco.train
  add(t, "Ratio wagon probe, tick " .. game.tick .. "; train of " .. #t.train.carriages .. " carriages (expected 5); stop faces "
    .. name_of(D, t.dir) .. " at " .. r2(t.stop.position.x) .. "," .. r2(t.stop.position.y) .. "; track centre y " .. t.y0)
  for _, c in ipairs(t.train.carriages) do
    add(t, "  at build: " .. t.label[c.unit_number] .. " " .. string.format("%.2f", along(t, c.position)) .. " from the stop")
  end
  t.train.schedule = {
    current = 1,
    records = { { station = "Ratio probe wagons", wait_conditions = { { type = "time", compare_type = "or", ticks = 60 * 600 } } } },
  }
  t.train.manual_mode = false
  storage.wagon_probe = t
  storage.wagon_probe_ents = t.ents
  player.print("[Ratio] Wagon probe: a train drives to a station to your right. Keep the game unpaused; it reports when the train has stopped.")
end

local function tick_body(t)
  local tr = t.train
  if not (tr and tr.valid) then error("the train is gone") end
  local state = name_of(defines.train_state, tr.state)
  if state ~= t.last_state then
    add(t, "train state " .. state .. ", speed " .. r2(tr.speed))
    t.last_state = state
  end
  -- While moving: what a reader point under wagon A's stop spot would see.
  if math.abs(tr.speed) > 0.05 and not t.moving_logged then
    t.moving_logged = true
    local w = t.wagons[1]
    add(t, "while moving: wagon A train speed " .. r2(w.train.speed) .. "; a search at A's position finds " ..
      stock_at(t, { w.position.x, w.position.y }, 0.05, WAGONS))
  end
  if tr.state == defines.train_state.wait_station and not t.measured then
    t.measured = true
    -- Wagon D: fill it with 40 kinds for the cost of a full read.
    local Dinv = t.wagons[4].get_inventory(defines.inventory.cargo_wagon)
    add(t, "before refill: " .. wagon_reads(t, t.wagons[4]))
    pcall(function() Dinv.set_bar() end)
    local n = 0
    for name, proto in pairs(prototypes.item) do
      if n >= 40 then break end
      local spoils = (proto.get_spoil_ticks() or 0) > 0
      if not proto.hidden and not spoils and proto.stack_size >= 10 then
        local ok, got = pcall(function() return Dinv.insert({ name = name, count = proto.stack_size }) end)
        if ok and got > 0 then n = n + 1 end
      end
    end
    add(t, "wagon D refilled with " .. n .. " kinds")
    measure(t)
    local ok, err = pcall(plates, t)
    if not ok then add(t, "plates: ERROR " .. tostring(err)) end
    ok, err = pcall(combinators, t)
    if not ok then
      add(t, "combinators: ERROR " .. tostring(err))
      finish(t)
    end
    return
  end
  if t.check_at and game.tick >= t.check_at then
    local ok, err = pcall(combinator_report, t)
    if not ok then add(t, "combinator report: ERROR " .. tostring(err)) end
    finish(t)
    return
  end
  if game.tick - t.t0 > TIMEOUT then
    add(t, "TIMEOUT: the train never waited at the station")
    finish(t)
  end
end

function M.tick()
  local t = storage.wagon_probe
  if not t then return end
  local ok, err = pcall(tick_body, t)
  if not ok then
    add(t, "ERROR: " .. tostring(err))
    local player = game.get_player(t.player_index)
    if player then player.print("[Ratio] Wagon probe error: " .. tostring(err)) end
    finish(t)
  end
end

function M.clear(player)
  storage.wagon_probe = nil
  local n = 0
  for _, e in ipairs(storage.wagon_probe_ents or {}) do
    if e.valid then
      e.destroy()
      n = n + 1
    end
  end
  storage.wagon_probe_ents = nil
  player.print("[Ratio] Removed " .. n .. " wagon probe entities.")
end

return M
