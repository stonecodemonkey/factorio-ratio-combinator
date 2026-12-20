-- /ratio-probe platforms [minutes]: read-only, safe in a real save. Built for the
-- parked platforms built-in (spec 20 on branch platforms-builtin).
-- Watches every platform of the player's force for a while (default 30 min):
--   * at the start, the fleet: names (shared names flagged), states, where each is
--   * every change of state, from on_space_platform_changed_state and from the
--     once-a-second poll, so a change the event misses shows up
--   * renames (compared each second)
--   * for each trip, an ETA prediction every 10 s (distance left / speed), checked
--     against the real arrival
--   * the cost of reading the whole fleet once, as the built-in's refresh would
-- It changes nothing in the world. State lives in storage.platform_watch (plain
-- tables); profilers can't be saved, so they live in locals and restart after a load.
-- /ratio-probe platforms stop ends it early.
local space = require("ratio/space")

local M = {}

local TXT = "ratio-probe-platforms.txt"
local PRED_EVERY = 600 -- ticks between ETA predictions on a trip

local refresh_prof, refresh_n = nil, 0

local function name_of(tbl, value)
  for k, v in pairs(tbl) do if v == value then return k end end
  return tostring(value)
end

local function try(f, ...)
  local ok, v = pcall(f, ...)
  if ok then return v end
  return nil, v
end

local function wlog(s)
  local w = storage.platform_watch
  local t = w and (game.tick - w.start) / 60 or 0
  helpers.write_file(TXT, string.format("[%7.1f s] %s\n", t, s), true)
end

local function fmt_ticks(t)
  if not t then return "-" end
  local s = t / 60
  if math.abs(s) >= 60 then return string.format("%dm %04.1fs", math.floor(math.abs(s) / 60) * (s < 0 and -1 or 1), math.abs(s) % 60) end
  return string.format("%.1fs", s)
end

-- Everything the built-in would read from one platform (spec 20.3).
local function read(p)
  local r = { index = p.index, name = p.name }
  r.state = name_of(defines.space_platform_state, p.state)
  r.paused = try(function() return p.paused end)
  local at = p.space_location
  r.at = at and at.name or nil
  local conn = p.space_connection
  if conn then
    r.from = conn.from and conn.from.name
    r.to_conn = conn.to and conn.to.name
    r.length = try(function() return conn.length end)
  end
  r.distance = p.distance
  r.speed = p.speed or 0
  r.last = p.last_visited_space_location and p.last_visited_space_location.name
  local to, progress, dir = space.trip(p)
  if to then
    r.dest, r.progress, r.dir = to.name, progress, dir
    if r.length then
      r.left = r.length * (1 - progress)
      if r.speed > 0 then r.eta = r.left / r.speed end
    end
  end
  r.surface = p.surface and p.surface.name
  return r
end

local function describe(r)
  local where
  if r.dest then
    where = string.format("%s -> %s (%s), progress %.3f, %s km of %s, speed %.2f km/s, ETA %s",
      r.from or "?", r.dest, r.dir or "?", r.progress or 0,
      r.left and string.format("%.0f", r.left) or "?", tostring(r.length), r.speed * 60, fmt_ticks(r.eta))
  else
    where = "at " .. tostring(r.at)
  end
  return string.format("#%d \"%s\" state=%s paused=%s %s", r.index, r.name, r.state, tostring(r.paused), where)
end

