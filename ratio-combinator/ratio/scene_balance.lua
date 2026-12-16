-- /ratio-scene balance and /ratio-scene drain: steered splitters against
-- vanilla ones, on every belt tier (the belt balancing guides). One row per
-- tier (yellow, red, blue, turbo), one lane per case.
--
-- balance: splitting one belt four ways.
--   1 steered chain, even shares, 70% feed     2 vanilla tree, 70% feed
--   3 steered chain, even shares, full feed    4 steered chain, 40/30/20/10
--   5 steered chain, output 2 blocked          6 vanilla tree, output 2 blocked
-- A steered chain is three splitters in a staircase, each steering its output
-- side with its own Ratio combinator (scene_scripts.balance).
--
-- drain: merging three full sources onto one belt, so the output is the
-- bottleneck. Each source carries its own item (iron, copper, stone), so the
-- output's items tell how much each source gave.
--   1 steered, even                            2 vanilla, the same staircase
--   3 steered, source 1 at 10% feed            4 vanilla, source 1 at 10%
--   5 steered, 50/30/20
-- Steered merges steer their input side (scene_scripts.drain).
--
-- Loaders from infinity chests feed each lane (switched off on some ticks for
-- a part feed); the script empties the last belt piece of each output every
-- tick and counts the items. After RUN ticks it writes the shares to
-- script-output/ratio-scene-<mode>.txt. No power needed.
local entity = require("ratio/entity")
local scripts = require("ratio/scene_scripts")

local M = {}

local W = defines.wire_connector_id
local D = defines.direction
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true, plant = true }
local KEEP = { character = true, resource = true }
local WARMUP = 60 * 10      -- ticks before counting starts: belts fill
local RUN = 60 * 120        -- ticks counted
local LANE_W, ROW_H = 10, 19
local ITEMS = { "iron-plate", "copper-plate", "stone" }

local TIERS = {
  { label = "yellow", belt = "transport-belt", splitter = "splitter", loader = "loader", top = 15 },
  { label = "red", belt = "fast-transport-belt", splitter = "fast-splitter", loader = "fast-loader", top = 30 },
  { label = "blue", belt = "express-transport-belt", splitter = "express-splitter", loader = "express-loader", top = 45 },
  { label = "turbo", belt = "turbo-transport-belt", splitter = "turbo-splitter", loader = "turbo-loader", top = 60 },
}

