-- /ratio-scene balance: steered splitter chains against the vanilla 1 -> 4
-- splitter tree, on every belt tier (the belt balancing guides). One row per
-- tier, six lanes a row:
--   1 steered chain, even shares, 70% feed     2 vanilla tree, 70% feed
--   3 steered chain, even shares, full feed    4 steered chain, 40/30/20/10
--   5 steered chain, output 2 blocked          6 vanilla tree, output 2 blocked
-- A steered chain is three splitters in a staircase; each has its own Ratio
-- combinator running scene_scripts.balance with its own share. A loader from
-- an infinity chest feeds each lane (switched off on some ticks for 70%), and
-- the script empties the last belt piece of each output every tick, counting
-- the items, except on a blocked output. After RUN ticks it writes each
-- output's share and rate to script-output/ratio-scene-balance.txt.
-- No power needed: loaders and Ratio combinators run without it.
local entity = require("ratio/entity")
local scripts = require("ratio/scene_scripts")

local M = {}

local W = defines.wire_connector_id
local D = defines.direction
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true, plant = true }
local KEEP = { character = true, resource = true }
local LOG_FILE = "ratio-scene-balance.txt"
local WARMUP = 60 * 10      -- ticks before counting starts: belts fill
local RUN = 60 * 120        -- ticks counted
local LANE_W, ROW_H = 10, 19

local TIERS = {
  { label = "yellow", belt = "transport-belt", splitter = "splitter", loader = "loader", top = 15 },
  { label = "red", belt = "fast-transport-belt", splitter = "fast-splitter", loader = "fast-loader", top = 30 },
  { label = "blue", belt = "express-transport-belt", splitter = "express-splitter", loader = "express-loader", top = 45 },
  { label = "turbo", belt = "turbo-transport-belt", splitter = "turbo-splitter", loader = "turbo-loader", top = 60 },
}

local EVEN = { "1/4", "1/3", "1/2" }
local CASES = {
  { kind = "chain", feed = 0.7, shares = EVEN, target = { 25, 25, 25, 25 }, what = "steered, even, 70% feed" },
  { kind = "tree", feed = 0.7, target = { 25, 25, 25, 25 }, what = "vanilla tree, 70% feed" },
  { kind = "chain", feed = 1, shares = EVEN, target = { 25, 25, 25, 25 }, what = "steered, even, full feed" },
  { kind = "chain", feed = 0.7, shares = { "0.4", "0.5", "2/3" }, target = { 40, 30, 20, 10 }, what = "steered, 40/30/20/10, 70% feed" },
  { kind = "chain", feed = 0.7, shares = EVEN, block = 2, target = { 25, 0, 37.5, 37.5 }, what = "steered, output 2 blocked, 70% feed" },
  { kind = "tree", feed = 0.7, block = 2, target = { 50, 0, 25, 25 }, what = "vanilla tree, output 2 blocked, 70% feed" },
}

