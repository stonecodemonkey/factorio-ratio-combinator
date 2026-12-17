-- /ratio-probe wirereads: what a wall's Read sensor (signal G) and a lab's
-- Read technology level (signal L) actually send, for Appendix B. Builds:
--   a stone wall line with a gate in it, the wall beside the gate set to
--   Read sensor, red-wired to a constant combinator;
--   a powered lab stocked with every science pack, set to read, red-wired to
--   another constant combinator.
-- Then, for 40 s, logs every change of the wires' signals, the gate's state
-- and the force's research, while it:
--   1 s:  asks the gate to open by script (request_to_open, 2 s)
--   10 s: starts an ordinary technology (no level in its name)
--   20 s: starts a levelled one (mining productivity 3, or the next level)
--   30 s: cancels the research
-- Walk through the gate yourself during the run to see what a player does.
-- Writes script-output/ratio-probe-wirereads.txt. TEST SAVES ONLY.
local M = {}

local FILE = "ratio-probe-wirereads.txt"
local W = defines.wire_connector_id
local D = defines.direction
local RUN = 40 * 60
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true, plant = true }
local PACKS = { "automation-science-pack", "logistic-science-pack", "military-science-pack", "chemical-science-pack",
  "production-science-pack", "utility-science-pack", "space-science-pack", "metallurgic-science-pack",
  "agricultural-science-pack", "electromagnetic-science-pack", "cryogenic-science-pack", "promethium-science-pack" }

