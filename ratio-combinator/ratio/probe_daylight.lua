-- /ratio-probe daylight: what the game gives for day and night (spec 19.7),
-- before the daylight record is written. On Nauvis, Vulcanus, Gleba, Fulgora,
-- Aquilo (each surface made if missing) and a new platform over Nauvis it
-- builds a solar panel, a pole and an accumulator on concrete, then steps
-- daytime from 0 to 1 with time frozen. At each step it empties the
-- accumulator, waits, and logs darkness and the panel's measured output next
-- to the surface's solar-power and solar_power_multiplier. It also logs each
-- surface's ticks_per_day, dusk, evening, morning, dawn and the lamp
-- thresholds, then one step with always_day on, and the platform part way
-- from Nauvis to Vulcanus (distance 0.25, 0.5, 0.75; set by script). Daytime and freeze_daytime
-- are put back afterwards. Writes script-output/ratio-probe-daylight.txt.
-- TEST SAVES ONLY: it makes planet surfaces and a platform.
local M = {}

local LOG_FILE = "ratio-probe-daylight.txt"
local PLANETS = { "nauvis", "vulcanus", "gleba", "fulgora", "aquilo" }
local STEPS = 80          -- daytime 0, 1/80, ... 1
local WAIT = 30           -- ticks the accumulator charges per step
local SETTLE = 2          -- ticks after setting daytime before the window starts
local AT = { x = 300, y = 300 }
local PLATFORM_NAME = "Ratio daylight probe"

