-- /ratio-probe trains: checks in game the train API facts that docs/trains-research.md
-- marks (verify), and writes them to script-output/ratio-probe-trains.txt.
--   1. The names and values of defines.train_state.
--   2. The fields of on_train_changed_state, and the states trains pass through.
--   3. What LuaSchedule.ticks_in_station and tick_of_last_activity count.
--   4. What get_trains filters, trains_count and train reservations report.
-- It builds five straight test tracks to the player's right, each with a
-- train in a known situation, and watches them for RUN_TICKS:
--   signal:   a train stopped by a red signal (a parked train holds the block)
--   no path:  a train sent to a stop on a separate piece of track
--   full:     a train sent to a stop whose train limit is 0
--   station:  a train that drives to a stop and waits there 10 minutes
--   idle:     an automatic train with no schedule
-- Everything stays afterwards; /ratio-probe trains clear removes it.
local entity = require("ratio/entity")

local M = {}

local D = defines.direction

-- A Ratio combinator beside the tracks reads every trains field; the report
-- compares its values with what the tracks should give.
local PROGRAM = table.concat({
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
  'show "group count" trains("Ratio probe group").count',
  'show "group arrivals /min" trains("Ratio probe group").arrivals in /min',
  'warn "stuck over 20 s" when trains.longest_stuck > 20s',
}, "\n")
local EXPECTED = {
  count = "6", moving = "0", at_signal = "1", no_path = "1", full = "1", no_schedule = "1", manual = "1",
  stuck = "2", ["longest_stuck"] = "about 30 s (the no-path train, stuck from the start)",
  ["arrivals /min"] = "1", ["group count"] = "1", ["group arrivals /min"] = "1",
}
local RUN_TICKS = 60 * 30
local SAMPLE_EVERY = 120
local LINE_GAP = 10       -- tiles between tracks
local RAILS = 41          -- straight rails per track, 2 tiles each
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true }
local KEEP = { character = true, resource = true }

local function line(v)
  local ok, s = pcall(function() return serpent.line(v, { comment = false, sortkeys = true, nocode = true }) end)
  return ok and s or tostring(v)
end

