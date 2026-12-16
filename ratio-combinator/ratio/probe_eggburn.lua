-- /ratio-probe eggburn: the egg burner's open questions (spec 17.4), on Gleba.
-- Three lanes, each a steel chest -> fast inserter -> heating tower, powered.
-- Every chest holds three full stacks of 20 eggs: slot 1 fresh (spoils in
-- 900 s), slot 2 stale (spoils in 120 s), slot 3 middle (spoils in 400 s).
--   Lane 1: spoil priority "spoiled-first", tower cold.
--   Lane 2: spoil priority "none", tower cold.
--   Lane 3: "spoiled-first", tower set to 999 C with nothing drawing its heat.
-- Logs, whenever a count changes: each chest's slots, what each inserter
-- holds, each tower's temperature, fuel slot and what it is burning; and
-- pentapods that hatch (removed at once). Also times a walk of a chest's
-- slots (spec 17.3). Runs 150 s, so the stale stacks reach their hatch time.
-- Writes script-output/ratio-probe-eggburn.txt. TEST SAVES ONLY.
local M = {}

local EGG = "pentapod-egg"
local HATCHLING = "big-wriggler-pentapod-premature"
local RUN = 60 * 150
local LOG_FILE = "ratio-probe-eggburn.txt"
local STACKS = { 900, 120, 400 } -- seconds to spoil, by slot