local function add(t, s) t.lines[#t.lines + 1] = s end

local function try(f, ...)
  local ok, v = pcall(f, ...)
  if ok then return v end
  return "ERROR " .. tostring(v)
end

local function fmt(v)
  if type(v) == "number" then return string.format("%.4f", v) end
  return tostring(v)
end

-- A concrete pad with a panel, a pole and an accumulator; returns the site.
local function build(t, label, s, tile, at)
  local x0, y0 = at.x, at.y
  if tile ~= "space-platform-foundation" then
    s.request_to_generate_chunks(at, 1)
    s.force_generate_chunk_requests()
  end
  local area = { { x0 - 6, y0 - 6 }, { x0 + 10, y0 + 6 } }
  for _, e in ipairs(s.find_entities_filtered({ area = area })) do
    if e.type ~= "character" then e.destroy() end
  end
  local tiles = {}
  for x = x0 - 6, x0 + 9 do
    for y = y0 - 6, y0 + 5 do tiles[#tiles + 1] = { name = tile, position = { x, y } } end
  end
  s.set_tiles(tiles)
  local force = game.forces.player
  local site = { label = label, surface = s }
  site.panel = s.create_entity({ name = "solar-panel", position = { x0 + 0.5, y0 + 0.5 }, force = force })
  site.pole = s.create_entity({ name = "medium-electric-pole", position = { x0 + 2.5, y0 + 0.5 }, force = force })
  site.acc = s.create_entity({ name = "accumulator", position = { x0 + 4, y0 + 1 }, force = force })
  storage.daylight_entities = storage.daylight_entities or {}
  for _, e in ipairs({ site.panel, site.pole, site.acc }) do
    if e then table.insert(storage.daylight_entities, e) end
  end
  add(t, string.format("%s: panel %s, pole %s, accumulator %s", label,
    tostring(site.panel ~= nil), tostring(site.pole ~= nil), tostring(site.acc ~= nil)))
  site.saved = { daytime = s.daytime, freeze = s.freeze_daytime, always_day = s.always_day }
  return site
end

local function describe(t, site)
  local s = site.surface
  add(t, "")
  add(t, "== " .. site.label .. " (surface " .. s.name .. ")")
  for _, k in ipairs({ "ticks_per_day", "dusk", "evening", "morning", "dawn", "daytime", "darkness",
    "always_day", "freeze_daytime", "solar_power_multiplier", "min_brightness", "wind_speed" }) do
    add(t, "  " .. k .. " = " .. fmt(try(function() return s[k] end)))
  end
  for _, p in ipairs({ "solar-power", "day-night-cycle" }) do
    add(t, "  get_property('" .. p .. "') = " .. fmt(try(function() return s.get_property(p) end)))
  end
  add(t, "  platform = " .. tostring(try(function() return s.platform and s.platform.name end)))
  if s.platform then
    add(t, "  platform.space_location = " .. tostring(try(function()
      return s.platform.space_location and s.platform.space_location.name end)))
  end
  add(t, "  panel status = " .. tostring(try(function()
    for k, v in pairs(defines.entity_status) do if v == site.panel.status then return k end end
  end)))
end

local function measured(site)
  if not (site.acc and site.acc.valid) then return "no accumulator" end
  return site.acc.energy * 60 / WAIT -- watts
end

local function set_daytime(t, d)
  for _, site in ipairs(t.sites) do
    site.surface.always_day = false
    site.surface.freeze_daytime = true
    site.surface.daytime = d
  end
end

local function start_window(t)
  for _, site in ipairs(t.sites) do
    if site.acc and site.acc.valid then site.acc.energy = 0 end
  end
end

local function record(t, label)
  local parts = { label }
  for _, site in ipairs(t.sites) do
    local s = site.surface
    local w = measured(site)
    local frac = type(w) == "number" and w / 60000 or w
    parts[#parts + 1] = string.format("%s dark %s panel %s", site.label, fmt(try(function() return s.darkness end)), fmt(frac))
  end
  add(t, table.concat(parts, " | "))
end

function M.start(player)
  if storage.daylight_probe then
    player.print("[Ratio] The daylight probe is already running.")
    return
  end
  local t = { player_index = player.index, lines = {}, sites = {}, step = 0, phase = "settle", t0 = game.tick }
  add(t, "Ratio daylight probe, game tick " .. game.tick)
  add(t, "Panel output is the accumulator's charge over " .. WAIT .. " ticks, as a fraction of 60 kW (a Nauvis panel at noon).")
  add(t, "small-lamp darkness_for_all_lamps_on = " .. fmt(try(function() return prototypes.entity["small-lamp"].darkness_for_all_lamps_on end))
    .. ", off = " .. fmt(try(function() return prototypes.entity["small-lamp"].darkness_for_all_lamps_off end)))
  for _, name in ipairs(PLANETS) do
    local planet = game.planets[name]
    local s = planet and (planet.surface or planet.create_surface())
    if s then
      local ok, site = pcall(build, t, name, s, "refined-concrete", AT)
      if ok then t.sites[#t.sites + 1] = site else add(t, name .. ": build failed: " .. tostring(site)) end
    else
      add(t, name .. ": no such planet")
    end
  end
  local ok, err = pcall(function()
    local p = player.force.create_space_platform({ name = PLATFORM_NAME, planet = "nauvis", starter_pack = "space-platform-starter-pack" })
    local hub = p.apply_starter_pack(true)
    storage.daylight_platform = p
    local at = { x = math.floor(hub.position.x), y = math.floor(hub.position.y) + 8 }
    t.sites[#t.sites + 1] = build(t, "platform", p.surface, "space-platform-foundation", at)
  end)
  if not ok then add(t, "platform: build failed: " .. tostring(err)) end
  for _, site in ipairs(t.sites) do describe(t, site) end
  add(t, "")
  add(t, "== Daytime sweep, time frozen (daytime: per site darkness and panel output)")
  storage.daylight_probe = t
  set_daytime(t, 0)
  t.next = game.tick + SETTLE
  player.print(string.format("[Ratio] Daylight probe running for about %d s. Keep the game unpaused.",
    math.ceil((STEPS + 5) * (WAIT + SETTLE) / 60)))
end

local function finish(t)
  for _, site in ipairs(t.sites) do
    local s = site.surface
    if s.valid then
      s.always_day = site.saved.always_day
      s.daytime = site.saved.daytime
      s.freeze_daytime = site.saved.freeze
    end
  end
  add(t, "")
  add(t, "Daytime, freeze_daytime and always_day put back.")
  local text = table.concat(t.lines, "\n")
  log("\n" .. text)
  local ok = pcall(function() helpers.write_file(LOG_FILE, text .. "\n", false) end)
  storage.daylight_probe = nil
  local player = game.get_player(t.player_index)
  if player then
    player.print("[Ratio] Daylight probe done: " .. (ok and ("script-output/" .. LOG_FILE) or "see factorio-current.log")
      .. ". /ratio-probe daylight clear removes what it built.")
  end
end

-- The steps after the sweep: a heading and a setup each.
local function extras(t)
  local list = {}
  list[#list + 1] = { label = "0.5000 always_day", head = "== daytime 0.5 (midnight) with always_day = true", setup = function()
    set_daytime(t, 0.5)
    for _, site in ipairs(t.sites) do try(function() site.surface.always_day = true end) end
  end }
  for _, d in ipairs({ 0.25, 0.5, 0.75 }) do
    list[#list + 1] = { label = "transit " .. d, head = d == 0.25 and "== platform paused between Nauvis and Vulcanus, daytime 0 (planets as at daytime 0)" or nil,
      setup = function()
        set_daytime(t, 0)
        local p = storage.daylight_platform
        if p and p.valid then
          try(function()
            p.paused = true
            p.space_connection = "nauvis-vulcanus"
            p.distance = d
          end)
        end
      end }
  end
  return list
end

local function platform_line(t)
  local p = storage.daylight_platform
  if not (p and p.valid) then return end
  add(t, "  platform: location " .. tostring(try(function() return p.space_location and p.space_location.name end))
    .. ", connection " .. tostring(try(function() return p.space_connection and p.space_connection.name end))
    .. ", distance " .. fmt(try(function() return p.distance end))
    .. ", solar-power " .. fmt(try(function() return p.surface.get_property("solar-power") end))
    .. ", solar_power_multiplier " .. fmt(try(function() return p.surface.solar_power_multiplier end)))
end

function M.tick()
  local t = storage.daylight_probe
  if not t or game.tick < t.next then return end
  if t.phase == "settle" then
    start_window(t)
    t.phase = "measure"
    t.next = game.tick + WAIT
    return
  end
  -- phase "measure": the window has ended
  if t.step <= STEPS then
    record(t, string.format("%.4f", t.step / STEPS))
  else
    local x = extras(t)[t.step - STEPS]
    record(t, x.label)
    if x.label:match("^transit") then platform_line(t) end
  end
  t.step = t.step + 1
  if t.step <= STEPS then
    set_daytime(t, t.step / STEPS)
  else
    -- Built each time: storage can't hold functions.
    local x = extras(t)[t.step - STEPS]
    if not x then return finish(t) end
    if x.head then add(t, ""); add(t, x.head) end
    x.setup()
  end
  t.phase = "settle"
  t.next = game.tick + SETTLE
end

-- Removes the entities and the platform; planet surfaces made stay.
function M.clear(player)
  storage.daylight_probe = nil
  local n = 0
  for _, e in ipairs(storage.daylight_entities or {}) do
    if e.valid then e.destroy(); n = n + 1 end
  end
  storage.daylight_entities = nil
  local p = storage.daylight_platform
  if p and p.valid then pcall(function() p.destroy() end) end
  storage.daylight_platform = nil
  player.print("[Ratio] Removed " .. n .. " probe entities and the probe platform.")
end

return M
