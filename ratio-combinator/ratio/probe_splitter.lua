-- /ratio-probe splitter: what a splitter's circuit settings do (the belt
-- balancing guides). The API lists LuaSplitterControlBehavior's set_input_side,
-- set_output_side, set_filter and four left/right conditions, with no word on
-- what they do. Twelve lanes, each a north-facing yellow splitter with two
-- input and two output belts. The script feeds the inputs (inserts at the back
-- of the first belt each tick) and empties the outputs (clears the last belt
-- each tick, unless the case blocks that side), so it counts exactly where
-- every item goes. A constant combinator on each splitter's red wire sends the
-- case's signals. Logs per-second counts, the totals, and the splitter's own
-- priority and filter properties whenever they change.
-- Writes script-output/ratio-probe-splitter.txt. TEST SAVES ONLY.
local M = {}

local RUN = 60 * 30
local LOG_FILE = "ratio-probe-splitter.txt"
local W = defines.wire_connector_id
local NATURAL = { cliff = true, tree = true, ["simple-entity"] = true, fish = true, corpse = true, ["item-entity"] = true, plant = true }

local function A_is(cmp, n) return { first_signal = { type = "virtual", name = "signal-A" }, comparator = cmp, constant = n } end

-- in_l / in_r: the item fed on that input belt (both lanes), or nil for none.
-- block: the output side that is never emptied. sig: the combinator's signals;
-- flip: signal-A alternates 1 / -1 every flip ticks.
local CASES = {
  { id = "A", what = "no circuit: baseline split of one full input", in_l = "iron-plate" },
  { id = "B", what = "set_output_side, left condition A>0 true, right blank", in_l = "iron-plate",
    cb = { set_output_side = true, output_left_condition = A_is(">", 0) }, sig = { A = 1 } },
  { id = "C", what = "set_output_side, right condition A>0 true, left blank", in_l = "iron-plate",
    cb = { set_output_side = true, output_right_condition = A_is(">", 0) }, sig = { A = 1 } },
  { id = "D", what = "set_output_side, both conditions A>0 true", in_l = "iron-plate",
    cb = { set_output_side = true, output_left_condition = A_is(">", 0), output_right_condition = A_is(">", 0) }, sig = { A = 1 } },
  { id = "E", what = "set_output_side, both conditions A>0, A not sent (both false)", in_l = "iron-plate",
    cb = { set_output_side = true, output_left_condition = A_is(">", 0), output_right_condition = A_is(">", 0) }, sig = {} },
  { id = "F", what = "set_output_side, left A>0, right A<0, A flips 1/-1 every 5 s", in_l = "iron-plate",
    cb = { set_output_side = true, output_left_condition = A_is(">", 0), output_right_condition = A_is("<", 0) }, sig = { A = 1 }, flip = 300 },
  { id = "G", what = "GUI output priority right set by script, then set_output_side with left A>0 true: who wins", in_l = "iron-plate",
    prio_out = "right", cb = { set_output_side = true, output_left_condition = A_is(">", 0) }, sig = { A = 1 } },
  { id = "H", what = "set_filter, iron-plate=1 on the wire; input lane 1 iron, lane 2 copper", in_l = "iron-plate", in_l2 = "copper-plate",
    cb = { set_filter = true }, sig = { ["iron-plate"] = 1 } },
  { id = "I", what = "set_filter with iron-plate=1, plus set_output_side left A>0 true", in_l = "iron-plate", in_l2 = "copper-plate",
    cb = { set_filter = true, set_output_side = true, output_left_condition = A_is(">", 0) }, sig = { ["iron-plate"] = 1, A = 1 } },
  { id = "J", what = "set_input_side, left condition A>0 true; both inputs full, right output blocked", in_l = "iron-plate", in_r = "copper-plate",
    block = "R", cb = { set_input_side = true, input_left_condition = A_is(">", 0) }, sig = { A = 1 } },
  { id = "K", what = "set_input_side, right condition A>0 true; both inputs full, right output blocked", in_l = "iron-plate", in_r = "copper-plate",
    block = "R", cb = { set_input_side = true, input_right_condition = A_is(">", 0) }, sig = { A = 1 } },
  { id = "L", what = "no circuit; both inputs full, right output blocked (baseline for J, K)", in_l = "iron-plate", in_r = "copper-plate",
    block = "R" },
}

