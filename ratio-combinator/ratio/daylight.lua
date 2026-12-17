-- The daylight record (spec 19.7): darkness, night, solar output and the
-- time to dusk and dawn on the combinator's surface. M.compute is pure, so
-- the tests can feed it a mock surface; M.read takes the values from the game.
--
-- What the probe measured (/ratio-probe daylight, Dec 17, 2026):
-- - darkness is 0 before dusk, rises in a straight line, and stops at
--   1 - min_brightness (0.85); it falls the same way in the morning.
-- - A solar panel does not follow darkness: its output falls in a straight
--   line from full at dusk to 0 at evening, is 0 until morning, and rises to
--   full at dawn. Times the surface's solar-power / 100 on a planet.
-- - Platforms are always day; their solar-power property reads 100, but a
--   panel gives the location's solar_power_in_space / 100, and in transit a
--   straight blend of the two ends by distance.
local M = {}

-- Lamps all come on at this darkness (small-lamp darkness_for_all_lamps_on).
M.NIGHT = 0.5

-- s: { daytime, darkness, dusk, evening, morning, dawn, ticks_per_day,
-- always_day, frozen, solar_peak (output at full light, 1 = Nauvis),
-- platform (true on a platform) }. Returns the record's fields.
function M.compute(s)
  local d = s.daytime
  local light
  if s.always_day or s.platform then
    light = 1
  elseif d < s.dusk or d >= s.dawn then
    light = 1
  elseif d < s.evening then
    light = 1 - (d - s.dusk) / (s.evening - s.dusk)
  elseif d < s.morning then
    light = 0
  else
    light = (d - s.morning) / (s.dawn - s.morning)
  end
  local darkness = (s.always_day or s.platform) and 0 or s.darkness
  local still = s.always_day or s.frozen or s.platform
  local tpd = s.ticks_per_day
  local until_dusk, until_dawn = 0, 0
  if not still then
    if d < s.dusk then
      until_dusk = (s.dusk - d) * tpd
    elseif d >= s.morning then
      until_dusk = (1 - d + s.dusk) * tpd
    else
      until_dawn = (s.morning - d) * tpd
    end
  end
  return {
    darkness = darkness,
    night = darkness >= M.NIGHT,
    solar = s.solar_peak * light,
    until_dusk = math.floor(until_dusk + 0.5),
    until_dawn = math.floor(until_dawn + 0.5),
    day_length = s.platform and 0 or tpd,
  }
end

local function in_space(loc) return (loc and loc.solar_power_in_space or 0) / 100 end

-- The output of a panel at full light where the platform is.
local function platform_peak(p)
  if p.space_location then return in_space(p.space_location) end
  local c = p.space_connection
  if not c then return 0 end
  local a, b = in_space(c.from), in_space(c.to)
  return a + (b - a) * (p.distance or 0)
end

-- One read per surface per tick, shared by every combinator on it.
local cache = {}

function M.read(surface)
  local t = game.tick
  local idx = surface.index
  local hit = cache[idx]
  if hit and hit.tick == t then return hit.v end
  local p = surface.platform
  local v = M.compute({
    daytime = surface.daytime,
    darkness = surface.darkness,
    dusk = surface.dusk, evening = surface.evening, morning = surface.morning, dawn = surface.dawn,
    ticks_per_day = surface.ticks_per_day,
    always_day = surface.always_day,
    frozen = surface.freeze_daytime,
    platform = p ~= nil,
    solar_peak = p and platform_peak(p)
      or (surface.get_property("solar-power") / 100) * surface.solar_power_multiplier,
  })
  cache[idx] = { tick = t, v = v }
  return v
end

return M
