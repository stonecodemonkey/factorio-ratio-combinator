-- /ratio-probe scripts: read-only, safe in a real save. Writes the source of
-- every Ratio combinator and billboard, grouped by identical source: how many
-- run it, on which surfaces, and a map link to each (up to 10).
-- Writes script-output/ratio-probe-scripts.txt.
local M = {}

local FILE = "ratio-probe-scripts.txt"

function M.run(player)
  local groups, order = {}, {}
  local total = 0
  for unit, rec in pairs(storage.combinators or {}) do
    local e = rec.entity
    if e and e.valid then
      total = total + 1
      local src = rec.source or ""
      local g = groups[src]
      if not g then
        g = { source = src, kind = rec.kind or "combinator", units = {}, surfaces = {} }
        groups[src] = g
        order[#order + 1] = g
      end
      g.units[#g.units + 1] = string.format("[gps=%.1f,%.1f,%s]", e.position.x, e.position.y, e.surface.name)
      g.surfaces[e.surface.name] = (g.surfaces[e.surface.name] or 0) + 1
    end
  end
  table.sort(order, function(a, b)
    if #a.units ~= #b.units then return #a.units > #b.units end
    return a.source < b.source
  end)
  local out = { string.format("Ratio scripts, game tick %d: %d buildings, %d different scripts", game.tick, total, #order) }
  for i, g in ipairs(order) do
    local s = {}
    for name, n in pairs(g.surfaces) do s[#s + 1] = name .. " " .. n end
    table.sort(s)
    out[#out + 1] = ""
    out[#out + 1] = string.format("===== SCRIPT %d: %s, %d buildings (%s)", i, g.kind, #g.units, table.concat(s, ", "))
    out[#out + 1] = "at: " .. table.concat(g.units, " ", 1, math.min(10, #g.units)) .. (#g.units > 10 and " ..." or "")
    out[#out + 1] = "-----"
    out[#out + 1] = g.source == "" and "(empty)" or g.source
  end
  helpers.write_file(FILE, table.concat(out, "\n") .. "\n", false)
  player.print("[Ratio] Scripts: " .. total .. " buildings, " .. #order .. " different scripts. Written to script-output/" .. FILE .. ".")
end

return M
