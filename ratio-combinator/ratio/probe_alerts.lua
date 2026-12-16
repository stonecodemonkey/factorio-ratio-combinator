-- /ratio-probe gamealerts: answers the questions of spec 16.5 (game alerts)
-- and writes the log to script-output/ratio-probe-gamealerts.txt.
--   1. Does a custom alert raised on Nauvis show to a player on a platform or
--      on another planet? (decides the feature)
--   2. How long does a custom alert last?
--   3. Does it play a sound, also when the player is on another surface?
--      (the user listens; the log says when each alert was raised)
--   4. Do rich-text tags draw as icons in the message?
--   5. Does remove_alert{entity, icon, message} remove exactly one alert?
-- Steps, each started by the player with /ratio-probe gamealerts next: raise
-- alerts on Nauvis (one kept alive by raising it every 5 s); move to a
-- platform; raise one on Nauvis; remove one of two; move to Fulgora; raise one
-- on Nauvis; back to Nauvis and stop the keeper; report. The player's alerts
-- are checked every half second and logged when they change; the probe ends
-- by itself after MAX_TICKS.
-- TEST SAVES ONLY: it unlocks space platforms and creates Fulgora's surface.
local entity = require("ratio/entity")

local M = {}

local MAX_TICKS = 60 * 60 * 20
local PLATFORM_NAME = "Ratio alerts probe"
local LOG_FILE = "ratio-probe-gamealerts.txt"

local function V(name) return { type = "virtual", name = name } end

-- Five alerts raised first, all from combinator 1 (the last run showed that a
-- combinator keeps only its newest alert; this checks it). E1 and E2 share entity
-- and icon and differ only in message: the remove test at 20 s removes E1.
local FIRST = {
  { key = "A", icon = V("signal-alert"), message = "Probe A: alert icon, plain text" },
  { key = "B", icon = V("signal-info"), message = "Probe B: info icon (a warn candidate)" },
  { key = "C", icon = V("signal-deny"), message = "Probe C: deny icon (a warn candidate)" },
  { key = "E1", icon = V("signal-alert"), message = "Probe E1: same icon as E2, removed in step 4" },
  { key = "E2", icon = V("signal-alert"), message = "Probe E2: same icon as E1, stays" },
}

local function line(v)
  local ok, s = pcall(function() return serpent.line(v, { comment = false, sortkeys = true, nocode = true }) end)
  return ok and s or tostring(v)
end