local function add(t, s) t.lines[#t.lines + 1] = string.format("[%6.2f s] ", (game.tick - t.t0) / 60) .. s end

local function stack_text(st)
  if not (st and st.valid_for_read) then return "-" end
  return string.format("%d %s (spoils in %.0f s)", st.count, st.name, (st.spoil_tick - game.tick) / 60)
end

local function inv_text(inv)
  if not inv then return "no inventory" end
  local parts = {}
  for i = 1, #inv do
    if inv[i].valid_for_read then parts[#parts + 1] = "slot " .. i .. ": " .. stack_text(inv[i]) end
  end
  return #parts > 0 and table.concat(parts, "; ") or "empty"
end

-- Counts only, for spotting changes (spoil times change every tick).
local function counts(s) return (s:gsub(" %(spoils in [^)]*%)", "")) end

local function lane_state(l)
  local parts = {}
  parts[#parts + 1] = "chest: " .. (l.chest.valid and inv_text(l.chest.get_inventory(defines.inventory.chest)) or "gone")
  parts[#parts + 1] = "hand: " .. (l.inserter.valid and stack_text(l.inserter.held_stack) or "gone")
  if l.tower.valid then
    local burner = l.tower.burner
    parts[#parts + 1] = string.format("tower %.0f C", l.tower.temperature)
    parts[#parts + 1] = "fuel: " .. inv_text(burner and burner.inventory)
    parts[#parts + 1] = "burning: " .. ((burner and burner.currently_burning) and (burner.currently_burning.name.name or tostring(burner.currently_burning.name)) or "nothing")
  end
  return table.concat(parts, " | ")
end

local function place(t, s, name, pos, extra)
  local spec = { name = name, position = pos, force = t.force, create_build_effect_smoke = false }
  for k, v in pairs(extra or {}) do spec[k] = v end
  local e = s.create_entity(spec)
  if not e then error("could not place " .. name .. " at " .. pos[1] .. ", " .. pos[2]) end
  t.ents[#t.ents + 1] = e
  return e
end

-- Points the inserter at the target: the direction whose drop position is nearest.
local function aim(ins, target)
  local function dist(p) return (p.x - target.position.x) ^ 2 + (p.y - target.position.y) ^ 2 end
  local best_dir, best = defines.direction.north, math.huge
  for _, dir in ipairs({ defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west }) do
    ins.direction = dir
    local d = dist(ins.drop_position)
    if d < best then best_dir, best = dir, d end
  end
  ins.direction = best_dir
end

-- Puts the player's character on Gleba, creating the surface if needed (test
-- saves: it unlocks Gleba for the force). Returns false if it can't.
local function go_to_gleba(player)
  local planet = game.planets["gleba"]
  if not planet then return false, "there is no planet called gleba" end
  local s = planet.surface or planet.create_surface()
  s.request_to_generate_chunks({ 0, 0 }, 4)
  s.force_generate_chunk_requests()
  pcall(function() player.force.unlock_space_location("gleba") end)
  pcall(function() player.force.chart(s, { { -96, -96 }, { 96, 96 } }) end)
  if player.controller_type == defines.controllers.remote then pcall(function() player.exit_remote_view() end) end
  if not player.character then return false, "you have no character to move (leave the editor or remote view)" end
  local pos = s.find_non_colliding_position("character", { 0, 0 }, 100, 0.5)
  if not pos then return false, "no free spot near Gleba's centre" end
  if not player.teleport(pos, s) then return false, "the teleport failed" end
  return true
end

function M.start(player)
  local running = storage.eggburn_probe
  if running then
    player.print(string.format("[Ratio] The egg burner probe is already running: %.0f of %.0f s%s.",
      (game.tick - running.t0) / 60, RUN / 60, running.error and (", error: " .. running.error) or ""))
    return
  end
  if player.surface.name ~= "gleba" then
    -- Pentapods die anywhere else, so the probe runs on Gleba.
    local ok, why = go_to_gleba(player)
    if not ok then
      player.print("[Ratio] The egg burner probe runs on Gleba, and moving you there failed: " .. why .. ".")
      return
    end
    player.print("[Ratio] Moved you to Gleba.")
  end
  local s = player.surface
  local ox, oy = math.floor(player.position.x) + 6, math.floor(player.position.y) - 6
  local t = { player_index = player.index, force = player.force, t0 = game.tick, lines = {}, ents = {}, lanes = {}, last = {}, hatched = 0 }
  t.lines[1] = "Ratio egg burner probe, game tick " .. game.tick .. ", on " .. s.name
  storage.eggburn_probe = t
  storage.eggburn_ents = t.ents -- kept after the run, for clear

  -- Ground: clear plants and rocks, pave with concrete.
  local area = { { ox - 8, oy - 3 }, { ox + 8, oy + 15 } }
  for _, e in ipairs(s.find_entities_filtered({ area = area })) do
    if e.valid and (e.type == "tree" or e.type == "simple-entity" or e.type == "cliff" or e.type == "plant") then e.destroy() end
  end
  local tiles = {}
  for x = ox - 8, ox + 8 do
    for y = oy - 3, oy + 15 do tiles[#tiles + 1] = { name = "concrete", position = { x, y } } end
  end
  s.set_tiles(tiles)

  local ok, err = pcall(function()
    place(t, s, "substation", { ox - 3, oy + 6 })
    local eei = place(t, s, "electric-energy-interface", { ox - 5, oy + 9 })
    eei.electric_buffer_size = 1e10
    eei.power_production = 1e8
    for i, cfg in ipairs({
      { label = "lane 1 (spoiled-first, cold tower)", priority = "spoiled-first", temp = nil },
      { label = "lane 2 (none, cold tower)", priority = "none", temp = nil },
      { label = "lane 3 (spoiled-first, tower at 999 C)", priority = "spoiled-first", temp = 999 },
    }) do
      local y = oy + (i - 1) * 5 + 0.5
      local chest = place(t, s, "steel-chest", { ox + 0.5, y })
      local inv = chest.get_inventory(defines.inventory.chest)
      for slot, secs in ipairs(STACKS) do
        inv[slot].set_stack({ name = EGG, count = 20 })
        inv[slot].spoil_tick = game.tick + secs * 60
      end
      local tower = place(t, s, "heating-tower", { ox + 3.5, y })
      if cfg.temp then tower.temperature = cfg.temp end
      local ins = place(t, s, "fast-inserter", { ox + 1.5, y })
      aim(ins, tower)
      ins.inserter_spoil_priority = cfg.priority
      local l = { label = cfg.label, chest = chest, inserter = ins, tower = tower }
      t.lanes[i] = l
      add(t, l.label .. ": inserter drops into " .. tostring(ins.drop_target and ins.drop_target.name) ..
        ", picks from " .. tostring(ins.pickup_target and ins.pickup_target.name) ..
        ", spoil priority " .. tostring(ins.inserter_spoil_priority))
      add(t, l.label .. " at the start: " .. lane_state(l))
      t.last[i] = counts(lane_state(l))
    end
  end)
  if not ok then add(t, "SETUP FAILED: " .. tostring(err)) end

  -- 17.3: the cost of walking one chest's slots and reading spoil_tick.
  pcall(function()
    local inv = t.lanes[1].chest.get_inventory(defines.inventory.chest)
    local prof = helpers.create_profiler()
    local n = 0
    for _ = 1, 100 do
      for i = 1, #inv do
        local st = inv[i]
        if st.valid_for_read and st.spoil_tick > 0 then n = n + st.count end
      end
    end
    prof.stop()
    prof.divide(100)
    t.prof = prof
    t.prof_text = "walk of a " .. #inv .. "-slot steel chest (3 stacks), reading spoil_tick, average of 100: "
  end)

  player.print("[Ratio] Egg burner probe running for " .. (RUN / 60) .. " s to your right. Pentapods that hatch are removed at once. Keep the game unpaused.")
end

local function finish(t)
  for i, l in ipairs(t.lanes) do add(t, l.label .. " at the end: " .. lane_state(l)) end
  add(t, "pentapods hatched in all: " .. t.hatched)
  log("\n" .. table.concat(t.lines, "\n"))
  local ok = pcall(function() helpers.write_file(LOG_FILE, table.concat(t.lines, "\n") .. "\n", false) end)
  -- The profiler is a localised string, written on its own line.
  if t.prof then pcall(function() helpers.write_file(LOG_FILE, { "", t.prof_text, t.prof, "\n" }, true) end) end
  storage.eggburn_probe = nil
  local player = game.get_player(t.player_index)
  if player then
    player.print("[Ratio] Egg burner probe done: " .. (ok and ("script-output/" .. LOG_FILE) or "failed to write") ..
      ". /ratio-probe eggburn clear removes it.")
  end
end

local tick_body

-- Reports the first error of the run in chat and the game log, and still
-- finishes on time, so a fault can't stop the probe silently.
function M.tick()
  local t = storage.eggburn_probe
  if not t then return end
  local ok, err = pcall(tick_body, t)
  if not ok and not t.error then
    t.error = tostring(err)
    add(t, "TICK ERROR: " .. t.error)
    log("[ratio] egg burner probe: " .. t.error)
    local player = game.get_player(t.player_index)
    if player then player.print("[Ratio] Egg burner probe error (it keeps running): " .. t.error) end
  end
  if storage.eggburn_probe and game.tick - t.t0 >= RUN then finish(t) end
end

tick_body = function(t)
  local first = t.lanes[1] and t.lanes[1].chest
  if first and first.valid then
    local found = first.surface.find_entities_filtered({ name = HATCHLING, position = first.position, radius = 30 })
    if #found > 0 then
      t.hatched = t.hatched + #found
      local where = {}
      for _, e in ipairs(found) do
        where[#where + 1] = string.format("(%.0f, %.0f)", e.position.x, e.position.y)
        e.destroy()
      end
      add(t, #found .. " pentapod(s) hatched this tick at " .. table.concat(where, " ") .. " (removed)")
    end
  end
  for i, l in ipairs(t.lanes) do
    local now = lane_state(l)
    local c = counts(now):gsub("tower %d+ C", "tower")
    if c ~= t.last[i] then add(t, l.label .. ": " .. now) end
    t.last[i] = c
  end
  -- The temperatures, every 10 s.
  if (game.tick - t.t0) % 600 == 0 then
    local temps = {}
    for _, l in ipairs(t.lanes) do temps[#temps + 1] = l.tower.valid and string.format("%.0f C", l.tower.temperature) or "-" end
    add(t, "tower temperatures: " .. table.concat(temps, ", "))
  end
end

-- Removes only the buildings the probe placed.
function M.clear(player)
  storage.eggburn_probe = nil
  local n = 0
  for _, e in ipairs(storage.eggburn_ents or {}) do
    if e.valid then
      e.destroy()
      n = n + 1
    end
  end
  storage.eggburn_ents = nil
  player.print("[Ratio] Removed " .. n .. " egg burner probe buildings. The concrete stays.")
end

return M
