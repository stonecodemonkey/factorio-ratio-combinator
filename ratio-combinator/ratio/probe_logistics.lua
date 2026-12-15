-- /ratio-probe logistics: checks the logistics.contents fix in a real save, and
-- touches nothing. For every logistic network of the player's force on this
-- surface it compares get_item_count (the named read) with get_contents (the
-- full read), item by item and quality by quality, and times both. Then it
-- lists the Ratio combinators on this surface that read logistics.contents,
-- by how they read it, with a map link for each full read.
-- Writes script-output/ratio-probe-logistics.txt.
local program = require("ratio/program")

local M = {}

local REPEAT = 20

local function profile(f)
  local p = helpers.create_profiler()
  for _ = 1, REPEAT do f() end
  p.stop()
  p.divide(REPEAT)
  return p
end

function M.run(player)
  local surface, force = player.surface, player.force
  local out = {}
  local function line(...) out[#out + 1] = { "", ... } end
  line("Logistics probe, ", surface.name, ", tick ", tostring(game.tick))

  local nets = force.logistic_networks[surface.name] or {}
  line(tostring(#nets), " logistic networks")
  for _, net in ipairs(nets) do
    local contents = net.get_contents()
    local full = {}
    for _, c in ipairs(contents) do
      local k = c.name .. "@" .. (c.quality or "normal")
      full[k] = (full[k] or 0) + c.count
    end
    local kinds, bad, first_bad = 0, 0, nil
    for k, count in pairs(full) do
      kinds = kinds + 1
      local name, q = k:match("^(.-)@(.*)$")
      local one = net.get_item_count({ name = name, quality = q })
      if one ~= count then
        bad = bad + 1
        first_bad = first_bad or (k .. ": named " .. one .. ", full " .. count)
      end
    end
    local sample = {}
    for _, c in ipairs(contents) do
      if #sample < 2 then sample[#sample + 1] = { name = c.name, quality = c.quality } end
    end
    -- The full read as the mod did it before the fix: get_contents and a key per entry.
    local t_full = profile(function()
      local b = {}
      for _, c in ipairs(net.get_contents()) do
        local k = "item/" .. c.name .. "/" .. (c.quality or "normal")
        b[k] = (b[k] or 0) + c.count
      end
    end)
    -- The game refuses a read whose result is thrown away, so keep a total.
    local sink = 0
    local t_named = profile(function()
      for _, s in ipairs(sample) do sink = sink + net.get_item_count(s) end
    end)
    line("network ", tostring(net.network_id), ": ", tostring(kinds), " item kinds, ",
      tostring(net.all_logistic_robots), " robots; named vs full: ", tostring(bad), " differ",
      first_bad and (" (first: " .. first_bad .. ")") or "")
    line("  one full read: ", t_full)
    line("  two named reads: ", t_named)
  end

  local named, full_list, none = 0, {}, 0
  for unit, rec in pairs(storage.combinators or {}) do
    local e = rec.entity
    if e and e.valid and e.surface == surface then
      local p = program.program(unit)
      local how = p and p.uses_logistics and p.read_logistics
      if type(how) == "table" then
        named = named + 1
      elseif how == "full" then
        full_list[#full_list + 1] = e
      elseif p and p.uses_logistics then
        none = none + 1
      end
    end
  end
  line("Ratio combinators here reading logistics.contents: ", tostring(named), " by named items, ",
    tostring(#full_list), " in full (", tostring(none), " more use logistics without contents)")
  for _, e in ipairs(full_list) do
    line(string.format("  full read: [gps=%.1f,%.1f,%s] (unit %d)", e.position.x, e.position.y, surface.name, e.unit_number))
  end

  helpers.write_file("ratio-probe-logistics.txt", "", false)
  for _, l in ipairs(out) do
    helpers.write_file("ratio-probe-logistics.txt", { "", l, "\n" }, true)
  end
  player.print("[Ratio] Logistics probe: " .. #nets .. " networks, " .. named .. " named and " .. #full_list ..
    " full reads. Results in script-output/ratio-probe-logistics.txt.")
  for i, e in ipairs(full_list) do
    if i > 10 then
      player.print("[Ratio] ... and " .. (#full_list - 10) .. " more in the file.")
      break
    end
    player.print(string.format("[Ratio] Full read: [gps=%.1f,%.1f,%s]", e.position.x, e.position.y, surface.name))
  end
end

return M
