-- /ratio-scene unload: even train unloading (spec 18, the wagon reader),
-- against the same station without Ratio. Six stations, one above the other:
--   1 vanilla, equal loads (2,000 iron plates in each wagon)
--   2 Ratio (scene_scripts.unload: within a margin of the fullest), equal loads
--   3 Ratio, staggered margins (scene_scripts.unload_staggered), equal loads
--   4-6 the same with uneven loads (2,000 / 1,000 / 2,000 / 500, front to back)
-- Each station: a locomotive and four cargo wagons standing still (manual
-- mode) on a straight track, six bulk inserters along each wagon's north side
-- dropping onto one turbo belt that runs east, past the locomotive, so the
-- rear wagon is upstream. The script empties the belt's last piece every
-- tick and counts the items. On the Ratio stations each wagon has a wagon
-- reader under it and a Ratio combinator (scene_scripts.unload) above the
-- belt, wired to the reader (red input), to its inserters (red output,
-- enable U > 0) and to the other combinators (green).
-- Logs each wagon's contents every 10 s, when each wagon and each train ran
-- empty, and the belt's rate, to script-output/ratio-scene-unload.txt.
-- Powered by an electric energy interface and substations. TEST SAVES ONLY.
local entity = require("ratio/entity")
local scripts = require("ratio/scene_scripts")
local wagon_reader = require("ratio/wagon_reader")

local M = {}

local LABELS = {}
local LABEL_PATTERN = "^%d%. .*loads$"

local W = defines.wire_connector_id
local D = defines.direction
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true, plant = true }
local KEEP = { character = true, resource = true }
local LOG_FILE = "ratio-scene-unload.txt"
local WIDTH, ROW = 52, 15
local TIMEOUT = 60 * 60 * 8
local ITEM = "iron-plate"
local EQUAL = { 2000, 2000, 2000, 2000 }
local UNEVEN = { 2000, 1000, 2000, 500 }
local CASES = {
  { load = EQUAL, what = "vanilla, equal loads" },
  { ratio = "unload", load = EQUAL, what = "Ratio, equal loads" },
  { ratio = "unload_staggered", load = EQUAL, what = "Ratio staggered, equal loads" },
  { load = UNEVEN, what = "vanilla, uneven loads" },
  { ratio = "unload", load = UNEVEN, what = "Ratio, uneven loads" },
  { ratio = "unload_staggered", load = UNEVEN, what = "Ratio staggered, uneven loads" },
}

