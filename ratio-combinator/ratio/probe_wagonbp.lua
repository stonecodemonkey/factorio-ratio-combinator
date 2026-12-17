-- /ratio-probe wagonbp: do wagon readers survive blueprints? Builds a short
-- straight track with a wagon reader on it, red-wired to a Ratio combinator,
-- blueprints it, then pastes it as a player would (on_built_entity fires):
--   A. onto empty ground: rails, reader and combinator all ghosts
--   B. onto existing track: the rails are real before the paste
--   C. rotated 90 degrees, onto empty ground
--   D. rotated 90 degrees, onto existing track
--   E. robots building the reader before its rail (ghosts revived in that order)
--   F. robots building the rails first, then the reader and the combinator:
--      is the reader kept, registered, and still wired to the combinator?
-- "Existing track" is made by pasting once, reviving only the rails, and
-- pasting again in the same place. Writes script-output/ratio-probe-wagonbp.txt.
-- TEST SAVES ONLY; /ratio-probe wagonbp clear removes everything in its area.
local wagon_reader = require("ratio/wagon_reader")

local M = {}

local FILE = "ratio-probe-wagonbp.txt"
local D = defines.direction
local W = defines.wire_connector_id
local READER = wagon_reader.NAME
local RAILS = 6
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true, plant = true }

