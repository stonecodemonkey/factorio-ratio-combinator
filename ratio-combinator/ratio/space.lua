-- Where a surface is in the solar system (spec 7.6): `here` and the
-- `platform` record. program.lua and /ratio-probe space both read through
-- this module, so the probe tests the code the programs run.
local M = {}

local function loc(p) return p and ("space-location/" .. p.name .. "/normal") or "" end
M.loc = loc

-- The trip a platform is on: the location it is going to and the fraction
-- done. LuaSpacePlatform.distance runs from the connection's `from` (0) to its
-- `to` (1); a platform that last visited `to` is travelling backwards.
function M.trip(p)
  local conn = p.space_connection
  if not conn then return nil end
  local d = p.distance or 0
  local last = p.last_visited_space_location
  if last and conn.to and last.name == conn.to.name then
    return conn.from, 1 - d, "backward"
  end
  return conn.to, d, (last and conn.from and last.name == conn.from.name) and "forward" or "assumed forward"
end

-- All fields of `here` and `platform` for a surface, as Ratio values.
function M.read(surface)
  local v = { here = "", exists = false, at = "", destination = "", moving = false, progress = 0, speed = 0 }
  if surface.planet then
    v.here = loc(surface.planet)
    return v
  end
  local p = surface.platform
  if not (p and p.valid) then return v end
  v.exists = true
  v.speed = p.speed or 0
  local at = p.space_location
  if at then
    v.at = loc(at)
    v.here = v.at
  end
  local to, progress = M.trip(p)
  if to then
    v.moving = true
    v.destination = loc(to)
    v.progress = progress
  end
  return v
end

return M