local function fleet(force)
  local list = {}
  for _, p in pairs(force.platforms) do
    if p.valid then list[#list + 1] = p end
  end
  return list
end

-- One full refresh, as the built-in would do it each second; timed.
local function refresh(force)
  if not refresh_prof then refresh_prof, refresh_n = helpers.create_profiler(true), 0 end
  refresh_prof.restart()
  local out = {}
  for _, p in pairs(fleet(force)) do out[p.index] = read(p) end
  refresh_prof.stop()
  refresh_n = refresh_n + 1
  return out
end

function M.start(player, minutes)
  local force = player.force
  local list = fleet(force)
  helpers.write_file(TXT, "", false)
  storage.platform_watch = {
    player = player.index, force = force.name, start = game.tick, stop = game.tick + minutes * 3600,
    last = {}, trips = {}, done = {}, events = 0, polled_changes = 0, missed = 0,
  }
  local w = storage.platform_watch
  wlog(string.format("Platform watch for %d min from tick %d, force %s, read-only. %d platforms.",
    minutes, game.tick, force.name, #list))
  wlog("States in defines.space_platform_state: " .. (function()
    local names = {}
    for k, v in pairs(defines.space_platform_state) do names[#names + 1] = k .. "=" .. v end
    table.sort(names)
    return table.concat(names, ", ")
  end)())
  -- The fleet, and shared names.
  local by_name = {}
  for _, p in pairs(list) do
    local r = read(p)
    w.last[p.index] = { name = r.name, state = r.state, at = r.at, dest = r.dest }
    by_name[r.name] = (by_name[r.name] or 0) + 1
    wlog("  " .. describe(r) .. " surface=" .. tostring(r.surface) .. " last_visited=" .. tostring(r.last))
  end
  for n, c in pairs(by_name) do
    if c > 1 then wlog(string.format("Shared name: %d platforms are named \"%s\"", c, n)) end
  end
  -- Cost of one full read, measured over 100 reads now (median-free: a plain average).
  local prof = helpers.create_profiler()
  for _ = 1, 100 do for _, p in pairs(list) do read(p) end end
  prof.stop()
  prof.divide(100)
  helpers.write_file(TXT, { "", string.format("One full read of %d platforms (average of 100): ", #list), prof, "\n" }, true)
  refresh_prof, refresh_n = nil, 0
  player.print("[Ratio] Platform watch: " .. minutes .. " min, read-only. Lines go to script-output/" .. TXT ..
    " as they happen. /ratio-probe platforms stop ends it early.")
end

local function trip_start(w, idx, r)
  w.trips[idx] = { start = game.tick, from = r.from, to = r.dest, preds = {}, last_pred = 0 }
end

local function trip_end(w, idx, r)
  local t = w.trips[idx]
  w.trips[idx] = nil
  if not t then return end
  local arrive = game.tick
  local line = string.format("ARRIVED \"%s\" %s -> %s in %s (watched from the start of the trip: %s)",
    r.name, tostring(t.from), tostring(t.to), fmt_ticks(arrive - t.start), tostring(t.full))
  wlog(line)
  local worst, worst_at = 0, nil
  for _, pr in ipairs(t.preds) do
    local err = pr.arrive - arrive
    if math.abs(err) > math.abs(worst) then worst, worst_at = err, pr.progress end
  end
  for _, pr in ipairs(t.preds) do
    wlog(string.format("    at progress %.3f speed %.2f km/s: predicted %s left, actual %s left, error %s",
      pr.progress, pr.speed * 60, fmt_ticks(pr.arrive - pr.tick), fmt_ticks(arrive - pr.tick), fmt_ticks(pr.arrive - arrive)))
  end
  wlog(string.format("    %d predictions; worst error %s at progress %s", #t.preds, fmt_ticks(worst),
    worst_at and string.format("%.3f", worst_at) or "-"))
  w.done[#w.done + 1] = { name = r.name, from = t.from, to = t.to, ticks = arrive - t.start, worst = worst, n = #t.preds, full = t.full }
end

function M.on_state(e)
  local w = storage.platform_watch
  if not w then return end
  local p = e.platform
  if not (p and p.valid) or p.force.name ~= w.force then return end
  w.events = w.events + 1
  local r = read(p)
  wlog(string.format("EVENT \"%s\" %s -> %s | %s", r.name,
    name_of(defines.space_platform_state, e.old_state), r.state, describe(r)))
  local last = w.last[p.index] or {}
  last.event_state = r.state
  w.last[p.index] = last
end

local function finish(reason)
  local w = storage.platform_watch
  wlog("== End (" .. reason .. ") ==")
  wlog(string.format("events: %d; state changes seen by the poll: %d, of which without an event: %d",
    w.events, w.polled_changes, w.missed))
  for _, d in ipairs(w.done) do
    wlog(string.format("  trip \"%s\" %s -> %s: %s, %d predictions, worst error %s%s", d.name, tostring(d.from), tostring(d.to),
      fmt_ticks(d.ticks), d.n, fmt_ticks(d.worst), d.full and "" or " (joined part way)"))
  end
  if refresh_prof and refresh_n > 0 then
    refresh_prof.divide(refresh_n)
    helpers.write_file(TXT, { "", string.format("Once-a-second refresh, average of %d: ", refresh_n), refresh_prof, "\n" }, true)
  end
  local player = game.get_player(w.player)
  storage.platform_watch = nil
  refresh_prof, refresh_n = nil, 0
  if player then player.print("[Ratio] Platform watch ended (" .. reason .. "). Results in script-output/" .. TXT .. ".") end
end

function M.stop(player)
  if storage.platform_watch then finish("stopped") else player.print("[Ratio] No platform watch running.") end
end

function M.tick()
  local w = storage.platform_watch
  if not w then return end
  if game.tick >= w.stop then finish("time up") return end
  if (game.tick - w.start) % 60 ~= 0 then return end
  local force = game.forces[w.force]
  if not force then storage.platform_watch = nil return end
  local now = refresh(force)
  for idx, r in pairs(now) do
    local last = w.last[idx]
    if not last then
      wlog("NEW platform " .. describe(r))
      last = { name = r.name, state = r.state, at = r.at, dest = r.dest }
      w.last[idx] = last
    end
    if last.name ~= r.name then
      wlog(string.format("RENAMED #%d \"%s\" -> \"%s\"", idx, last.name, r.name))
      last.name = r.name
    end
    if last.state ~= r.state then
      w.polled_changes = w.polled_changes + 1
      if last.event_state ~= r.state then
        w.missed = w.missed + 1
        wlog(string.format("POLL \"%s\" %s -> %s with no event | %s", r.name, last.state, r.state, describe(r)))
      end
      last.state = r.state
    end
    -- Trips: start when a destination appears, end when it is gone.
    if r.dest and not w.trips[idx] then
      trip_start(w, idx, r)
      w.trips[idx].full = (last.dest == nil and last.at ~= nil)
      wlog("DEPART " .. describe(r))
    elseif not r.dest and w.trips[idx] then
      trip_end(w, idx, r)
    elseif r.dest and w.trips[idx] and w.trips[idx].to ~= r.dest then
      wlog("TURNED " .. describe(r))
      w.trips[idx] = nil
      trip_start(w, idx, r)
      w.trips[idx].full = false
    end
    local t = w.trips[idx]
    if t and r.eta and game.tick - t.last_pred >= PRED_EVERY then
      t.last_pred = game.tick
      t.preds[#t.preds + 1] = { tick = game.tick, arrive = game.tick + r.eta, progress = r.progress, speed = r.speed }
    end
    last.at, last.dest = r.at, r.dest
  end
  for idx, last in pairs(w.last) do
    if not now[idx] and not last.gone then
      last.gone = true
      wlog(string.format("GONE #%d \"%s\"", idx, last.name))
    end
  end
end

return M