local function add(t, s) t.lines[#t.lines + 1] = s end

local function ghosts_of(list, name)
  local n = 0
  for _, g in ipairs(list or {}) do
    if g.valid and g.name == "entity-ghost" and g.ghost_name == name then n = n + 1 end
  end
  return n
end

local function count(list)
  local by = {}
  for _, g in ipairs(list or {}) do
    if g.valid then
      local k = g.name == "entity-ghost" and (g.ghost_name .. " ghost") or g.name
      by[k] = (by[k] or 0) + 1
    end
  end
  local out = {}
  for k, n in pairs(by) do out[#out + 1] = k .. " " .. n end
  table.sort(out)
  return #out > 0 and table.concat(out, ", ") or "nothing"
end

-- Reader ghosts left in the area around pos, after the paste and its events.
local function readers_near(t, pos, radius)
  local ghosts = t.surface.find_entities_filtered({ ghost_name = READER, position = pos, radius = radius })
  local real = t.surface.find_entities_filtered({ name = READER, position = pos, radius = radius })
  return #ghosts, #real
end

-- Logs every call of the reader's build check while the probe runs: where,
-- ghost or real, the straight rails (and rail ghosts) under it, and the result.
local function watch(t)
  local orig = wagon_reader.on_built
  t.restore = function() wagon_reader.on_built = orig end
  wagon_reader.on_built = function(e)
    local ent = e.entity
    local ghost = ent.name == "entity-ghost"
    local p = ent.position
    local area = { { p.x - 1.5, p.y - 1.5 }, { p.x + 1.5, p.y + 1.5 } }
    local rails, rghosts = {}, {}
    for _, r in ipairs(ent.surface.find_entities_filtered({ type = "straight-rail", area = area })) do
      rails[#rails + 1] = string.format("%.1f,%.1f dir %d", r.position.x, r.position.y, r.direction)
    end
    for _, r in ipairs(ent.surface.find_entities_filtered({ ghost_type = "straight-rail", area = area })) do
      rghosts[#rghosts + 1] = string.format("%.1f,%.1f dir %d", r.position.x, r.position.y, r.direction)
    end
    orig(e)
    add(t, string.format("    build check: %s at %.1f,%.1f; rails near: %s; rail ghosts near: %s -> %s",
      ghost and "ghost" or "reader", p.x, p.y,
      #rails > 0 and table.concat(rails, "; ") or "none", #rghosts > 0 and table.concat(rghosts, "; ") or "none",
      ent.valid and "kept" or "REMOVED"))
  end
end

local function paste(t, label, pos, dir)
  add(t, string.format("%s, at %.1f,%.1f:", label, pos[1], pos[2]))
  local ok, list = pcall(function()
    return t.bp.build_blueprint({ surface = t.surface, force = t.force, position = pos, direction = dir,
      build_mode = defines.build_mode.forced, by_player = t.player })
  end)
  if not ok then
    add(t, label .. ": build_blueprint failed: " .. tostring(list))
    return {}
  end
  local g, r = readers_near(t, pos, 12)
  local gone = 0
  for _, x in ipairs(list or {}) do if not x.valid then gone = gone + 1 end end
  add(t, string.format("  returned %s, %d already removed; reader ghosts there now %d (reader built %d)",
    count(list), gone, g, r))
  return list
end

-- Revives the ghosts in list whose ghost_name is in names, in list order.
local function revive(t, list, names)
  local built = {}
  for _, g in ipairs(list) do
    if g.valid and g.name == "entity-ghost" and names[g.ghost_name] then
      local name = g.ghost_name
      local ok, _, e = pcall(function() return g.revive({ raise_revive = true }) end)
      if ok and e and e.valid then
        built[#built + 1] = e
      else
        add(t, "  revive " .. name .. ": " .. (ok and "nothing built" or "failed"))
      end
    end
  end
  return built
end

local RAIL = { ["straight-rail"] = true }

-- The ghosts in a paste's cell, found by area: build_blueprint's returned
-- list leaves some out.
local function cell(pos) return { { pos[1] - 14, pos[2] - 14 }, { pos[1] + 14, pos[2] + 14 } } end
local function ghosts_in(t, pos)
  return t.surface.find_entities_filtered({ name = "entity-ghost", area = cell(pos) })
end

-- Every ghost in the cell with its position and direction, and a reader ghost
-- placed by hand on the middle rail (ghost or real), to see whether the spot
-- itself takes a reader.
local function diagnose(t, pos)
  local parts, rails = {}, {}
  for _, g in ipairs(ghosts_in(t, pos)) do
    parts[#parts + 1] = string.format("%s %.1f,%.1f dir %d", g.ghost_name, g.position.x, g.position.y, g.direction)
    if g.ghost_type == "straight-rail" then rails[#rails + 1] = g end
  end
  for _, r in ipairs(t.surface.find_entities_filtered({ type = "straight-rail", area = cell(pos) })) do
    parts[#parts + 1] = string.format("straight-rail (built) %.1f,%.1f dir %d", r.position.x, r.position.y, r.direction)
    rails[#rails + 1] = r
  end
  add(t, "  in the cell: " .. (#parts > 0 and table.concat(parts, "; ") or "nothing"))
  table.sort(rails, function(a, b)
    if a.position.y ~= b.position.y then return a.position.y < b.position.y end
    return a.position.x < b.position.x
  end)
  local mid = rails[math.ceil(#rails / 2)]
  if not mid then return end
  local mp = { mid.position.x, mid.position.y }
  local can = t.surface.can_place_entity({ name = "entity-ghost", inner_name = READER, position = mp, force = t.force })
  add(t, string.format("  by hand on the middle rail %.1f,%.1f: can_place %s", mp[1], mp[2], tostring(can)))
  local ok, g = pcall(function()
    return t.surface.create_entity({ name = "entity-ghost", inner_name = READER, position = mp, force = t.force, raise_built = true })
  end)
  add(t, "  by hand: " .. (not ok and ("create failed: " .. tostring(g))
    or (g and g.valid) and string.format("ghost kept at %.1f,%.1f", g.position.x, g.position.y) or "ghost not kept"))
end

-- Revives the ghosts in the cell whose ghost_name is in names.
local function revive_in(t, pos, names)
  return revive(t, ghosts_in(t, pos), names)
end
local REST = { [READER] = true, ["ratio-combinator"] = true }

local function spilled(t, pos)
  return t.surface.count_entities_filtered({ name = "item-on-ground", position = pos, radius = 12 })
end

local function reader_report(t, label, pos)
  local list = t.surface.find_entities_filtered({ name = READER, position = pos, radius = 12 })
  if #list == 0 then
    add(t, label .. ": no reader built; items on the ground here " .. spilled(t, pos))
    return
  end
  for _, r in ipairs(list) do
    local registered = storage.wagon_readers and storage.wagon_readers[r.unit_number] ~= nil
    local wires = {}
    local con = r.get_wire_connector(W.circuit_red, false)
    for _, c in ipairs(con and con.connections or {}) do
      local o = c.target.owner
      wires[#wires + 1] = (o.name == "entity-ghost" and (o.ghost_name .. " ghost") or o.name)
    end
    add(t, string.format("%s: reader at %.1f,%.1f, registered %s, red wire to %s; items on the ground here %d",
      label, r.position.x, r.position.y, tostring(registered), #wires > 0 and table.concat(wires, ", ") or "nothing",
      spilled(t, pos)))
  end
end

local function clear_area(t)
  for _, e in ipairs(t.surface.find_entities_filtered({ area = t.area })) do
    if e.valid and NATURAL[e.type] then e.destroy() end
  end
  local water = {}
  for x = t.area[1][1], t.area[2][1] do
    for y = t.area[1][2], t.area[2][2] do
      local wet = false
      pcall(function() wet = t.surface.get_tile(x, y).collides_with("water_tile") end)
      if wet then water[#water + 1] = { name = "landfill", position = { x, y } } end
    end
  end
  if #water > 0 then t.surface.set_tiles(water) end
end

function M.start(player)
  if player.surface.platform then
    player.print("[Ratio] Run the wagon blueprint probe on a planet.")
    return
  end
  local t = { player = player, surface = player.surface, force = player.force, lines = {} }
  local bx = math.floor(player.position.x / 2) * 2 + 10
  local by = math.floor(player.position.y / 2) * 2
  t.area = { { bx - 4, by - 8 }, { bx + 200, by + 40 } }
  storage.wagonbp_area = { surface = t.surface.index, area = t.area }
  clear_area(t)
  add(t, "Ratio wagon reader blueprint probe, game tick " .. game.tick)

  -- The source: rails along y = by, the reader on the third rail, the combinator below.
  local x0, y0
  for _, dx in ipairs({ 0, 1 }) do
    for _, dy in ipairs({ 0, 1 }) do
      if not x0 and t.surface.can_place_entity({ name = "straight-rail", position = { bx + dx, by + dy }, direction = D.east, force = t.force }) then
        x0, y0 = bx + dx, by + dy
      end
    end
  end
  if not x0 then error("could not place a rail") end
  local rails = {}
  for k = 0, RAILS - 1 do
    rails[#rails + 1] = t.surface.create_entity({ name = "straight-rail", position = { x0 + 2 * k, y0 }, direction = D.east, force = t.force })
  end
  local rp = rails[3].position
  local reader = t.surface.create_entity({ name = READER, position = { rp.x, rp.y }, force = t.force, raise_built = true })
  if not (reader and reader.valid) then error("the source reader was refused at " .. rp.x .. "," .. rp.y) end
  local comb = t.surface.create_entity({ name = "ratio-combinator", position = { rp.x, rp.y + 4 }, direction = D.north, force = t.force, raise_built = true })
  local wired = reader.get_wire_connector(W.circuit_red, true).connect_to(comb.get_wire_connector(W.combinator_input_red, true), false)
  add(t, string.format("source: %d rails at y %.1f, reader at %.1f,%.1f, combinator below, red wire %s",
    RAILS, y0, reader.position.x, reader.position.y, tostring(wired)))

  t.inv = game.create_inventory(1)
  t.inv.insert({ name = "blueprint" })
  t.bp = t.inv[1]
  t.bp.create_blueprint({ surface = t.surface, force = t.force,
    area = { { x0 - 1, y0 - 2 }, { x0 + 2 * RAILS - 1, y0 + 6 } } })
  local names = {}
  for _, be in ipairs(t.bp.get_blueprint_entities() or {}) do names[#names + 1] = be.name end
  add(t, "blueprint entities: " .. table.concat(names, ", "))
  local wires = t.bp.get_blueprint_entities and t.bp.get_blueprint_entities()
  local nw = 0
  pcall(function() for _, be in ipairs(wires) do if be.wires then nw = nw + #be.wires end end end)
  pcall(function() if t.bp.get_blueprint_wires then nw = nw + #(t.bp.get_blueprint_wires() or {}) end end)
  add(t, "wires in the blueprint: " .. nw)
  add(t, "")

  local cx = x0 + RAILS - 1
  -- Each paste gets its own 30 x 30 cell, a row below the source.
  local function at(i) return { cx + 30 * (i - 1), y0 + 24 } end

  watch(t)
  local ok_all, err_all = pcall(function()
  -- Readers in the blueprint, and where the blueprint puts them.
  for _, be in ipairs(t.bp.get_blueprint_entities() or {}) do
    add(t, string.format("  in the blueprint: %s at %.1f,%.1f dir %s", be.name, be.position.x, be.position.y, tostring(be.direction)))
  end
  add(t, "")

  -- A. Empty ground.
  paste(t, "A. empty ground", at(1), D.north)

  -- B. Existing track: paste, build every rail in the cell, paste again.
  paste(t, "B. first paste (to lay the track)", at(2), D.north)
  add(t, "  rails built: " .. #revive_in(t, at(2), RAIL))
  paste(t, "B. onto existing track", at(2), D.north)

  -- C. Rotated, empty ground.
  paste(t, "C. rotated, empty ground", at(3), D.east)
  diagnose(t, at(3))

  -- D. Rotated, existing track.
  paste(t, "D. rotated first paste (to lay the track)", at(4), D.east)
  add(t, "  rails built: " .. #revive_in(t, at(4), RAIL))
  paste(t, "D. rotated, onto existing track", at(4), D.east)
  diagnose(t, at(4))

  -- E. Robots: the reader before its rail, on empty ground.
  paste(t, "E. empty ground, for the build order", at(5), D.north)
  local first = revive_in(t, at(5), { [READER] = true })
  add(t, "  reader built first: " .. #first)
  revive_in(t, at(5), RAIL)
  revive_in(t, at(5), { ["ratio-combinator"] = true })
  reader_report(t, "E. reader before rail", at(5))

  -- F. Robots: rails first, then the reader and the combinator, on empty ground.
  paste(t, "F. empty ground, for the build order", at(6), D.north)
  add(t, "  rails built first: " .. #revive_in(t, at(6), RAIL))
  revive_in(t, at(6), REST)
  reader_report(t, "F. rails first, then reader and combinator", at(6))
  end)
  t.restore()
  if not ok_all then add(t, "PROBE ERROR: " .. tostring(err_all)) end

  t.inv.destroy()
  helpers.write_file(FILE, table.concat(t.lines, "\n") .. "\n", false)
  player.print("[Ratio] Wagon blueprint probe done: script-output/" .. FILE .. ". /ratio-probe wagonbp clear removes it.")
end

function M.clear(player)
  local a = storage.wagonbp_area
  storage.wagonbp_area = nil
  if not a then
    player.print("[Ratio] Nothing to clear.")
    return
  end
  local s = game.surfaces[a.surface]
  local n = 0
  for _, e in ipairs(s and s.find_entities_filtered({ area = a.area }) or {}) do
    if e.valid and e.type ~= "character" and not NATURAL[e.type] then e.destroy(); n = n + 1 end
  end
  player.print("[Ratio] Removed " .. n .. " entities and ghosts from the probe area.")
end

return M