local function add(t, s) t.lines[#t.lines + 1] = string.format("[%5.2f s] ", (game.tick - t.t0) / 60) .. s end

local function signal_id(name)
  if prototypes.item[name] then return { type = "item", name = name, quality = "normal" } end
  return { type = "virtual", name = "signal-" .. name, quality = "normal" }
end

local function set_signals(cc, sig)
  local cb = cc.get_or_create_control_behavior()
  local section = cb.sections[1] or cb.add_section()
  for i = 1, 5 do pcall(function() section.clear_slot(i) end) end
  local i = 0
  for name, v in pairs(sig) do
    i = i + 1
    section.set_slot(i, { value = signal_id(name), min = v })
  end
end

local function state(sp)
  local cb = sp.get_control_behavior()
  local parts = {
    "in=" .. tostring(sp.splitter_input_priority),
    "out=" .. tostring(sp.splitter_output_priority),
    "filter=" .. (sp.splitter_filter and sp.splitter_filter.name or "none"),
  }
  if cb then
    for _, k in ipairs({ "input_left_condition", "input_right_condition", "output_left_condition", "output_right_condition" }) do
      local ok, c = pcall(function() return cb[k] end)
      if ok and c and c.first_signal then parts[#parts + 1] = k:gsub("_condition", "") .. "=" .. tostring(c.fulfilled) end
    end
  end
  return table.concat(parts, " ")
end

local function count_str(c)
  local parts = {}
  for _, side in ipairs({ "L", "R" }) do
    local items = {}
    for name, n in pairs(c[side]) do items[#items + 1] = name:gsub("%-plate", "") .. " " .. n end
    table.sort(items)
    parts[#parts + 1] = side .. ": " .. (#items > 0 and table.concat(items, ", ") or "0")
  end
  return table.concat(parts, " | ")
end

local function ground(s, area)
  for _, e in ipairs(s.find_entities_filtered({ area = area })) do
    if NATURAL[e.type] and e.valid then e.destroy() end
  end
  local tiles = {}
  for x = area[1][1], area[2][1] - 1 do
    for y = area[1][2], area[2][2] - 1 do tiles[#tiles + 1] = { name = "concrete", position = { x, y } } end
  end
  s.set_tiles(tiles)
end

function M.start(player)
  if storage.splitter_probe then
    player.print("[Ratio] The splitter probe is already running.")
    return
  end
  local s = player.surface
  local ox, oy = math.floor(player.position.x) + 4, math.floor(player.position.y) - 8
  ground(s, { { ox - 1, oy - 1 }, { ox + #CASES * 5 + 1, oy + 15 } })
  local t = { player_index = player.index, t0 = game.tick, lines = {}, lanes = {}, ents = {} }
  t.lines[1] = "Ratio splitter probe, game tick " .. game.tick .. ", yellow belts (15/s, 7.5/s a lane), " .. (RUN / 60) .. " s"
  local function make(name, x, y, extra)
    local spec = { name = name, position = { x, y }, force = player.force, direction = defines.direction.north }
    for k, v in pairs(extra or {}) do spec[k] = v end
    local e = s.create_entity(spec)
    if not e then error("could not place " .. name .. " at " .. x .. ", " .. y) end
    t.ents[#t.ents + 1] = e
    return e
  end
  for i, case in ipairs(CASES) do
    local cx = ox + (i - 1) * 5
    local lane = { case = case, src = {}, sink = {}, counts = { L = {}, R = {} }, sec = { L = {}, R = {} } }
    for k, side in ipairs({ "L", "R" }) do
      local x = cx + k - 0.5
      for y = 9, 12 do
        local b = make("transport-belt", x, oy + y + 0.5)
        if y == 12 then lane.src[side] = b end
      end
      for y = 3, 7 do
        local b = make("transport-belt", x, oy + y + 0.5)
        if y == 3 then lane.sink[side] = b end
      end
    end
    local sp = make("splitter", cx + 1, oy + 8.5)
    lane.splitter = sp
    if case.prio_out then sp.splitter_output_priority = case.prio_out end
    if case.cb then
      local cb = sp.get_or_create_control_behavior()
      for k, v in pairs(case.cb) do
        local ok, err = pcall(function() cb[k] = v end)
        if not ok then add(t, case.id .. ": could not set " .. k .. ": " .. tostring(err)) end
      end
    end
    if case.sig then
      local cc = make("constant-combinator", cx + 2.5, oy + 10.5)
      set_signals(cc, case.sig)
      lane.cc = cc
      local ok = cc.get_wire_connector(W.circuit_red, true).connect_to(sp.get_wire_connector(W.circuit_red, true), false)
      if not ok then add(t, case.id .. ": could not wire the combinator") end
    end
    pcall(function()
      rendering.draw_text({ text = case.id, surface = s, target = { cx + 1, oy + 1.5 }, color = { 1, 1, 1 }, scale = 2, alignment = "center" })
    end)
    lane.last_state = state(sp)
    add(t, case.id .. " " .. case.what .. "; start: " .. lane.last_state)
    t.lanes[i] = lane
  end
  storage.splitter_probe = t
  storage.splitter_probe_ents = t.ents
  player.print("[Ratio] Splitter probe running for " .. (RUN / 60) .. " s, lanes A to L to your right. Keep the game unpaused.")
end

local function feed(belt, item1, item2)
  for line_i, item in ipairs({ item1, item2 or item1 }) do
    local line = belt.get_transport_line(line_i)
    if line.can_insert_at_back() then line.insert_at_back({ name = item, count = 1 }) end
  end
end

local function drain(belt, into, sec)
  for line_i = 1, 2 do
    local line = belt.get_transport_line(line_i)
    for _, it in ipairs(line.get_contents()) do
      into[it.name] = (into[it.name] or 0) + it.count
      sec[it.name] = (sec[it.name] or 0) + it.count
    end
    line.clear()
  end
end

local function finish(t)
  add(t, "TOTALS over " .. (RUN / 60) .. " s (items out of each output side)")
  for _, lane in ipairs(t.lanes) do
    add(t, lane.case.id .. " " .. count_str(lane.counts) .. "   [" .. lane.case.what .. "]")
  end
  local text = table.concat(t.lines, "\n")
  log("\n" .. text)
  local ok = pcall(function() helpers.write_file(LOG_FILE, text .. "\n", false) end)
  storage.splitter_probe = nil
  local player = game.get_player(t.player_index)
  if player then
    player.print("[Ratio] Splitter probe done: " .. (ok and ("script-output/" .. LOG_FILE) or "see factorio-current.log")
      .. ". /ratio-probe splitter clear removes it.")
  end
end

local function tick_body(t)
  local elapsed = game.tick - t.t0
  for _, lane in ipairs(t.lanes) do
    local case = lane.case
    if lane.splitter.valid then
      if case.in_l then feed(lane.src.L, case.in_l, case.in_l2) end
      if case.in_r then feed(lane.src.R, case.in_r) end
      for _, side in ipairs({ "L", "R" }) do
        if case.block ~= side then drain(lane.sink[side], lane.counts[side], lane.sec[side]) end
      end
      if case.flip and elapsed > 0 and elapsed % case.flip == 0 then
        local a = (elapsed / case.flip) % 2 == 1 and -1 or 1
        set_signals(lane.cc, { A = a })
        add(t, case.id .. ": A set to " .. a)
      end
      local now = state(lane.splitter)
      if now ~= lane.last_state then
        add(t, case.id .. " state: " .. now)
        lane.last_state = now
      end
    end
  end
  if elapsed > 0 and elapsed % 60 == 0 then
    local parts = {}
    for _, lane in ipairs(t.lanes) do
      parts[#parts + 1] = lane.case.id .. " " .. count_str(lane.sec)
      lane.sec = { L = {}, R = {} }
    end
    add(t, "last second: " .. table.concat(parts, "  ;  "))
  end
  if elapsed >= RUN then finish(t) end
end

function M.tick()
  local t = storage.splitter_probe
  if not t then return end
  local ok, err = pcall(tick_body, t)
  if not ok then
    add(t, "ERROR: " .. tostring(err))
    local player = game.get_player(t.player_index)
    if player then player.print("[Ratio] Splitter probe error: " .. tostring(err)) end
    finish(t)
  end
end

-- Removes only the entities the probe placed; the concrete stays.
function M.clear(player)
  storage.splitter_probe = nil
  local n = 0
  for _, e in ipairs(storage.splitter_probe_ents or {}) do
    if e.valid then
      e.destroy()
      n = n + 1
    end
  end
  storage.splitter_probe_ents = nil
  player.print("[Ratio] Removed " .. n .. " probe entities.")
end

return M