local EVEN = { "1/4", "1/3", "1/2" }
local MODES = {
  balance = {
    title = "Balance scene", parts = "outputs",
    cases = {
      { kind = "chain", feed = 0.7, shares = EVEN, target = { 25, 25, 25, 25 }, what = "steered, even, 70% feed" },
      { kind = "tree", feed = 0.7, target = { 25, 25, 25, 25 }, what = "vanilla tree, 70% feed" },
      { kind = "chain", feed = 1, shares = EVEN, target = { 25, 25, 25, 25 }, what = "steered, even, full feed" },
      { kind = "chain", feed = 0.7, shares = { "0.4", "0.5", "2/3" }, target = { 40, 30, 20, 10 }, what = "steered, 40/30/20/10, 70% feed" },
      { kind = "chain", feed = 0.7, shares = EVEN, block = 2, target = { 25, 0, 37.5, 37.5 }, what = "steered, output 2 blocked, 70% feed" },
      { kind = "tree", feed = 0.7, block = 2, target = { 50, 0, 25, 25 }, what = "vanilla tree, output 2 blocked, 70% feed" },
    },
  },
  drain = {
    title = "Drain scene", parts = "sources",
    cases = {
      { kind = "merge", feeds = { 1, 1, 1 }, shares = { "1/2", "2/3" }, target = { 33.3, 33.3, 33.3 }, what = "steered, even" },
      { kind = "vmerge", feeds = { 1, 1, 1 }, target = { 25, 25, 50 }, what = "vanilla staircase" },
      { kind = "merge", feeds = { 0.1, 1, 1 }, shares = { "1/2", "2/3" }, what = "steered, even, source 1 at 10% feed" },
      { kind = "vmerge", feeds = { 0.1, 1, 1 }, what = "vanilla staircase, source 1 at 10% feed" },
      { kind = "merge", feeds = { 1, 1, 1 }, shares = { "5/8", "4/5" }, target = { 50, 30, 20 }, what = "steered, 50/30/20" },
    },
  },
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

-- A source: an infinity chest of `item` at row 16, a loader on rows 14-15,
-- belts from row 13 up to row `to`.
local function source(b, tier, x, to, item)
  local chest = place(b, "infinity-chest", x + 0.5, 16.5)
  pcall(function() chest.set_infinity_container_filter(1, { name = item or "iron-plate", count = 100, mode = "exactly" }) end)
  local loader = place(b, tier.loader, x + 0.5, 15, D.north, { type = "output" })
  return loader, column(b, tier, x, 13, to)
end

-- A steered splitter: its combinator reads red_belt on red and green_belt on
-- green, and sets the splitter's output side (split) or input side (merge).
local function steer(b, splitter, red_belt, green_belt, share, cx, cy, label, merge)
  pcall(function()
    local cb = splitter.get_or_create_control_behavior()
    local side = merge and "input" or "output"
    cb["set_" .. side .. "_side"] = true
    cb[side .. "_left_condition"] = { first_signal = { type = "virtual", name = "signal-L" }, comparator = ">", constant = 0 }
    cb[side .. "_right_condition"] = { first_signal = { type = "virtual", name = "signal-R" }, comparator = ">", constant = 0 }
  end)
  pulse_reader(b, red_belt)
  pulse_reader(b, green_belt)
  local r = place(b, entity.HOST, cx, cy)
  local src = (merge and scripts.drain or scripts.balance):gsub("const share = [%d/%.]+", "const share = " .. share, 1)
  entity.register(r, src)
  wire(b, red_belt, W.circuit_red, r, W.combinator_input_red, label .. " red belt to its combinator")
  wire(b, green_belt, W.circuit_green, r, W.combinator_input_green, label .. " green belt to its combinator")
  wire(b, r, W.combinator_output_red, splitter, W.circuit_red, label .. " combinator to its splitter")
  return r
end

local function feeder(loader, feed) return { loader = loader, feed = feed, acc = 0 } end

-- Steered chain: splitter k covers columns k-1 and k, on rows 10, 8, 6.
-- Outputs 1-4 are columns 0-3, emptied at row 1.
local function chain(b, tier, x, case)
  local lane = { combinators = {} }
  local loader, feed = source(b, tier, x, 11)
  lane.feeders = { feeder(loader, case.feed) }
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
  lane.combinators[1] = steer(b, s1, o1[9], feed[11], case.shares[1], x + 5.5, 11, "s1")
  lane.combinators[2] = steer(b, s2, o2[7], mid1[9], case.shares[2], x + 6.5, 9, "s2")
  lane.combinators[3] = steer(b, s3, o3[5], mid2[7], case.shares[3], x + 7.5, 7, "s3")
  return lane
end

-- Vanilla tree: splitter A on columns 1-2, row 10; B on 0-1 and C on 2-3, row 8.
local function tree(b, tier, x, case)
  local lane = { combinators = {} }
  lane.feeders = { feeder(select(1, source(b, tier, x + 1, 11)), case.feed) }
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

-- Merge staircase: sources 1 and 2 (columns 0, 1) into M1's inputs on row 10;
-- M1's right output runs up column 1 (rows 9, 8) into M2's left input on row
-- 7; source 3 runs up column 2 into M2's right input. M2's right output runs
-- up column 2 to the sink at row 1. Neither splitter's left output has a belt.
local function staircase(b, tier, x, case, steered)
  local lane = { combinators = {}, feeders = {} }
  local feeds = {}
  for k = 1, 3 do
    local loader, belts = source(b, tier, x + k - 1, k == 3 and 8 or 11, ITEMS[k])
    lane.feeders[k] = feeder(loader, case.feeds[k])
    feeds[k] = belts
  end
  local m1 = place(b, tier.splitter, x + 1, 10.5)
  local mid = column(b, tier, x + 1, 9, 8)
  local m2 = place(b, tier.splitter, x + 2, 7.5)
  local out = column(b, tier, x + 2, 6, 1)
  lane.sinks = { out[1] }
  lane.splitters = { m1, m2 }
  if steered then
    lane.combinators[1] = steer(b, m1, feeds[1][11], mid[9], case.shares[1], x + 4.5, 11, "m1", true)
    lane.combinators[2] = steer(b, m2, mid[8], out[6], case.shares[2], x + 5.5, 8, "m2", true)
  end
  return lane
end

local BUILDERS = {
  chain = chain, tree = tree,
  merge = function(b, tier, x, case) return staircase(b, tier, x, case, true) end,
  vmerge = function(b, tier, x, case) return staircase(b, tier, x, case, false) end,
}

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

local function log_file(t) return "ratio-scene-" .. t.mode .. ".txt" end

function M.exists() return storage.balance_scene ~= nil end

function M.build(player, mode)
  mode = mode or "balance"
  local spec = MODES[mode]
  if storage.balance_scene then
    player.print("[Ratio] A " .. storage.balance_scene.mode .. " scene already exists. Run /ratio-scene clear first.")
    return
  end
  if player.surface.platform then
    player.print("[Ratio] Build scenes on a planet, not on a space platform.")
    return
  end
  local cases = spec.cases
  local w, h = #cases * LANE_W + 2, #TIERS * ROW_H + 2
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
  local t = { mode = mode, player_index = player.index, t0 = game.tick, ents = {}, notes = {}, lanes = {} }
  storage.balance_scene = t
  for ti, tier in ipairs(TIERS) do
    for ci, case in ipairs(cases) do
      local b = { surface = player.surface, force = player.force, ents = t.ents, notes = t.notes,
        o = { x = o.x + 1 + (ci - 1) * LANE_W, y = o.y + 1 + (ti - 1) * ROW_H } }
      local ok, lane = pcall(BUILDERS[case.kind], b, tier, 0, case)
      if ok then
        local n = (case.kind == "merge" or case.kind == "vmerge") and 3 or 4
        lane.tier, lane.case, lane.n = tier, case, n
        lane.by_item = n == 3
        lane.counts, lane.window = {}, {}
        for k = 1, n do lane.counts[k], lane.window[k] = 0, 0 end
        lane.switches, lane.last_prio = 0, {}
        lane.prio_key = lane.by_item and "splitter_input_priority" or "splitter_output_priority"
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
  player.print("[Ratio] " .. spec.title .. " built to your right: " .. #TIERS .. " rows (yellow, red, blue, turbo) of " .. #cases ..
    " lanes. It counts for " .. (RUN / 60) .. " s after a " .. (WARMUP / 60) .. " s warm-up, then writes script-output/" .. log_file(t) .. ".")
  if #t.notes > 0 then player.print("[Ratio] " .. #t.notes .. " problems: " .. t.notes[1]) end
end

-- Empties a belt piece; returns the count of each item taken.
local function empty(belt)
  local got = {}
  for line_i = 1, 2 do
    local line = belt.get_transport_line(line_i)
    for _, it in ipairs(line.get_contents()) do got[it.name] = (got[it.name] or 0) + it.count end
    line.clear()
  end
  return got
end

local function lane_line(lane, counts, secs)
  local total = 0
  for k = 1, lane.n do total = total + counts[k] end
  local parts, worst = {}, 0
  for k = 1, lane.n do
    local share = total > 0 and 100 * counts[k] / total or 0
    parts[#parts + 1] = string.format("%5.1f%%", share)
    if lane.case.target then worst = math.max(worst, math.abs(share - lane.case.target[k])) end
  end
  return string.format("%-6s %-42s %6.1f/s (%3.0f%% of belt)  shares %s%s",
    lane.tier.label, lane.case.what, total / secs, 100 * total / secs / lane.tier.top, table.concat(parts, " "),
    lane.case.target and string.format("  off target by up to %.1f pts", worst) or "")
end

local function write(t, final)
  local elapsed = (game.tick - t.t0 - WARMUP) / 60
  local spec = MODES[t.mode]
  local lines = { string.format("Ratio %s: %s after %.0f s of counting (tick %d); shares are of the %s",
    spec.title, final and "FINAL" or "progress", elapsed, game.tick, spec.parts) }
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
        lines[#lines + 1] = "combinator " .. lane.tier.label .. " " .. lane.case.what .. " " .. k .. ": " .. tostring(rec.status) .. " " .. tostring(rec.error)
      end
    end
  end
  pcall(function() helpers.write_file(log_file(t), table.concat(lines, "\n") .. "\n\n", true) end)
end

local function switch_loader(t, f, on)
  -- disabled_by_script first; active is refused for loaders.
  local ok, err = pcall(function() f.loader.disabled_by_script = not on end)
  if not ok then
    local ok2, err2 = pcall(function() f.loader.active = on end)
    if not ok2 and not t.active_failed then
      t.active_failed = true
      t.notes[#t.notes + 1] = "could not switch a loader off; part feeds run full. disabled_by_script: "
        .. tostring(err) .. "; active: " .. tostring(err2)
    end
  end
end

local function tick_body(t)
  local elapsed = game.tick - t.t0
  local counting = elapsed > WARMUP
  for _, lane in ipairs(t.lanes) do
    -- Feed: each loader runs on its feed share of the ticks.
    for _, f in ipairs(lane.feeders) do
      if f.loader.valid then
        f.acc = f.acc + f.feed
        local on = f.acc >= 1
        if on then f.acc = f.acc - 1 end
        if f.on ~= on then
          f.on = on
          switch_loader(t, f, on)
        end
      end
    end
    for k, sink in ipairs(lane.sinks) do
      if sink.valid and lane.case.block ~= k then
        local got = empty(sink)
        if counting then
          if lane.by_item then
            for i, item in ipairs(ITEMS) do
              lane.counts[i] = lane.counts[i] + (got[item] or 0)
              lane.window[i] = lane.window[i] + (got[item] or 0)
            end
          else
            local n = 0
            for _, c in pairs(got) do n = n + c end
            lane.counts[k] = lane.counts[k] + n
            lane.window[k] = lane.window[k] + n
          end
        end
      end
    end
    if counting then
      for k, sp in ipairs(lane.splitters) do
        local p = sp.valid and sp[lane.prio_key]
        if lane.last_prio[k] and p ~= lane.last_prio[k] then lane.switches = lane.switches + 1 end
        lane.last_prio[k] = p
      end
    end
  end
  if counting and (elapsed - WARMUP) % 600 == 0 then
    local final = elapsed - WARMUP >= RUN
    write(t, final)
    for _, lane in ipairs(t.lanes) do
      for k = 1, lane.n do lane.window[k] = 0 end
    end
    if final then
      t.done = true
      local player = game.get_player(t.player_index)
      if player then
        player.print("[Ratio] " .. MODES[t.mode].title .. " done: script-output/" .. log_file(t) ..
          ". The belts keep running; /ratio-scene clear removes it.")
      end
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
    if player then player.print("[Ratio] Scene error: " .. tostring(err)) end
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
  player.print("[Ratio] Removed " .. n .. " " .. (t and t.mode or "balance") .. " scene entities. The concrete stays.")
end

return M