local function note(t, s) t.notes[#t.notes + 1] = s end

local function place(t, spec)
  spec.force = spec.force or t.force
  spec.create_build_effect_smoke = false
  local e = t.surface.create_entity(spec)
  if not e then error("could not place " .. spec.name .. " at " .. spec.position[1] .. ", " .. spec.position[2]) end
  t.ents[#t.ents + 1] = e
  return e
end

local function wire(t, a, a_id, c, c_id, what)
  local ok = pcall(function()
    if not a.get_wire_connector(a_id, true).connect_to(c.get_wire_connector(c_id, true), false, defines.wire_origin.player) then
      error("refused")
    end
  end)
  if not ok then note(t, "could not wire " .. what) end
end

local function copper(a, c)
  pcall(function()
    local p, q = a.get_wire_connector(W.pole_copper, true), c.get_wire_connector(W.pole_copper, true)
    if not p.is_connected_to(q) then p.connect_to(q, false) end
  end)
end

local function ground(surface, area)
  for _, e in ipairs(surface.find_entities_filtered({ area = area })) do
    if NATURAL[e.type] and e.valid then e.destroy() end
  end
  surface.destroy_decoratives({ area = area })
  local water, tiles = {}, {}
  for x = area[1][1], area[2][1] - 1 do
    for y = area[1][2], area[2][2] - 1 do
      local is_water = false
      pcall(function() is_water = surface.get_tile(x, y).collides_with("water_tile") end)
      if is_water then water[#water + 1] = { name = "landfill", position = { x, y } } end
      tiles[#tiles + 1] = { name = "concrete", position = { x, y } }
    end
  end
  if #water > 0 then surface.set_tiles(water) end
  surface.set_tiles(tiles)
end

-- A bulk inserter at (x, y) taking from the wagon to its south and dropping
-- onto the belt to its north: the facing is the one whose drop position is
-- on the belt row.
local function unloader(t, x, y, belt_y)
  local e = place(t, { name = "bulk-inserter", position = { x, y }, direction = D.north })
  local best, best_d = D.north, math.huge
  for _, dir in ipairs({ D.north, D.east, D.south, D.west }) do
    e.direction = dir
    local d = math.abs(e.drop_position.y - belt_y) + math.abs(e.drop_position.x - x)
    if d < best_d then best, best_d = dir, d end
  end
  e.direction = best
  return e
end

local function enable_on_u(t, e)
  local ok, err = pcall(function()
    local cb = e.get_or_create_control_behavior()
    cb.circuit_enable_disable = true
    cb.circuit_condition = { first_signal = { type = "virtual", name = "signal-U" }, comparator = ">", constant = 0 }
  end)
  if not ok then note(t, "inserter: could not set the enable condition: " .. tostring(err)) end
end

-- One station with its top-left corner at (ox, oy).
local function station(t, ci, case, ox, oy)
  local st = { case = case, n = ci, wagons = {}, empty_at = {}, out = 0, window = {}, combis = {} }
  -- Rails: find the grid parity, then a straight track 23 pieces long.
  local x0, y0
  for _, dx in ipairs({ 2, 3 }) do
    for _, dy in ipairs({ 0, 1 }) do
      if not x0 and t.surface.can_place_entity({ name = "straight-rail", position = { ox + dx + 20, oy + 9 + dy }, direction = D.east, force = t.force }) then
        x0, y0 = ox + dx, oy + 9 + dy
      end
    end
  end
  if not x0 then error("could not place a rail") end
  for k = 0, 22 do place(t, { name = "straight-rail", position = { x0 + 2 * k, y0 }, direction = D.east }) end
  local lx = x0 + 36
  local loco = place(t, { name = "locomotive", position = { lx, y0 }, direction = D.east })
  for i = 1, 4 do
    local w = place(t, { name = "cargo-wagon", position = { lx - 7 * i, y0 }, direction = D.east })
    local inv = w.get_inventory(defines.inventory.cargo_wagon)
    local got = inv.insert({ name = ITEM, count = case.load[i] })
    if got < case.load[i] then note(t, case.what .. ": wagon " .. i .. " took only " .. got) end
    st.wagons[i] = w
  end
  st.train = loco.train
  pcall(function() st.train.manual_mode = true end)
  if #st.train.carriages ~= 5 then note(t, case.what .. ": the train has " .. #st.train.carriages .. " carriages, not 5") end
  local cy = loco.position.y
  -- A stop in front of the locomotive, on the right of the direction of travel.
  pcall(function()
    local stop = t.surface.create_entity({ name = "train-stop", position = { lx + 4, cy + 2 }, direction = D.east, force = t.force })
    if stop then
      stop.backer_name = "Unload " .. ci
      t.ents[#t.ents + 1] = stop
    end
  end)

  -- The belt along the north side, east to past the locomotive.
  local belt_y = cy - 2.5
  local first, last = math.floor(lx - 7 * 4 - 4), math.floor(lx + 6)
  for x = first, last do
    local b = place(t, { name = "turbo-transport-belt", position = { x + 0.5, belt_y }, direction = D.east })
    if x == last then st.belt_end = b end
  end

  -- Six bulk inserters per wagon, a reader and a combinator on the Ratio stations.
  local prev_combi
  for i, w in ipairs(st.wagons) do
    local wx = w.position.x
    local ins = {}
    for k = 0, 5 do
      ins[#ins + 1] = unloader(t, wx - 2.5 + k, cy - 1.5, belt_y)
    end
    if case.ratio then
      local plate = t.surface.create_entity({ name = wagon_reader.NAME, position = { wx, cy }, force = t.force, raise_built = true })
      if not (plate and plate.valid) then
        note(t, case.what .. ": the wagon reader under wagon " .. i .. " was refused")
      else
        t.ents[#t.ents + 1] = plate
      end
      local r = place(t, { name = entity.HOST, position = { wx + 0.5, cy - 5 }, direction = D.north })
      entity.register(r, scripts[case.ratio])
      st.combis[i] = r
      if plate and plate.valid then wire(t, plate, W.circuit_red, r, W.combinator_input_red, "the reader to combinator " .. i) end
      wire(t, r, W.combinator_output_green, r, W.combinator_input_green, "combinator " .. i .. "'s green output to its input")
      if prev_combi then wire(t, prev_combi, W.combinator_output_green, r, W.combinator_output_green, "the combinators' green wire") end
      prev_combi = r
      local prev = r
      local prev_id = W.combinator_output_red
      for _, e in ipairs(ins) do
        enable_on_u(t, e)
        wire(t, prev, prev_id, e, W.circuit_red, "combinator " .. i .. " to its inserters")
        prev, prev_id = e, W.circuit_red
      end
    end
  end

  -- Power: substations below the track, fed by an energy interface.
  local subs = {}
  for k, x in ipairs({ ox + 9, ox + 27, ox + 45 }) do
    local ok, s = pcall(place, t, { name = "substation", position = { x, cy + 4 } })
    if ok then subs[#subs + 1] = s else note(t, case.what .. ": substation " .. k .. ": " .. tostring(s)) end
  end
  for k = 2, #subs do copper(subs[k - 1], subs[k]) end
  if t.last_sub and subs[1] then copper(t.last_sub, subs[1]) end
  t.last_sub = subs[1]
  if ci == 1 then
    local eei = place(t, { name = "electric-energy-interface", position = { ox + 3, cy + 4 } })
    pcall(function()
      eei.electric_buffer_size = 1e12
      eei.power_production = 1e9
    end)
  end
  pcall(function()
    rendering.draw_text({ text = ci .. ". " .. case.what, surface = t.surface, target = { ox + 1, cy - 7.5 },
      color = { 1, 1, 1 }, scale = 2, alignment = "left" })
  end)
  return st
end

local function contents(w)
  local inv = w.valid and w.get_inventory(defines.inventory.cargo_wagon)
  return inv and inv.get_item_count() or 0
end

function M.exists() return storage.unload_scene ~= nil end

function M.build(player)
  if storage.unload_scene then
    player.print("[Ratio] An unload scene already exists. Run /ratio-scene clear first.")
    return
  end
  if player.surface.platform then
    player.print("[Ratio] Build scenes on a planet, not on a space platform.")
    return
  end
  local h = #CASES * ROW + 2
  local o = { x = math.floor(player.position.x) + 4, y = math.floor(player.position.y) - math.floor(h / 2) }
  local area = { { o.x, o.y }, { o.x + WIDTH, o.y + h } }
  local blocking = 0
  for _, e in ipairs(player.surface.find_entities_filtered({ area = area })) do
    if not (NATURAL[e.type] or KEEP[e.type]) then blocking = blocking + 1 end
  end
  if blocking > 0 then
    player.print("[Ratio] " .. blocking .. " built entities are in the " .. WIDTH .. " x " .. h ..
      " area to your right. Move somewhere clear and try again.")
    return
  end
  ground(player.surface, area)
  local t = { player_index = player.index, t0 = game.tick, ents = {}, notes = {}, stations = {}, lines = {},
    surface = player.surface, force = player.force }
  storage.unload_scene = t
  for ci, case in ipairs(CASES) do
    local ok, st = pcall(station, t, ci, case, o.x, o.y + 1 + (ci - 1) * ROW)
    if ok then
      t.stations[ci] = st
    else
      note(t, case.what .. ": stopped: " .. tostring(st))
    end
  end
  local f = player.force
  t.lines[#t.lines + 1] = string.format("Ratio unload scene, tick %d. Force bonuses: bulk inserter capacity %s, inserter stack size %s, belt stack size %s",
    game.tick, tostring(f.bulk_inserter_capacity_bonus), tostring(f.inserter_stack_size_bonus), tostring(f.belt_stack_size_bonus))
  pcall(function() player.game_view_settings.show_entity_info = true end)
  player.print("[Ratio] Unload scene built to your right: six stations (vanilla and two Ratio rules, equal and uneven loads). " ..
    "It logs until every train is empty, then writes script-output/" .. LOG_FILE .. ".")
  if #t.notes > 0 then player.print("[Ratio] " .. #t.notes .. " problems: " .. t.notes[1]) end
end

local function secs(t) return (game.tick - t.t0) / 60 end

local function sample(t)
  local parts = {}
  for _, st in ipairs(t.stations) do
    local c = {}
    for i, w in ipairs(st.wagons) do c[i] = contents(w) end
    parts[#parts + 1] = string.format("%d: %s (out %d)", st.n, table.concat(c, "/"), st.out)
  end
  t.lines[#t.lines + 1] = string.format("[%5.0f s] wagons front to back  %s", secs(t), table.concat(parts, " | "))
end

local function write(t)
  local lines = {}
  for _, l in ipairs(t.lines) do lines[#lines + 1] = l end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Summary (seconds from the build):"
  for _, st in ipairs(t.stations) do
    local total = 0
    for _, v in ipairs(st.case.load) do total = total + v end
    local e = {}
    for i = 1, 4 do e[i] = st.empty_at[i] and string.format("%.0f", st.empty_at[i]) or "-" end
    local done = st.done_at
    lines[#lines + 1] = string.format("  %d. %-30s %5d items; wagons empty at %s; train empty at %s; average %.1f/s; " ..
      "the last wagon ran alone for %s s; biggest gap between wagons after 60 s: %d items",
      st.n, st.case.what, total, table.concat(e, " / "), done and string.format("%.0f s", done) or "not yet",
      done and total / done or 0, (done and st.first_empty) and string.format("%.0f", done - st.first_empty) or "-",
      st.max_gap or 0)
  end
  if #t.notes > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Notes:"
    for _, n in ipairs(t.notes) do lines[#lines + 1] = "  " .. n end
  end
  pcall(function() helpers.write_file(LOG_FILE, table.concat(lines, "\n") .. "\n", false) end)
end

local function tick_body(t)
  local all_done = true
  for _, st in ipairs(t.stations) do
    local b = st.belt_end
    if b and b.valid then
      for line_i = 1, 2 do
        local line = b.get_transport_line(line_i)
        st.out = st.out + line.get_item_count()
        line.clear()
      end
    end
    if game.tick % 60 == 0 then
      local c, left = {}, 0
      for i, w in ipairs(st.wagons) do
        c[i] = contents(w)
        left = left + c[i]
        if c[i] == 0 and not st.empty_at[i] then
          st.empty_at[i] = secs(t)
          st.first_empty = st.first_empty or secs(t)
        end
      end
      if secs(t) >= 60 and left > 0 then
        local gap = math.max(c[1], c[2], c[3], c[4]) - math.min(c[1], c[2], c[3], c[4])
        st.max_gap = math.max(st.max_gap or 0, gap)
      end
      if left == 0 and not st.done_at then st.done_at = secs(t) end
    end
    if not st.done_at then all_done = false end
  end
  if game.tick % 600 == 0 then sample(t) end
  if (all_done or game.tick - t.t0 > TIMEOUT) and not t.done then
    t.done = true
    if not all_done then note(t, "TIMEOUT after " .. (TIMEOUT / 3600) .. " min") end
    sample(t)
    write(t)
    local player = game.get_player(t.player_index)
    if player then player.print("[Ratio] Unload scene done: script-output/" .. LOG_FILE .. ". /ratio-scene clear removes it.") end
  elseif game.tick % 600 == 0 then
    write(t)
  end
end

function M.tick()
  local t = storage.unload_scene
  if not t or t.done then return end
  local ok, err = pcall(tick_body, t)
  if not ok then
    t.done = true
    note(t, "tick error: " .. tostring(err))
    write(t)
    local player = game.get_player(t.player_index)
    if player then player.print("[Ratio] Unload scene error: " .. tostring(err)) end
  end
end

-- Labels this scene draws; clear also removes ones an older clear left behind.
local function is_label(text)
  return type(text) == "string" and (LABELS[text] or text:match(LABEL_PATTERN)) ~= nil
end

function M.clear(player)
  local t = storage.unload_scene
  storage.unload_scene = nil
  local n = 0
  -- Newest first: the trains go before the rails they stand on, which the
  -- game won't remove while a train is on them.
  local ents = t and t.ents or {}
  for i = #ents, 1, -1 do
    local e = ents[i]
    if e.valid and e.destroy() then n = n + 1 end
  end
  local labels = 0
  pcall(function()
    for _, obj in ipairs(rendering.get_all_objects(script.mod_name)) do
      if obj.valid and obj.type == "text" and is_label(obj.text) then
        obj.destroy()
        labels = labels + 1
      end
    end
  end)
  player.print("[Ratio] Removed " .. n .. " unload scene entities and " .. labels .. " labels. The concrete stays.")
end

return M