local function add(t, s) t.lines[#t.lines + 1] = string.format("[%5.2f s] ", (game.tick - t.t0) / 60) .. s end

local function signals(ent)
  if not (ent and ent.valid) then return "gone" end
  local net = ent.get_circuit_network(W.circuit_red)
  if not net then return "no network" end
  local parts = {}
  for _, s in ipairs(net.signals or {}) do
    parts[#parts + 1] = (s.signal.name or "?") .. "=" .. s.count
  end
  table.sort(parts)
  return #parts > 0 and table.concat(parts, " ") or "nothing"
end

local function research(t)
  local r = t.force.current_research
  if not r then return "none" end
  return string.format("%s (level %d, progress %.3f)", r.name, r.level, t.force.research_progress or 0)
end

local function gate_state(g)
  if not (g and g.valid) then return "gone" end
  local ok, s = pcall(function()
    return (g.is_opened() and "open") or (g.is_opening() and "opening") or (g.is_closing() and "closing") or "closed"
  end)
  return ok and s or ("? " .. tostring(s))
end

local function place(t, spec)
  spec.force = spec.force or t.force
  local e = t.surface.create_entity(spec)
  if not e then error("could not place " .. spec.name .. " at " .. spec.position[1] .. "," .. spec.position[2]) end
  t.ents[#t.ents + 1] = e
  return e
end

-- Sets every boolean read_* field of a control behavior to true; returns what it set.
local function switch_reads(cb)
  local set = {}
  local help = ""
  pcall(function() help = cb.help() end)
  for name in help:gmatch("(read_[%w_]+)") do
    if not set[name] then
      local ok = pcall(function() if type(cb[name]) == "boolean" then cb[name] = true end end)
      set[name] = ok and tostring(cb[name]) or "not settable"
    end
  end
  local out = {}
  for k, v in pairs(set) do out[#out + 1] = k .. "=" .. v end
  table.sort(out)
  return #out > 0 and table.concat(out, ", ") or "no read_ fields"
end

-- An unresearched technology the lab can take: plain (no level in its name)
-- or levelled.
local function pick(t, levelled)
  local best
  for name, tech in pairs(t.force.technologies) do
    if tech.enabled and not tech.researched then
      local has_level = name:match("%-%d+$") ~= nil
      local packs = 0
      pcall(function() packs = #tech.research_unit_ingredients end)
      if has_level == levelled and packs > 0 then
        local ready = true
        for _, pre in pairs(tech.prerequisites) do if not pre.researched then ready = false end end
        if ready and (not best or name < best.name) then best = tech end
      end
    end
  end
  -- Mining productivity 3 is the infinite one; research its prerequisites
  -- (a test save) so it can start.
  local mp = levelled and t.force.technologies["mining-productivity-3"]
  if mp and not mp.researched then
    for _, name in ipairs({ "mining-productivity-1", "mining-productivity-2" }) do
      local pre = t.force.technologies[name]
      if pre then for _, p in pairs(pre.prerequisites) do p.researched = true end; pre.researched = true end
    end
    for _, p in pairs(mp.prerequisites) do p.researched = true end
    best = mp
  end
  return best
end

function M.start(player)
  if storage.wirereads_probe then
    player.print("[Ratio] The wire reads probe is already running.")
    return
  end
  if player.surface.platform then
    player.print("[Ratio] Run the wire reads probe on a planet.")
    return
  end
  local t = { player_index = player.index, surface = player.surface, force = player.force, t0 = game.tick,
    lines = {}, ents = {}, last = {} }
  local bx, by = math.floor(player.position.x) + 6, math.floor(player.position.y) - 6
  t.area = { { bx - 2, by - 4 }, { bx + 24, by + 14 } }
  for _, e in ipairs(t.surface.find_entities_filtered({ area = t.area })) do
    if e.valid and NATURAL[e.type] then e.destroy() end
  end
  add(t, "Ratio wire reads probe (wall sensor, lab technology level)")

  -- The wall line runs east-west; the gate in it lets you walk north-south.
  for dx = 0, 6 do
    if dx == 3 then
      t.gate = place(t, { name = "gate", position = { bx + dx + 0.5, by + 0.5 }, direction = D.east })
    else
      local w = place(t, { name = "stone-wall", position = { bx + dx + 0.5, by + 0.5 } })
      if dx == 2 then t.wall = w end
    end
  end
  -- A wired wall controls its gate ("Open gate") by default, which keeps the
  -- gate shut for players; switch that off and Read sensor on.
  local cb = t.wall.get_or_create_control_behavior()
  local ok_w, err_w = pcall(function() cb.open_gate = false; cb.read_sensor = true end)
  add(t, string.format("wall control behavior: open_gate %s, read_sensor %s, output_signal %s%s",
    tostring(cb.open_gate), tostring(cb.read_sensor), cb.output_signal and cb.output_signal.name or "none",
    ok_w and "" or (" (set failed: " .. tostring(err_w) .. ")")))
  -- West of the wall line, clear of the walk through the gate.
  t.wall_cc = place(t, { name = "constant-combinator", position = { bx - 1.5, by + 0.5 } })
  add(t, "wall wired: " .. tostring(t.wall.get_wire_connector(W.circuit_red, true)
    .connect_to(t.wall_cc.get_wire_connector(W.circuit_red, true), false)))

  -- The lab, powered by an energy interface, with every pack.
  t.lab = place(t, { name = "lab", position = { bx + 14.5, by + 4.5 } })
  local eei = place(t, { name = "electric-energy-interface", position = { bx + 19, by + 4 } })
  pcall(function() eei.power_production = 10e6 / 60; eei.electric_buffer_size = 10e6 end)
  place(t, { name = "medium-electric-pole", position = { bx + 17.5, by + 6.5 } })
  local inv = t.lab.get_inventory(defines.inventory.lab_input)
  local stocked = {}
  for _, p in ipairs(PACKS) do
    local n = 0
    pcall(function() n = inv.insert({ name = p, count = 200 }) end)
    if n > 0 then stocked[#stocked + 1] = p end
  end
  add(t, "lab stocked with " .. #stocked .. " kinds of science pack")
  local lcb = t.lab.get_or_create_control_behavior()
  local ok_l, err_l = pcall(function() lcb.read_technology_level = true end)
  add(t, string.format("lab control behavior: read_technology_level %s, technology_level_signal %s, read_contents %s, read_research_cost %s%s",
    tostring(lcb.read_technology_level), lcb.technology_level_signal and lcb.technology_level_signal.name or "none",
    tostring(lcb.read_contents), tostring(lcb.read_research_cost), ok_l and "" or (" (set failed: " .. tostring(err_l) .. ")")))
  t.lab_cc = place(t, { name = "constant-combinator", position = { bx + 14.5, by + 8.5 } })
  add(t, "lab wired: " .. tostring(t.lab.get_wire_connector(W.circuit_red, true)
    .connect_to(t.lab_cc.get_wire_connector(W.circuit_red, true), false)))

  t.plain = pick(t, false)
  t.levelled = pick(t, true)
  add(t, "plain technology: " .. (t.plain and (t.plain.name .. ", level " .. t.plain.level) or "none left"))
  add(t, "levelled technology: " .. (t.levelled and (t.levelled.name .. ", level " .. t.levelled.level) or "none left"))
  pcall(function() t.force.cancel_current_research() end)
  add(t, "research at the start: " .. research(t))

  storage.wirereads_probe = t
  storage.wirereads_area = { surface = t.surface.index, area = t.area }
  player.print("[Ratio] Wire reads probe running for 40 s. Walk through the gate (north of you) during it if you can.")
end

local function watch(t)
  local now = {
    wall = signals(t.wall), gate = gate_state(t.gate), lab = signals(t.lab), research = research(t),
    lab_status = t.lab.valid and t.lab.status or -1,
  }
  for _, k in ipairs({ "wall", "gate", "lab", "research", "lab_status" }) do
    if now[k] ~= t.last[k] then
      local v = now[k]
      if k == "lab_status" then
        for name, n in pairs(defines.entity_status) do if n == v then v = name end end
      end
      add(t, k .. ": " .. tostring(v))
      t.last[k] = now[k]
    end
  end
end

function M.tick()
  local t = storage.wirereads_probe
  if not t then return end
  local dt = game.tick - t.t0
  if dt == 60 then
    local ok, err = pcall(function() t.gate.request_to_open(t.force, 120) end)
    add(t, "asked the gate to open for 2 s: " .. (ok and "ok" or tostring(err)))
  elseif dt == 600 and t.plain then
    local ok, r = pcall(function() t.force.research_queue = { t.plain.name }; return research(t) end)
    add(t, "start " .. t.plain.name .. ": " .. tostring(r))
  elseif dt == 1200 and t.levelled then
    pcall(function() t.force.cancel_current_research() end)
    local ok, r = pcall(function() t.force.research_queue = { t.levelled.name }; return research(t) end)
    add(t, "start " .. t.levelled.name .. " (level " .. t.levelled.level .. "): " .. tostring(r))
  elseif dt == 1800 then
    pcall(function() t.force.research_queue = {} end)
    add(t, "cancelled the research")
  end
  if dt % 2 == 0 then watch(t) end
  if dt >= RUN then
    storage.wirereads_probe = nil
    helpers.write_file(FILE, table.concat(t.lines, "\n") .. "\n", false)
    local player = game.get_player(t.player_index)
    if player then player.print("[Ratio] Wire reads probe done: script-output/" .. FILE .. ". /ratio-probe wirereads clear removes it.") end
  end
end

function M.clear(player)
  storage.wirereads_probe = nil
  local a = storage.wirereads_area
  storage.wirereads_area = nil
  local n = 0
  local s = a and game.surfaces[a.surface]
  for _, e in ipairs(s and s.find_entities_filtered({ area = a.area }) or {}) do
    if e.valid and e.type ~= "character" and not NATURAL[e.type] then e.destroy(); n = n + 1 end
  end
  player.print("[Ratio] Removed " .. n .. " probe entities.")
end

return M
