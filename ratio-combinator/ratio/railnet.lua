-- /ratio-railnet: builds large rail networks for testing the trains built-in,
-- on a separate lab-tile surface so the player's map is untouched.
--
-- Track is laid by a "turtle": from a rail end, LuaRailEnd.get_rail_extensions
-- ("rail") lists the pieces the rail planner would offer, each with the place
-- it leads to (goal). The turtle picks the one that goes straight, or turns
-- 22.5 degrees left or right, places it, and continues from its far end. So
-- no rail geometry is hard-coded here.
--
-- Stage 1, /ratio-railnet probe: checks the turtle in game and writes
-- script-output/ratio-railnet.txt.
local entity = require("ratio/entity")
local trains_data = require("ratio/trains")

local M = {}

local D = defines.direction
local SURFACE = "ratio-rail-test"
local PLANNER = "rail"

local lines
local function add(s) lines[#lines + 1] = s end
local function line(v)
  local ok, s = pcall(function() return serpent.line(v, { comment = false, sortkeys = true, nocode = true }) end)
  return ok and s or tostring(v)
end
local function name_of(tbl, value)
  for k, v in pairs(tbl) do if v == value then return k end end
  return tostring(value)
end
local function near(a, b) return math.abs(a.x - b.x) < 0.01 and math.abs(a.y - b.y) < 0.01 end

---------------------------------------------------------------------------
-- The surface
---------------------------------------------------------------------------
function M.surface(radius_chunks)
  local s = game.surfaces[SURFACE]
  if not s then
    s = game.create_surface(SURFACE, { width = 0, height = 0, peaceful_mode = true })
    s.generate_with_lab_tiles = true
    s.always_day = true
  end
  s.request_to_generate_chunks({ 0, 0 }, radius_chunks or 4)
  s.force_generate_chunk_requests()
  return s
end

---------------------------------------------------------------------------
-- The turtle
---------------------------------------------------------------------------
-- A turtle is { surface, force, finish = LuaRailEnd, placed = { entities } }.
-- finish is the open end the next piece attaches to.
local Turtle = {}
Turtle.__index = Turtle

-- Starts with one straight rail at pos, heading dir (a 45-degree direction).
function M.turtle(surface, force, pos, dir)
  local rail = surface.create_entity({ name = "straight-rail", position = pos, direction = dir, force = force })
  if not rail then
    rail = surface.find_entity("straight-rail", pos)
    if not rail then error("could not place the first rail at " .. line(pos)) end
  end
  local t = setmetatable({ surface = surface, force = force, placed = { rail } }, Turtle)
  for _, rd in ipairs({ defines.rail_direction.front, defines.rail_direction.back }) do
    local e = rail.get_rail_end(rd)
    if e.location.direction == dir then t.finish = e end
  end
  if not t.finish then
    t.finish = rail.get_rail_end(defines.rail_direction.front)
    t.note = "no end of the first rail faces " .. name_of(D, dir) .. "; using front, facing " .. name_of(D, t.finish.location.direction)
  end
  return t
end

function Turtle:heading() return self.finish.location.direction end
function Turtle:position() return self.finish.location.position end

-- The extension that turns by delta sixteenths (0 straight, +1 right, -1 left).
function Turtle:extension(delta)
  local here = self:heading()
  local want = (here + delta) % 16
  local best
  for _, ext in ipairs(self.finish.get_rail_extensions(PLANNER)) do
    if ext.goal.direction == want and ext.goal.rail_layer == defines.rail_layer.ground then
      -- Several pieces can head the same way (for example longer straights):
      -- take the shortest step.
      local dx, dy = ext.goal.position.x - self:position().x, ext.goal.position.y - self:position().y
      local len = dx * dx + dy * dy
      if not best or len < best.len then best = { ext = ext, len = len } end
    end
  end
  return best and best.ext
end

-- Places one piece. Returns the rail. A piece that already exists (closing a
-- loop, or joining track built earlier) is reused.
function Turtle:step(delta)
  local ext = self:extension(delta)
  if not ext then
    error("no extension turning " .. delta .. " from " .. line(self:position()) .. " heading " .. name_of(D, self:heading()))
  end
  local rail = self.surface.find_entities_filtered({ name = ext.name, position = ext.position, direction = ext.direction })[1]
  if not rail then
    rail = self.surface.create_entity({ name = ext.name, position = ext.position, direction = ext.direction, force = self.force })
    if not rail then error("could not place " .. ext.name .. " at " .. line(ext.position)) end
    self.placed[#self.placed + 1] = rail
  end
  local nxt
  for _, rd in ipairs({ defines.rail_direction.front, defines.rail_direction.back }) do
    local e = rail.get_rail_end(rd)
    if near(e.location.position, ext.goal.position) and e.location.direction == ext.goal.direction then nxt = e end
  end
  if not nxt then error("the new " .. ext.name .. " has no end at its goal " .. line(ext.goal)) end
  self.finish = nxt
  return rail
end

function Turtle:straight(n) for _ = 1, n or 1 do self:step(0) end end
function Turtle:left(n) for _ = 1, n or 1 do self:step(-1) end end
function Turtle:right(n) for _ = 1, n or 1 do self:step(1) end end

---------------------------------------------------------------------------
-- Stage 1: the probe
---------------------------------------------------------------------------
local function describe_end(e)
  local l = e.location
  return line({ pos = { l.position.x, l.position.y }, dir = name_of(D, l.direction) })
end

local function probe_extensions(surface, force)
  for _, dir in ipairs({ D.east, D.north, D.northeast }) do
    local t = M.turtle(surface, force, dir == D.northeast and { 41, -39 } or (dir == D.east and { 1, 1 } or { 21, 1 }), dir)
    if t.note then add("  note: " .. t.note) end
    add("straight rail heading " .. name_of(D, dir) .. ": open end " .. describe_end(t.finish))
    for _, ext in ipairs(t.finish.get_rail_extensions(PLANNER)) do
      local delta = (ext.goal.direction - t:heading()) % 16
      add("  extension " .. ext.name .. " at " .. line({ ext.position.x, ext.position.y }) .. " dir " .. name_of(D, ext.direction) ..
        " -> goal " .. line({ ext.goal.position.x, ext.goal.position.y }) .. " heading " .. name_of(D, ext.goal.direction) ..
        " (turn " .. (delta == 0 and "straight" or delta == 1 and "right" or delta == 15 and "left" or delta) ..
        ", layer " .. name_of(defines.rail_layer, ext.goal.rail_layer) .. ")")
    end
  end
end

-- A closed loop: four sides of straights joined by 90-degree turns (four
-- 22.5-degree steps each). Reports whether the turtle ends where it began.
local function probe_loop(surface, force, origin, turn, label)
  local t = M.turtle(surface, force, origin, D.east)
  local start = { pos = t:position(), dir = t:heading() }
  local ok, err = pcall(function()
    for _ = 1, 4 do
      t:straight(4)
      if turn > 0 then t:right(4) else t:left(4) end
    end
  end)
  local closed = near(t:position(), start.pos) and t:heading() == start.dir
  add(label .. ": " .. (ok and "built" or ("STOPPED: " .. tostring(err))) .. ", " .. #t.placed .. " pieces; ends at " ..
    describe_end(t.finish) .. "; start was " .. line({ start.pos.x, start.pos.y }) .. " " .. name_of(D, start.dir) ..
    (closed and "  -> CLOSED" or "  -> NOT closed"))
  return t
end

-- Signals at a rail end's own signal locations.
local function probe_signals(surface, force, t)
  local e = t.finish
  local results = {}
  for _, f in ipairs({ "out_signal_location", "in_signal_location" }) do
    local loc = e[f]
    local s = surface.create_entity({ name = "rail-signal", position = loc.position, direction = loc.direction, force = force })
    results[#results + 1] = f .. " " .. line({ loc.position.x, loc.position.y }) .. " " .. name_of(D, loc.direction) ..
      ": " .. (s and ("placed, connected rails " .. #s.get_connected_rails()) or "could not place")
  end
  add("signals at the open end of the east straight (heading " .. name_of(D, e.location.direction) .. "): " .. table.concat(results, "; "))
end

function M.probe(player)
  lines = { "Ratio rail turtle probe, tick " .. game.tick }
  local surface = M.surface(3)
  local force = player.force
  for _, e in ipairs(surface.find_entities()) do if e.valid and e.type ~= "character" then e.destroy() end end
  local ok, err = pcall(probe_extensions, surface, force)
  if not ok then add("EXTENSIONS STOPPED: " .. tostring(err)) end
  local t
  ok, err = pcall(function() t = probe_loop(surface, force, { 1, 41 }, -1, "left loop (counterclockwise)") end)
  if not ok then add("LEFT LOOP STOPPED: " .. tostring(err)) end
  ok, err = pcall(function() probe_loop(surface, force, { 61, 41 }, 1, "right loop (clockwise)") end)
  if not ok then add("RIGHT LOOP STOPPED: " .. tostring(err)) end
  ok, err = pcall(function()
    local s = M.turtle(surface, force, { 1, -39 }, D.east)
    s:straight(3)
    probe_signals(surface, force, s)
  end)
  if not ok then add("SIGNALS STOPPED: " .. tostring(err)) end
  local text = table.concat(lines, "\n")
  helpers.write_file("ratio-railnet.txt", text .. "\n", false)
  player.print("[Ratio] Rail probe done: script-output/ratio-railnet.txt. /ratio-railnet visit takes you to the test surface.")
end

---------------------------------------------------------------------------
-- Stage 2: the network
---------------------------------------------------------------------------
-- The user's roundabout ("Round-About3"), relative to its centre, without its
-- poles and roboport. Four ports, double track 10 tiles apart, right-hand
-- drive: a chain signal on each way in, a rail signal on each way out. Its
-- outer straight rails sit 23 tiles from the centre; roads start at 25.
local ROUNDABOUT = {
  { "curved-rail-a", -15, -4, 2 }, { "curved-rail-a", -15, 4, 8 }, { "curved-rail-a", -20, -5, 4 },
  { "curved-rail-a", -20, 5, 6 }, { "curved-rail-a", -4, -15, 12 }, { "curved-rail-a", -4, 15, 14 },
  { "curved-rail-a", -5, -20, 10 }, { "curved-rail-a", -5, 20, 0 }, { "curved-rail-a", 15, -4, 0 },
  { "curved-rail-a", 15, 4, 10 }, { "curved-rail-a", 20, -5, 14 }, { "curved-rail-a", 20, 5, 12 },
  { "curved-rail-a", 4, -15, 6 }, { "curved-rail-a", 4, 15, 4 }, { "curved-rail-a", 5, -20, 8 },
  { "curved-rail-a", 5, 20, 2 },
  { "curved-rail-b", -13, -9, 2 }, { "curved-rail-b", -13, 9, 8 }, { "curved-rail-b", -15, -7, 4 },
  { "curved-rail-b", -15, 7, 6 }, { "curved-rail-b", -7, -15, 10 }, { "curved-rail-b", -7, 15, 0 },
  { "curved-rail-b", -9, -13, 12 }, { "curved-rail-b", -9, 13, 14 }, { "curved-rail-b", 13, -9, 0 },
  { "curved-rail-b", 13, 9, 10 }, { "curved-rail-b", 15, -7, 14 }, { "curved-rail-b", 15, 7, 12 },
  { "curved-rail-b", 7, -15, 8 }, { "curved-rail-b", 7, 15, 2 }, { "curved-rail-b", 9, -13, 6 },
  { "curved-rail-b", 9, 13, 4 },
  { "straight-rail", -1, -15, 4 }, { "straight-rail", -1, 15, 4 }, { "straight-rail", -10, -12, 2 },
  { "straight-rail", -10, 12, 6 }, { "straight-rail", -12, -10, 2 }, { "straight-rail", -12, 10, 6 },
  { "straight-rail", -15, -1, 0 }, { "straight-rail", -15, 1, 0 }, { "straight-rail", -23, -5, 4 },
  { "straight-rail", -23, 5, 4 }, { "straight-rail", -5, -23, 0 }, { "straight-rail", -5, 23, 0 },
  { "straight-rail", 1, -15, 4 }, { "straight-rail", 1, 15, 4 }, { "straight-rail", 10, -12, 6 },
  { "straight-rail", 10, 12, 2 }, { "straight-rail", 12, -10, 6 }, { "straight-rail", 12, 10, 2 },
  { "straight-rail", 15, -1, 0 }, { "straight-rail", 15, 1, 0 }, { "straight-rail", 23, -5, 4 },
  { "straight-rail", 23, 5, 4 }, { "straight-rail", 5, -23, 0 }, { "straight-rail", 5, 23, 0 },
  { "rail-chain-signal", -23.5, 6.5, 12 }, { "rail-chain-signal", -6.5, -23.5, 0 },
  { "rail-chain-signal", 23.5, -6.5, 4 }, { "rail-chain-signal", 6.5, 23.5, 8 },
  { "rail-signal", -23.5, -6.5, 4 }, { "rail-signal", -6.5, 23.5, 0 },
  { "rail-signal", 23.5, 6.5, 12 }, { "rail-signal", 6.5, -23.5, 8 },
}
local PORT = 23            -- the roundabout's outer straight rails
-- Where a siding leaves the road, from the roundabout's centre. The block
-- from the roundabout's exit signal to here must hold a whole train (14
-- tiles), or a train could stop with its tail inside the roundabout.
local SPLIT = PORT + 32
local SPACING = 160        -- tiles between roundabout centres (even)
local NAMES = 16           -- station names, each shared by many stops
local GROUPS = 8           -- train groups, each with its own route
local SIDING_STRAIGHTS = 9 -- straight rails on a station siding (18 tiles)

-- Unit vectors for the four travel directions; right = the right-hand side.
local HEAD = {
  [D.east] = { dx = 1, dy = 0, rx = 0, ry = 1 },
  [D.west] = { dx = -1, dy = 0, rx = 0, ry = -1 },
  [D.south] = { dx = 0, dy = 1, rx = -1, ry = 0 },
  [D.north] = { dx = 0, dy = -1, rx = 1, ry = 0 },
}

local function station_name(i) return "Rail test " .. string.char(64 + i) end   -- A, B, ...

local function put(n, spec)
  spec.force = spec.force or n.force
  spec.create_build_effect_smoke = false
  local e = n.surface.create_entity(spec)
  if not e then
    n.failed[spec.name] = (n.failed[spec.name] or 0) + 1
    return nil
  end
  n.counts[spec.name] = (n.counts[spec.name] or 0) + 1
  return e
end

local function roundabout(n, cx, cy)
  for _, r in ipairs(ROUNDABOUT) do
    put(n, { name = r[1], position = { cx + r[2], cy + r[3] }, direction = r[4] })
  end
  -- A radar inside the ring, so remote view shows the trains live. Radars
  -- 160 tiles apart, each keeping about 224 tiles around it live, cover the
  -- whole network. Each has its own power.
  put(n, { name = "radar", position = { cx, cy } })
  put(n, { name = "substation", position = { cx - 4, cy } })
  local eei = put(n, { name = "electric-energy-interface", position = { cx + 4, cy } })
  if eei then
    eei.electric_buffer_size = 1e7
    eei.power_production = 1e6
  end
end

-- A one-way track from a to b (inclusive) along x or y, straight rails every 2 tiles.
local function track(n, x1, y1, x2, y2)
  local dir = (y1 == y2) and D.east or D.north
  local sx = x2 > x1 and 2 or (x2 < x1 and -2 or 0)
  local sy = y2 > y1 and 2 or (y2 < y1 and -2 or 0)
  local x, y = x1, y1
  while true do
    put(n, { name = "straight-rail", position = { x, y }, direction = dir })
    if x == x2 and y == y2 then break end
    x, y = x + sx, y + sy
  end
end

local function signal_at(n, name, loc)
  return put(n, { name = name, position = loc.position, direction = loc.direction })
end

-- The rail end of the straight rail at pos that faces heading.
local function end_at(n, pos, heading)
  local rail = n.surface.find_entities_filtered({ name = "straight-rail", position = pos })[1]
  if not rail then error("no straight rail at " .. line(pos)) end
  for _, rd in ipairs({ defines.rail_direction.front, defines.rail_direction.back }) do
    local e = rail.get_rail_end(rd)
    if e.location.direction == heading then return e end
  end
  error("the rail at " .. line(pos) .. " has no end facing " .. name_of(D, heading))
end

-- A station siding off the main track: split right, run parallel past a
-- stop, merge back. Signals: before the split and after the merge on the
-- main track, and at both ends of the siding, which is a block of its own.
local function siding(n, start_pos, heading, name_index)
  local h = HEAD[heading]
  local split = end_at(n, start_pos, heading)
  signal_at(n, "rail-signal", split.out_signal_location)
  local t = setmetatable({ surface = n.surface, force = n.force, placed = {}, finish = split }, Turtle)
  t:right(2)
  t:left(2)
  -- Its own block, so a train at the stop doesn't hold up the main line.
  signal_at(n, "rail-signal", t.finish.out_signal_location)
  local stop_rail
  for i = 1, SIDING_STRAIGHTS do
    local r = t:step(0)
    if i == SIDING_STRAIGHTS - 1 then stop_rail = r end
  end
  local p = stop_rail.position
  local stop = put(n, { name = "train-stop", position = { p.x + 2 * h.rx, p.y + 2 * h.ry }, direction = heading })
  if stop then
    stop.backer_name = station_name(name_index)
    stop.trains_limit = 1
    n.stops[#n.stops + 1] = stop
  end
  signal_at(n, "rail-signal", t.finish.out_signal_location)
  t:left(2)
  t:right(2)
  -- The turtle must be back on the main line, heading the same way.
  local q = t:position()
  local on_main = (h.dy == 0 and math.abs(q.y - start_pos[2]) < 1.01) or (h.dx == 0 and math.abs(q.x - start_pos[1]) < 1.01)
  if not on_main or t:heading() ~= heading then
    n.bad_sidings = n.bad_sidings + 1
    if n.bad_sidings == 1 then
      add("first bad siding: started " .. line(start_pos) .. " heading " .. name_of(D, heading) .. ", ended " ..
        describe_end(t.finish))
    end
    return
  end
  signal_at(n, "rail-signal", t.finish.out_signal_location)
  -- A train on the siding: locomotive at the stop, one wagon behind.
  -- Trains are spread evenly over the sidings: every siding where the
  -- running share crosses a whole number gets one.
  n.siding_count = n.siding_count + 1
  local k = n.siding_count
  if stop and math.floor(k * n.density) > math.floor((k - 1) * n.density) then
    local front = { x = p.x - 3 * h.dx, y = p.y - 3 * h.dy }
    local loco = put(n, { name = "locomotive", position = front, direction = heading })
    if loco then
      put(n, { name = "cargo-wagon", position = { front.x - 7 * h.dx, front.y - 7 * h.dy }, direction = heading })
      loco.get_inventory(defines.inventory.fuel).insert({ name = "nuclear-fuel", count = 3 })
      n.trains[#n.trains + 1] = loco.train
    end
  end
end

local function route(g)
  local a, b, c = g, (g + 4) % NAMES + 1, (g + 10) % NAMES + 1
  local records = {}
  for _, i in ipairs({ a, b, c }) do
    records[#records + 1] = { station = station_name(i), wait_conditions = { { type = "time", compare_type = "or", ticks = 300 } } }
  end
  return { current = 1, records = records }
end

-- args: "<size> [percent]": size x size roundabouts; trains on this percentage
-- of the station sidings (default 40).
function M.build(player, args)
  local a, b = tostring(args or ""):match("^%s*(%d*)%s*(%d*)")
  local size = math.max(2, math.min(tonumber(a) or 8, 16))
  local density = math.max(1, math.min(tonumber(b) or 40, 100)) / 100
  lines = { "Ratio rail network, " .. size .. " x " .. size .. " roundabouts, trains on " .. math.floor(density * 100) ..
    "% of the sidings, built at tick " .. game.tick }
  local half = (size - 1) * SPACING / 2
  local radius = math.ceil((half + SPACING) / 32) + 1
  local surface = M.surface(radius)
  for _, e in ipairs(surface.find_entities()) do if e.valid and e.type ~= "character" then e.destroy() end end
  local n = {
    surface = surface, force = player.force, counts = {}, failed = {}, stops = {}, trains = {},
    bad_sidings = 0, density = density, siding_count = 0,
  }
  local function centre(i) return 2 * math.floor((i * SPACING - half) / 2) end

  local ok, err = pcall(function()
    for i = 0, size - 1 do
      for j = 0, size - 1 do roundabout(n, centre(i), centre(j)) end
    end
    -- Roads: eastbound on the south track, westbound on the north, southbound
    -- on the west, northbound on the east. Then a siding on each.
    local name_index = 0
    local function next_name() name_index = name_index % NAMES + 1; return name_index end
    for i = 0, size - 2 do
      for j = 0, size - 1 do
        local ax, bx, y = centre(i), centre(i + 1), centre(j)
        track(n, ax + PORT + 2, y + 5, bx - PORT - 2, y + 5)      -- eastbound
        track(n, bx - PORT - 2, y - 5, ax + PORT + 2, y - 5)      -- westbound
        local x, ay, by = centre(j), centre(i), centre(i + 1)
        track(n, x - 5, ay + PORT + 2, x - 5, by - PORT - 2)      -- southbound
        track(n, x + 5, by - PORT - 2, x + 5, ay + PORT + 2)      -- northbound
      end
    end
    for i = 0, size - 2 do
      for j = 0, size - 1 do
        local ax, bx, y = centre(i), centre(i + 1), centre(j)
        local x, ay, by = centre(j), centre(i), centre(i + 1)
        for _, s in ipairs({
          { { ax + SPLIT, y + 5 }, D.east }, { { bx - SPLIT, y - 5 }, D.west },
          { { x - 5, ay + SPLIT }, D.south }, { { x + 5, by - SPLIT }, D.north },
        }) do
          local sok, serr = pcall(siding, n, s[1], s[2], next_name())
          if not sok then
            n.bad_sidings = n.bad_sidings + 1
            if n.bad_sidings <= 3 then add("siding at " .. line(s[1]) .. " " .. name_of(D, s[2]) .. ": " .. tostring(serr)) end
          end
        end
      end
    end
  end)
  if not ok then add("BUILD STOPPED: " .. tostring(err)) end

  -- Schedules and groups: each group runs a loop of three station names.
  for k, train in ipairs(n.trains) do
    local g = (k - 1) % GROUPS + 1
    pcall(function()
      train.schedule = route(g)
      train.group = "Rail test group " .. g
      train.manual_mode = false
    end)
  end

  -- One train that can never arrive: on a short piece of track of its own.
  pcall(function()
    local x, y = centre(0) - 80, centre(0) - 80
    track(n, x, y, x + 30, y)
    local loco = put(n, { name = "locomotive", position = { x + 15, y }, direction = D.east })
    loco.get_inventory(defines.inventory.fuel).insert({ name = "nuclear-fuel", count = 1 })
    loco.train.schedule = route(1)
    loco.train.manual_mode = false
    n.stranded = loco.train
  end)

  -- Ratio combinators reading the trains built-in, with their own power.
  local ratios = {}
  pcall(function()
    local x, y = centre(0) - 80, centre(0) - 50
    local eei = put(n, { name = "electric-energy-interface", position = { x - 4, y } })
    eei.electric_buffer_size = 1e9
    eei.power_production = 1e7
    put(n, { name = "substation", position = { x, y + 4 } })
    for k, program in ipairs(M.PROGRAMS) do
      local host = put(n, { name = entity.HOST, position = { x + 2 * k + 0.5, y }, direction = D.north })
      if host then
        entity.register(host, program)
        ratios[#ratios + 1] = host
      end
    end
  end)

  -- Chart it all, so remote view and the map show the network.
  pcall(function()
    local reach = half + SPACING
    player.force.chart(surface, { { -reach, -reach }, { reach, reach } })
  end)

  storage.railnet = {
    size = size, trains = #n.trains, stops = #n.stops, built = game.tick, ratios = ratios,
    home = { centre(0) - 72, centre(0) - 46 },   -- beside the Ratio combinators
    stranded = n.stranded, stranded_id = n.stranded and n.stranded.valid and n.stranded.id,
    stranded_log = { "0.0 s: built; stuck timer " .. tostring(storage.trains and n.stranded and storage.trains.since[n.stranded.id]) },
  }
  local parts = {}
  for k, v in pairs(n.counts) do parts[#parts + 1] = k .. " " .. v end
  table.sort(parts)
  add("built: " .. table.concat(parts, ", "))
  local bad = {}
  for k, v in pairs(n.failed) do bad[#bad + 1] = k .. " " .. v end
  table.sort(bad)
  add("could not place: " .. (#bad > 0 and table.concat(bad, ", ") or "nothing"))
  add("sidings that did not rejoin the main line: " .. n.bad_sidings)
  add("trains: " .. #n.trains .. " in " .. GROUPS .. " groups, plus 1 stranded; stops: " .. #n.stops .. " under " .. NAMES .. " names, limit 1 each")
  helpers.write_file("ratio-railnet.txt", table.concat(lines, "\n") .. "\n", false)
  player.print("[Ratio] Rail network built on the test surface: " .. #n.trains .. " trains, " .. #n.stops ..
    " stops. Details: script-output/ratio-railnet.txt. /ratio-railnet visit to look; /ratio-railnet report to measure.")
end

M.PROGRAMS = {
  table.concat({
    'show "count" trains.count',
    'show "moving" trains.moving',
    'show "at_signal" trains.at_signal',
    'show "no_path" trains.no_path',
    'show "full" trains.full',
    'show "no_schedule" trains.no_schedule',
    'show "manual" trains.manual',
    'show "stuck" trains.stuck',
    'show "longest_stuck" trains.longest_stuck',
    'show "arrivals /min" trains.arrivals in /min',
    'warn "A train has been stuck for a minute" when trains.longest_stuck > 1min',
  }, "\n"),
  table.concat({
    'show "group 1 count" trains("Rail test group 1").count',
    'show "group 1 stuck" trains("Rail test group 1").stuck',
    'show "group 1 arrivals /min" trains("Rail test group 1").arrivals in /min',
    'show "group 2 count" trains("Rail test group 2").count',
    'show "group 2 arrivals /min" trains("Rail test group 2").arrivals in /min',
  }, "\n"),
}

-- Measuring. Profilers can't be saved, so a measurement is lost if the game
-- is saved and loaded part-way; just run /ratio-railnet report again.
local MEASURE_TICKS = 60 * 60
local P = {}

-- Every state change and new train of the stranded train, from the build on.
local function trace(r, what)
  r.stranded_log = r.stranded_log or {}
  if #r.stranded_log < 40 then
    r.stranded_log[#r.stranded_log + 1] = string.format("%.1f s: %s", (game.tick - r.built) / 60, what)
  end
end

function M.on_created(e)
  local r = storage.railnet
  if not (r and r.stranded and r.stranded.valid and e.train and e.train.valid) then return end
  if e.train == r.stranded or e.old_train_id_1 == r.stranded_id or e.old_train_id_2 == r.stranded_id then
    trace(r, "train created, id " .. e.train.id .. " (old ids " .. tostring(e.old_train_id_1) .. ", " .. tostring(e.old_train_id_2) .. ")")
  end
end

function M.count_event(e)
  local r = storage.railnet
  if not r then return end
  if r.stranded and r.stranded.valid and e.train and e.train.valid and e.train == r.stranded then
    trace(r, name_of(defines.train_state, e.old_state) .. " -> " .. name_of(defines.train_state, e.train.state))
  end
  if not r.measure then return end
  r.measure.events = r.measure.events + 1
  if e.train and e.train.valid and e.train.state == e.old_state then
    r.measure.same_state = (r.measure.same_state or 0) + 1
  end
  if r.stranded and r.stranded.valid and e.train == r.stranded then
    local m = r.measure
    m.stranded_events = m.stranded_events or {}
    m.stranded_events[#m.stranded_events + 1] = (game.tick - m.t0) .. ": " ..
      name_of(defines.train_state, e.old_state) .. " -> " .. name_of(defines.train_state, e.train.state)
  end
end

function M.report(player)
  local r = storage.railnet
  if not r then
    player.print("[Ratio] Build a network first: /ratio-railnet build [size].")
    return
  end
  r.measure = { t0 = game.tick, events = 0, player_index = player.index }
  P.wall = helpers.create_profiler()
  player.print("[Ratio] Measuring the rail network for " .. (MEASURE_TICKS / 60) .. " s. Keep the game unpaused.")
end

local function state_counts(surface)
  local by = {}
  for _, tr in ipairs(game.train_manager.get_trains({ surface = surface })) do
    local k = name_of(defines.train_state, tr.state)
    by[k] = (by[k] or 0) + 1
  end
  local parts = {}
  for k, v in pairs(by) do parts[#parts + 1] = k .. " " .. v end
  table.sort(parts)
  return table.concat(parts, ", ")
end

local function finish(r)
  local m = r.measure
  r.measure = nil
  local ticks = game.tick - m.t0
  local surface = game.surfaces[SURFACE]
  local force = game.get_player(m.player_index).force
  local out = {}
  local function put_line(...) out[#out + 1] = { "", ... } end

  if P.wall then
    P.wall.stop()
    P.wall.divide(ticks)
    put_line("whole game tick, average over " .. ticks .. " ticks: ", P.wall, " (16.7 ms is 60 UPS)")
  else
    put_line("whole game tick: not measured (the game was loaded part-way)")
  end
  put_line(string.format("state changes: %d in %d s, %.1f a second", m.events, ticks / 60, m.events * 60 / ticks))
  put_line("trains by state now: " .. state_counts(surface))

  -- The once-a-second recount: force 20 recounts of the whole surface.
  local d = storage.trains
  local key = surface.index .. ":" .. force.index .. ":"
  local recount = helpers.create_profiler()
  for _ = 1, 20 do
    d.cache[key] = nil
    trains_data.read(surface, force, "count")
  end
  recount.stop()
  recount.divide(20)
  put_line("one recount of every train on the surface (done once a second): ", recount)

  -- The state-change handler, timed on every train once. Stuck timers and
  -- arrivals are restored afterwards.
  local list = game.train_manager.get_trains({ surface = surface })
  local saved_since = {}
  for k, v in pairs(d.since) do saved_since[k] = v end
  local saved_arrivals = #d.arrivals
  local handler = helpers.create_profiler()
  for _, tr in ipairs(list) do trains_data.on_state({ train = tr, tick = game.tick }) end
  handler.stop()
  d.since = saved_since
  for i = #d.arrivals, saved_arrivals + 1, -1 do d.arrivals[i] = nil end
  handler.divide(math.max(1, #list))
  put_line("state-change handler, per event (" .. #list .. " trains): ", handler)

  for k, host in ipairs(r.ratios or {}) do
    local rec = host.valid and storage.combinators[host.unit_number]
    if rec then
      put_line("Ratio combinator " .. k .. ": status " .. tostring(rec.status) .. ", ops last tick " .. tostring(rec.last_ops))
      for _, sh in ipairs(rec.shows or {}) do put_line("    " .. sh[1] .. " = " .. tostring(sh[2])) end
      for _, a in ipairs(rec.alerts or {}) do put_line("    alert: " .. tostring(a[2] or a[1])) end
    end
  end
  put_line("events where the state did not change: " .. tostring(m.same_state or 0))
  if r.stranded and r.stranded.valid then
    local since = saved_since[r.stranded.id]
    put_line("stranded train: " .. name_of(defines.train_state, r.stranded.state) .. "; built " ..
      string.format("%.1f", (game.tick - r.built) / 60) .. " s ago; its stuck timer started " ..
      (since and string.format("%.1f s ago (tick %d)", (game.tick - since) / 60, since) or "never"))
    put_line("stranded train's events while measuring: " .. (m.stranded_events and table.concat(m.stranded_events, "; ") or "none"))
    put_line("stranded train since the build: " .. table.concat(r.stranded_log or {}, "; "))
  end
  -- The trains stuck longest: where they are and what they wait for.
  local stuck = {}
  for _, tr in ipairs(list) do
    local st = tr.state
    if (st == defines.train_state.wait_signal or st == defines.train_state.no_path) and saved_since[tr.id] then
      stuck[#stuck + 1] = { tr = tr, for_s = (game.tick - saved_since[tr.id]) / 60 }
    end
  end
  table.sort(stuck, function(a, b) return a.for_s > b.for_s end)
  for i = 1, math.min(8, #stuck) do
    local tr, info = stuck[i].tr, {}
    pcall(function() info.at = { math.floor(tr.front_stock.position.x), math.floor(tr.front_stock.position.y) } end)
    pcall(function() if tr.signal then info.signal = { tr.signal.name, math.floor(tr.signal.position.x), math.floor(tr.signal.position.y) } end end)
    pcall(function() if tr.path_end_stop then info.heading_to = tr.path_end_stop.backer_name end end)
    info.group = tr.group
    put_line(string.format("stuck %.0f s: train %d, %s, ", stuck[i].for_s, tr.id, name_of(defines.train_state, tr.state)) .. line(info))
  end

  local header = "Ratio rail network report: " .. r.size .. " x " .. r.size .. " roundabouts, " .. r.trains ..
    " trains, " .. r.stops .. " stops, measured at tick " .. game.tick .. "\n"
  pcall(function() helpers.write_file("ratio-railnet-report.txt", header, false) end)
  for _, l in ipairs(out) do
    pcall(function() helpers.write_file("ratio-railnet-report.txt", { "", l, "\n" }, true) end)
  end
  P = {}
  local player = game.get_player(m.player_index)
  if player then player.print("[Ratio] Rail network report: script-output/ratio-railnet-report.txt.") end
end

function M.tick()
  local r = storage.railnet
  if not (r and r.measure) then return end
  if game.tick - r.measure.t0 >= MEASURE_TICKS then finish(r) end
end

function M.clear(player)
  if player.surface.name == SURFACE then M.visit(player) end
  if game.surfaces[SURFACE] then game.delete_surface(SURFACE) end
  storage.railnet = nil
  player.print("[Ratio] The rail test surface is deleted.")
end

function M.visit(player)
  local surface = M.surface(3)
  if player.surface == surface then
    local back = storage.railnet_return
    if back and game.surfaces[back.surface] then
      player.teleport(back.position, game.surfaces[back.surface])
    else
      player.teleport({ 0, 0 }, game.surfaces.nauvis)
    end
    return
  end
  storage.railnet_return = { surface = player.surface.name, position = player.position }
  local home = storage.railnet and storage.railnet.home or { 30, 20 }
  player.teleport(home, surface)
end

return M