local function add(t, s) t.lines[#t.lines + 1] = "[" .. string.format("%.1f", (game.tick - t.t0) / 60) .. " s] " .. s end

local function try(t, label, f)
  local ok, v = pcall(f)
  add(t, label .. ": " .. (ok and line(v) or ("ERROR " .. tostring(v))))
  return ok, v
end

local function tell(t, s)
  local player = game.get_player(t.player_index)
  if player then player.print("[Ratio alerts probe] " .. s) end
  add(t, "TOLD THE PLAYER: " .. s)
end

local function where(player)
  local s = player.physical_surface or player.surface
  return string.format("controller %s, surface %s, physical surface %s",
    tostring(player.controller_type), player.surface.name, s and s.name or "?")
end

-- Every alert the player has, per surface and type; custom ones in full.
local function report_alerts(t, label)
  local player = game.get_player(t.player_index)
  if not player then return end
  local ok, all = pcall(function() return player.get_alerts({}) end)
  if not ok then add(t, label .. " get_alerts ERROR " .. tostring(all)) return end
  local types = {}
  for name, id in pairs(defines.alert_type) do types[id] = name end
  local parts, customs = {}, {}
  for surface_index, by_type in pairs(all) do
    local sname = game.surfaces[surface_index] and game.surfaces[surface_index].name or tostring(surface_index)
    for type_id, list in pairs(by_type) do
      parts[#parts + 1] = sname .. "/" .. (types[type_id] or tostring(type_id)) .. "=" .. #list
      if type_id == defines.alert_type.custom then
        for _, a in ipairs(list) do
          customs[#customs + 1] = string.format("    %s, raised at tick %s (%.1f s), icon %s, target %s", tostring(a.message),
            tostring(a.tick), ((a.tick or 0) - t.t0) / 60, line(a.icon), a.target and a.target.valid and a.target.surface.name or "none")
        end
      end
    end
  end
  table.sort(parts)
  table.sort(customs)
  local sig = table.concat(parts, " ") .. "|" .. table.concat(customs, "|")
  if label == "changed" and sig == t.last_sig then return end
  t.last_sig = sig
  add(t, label .. " (" .. where(player) .. "): " .. (#parts > 0 and table.concat(parts, " ") or "no alerts"))
  for _, c in ipairs(customs) do t.lines[#t.lines + 1] = c end
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
local function place_host(t, player, dx, label)
  local s = player.surface
  local pos = s.find_non_colliding_position(entity.HOST, { player.position.x + dx, player.position.y - 3 }, 20, 1)
  if not pos then error("no room for a Ratio combinator") end
  local host = s.create_entity({ name = entity.HOST, position = pos, force = player.force })
  if not host then error("could not place a Ratio combinator") end
  entity.register(host, 'show "' .. label .. '" 1')
  t.hosts[#t.hosts + 1] = host
  add(t, label .. " placed at " .. line(host.position) .. " on " .. s.name)
  return host
end

local function make_platform(t, player)
  for _, p in pairs(player.force.platforms) do
    if p.valid and p.name == PLATFORM_NAME then p.destroy() end
  end
  pcall(function() player.force.unlock_space_platforms() end)
  local p = player.force.create_space_platform({ name = PLATFORM_NAME, planet = "nauvis", starter_pack = "space-platform-starter-pack" })
  if not p then error("create_space_platform returned nil") end
  local hub = p.apply_starter_pack(true)
  if not hub then error("apply_starter_pack returned no hub") end
  t.platform = p
  add(t, "platform '" .. p.name .. "' over Nauvis, surface " .. p.surface.name)
end

local function make_fulgora(t)
  local planet = game.planets["fulgora"]
  if not planet then error("no planet fulgora") end
  local s = planet.surface or planet.create_surface()
  s.request_to_generate_chunks({ 0, 0 }, 3)
  s.force_generate_chunk_requests()
  t.fulgora = s
  add(t, "Fulgora surface ready: " .. s.name)
end

---------------------------------------------------------------------------
-- Moving the player
---------------------------------------------------------------------------
local function leave_platform(t, player)
  if player.physical_surface and player.physical_surface.platform then
    try(t, "leave_space_platform", function() return player.leave_space_platform() end)
  end
  if player.controller_type == defines.controllers.remote then pcall(function() player.exit_remote_view() end) end
end

local function to_platform(t, player)
  if not (t.platform and t.platform.valid) then add(t, "no platform to move to") return end
  if player.controller_type == defines.controllers.remote then pcall(function() player.exit_remote_view() end) end
  local ok = try(t, "enter_space_platform", function() return player.enter_space_platform(t.platform) end)
  if not (ok and player.physical_surface == t.platform.surface) then
    add(t, "enter_space_platform did not move the player; trying teleport")
    try(t, "teleport to the platform", function() return player.teleport({ 0, 3 }, t.platform.surface) end)
  end
  add(t, "after moving to the platform: " .. where(player))
end

local function to_surface(t, player, s, pos)
  leave_platform(t, player)
  if not player.character then
    add(t, "no character to move (" .. where(player) .. ")")
    return
  end
  pos = s.find_non_colliding_position("character", pos, 60, 0.5) or pos
  try(t, "teleport to " .. s.name, function() return player.teleport(pos, s) end)
  add(t, "after moving: " .. where(player))
end

---------------------------------------------------------------------------
-- Steps, one per /ratio-probe gamealerts next
---------------------------------------------------------------------------
local NEXT = " Type /ratio-probe gamealerts next when you are ready."
local KEEPER_MESSAGE = "Probe K: raised again every 5 s"
local D_ICON = { type = "item", name = "iron-ore" }
local D_MESSAGE = "Probe D: [item=iron-ore] iron ore low, [virtual-signal=signal-alert] rich text"
local STEPS = {
  function(t, player)
    local host = t.hosts[1]
    for _, a in ipairs(FIRST) do
      try(t, "add_custom_alert " .. a.key, function() return player.force.add_custom_alert(host, a.icon, a.message, true) end)
    end
    try(t, "add_custom_alert D (combinator 4)", function() return player.force.add_custom_alert(t.hosts[4], D_ICON, D_MESSAGE, true) end)
    t.keeper = true
    tell(t, "Step 1 of 8: raised A, B, C, E1, E2 from combinator 1, D from combinator 4, and K from combinator 3, which is raised again every 5 s. How many alerts do you see? Hover D: icon or [item=...] text? Does K make a sound every 5 s?" .. NEXT .. " Next: you move to a platform.")
  end,
  function(t, player)
    report_alerts(t, "before the platform")
    to_platform(t, player)
    tell(t, "Step 2 of 8: you are on the platform. Is K still in the alert bar, and does it still sound every 5 s?" .. NEXT .. " Next: a new alert is raised on Nauvis.")
  end,
  function(t, player)
    try(t, "add_custom_alert G", function()
      return player.force.add_custom_alert(t.hosts[2], V("signal-alert"), "Probe G: raised on Nauvis while you are on the platform", true)
    end)
    tell(t, "Step 3 of 8: raised alert G on Nauvis just now. Did it appear, and did it make a sound?" .. NEXT .. " Next: the remove test.")
  end,
  function(t, player)
    -- R1 and R2 differ in combinator and message, share the icon; remove R1 only.
    local icon = V("signal-alert")
    try(t, "add_custom_alert R1 (combinator 1)", function() return player.force.add_custom_alert(t.hosts[1], icon, "Probe R1: removed at once", true) end)
    try(t, "add_custom_alert R2 (combinator 2)", function() return player.force.add_custom_alert(t.hosts[2], icon, "Probe R2: stays", true) end)
    report_alerts(t, "before the remove")
    try(t, "remove_alert{entity = combinator 1, icon, message R1}", function()
      return player.force.remove_alert({ entity = t.hosts[1], icon = icon, message = "Probe R1: removed at once" })
    end)
    report_alerts(t, "after the remove")
    tell(t, "Step 4 of 8: raised R1 and R2 and removed R1 at once. Is R2 there?" .. NEXT .. " Next: you move to Fulgora.")
  end,
  function(t, player)
    if t.fulgora then to_surface(t, player, t.fulgora, { 0, 0 }) end
    tell(t, "Step 5 of 8: you are on Fulgora. Are the alerts still there?" .. NEXT .. " Next: a new alert is raised on Nauvis.")
  end,
  function(t, player)
    try(t, "add_custom_alert H", function()
      return player.force.add_custom_alert(t.hosts[2], V("signal-info"), "Probe H: raised on Nauvis while you are on Fulgora", true)
    end)
    tell(t, "Step 6 of 8: raised alert H on Nauvis just now. Did it appear, and did it make a sound?" .. NEXT .. " Next: you go back to Nauvis.")
  end,
  function(t, player)
    report_alerts(t, "on Fulgora")
    to_surface(t, player, game.surfaces["nauvis"], t.home)
    t.keeper = nil
    tell(t, "Step 7 of 8: back on Nauvis. K is no longer raised again, so watch how long it stays. Click an alert to see where it leads." .. NEXT .. " Next: the report is written.")
  end,
}

function M.start(player)
  if storage.alerts_probe then
    player.print("[Ratio] The alerts probe is already running.")
    return
  end
  if player.surface.name ~= "nauvis" then
    player.print("[Ratio] Run /ratio-probe gamealerts on Nauvis.")
    return
  end
  if not player.character then
    player.print("[Ratio] The alerts probe needs your character (leave remote view or the editor).")
    return
  end
  local t = { player_index = player.index, t0 = game.tick, lines = {}, hosts = {}, home = { x = player.position.x, y = player.position.y } }
  t.lines[1] = "Ratio game alerts probe, game tick " .. game.tick .. ", mod " .. tostring(script.active_mods["ratio-combinator"])
  t.lines[2] = "Times in [ ] are seconds since the start."
  storage.alerts_probe = t
  for _, step in ipairs({
    function() place_host(t, player, -2, "alerts probe 1") end,
    function() place_host(t, player, 2, "alerts probe 2") end,
    function() place_host(t, player, 6, "alerts probe 3") end,
    function() place_host(t, player, 10, "alerts probe 4") end,
    function() make_platform(t, player) end,
    function() make_fulgora(t) end,
  }) do
    local ok, err = pcall(step)
    if not ok then add(t, "SETUP FAILED: " .. tostring(err)) end
  end
  report_alerts(t, "at the start")
  t.step = 0
  M.next(player)
end

local function finish(t)
  report_alerts(t, "at the end")
  local text = table.concat(t.lines, "\n")
  log("\n" .. text)
  local written = pcall(function() helpers.write_file(LOG_FILE, text .. "\n", false) end)
  storage.alerts_probe = nil
  local player = game.get_player(t.player_index)
  if player then
    player.print("[Ratio] Alerts probe done: " .. (written and ("script-output/" .. LOG_FILE) or "see factorio-current.log")
      .. ". /ratio-probe gamealerts clear removes its combinators and platform.")
  end
end

function M.next(player)
  local t = storage.alerts_probe
  if not t then
    player.print("[Ratio] The alerts probe is not running; start it with /ratio-probe gamealerts.")
    return
  end
  t.step = t.step + 1
  local step = STEPS[t.step]
  if not step then
    finish(t)
    return
  end
  add(t, "STEP " .. t.step)
  local ok, err = pcall(step, t, player)
  if not ok then add(t, "STEP " .. t.step .. " ERROR: " .. tostring(err)) end
end

function M.tick()
  local t = storage.alerts_probe
  if not t then return end
  local dt = game.tick - t.t0
  if t.keeper and dt % 300 == 0 and t.hosts[3] and t.hosts[3].valid then
    local player = game.get_player(t.player_index)
    if player then pcall(function() player.force.add_custom_alert(t.hosts[3], V("signal-alert"), KEEPER_MESSAGE, true) end) end
  end
  if dt % 30 == 0 then report_alerts(t, "changed") end
  if dt >= MAX_TICKS then
    add(t, "ended after " .. (MAX_TICKS / 3600) .. " minutes without the last step")
    finish(t)
  end
end

function M.clear(player)
  storage.alerts_probe = nil
  local n = 0
  for _, s in pairs(game.surfaces) do
    for _, e in ipairs(s.find_entities_filtered({ name = entity.HOST })) do
      local rec = storage.combinators and storage.combinators[e.unit_number]
      local src = rec and rec.source
      if src and src:find('^show "alerts probe') then
        pcall(function() player.force.remove_alert({ entity = e }) end)
        e.destroy()
        n = n + 1
      end
    end
  end
  for _, p in pairs(player.force.platforms) do
    if p.valid and p.name == PLATFORM_NAME then p.destroy() end
  end
  player.print("[Ratio] Removed " .. n .. " alerts-probe combinators and the probe's platform.")
end

return M