local function add(t, s) t.lines[#t.lines + 1] = "[" .. (game.tick - t.t0) .. "] " .. s end

local function name_of(tbl, value)
  for k, v in pairs(tbl) do if v == value then return k end end
  return tostring(value)
end

local function state_name(v) return name_of(defines.train_state, v) end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function place(t, spec)
  spec.force = spec.force or t.force
  spec.create_build_effect_smoke = false
  local e = t.surface.create_entity(spec)
  if not e then error("could not place " .. spec.name .. " at " .. spec.position[1] .. ", " .. spec.position[2]) end
  t.ents[#t.ents + 1] = e
  return e
end

-- x along a track, measured from its upstream end, so the same layout works
-- whichever way the stops make the trains run.
local function X(t, rel) return t.east and (t.x0 + rel) or (t.x0 + 2 * (RAILS - 1) - rel) end

-- Rails from..to, counted from the upstream end like X.
local function rails(t, y, from, to)
  for k = from, to do
    local abs = t.east and k or (RAILS - 1 - k)
    place(t, { name = "straight-rail", position = { t.x0 + 2 * abs, y }, direction = D.east })
  end
end

local function stop_at(t, y, rel, name)
  local s = place(t, { name = "train-stop", position = { X(t, rel) + t.stop_dx, y + t.stop_dy }, direction = t.dir })
  s.backer_name = name
  return s
end

local function loco(t, y, rel, dir)
  local e = place(t, { name = "locomotive", position = { X(t, rel), y }, direction = dir or t.dir })
  e.get_inventory(defines.inventory.fuel).insert({ name = "nuclear-fuel", count = 1 })
  return e.train
end

local function send(t, train, station, wait_ticks)
  train.schedule = {
    current = 1,
    records = { { station = station, wait_conditions = { { type = "time", compare_type = "or", ticks = wait_ticks or 36000 } } } },
  }
  train.manual_mode = false
end

-- Finds the rail grid's parity and a train-stop placement on the first track.
-- The stop's direction decides which way trains run on every track.
local function find_layout(t, base)
  for _, dx in ipairs({ 0, 1 }) do
    for _, dy in ipairs({ 0, 1 }) do
      if not t.x0 and t.surface.can_place_entity({ name = "straight-rail", position = { base.x + dx, base.y + dy }, direction = D.east, force = t.force }) then
        t.x0, t.y0 = base.x + dx, base.y + dy
      end
    end
  end
  if not t.x0 then error("could not place a rail") end
  -- Try a stop beside a temporary rail, both sides and both facings.
  local probe_rails = {}
  for k = 18, 22 do
    probe_rails[#probe_rails + 1] = t.surface.create_entity({ name = "straight-rail", position = { t.x0 + 2 * k, t.y0 }, direction = D.east, force = t.force })
  end
  for _, c in ipairs({ { 0, 2, D.east }, { 0, -2, D.west }, { 1, 2, D.east }, { 1, -2, D.west },
                       { 0, 2, D.west }, { 0, -2, D.east }, { 1, 2, D.west }, { 1, -2, D.east } }) do
    if not t.dir and t.surface.can_place_entity({ name = "train-stop", position = { t.x0 + 40 + c[1], t.y0 + c[2] }, direction = c[3], force = t.force }) then
      t.stop_dx, t.stop_dy, t.dir = c[1], c[2], c[3]
    end
  end
  for _, r in ipairs(probe_rails) do if r and r.valid then r.destroy() end end
  if not t.dir then error("could not place a train stop beside the rail") end
  t.east = t.dir == D.east
end

local function signal_at(t, y, rel)
  local side = t.stop_dy > 0 and 1 or -1
  for _, dy in ipairs({ 1.5, 1, 2, 0.5 }) do
    for _, dx in ipairs({ 0, 0.5, 1, -0.5, 1.5 }) do
      for _, dir in ipairs({ t.dir, (t.dir + 8) % 16 }) do
        local pos = { X(t, rel) + dx, y + side * dy }
        if t.surface.can_place_entity({ name = "rail-signal", position = pos, direction = dir, force = t.force }) then
          local s = place(t, { name = "rail-signal", position = pos, direction = dir })
          if #s.get_connected_rails() > 0 then
            add(t, "signal placed at offset " .. line({ dx = dx, dy = side * dy }) .. ", direction " .. name_of(D, dir) ..
              " (stops face " .. name_of(D, t.dir) .. ")")
            return s
          end
          s.destroy()
        end
      end
    end
  end
  error("could not place a rail signal")
end

local function prepare_ground(t)
  for _, e in ipairs(t.surface.find_entities_filtered({ area = t.area })) do
    if NATURAL[e.type] and e.valid then e.destroy() end
  end
  t.surface.destroy_decoratives({ area = t.area })
  local water = {}
  for x = t.area[1][1], t.area[2][1] do
    for y = t.area[1][2], t.area[2][2] do
      local is_water = false
      pcall(function() is_water = t.surface.get_tile(x, y).collides_with("water_tile") end)
      if is_water then water[#water + 1] = { name = "landfill", position = { x, y } } end
    end
  end
  if #water > 0 then t.surface.set_tiles(water) end
end

local function build(t)
  local y = function(i) return t.y0 + i * LINE_GAP end
  local trains = t.trains

  -- 1. Signal: the mover stops at a red signal; a parked train holds the next block.
  rails(t, y(0), 0, RAILS - 1)
  t.stops.signal = stop_at(t, y(0), 76, "Ratio probe signal")
  signal_at(t, y(0), 40)
  trains.blocker = loco(t, y(0), 56)
  trains.signal = loco(t, y(0), 8)
  send(t, trains.signal, "Ratio probe signal")

  -- 2. No path: the stop is on a separate piece of track.
  rails(t, y(1), 0, 15)
  rails(t, y(1), 25, RAILS - 1)
  t.stops.no_path = stop_at(t, y(1), 76, "Ratio probe island")
  trains.no_path = loco(t, y(1), 8)
  send(t, trains.no_path, "Ratio probe island")

  -- 3. Destination full: the only stop with this name has a limit of 0.
  rails(t, y(2), 0, RAILS - 1)
  t.stops.full = stop_at(t, y(2), 76, "Ratio probe full")
  t.stops.full.trains_limit = 0
  trains.full = loco(t, y(2), 8)
  send(t, trains.full, "Ratio probe full")

  -- 4. Station: drives to a stop and waits there 10 minutes.
  rails(t, y(3), 0, RAILS - 1)
  t.stops.station = stop_at(t, y(3), 60, "Ratio probe station")
  trains.station = loco(t, y(3), 8)
  send(t, trains.station, "Ratio probe station", 36000)
  local ok, err = pcall(function() trains.station.group = "Ratio probe group" end)
  if not ok then add(t, "could not put the station train in a group: " .. tostring(err)) end

  -- 5. Idle: automatic with no schedule.
  rails(t, y(4), 0, 10)
  trains.idle = loco(t, y(4), 8)
  pcall(function() trains.idle.manual_mode = false end)

  for label, tr in pairs(trains) do t.label_of[tr.id] = label end

  -- 6. A powered Ratio combinator reading the trains built-in.
  local px, py = X(t, 20), y(5)
  local eei = place(t, { name = "electric-energy-interface", position = { px - 3, py } })
  pcall(function()
    eei.electric_buffer_size = 1e9
    eei.power_production = 1e7
  end)
  place(t, { name = "substation", position = { px, py + 3 } })
  t.ratio = place(t, { name = entity.HOST, position = { px + 0.5, py }, direction = D.north })
  entity.register(t.ratio, PROGRAM)
end

---------------------------------------------------------------------------
-- Reports
---------------------------------------------------------------------------
local function sample(t)
  local labels = {}
  for label in pairs(t.trains) do labels[#labels + 1] = label end
  table.sort(labels)
  for _, label in ipairs(labels) do
    local tr = t.trains[label]
    if tr and tr.valid then
      local info = { state = state_name(tr.state), has_path = tr.has_path, speed = math.floor(tr.speed * 1000) / 1000, manual = tr.manual_mode }
      pcall(function() if tr.signal then info.signal = tr.signal.name end end)
      pcall(function() if tr.station then info.station = tr.station.backer_name end end)
      pcall(function() if tr.path_end_stop then info.heading_to = tr.path_end_stop.backer_name end end)
      pcall(function()
        local s = tr.get_schedule()
        info.ticks_in_station = s.ticks_in_station
        info.ticks_since_activity = game.tick - s.tick_of_last_activity
        info.current = s.current
      end)
      add(t, label .. ": " .. line(info))
    else
      add(t, label .. ": train no longer valid (split or removed?)")
    end
  end
end

local function stop_report(t)
  local names = {}
  for k in pairs(t.stops) do names[#names + 1] = k end
  table.sort(names)
  for _, k in ipairs(names) do
    local s = t.stops[k]
    local info = {}
    for _, f in ipairs({ "trains_count", "trains_limit", "train_reservations_count" }) do
      local ok, v = pcall(function() return s[f] end)
      info[f] = ok and v or ("ERROR " .. tostring(v))
    end
    pcall(function() info.scheduled_trains = #s.get_train_stop_trains() end)
    pcall(function()
      local st = s.get_stopped_train()
      info.stopped_train = st and (t.label_of[st.id] or st.id) or "none"
    end)
    add(t, "stop " .. k .. " (" .. s.backer_name .. "): " .. line(info))
  end
end

local function manager_report(t)
  local tm = game.train_manager
  local function count(filter)
    local ok, v = pcall(function() return #tm.get_trains(filter) end)
    return ok and v or ("ERROR " .. tostring(v))
  end
  add(t, "get_trains on this surface and force: " .. line(count({ surface = t.surface, force = t.force })))
  add(t, "get_trains is_moving=true: " .. line(count({ surface = t.surface, is_moving = true })))
  add(t, "get_trains is_manual=true: " .. line(count({ surface = t.surface, is_manual = true })))
  local ok, v = pcall(function()
    local out = {}
    for _, s in ipairs(tm.get_train_stops({ surface = t.surface, is_full = true })) do out[#out + 1] = s.backer_name end
    table.sort(out)
    return out
  end)
  add(t, "get_train_stops is_full=true: " .. line(ok and v or ("ERROR " .. tostring(v))))
end

local function ratio_report(t)
  local rec = t.ratio and t.ratio.valid and storage.combinators[t.ratio.unit_number]
  if not rec then
    add(t, "Ratio combinator: missing")
    return
  end
  add(t, "Ratio combinator status: " .. tostring(rec.status) .. (rec.error and (", error " .. rec.error) or ""))
  for _, sh in ipairs(rec.shows or {}) do
    local want = EXPECTED[sh[1]]
    local got = tostring(sh[2])
    local mark = (want == nil or want:find(" ")) and "  " or (got == want and "ok" or "!!")
    add(t, mark .. " trains " .. sh[1] .. " = " .. got .. (want and ("   (expected " .. want .. ")") or ""))
  end
  for _, a in ipairs(rec.alerts or {}) do add(t, "   alert: " .. tostring(a[2] or a[1])) end
end

local function group_test(t)
  local tr = t.trains.station
  if not (tr and tr.valid) then return end
  local ok, err = pcall(function() tr.group = "Ratio probe group" end)
  add(t, "set group on the station train: " .. (ok and "ok" or ("ERROR " .. tostring(err))))
  if ok then
    local ok2, v = pcall(function() return #game.train_manager.get_trains({ surface = t.surface, group = "Ratio probe group" }) end)
    add(t, "get_trains group='Ratio probe group': " .. line(ok2 and v or ("ERROR " .. tostring(v))))
    add(t, "station train after joining the group: " .. line({
      state = state_name(tr.state), group = tr.group, records = #(tr.get_schedule().get_records() or {}),
    }))
  end
end

---------------------------------------------------------------------------
-- Events and ticks
---------------------------------------------------------------------------
function M.on_state(e)
  local t = storage.train_probe
  if not t or t.done then return end
  local keys = {}
  for k in pairs(e) do keys[#keys + 1] = k end
  table.sort(keys)
  if not t.event_keys then
    t.event_keys = true
    add(t, "on_train_changed_state fields: " .. table.concat(keys, ", "))
  end
  local tr = e.train
  local label = tr and tr.valid and (t.label_of[tr.id] or ("train " .. tr.id)) or "?"
  add(t, "EVENT " .. label .. ": " .. state_name(e.old_state) .. " -> " .. (tr and tr.valid and state_name(tr.state) or "?") ..
    "  (event tick " .. tostring(e.tick) .. ", game tick " .. game.tick .. ")")
end

local function finish(t)
  add(t, "--- at the end ---")
  sample(t)
  stop_report(t)
  manager_report(t)
  ratio_report(t)
  group_test(t)
  t.done = true
  local text = table.concat(t.lines, "\n")
  log("\n" .. text)
  local written = pcall(function() helpers.write_file("ratio-probe-trains.txt", text, false) end)
  local player = game.get_player(t.player_index)
  if player then
    player.print("[Ratio] Train probe done: " .. (written and "script-output/ratio-probe-trains.txt" or "see factorio-current.log") ..
      ". The tracks stay for you to look at; /ratio-probe trains clear removes them.")
  end
end

function M.tick()
  local t = storage.train_probe
  if not t or t.done then return end
  local dt = game.tick - t.t0
  if dt > 0 and dt % SAMPLE_EVERY == 0 then
    add(t, "--- sample ---")
    local ok, err = pcall(sample, t)
    if not ok then add(t, "SAMPLE ERROR: " .. tostring(err)) end
  end
  if dt >= RUN_TICKS then
    local ok, err = pcall(finish, t)
    if not ok then
      t.done = true
      add(t, "FINISH ERROR: " .. tostring(err))
      pcall(function() helpers.write_file("ratio-probe-trains.txt", table.concat(t.lines, "\n"), false) end)
    end
  end
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
function M.start(player)
  local old = storage.train_probe
  if old and not old.done then
    player.print("[Ratio] The train probe is already running.")
    return
  end
  if old then
    player.print("[Ratio] Run /ratio-probe trains clear first to remove the last probe's tracks.")
    return
  end
  if player.surface.platform then
    player.print("[Ratio] Run the train probe on a planet, not on a space platform.")
    return
  end
  local base = { x = math.floor(player.position.x) + 6, y = math.floor(player.position.y) - 2 * LINE_GAP }
  local t = {
    player_index = player.index, t0 = game.tick, lines = {}, ents = {}, trains = {}, stops = {}, label_of = {},
    surface = player.surface, force = player.force,
    area = { { base.x - 2, base.y - 4 }, { base.x + 2 * RAILS + 4, base.y + 5 * LINE_GAP + 6 } },
  }
  local blocking = 0
  for _, e in ipairs(t.surface.find_entities_filtered({ area = t.area })) do
    if not (NATURAL[e.type] or KEEP[e.type]) then blocking = blocking + 1 end
  end
  if blocking > 0 then
    player.print("[Ratio] " .. blocking .. " built entities are in the area to your right. Move somewhere clear and try again.")
    return
  end
  t.lines[1] = "Ratio train probe, game tick " .. game.tick .. ", mod " .. tostring(script.active_mods["ratio-combinator"])
  t.lines[2] = "Times in [ ] are ticks since the start."
  storage.train_probe = t

  local names = {}
  for k, v in pairs(defines.train_state) do names[#names + 1] = k .. "=" .. tostring(v) end
  table.sort(names)
  add(t, "defines.train_state: " .. table.concat(names, ", "))

  local ok, err = pcall(prepare_ground, t)
  if not ok then add(t, "GROUND: " .. tostring(err)) end
  ok, err = pcall(find_layout, t, base)
  if ok then
    add(t, "layout: stops face " .. name_of(D, t.dir) .. ", stop offset " .. line({ dx = t.stop_dx, dy = t.stop_dy }))
    ok, err = pcall(build, t)
    if not ok then add(t, "BUILD STOPPED: " .. tostring(err)) end
  else
    add(t, "LAYOUT FAILED: " .. tostring(err))
  end
  add(t, "--- just after building ---")
  pcall(sample, t)
  player.print("[Ratio] Train probe running for " .. (RUN_TICKS / 60) .. " s. Keep the game unpaused; the report goes to script-output/ratio-probe-trains.txt.")
end

function M.clear(player)
  local t = storage.train_probe
  if not t then
    player.print("[Ratio] There is no train probe to remove.")
    return
  end
  local n = 0
  for _, e in ipairs(t.ents) do
    if e.valid then
      e.destroy()
      n = n + 1
    end
  end
  storage.train_probe = nil
  player.print("[Ratio] Removed " .. n .. " train probe entities.")
end

return M