local function note(b, s) b.notes[#b.notes + 1] = s end

local function place(b, name, x, y, direction, extra)
  local spec = { name = name, position = { b.o.x + x, b.o.y + y }, force = b.force, direction = direction or D.north,
    create_build_effect_smoke = false }
  for k, v in pairs(extra or {}) do spec[k] = v end
  local e = b.surface.create_entity(spec)
  if not e then error("could not place " .. name .. " at " .. x .. ", " .. y) end
  b.ents[#b.ents + 1] = e
  return e
end

local function wire(b, a, a_id, c, c_id, what)
  local ok = pcall(function()
    if not a.get_wire_connector(a_id, true).connect_to(c.get_wire_connector(c_id, true), false, defines.wire_origin.player) then
      error("refused")
    end
  end)
  if not ok then note(b, "could not wire " .. what) end
end

local function pulse_reader(b, belt)
  local ok, err = pcall(function()
    local cb = belt.get_or_create_control_behavior()
    cb.read_contents = true
    cb.read_contents_mode = defines.control_behavior.transport_belt.content_read_mode.pulse
  end)
  if not ok then note(b, "belt reader: " .. tostring(err)) end
end

local function column(b, tier, x, y_from, y_to)
  local belts = {}
  for y = y_from, y_to, -1 do belts[y] = place(b, tier.belt, x + 0.5, y + 0.5) end
  return belts
end

-- The loader feeding a lane: an infinity chest of iron plate at row 16, the
-- loader on rows 14-15, belts from row 13 up to row `to`.
local function source(b, tier, x, to)
  local chest = place(b, "infinity-chest", x + 0.5, 16.5)
  pcall(function() chest.set_infinity_container_filter(1, { name = "iron-plate", count = 100, mode = "exactly" }) end)
  local loader = place(b, tier.loader, x + 0.5, 15, D.north, { type = "output" })
  return loader, column(b, tier, x, 13, to)
end

local function steer(b, splitter, out_belt, in_belt, share, cx, cy, label)
  pcall(function()
    local cb = splitter.get_or_create_control_behavior()
    cb.set_output_side = true
    cb.output_left_condition = { first_signal = { type = "virtual", name = "signal-L" }, comparator = ">", constant = 0 }
    cb.output_right_condition = { first_signal = { type = "virtual", name = "signal-R" }, comparator = ">", constant = 0 }
  end)
  pulse_reader(b, out_belt)
  pulse_reader(b, in_belt)
  local r = place(b, entity.HOST, cx, cy)
  local src = scripts.balance:gsub("const share = [%d/%.]+", "const share = " .. share, 1)
  entity.register(r, src)
  wire(b, out_belt, W.circuit_red, r, W.combinator_input_red, label .. " left output belt to its combinator")
  wire(b, in_belt, W.circuit_green, r, W.combinator_input_green, label .. " input belt to its combinator")
  wire(b, r, W.combinator_output_red, splitter, W.circuit_red, label .. " combinator to its splitter")
  return r
end

-- Steered chain: splitter k covers columns k-1 and k, on rows 10, 8, 6.
-- Outputs 1-4 are columns 0-3, emptied at row 1.
local function chain(b, tier, x, case)
  local lane = { splitters = {}, combinators = {} }
  local loader, feed = source(b, tier, x, 11)
  lane.loader = loader
  local input = feed[11]
  local s1 = place(b, tier.splitter, x + 1, 10.5)
  local s2 = place(b, tier.splitter, x + 2, 8.5)
  local s3 = place(b, tier.splitter, x + 3, 6.5)
  local o1 = column(b, tier, x, 9, 1)
  local mid1 = column(b, tier, x + 1, 9, 9)       -- s1 right -> s2
  local o2 = column(b, tier, x + 1, 7, 1)
  local mid2 = column(b, tier, x + 2, 7, 7)       -- s2 right -> s3
  local o3 = column(b, tier, x + 2, 5, 1)
  local o4 = column(b, tier, x + 3, 5, 1)
  lane.sinks = { o1[1], o2[1], o3[1], o4[1] }
  lane.splitters = { s1, s2, s3 }
  lane.combinators[1] = steer(b, s1, o1[9], input, case.shares[1], x + 5.5, 11, "s1")
  lane.combinators[2] = steer(b, s2, o2[7], mid1[9], case.shares[2], x + 6.5, 9, "s2")
  lane.combinators[3] = steer(b, s3, o3[5], mid2[7], case.shares[3], x + 7.5, 7, "s3")
  return lane
end

-- Vanilla tree: splitter A on columns 1-2, row 10; B on 0-1 and C on 2-3, row 8.
local function tree(b, tier, x)
  local lane = { combinators = {} }
  lane.loader = select(1, source(b, tier, x + 1, 11))
  local a = place(b, tier.splitter, x + 2, 10.5)
  column(b, tier, x + 1, 9, 9)
  column(b, tier, x + 2, 9, 9)
  local sb = place(b, tier.splitter, x + 1, 8.5)
  local sc = place(b, tier.splitter, x + 3, 8.5)
  local outs = {}
  for k = 0, 3 do outs[k + 1] = column(b, tier, x + k, 7, 1)[1] end
  lane.sinks = outs
  lane.splitters = { a, sb, sc }
  return lane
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

function M.exists() return storage.balance_scene ~= nil end

function M.build(player)
  if storage.balance_scene then
    player.print("[Ratio] The balance scene already exists. Run /ratio-scene clear first.")
    return
  end
  if player.surface.platform then
    player.print("[Ratio] Build scenes on a planet, not on a space platform.")
    return
  end
  local w, h = #CASES * LANE_W + 2, #TIERS * ROW_H + 2
  local o = { x = math.floor(player.position.x) + 4, y = math.floor(player.position.y) - math.floor(h / 2) }
  local area = { { o.x, o.y }, { o.x + w, o.y + h } }
  local blocking = 0
  for _, e in ipairs(player.surface.find_entities_filtered({ area = area })) do
    if not (NATURAL[e.type] or KEEP[e.type]) then blocking = blocking + 1 end
  end
  if blocking > 0 then
    player.print("[Ratio] " .. blocking .. " built entities are in the " .. w .. " x " .. h ..
      " area to your right. Move somewhere clear and try again.")
    return
  end
  ground(player.surface, area)
  local t = { player_index = player.index, t0 = game.tick, ents = {}, notes = {}, lanes = {} }
  storage.balance_scene = t
  for ti, tier in ipairs(TIERS) do
    for ci, case in ipairs(CASES) do
      local b = { surface = player.surface, force = player.force, ents = t.ents, notes = t.notes,
        o = { x = o.x + 1 + (ci - 1) * LANE_W, y = o.y + 1 + (ti - 1) * ROW_H } }
      local ok, lane = pcall(case.kind == "chain" and chain or tree, b, tier, 0, case)
      if ok then
        lane.tier, lane.case = tier, case
        lane.counts, lane.window = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }
        lane.switches, lane.last_prio = 0, {}
        lane.acc = 0
        t.lanes[#t.lanes + 1] = lane
        pcall(function()
          rendering.draw_text({ text = tier.label .. " " .. ci, surface = b.surface, target = { b.o.x + 2, b.o.y + 18 },
            color = { 1, 1, 1 }, scale = 1.5, alignment = "center" })
        end)
      else
        note(b, tier.label .. " lane " .. ci .. " stopped: " .. tostring(lane))
      end
    end
  end
  pcall(function() player.game_view_settings.show_entity_info = true end)
  player.print("[Ratio] Balance scene built to your right: " .. #TIERS .. " rows (yellow, red, blue, turbo) of " .. #CASES ..
    " lanes. It counts for " .. (RUN / 60) .. " s after a " .. (WARMUP / 60) .. " s warm-up, then writes script-output/" .. LOG_FILE .. ".")
  if #t.notes > 0 then player.print("[Ratio] " .. #t.notes .. " problems: " .. t.notes[1]) end
end

local function drain(belt)
  local n = 0
  for line_i = 1, 2 do
    local line = belt.get_transport_line(line_i)
    n = n + line.get_item_count()
    line.clear()
  end
  return n
end

local function lane_line(lane, counts, secs)
  local total = counts[1] + counts[2] + counts[3] + counts[4]
  local parts, worst = {}, 0
  for k = 1, 4 do
    local share = total > 0 and 100 * counts[k] / total or 0
    parts[#parts + 1] = string.format("%5.1f%%", share)
    worst = math.max(worst, math.abs(share - lane.case.target[k]))
  end
  return string.format("%-6s %-42s %6.1f/s (%3.0f%% of belt)  shares %s  off target by up to %.1f pts",
    lane.tier.label, lane.case.what, total / secs, 100 * total / secs / lane.tier.top, table.concat(parts, " "), worst)
end

local function write(t, final)
  local elapsed = (game.tick - t.t0 - WARMUP) / 60
  local lines = { string.format("Ratio balance scene: %s after %.0f s of counting (tick %d)", final and "FINAL" or "progress", elapsed, game.tick) }
  for _, n in ipairs(t.notes) do lines[#lines + 1] = "problem: " .. n end
  lines[#lines + 1] = "Whole run:"
  for _, lane in ipairs(t.lanes) do
    lines[#lines + 1] = "  " .. lane_line(lane, lane.counts, math.max(elapsed, 1 / 60)) .. "  switches " .. lane.switches
  end
  lines[#lines + 1] = "Last 10 s:"
  for _, lane in ipairs(t.lanes) do lines[#lines + 1] = "  " .. lane_line(lane, lane.window, 10) end
  for _, lane in ipairs(t.lanes) do
    for k, r in ipairs(lane.combinators) do
      local rec = r.valid and storage.combinators[r.unit_number]
      if rec and rec.status ~= "ok" then
        lines[#lines + 1] = "combinator " .. lane.tier.label .. " " .. lane.case.what .. " s" .. k .. ": " .. tostring(rec.status) .. " " .. tostring(rec.error)
      end
    end
  end
  pcall(function() helpers.write_file(LOG_FILE, table.concat(lines, "\n") .. "\n\n", true) end)
end

local function tick_body(t)
  local elapsed = game.tick - t.t0
  local counting = elapsed > WARMUP
  for _, lane in ipairs(t.lanes) do
    -- Feed: the loader runs on feed share of the ticks.
    if lane.loader.valid then
      lane.acc = lane.acc + lane.case.feed
      local on = lane.acc >= 1
      if on then lane.acc = lane.acc - 1 end
      if lane.on ~= on then
        lane.on = on
        -- disabled_by_script first; active is refused for loaders.
        local ok, err = pcall(function() lane.loader.disabled_by_script = not on end)
        if not ok then
          local ok2, err2 = pcall(function() lane.loader.active = on end)
          if not ok2 and not t.active_failed then
            t.active_failed = true
            t.notes[#t.notes + 1] = "could not switch a loader off; the 70% lanes run at full feed. disabled_by_script: "
              .. tostring(err) .. "; active: " .. tostring(err2)
          end
        end
      end
    end
    for k, sink in ipairs(lane.sinks) do
      if sink.valid and lane.case.block ~= k then
        local n = drain(sink)
        if counting then
          lane.counts[k] = lane.counts[k] + n
          lane.window[k] = lane.window[k] + n
        end
      end
    end
    if counting then
      for k, sp in ipairs(lane.splitters) do
        local p = sp.valid and sp.splitter_output_priority
        if lane.last_prio[k] and p ~= lane.last_prio[k] then lane.switches = lane.switches + 1 end
        lane.last_prio[k] = p
      end
    end
  end
  if counting and (elapsed - WARMUP) % 600 == 0 then
    local final = elapsed - WARMUP >= RUN
    write(t, final)
    for _, lane in ipairs(t.lanes) do lane.window = { 0, 0, 0, 0 } end
    if final then
      t.done = true
      local player = game.get_player(t.player_index)
      if player then player.print("[Ratio] Balance scene done: script-output/" .. LOG_FILE .. ". The belts keep running; /ratio-scene clear removes it.") end
    end
  end
end

function M.tick()
  local t = storage.balance_scene
  if not t or t.done then return end
  local ok, err = pcall(tick_body, t)
  if not ok then
    t.done = true
    t.notes[#t.notes + 1] = "tick error: " .. tostring(err)
    write(t, true)
    local player = game.get_player(t.player_index)
    if player then player.print("[Ratio] Balance scene error: " .. tostring(err)) end
  end
end

function M.clear(player)
  local t = storage.balance_scene
  storage.balance_scene = nil
  local n = 0
  for _, e in ipairs(t and t.ents or {}) do
    if e.valid then
      e.destroy()
      n = n + 1
    end
  end
  player.print("[Ratio] Removed " .. n .. " balance scene entities. The concrete stays.")
end

return M
