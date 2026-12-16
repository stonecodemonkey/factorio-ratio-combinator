-- Game alerts (spec 16): with "Raise game alerts" on, a combinator's active
-- alert and warn lines raise one custom alert for its force, seen on every
-- planet and platform.
--
-- What the game does (probe, spec 16.5): a custom alert lasts 10 s unless
-- raised again; an entity holds one custom alert, so a new one replaces the
-- last; custom alerts are silent; remove_alert with a filter removes every
-- custom alert, so it is never used. Hence: one alert per combinator, its
-- message joining all active lines, raised again every REFRESH ticks while
-- anything is active, and left to expire when nothing is.
local M = {}

M.TAG = "ratio_game_alerts"           -- blueprint, ghost and undo tag (spec 16.3)
M.SOUND = "ratio-alert"             -- once when an alert line turns on (data.lua: speaker alarm-2)
M.ICON_ALERT = { type = "virtual", name = "signal-alert" }
M.ICON_WARN = { type = "virtual", name = "signal-info" }
M.REFRESH = 300                       -- ticks; an alert lasts 600
M.HOLD = 600                          -- an alert line back within this many ticks stays silent
M.SEPARATOR = " \194\183 "            -- " · "

-- The calls into the game; the tests replace them.
M.api = {
  raise = function(host, icon, message)
    host.force.add_custom_alert(host, icon, message, true)
  end,
  beep = function(host)
    host.force.play_sound({ path = M.SOUND })
  end,
}

local function hosts()
  storage.game_alert_hosts = storage.game_alert_hosts or {}
  return storage.game_alert_hosts
end

-- The one alert for a run's alert list ({ level, label } pairs, in script
-- order): message, icon, and the set of alert-level texts. nil if empty.
function M.build(alerts)
  if not alerts or #alerts == 0 then return nil end
  local parts, seen, loud = {}, {}, {}
  for pass = 1, 2 do
    local level = pass == 1 and "alert" or "warn"
    for _, a in ipairs(alerts) do
      local key = a[1] .. "\0" .. a[2]
      if a[1] == level and not seen[key] then
        seen[key] = true
        parts[#parts + 1] = a[2]
        if level == "alert" then loud[a[2]] = true end
      end
    end
  end
  if #parts == 0 then return nil end
  return table.concat(parts, M.SEPARATOR), next(loud) and M.ICON_ALERT or M.ICON_WARN, loud
end

-- Stop keeping this combinator's alert up; the game drops it within 10 s.
function M.stop(rec, unit)
  rec.game_alert = nil
  if storage.game_alert_hosts then storage.game_alert_hosts[unit] = nil end
end

-- After a committed run (or a failed compile, with alerts nil): raise, beep,
-- keep up or let go. Costs nothing for a combinator with the setting off.
function M.update(rec, unit, tick, alerts)
  if not rec.game_alerts then
    if rec.game_alert then M.stop(rec, unit) end
    return
  end
  local message, icon, loud = M.build(alerts)
  local cur = rec.game_alert
  local was = (cur and cur.loud) or {}

  -- The beep: an alert line that is new since the last run, unless it went
  -- off less than HOLD ticks ago. Remember when lines go off.
  local cleared = rec.alert_cleared
  local beep = false
  for text in pairs(loud or {}) do
    if not was[text] then
      local off = cleared and cleared[text]
      if not off or tick - off >= M.HOLD then beep = true end
    end
  end
  for text in pairs(was) do
    if not (loud and loud[text]) then
      cleared = cleared or {}
      cleared[text] = tick
    end
  end
  if cleared then
    for text, off in pairs(cleared) do
      if tick - off >= M.HOLD then cleared[text] = nil end
    end
    if next(cleared) == nil then cleared = nil end
  end
  rec.alert_cleared = cleared

  if not message then
    if cur then M.stop(rec, unit) end
    return
  end
  local host = rec.entity
  if not (host and host.valid) then return end
  if not cur or cur.message ~= message or cur.icon ~= icon then
    M.api.raise(host, icon, message)
    rec.game_alert = { message = message, icon = icon, loud = loud, raised = tick }
    hosts()[unit] = true
  else
    cur.loud = loud
  end
  if beep then M.api.beep(host) end
end

-- Every second: raise again each alert last raised REFRESH or more ticks ago.
function M.refresh(tick)
  local list = storage.game_alert_hosts
  if not list then return end
  for unit in pairs(list) do
    local rec = storage.combinators[unit]
    local cur = rec and rec.game_alerts and rec.game_alert
    if not (cur and rec.entity.valid) then
      list[unit] = nil
      if rec then rec.game_alert = nil end
    elseif tick - cur.raised >= M.REFRESH then
      M.api.raise(rec.entity, cur.icon, cur.message)
      cur.raised = tick
    end
  end
end

-- The checkbox: on or off, from the GUI, a paste or a tag.
function M.set(rec, unit, on)
  rec.game_alerts = on or nil
  rec.last_run = nil -- run next tick even if nothing changed (program.lua can_skip)
  if not on then
    M.stop(rec, unit)
    rec.alert_cleared = nil
  end
end

return M
