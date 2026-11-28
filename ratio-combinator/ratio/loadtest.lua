-- /ratio-loadtest: performance measurement for milestone 7 (spec 13.5).
-- Builds a grid of Ratio combinators to the player's right, all reading one
-- shared red and green network (30 + 10 signals, #signal-T changing every
-- tick), and times the mod's on_tick work with the game's profiler.
--
--   /ratio-loadtest run                the whole suite (programs.SUITE)
--   /ratio-loadtest <n> [kind|mixed]   build one grid and measure it
--   /ratio-loadtest clear              remove the grid
--
-- Results are appended to script-output/ratio-loadtest.txt. The profiler is
-- kept in a module local: it cannot be saved, and the measurement is for a
-- single-player test map only.
local entity = require("ratio/entity")
local programs = require("ratio/loadtest_programs")

local M = {}

local W = defines.wire_connector_id
local COLUMNS = 50
local WARMUP = 120
local MEASURE = 600
local FILE = "ratio-loadtest.txt"

-- Profilers, not saved. run/total: Ratio's on_tick loop. wall/wall_total:
-- from one tick's start to the next, i.e. the whole game tick (1000 / UPS ms).
local P = {}

local function out(line, append)
  pcall(function() helpers.write_file(FILE, line, append ~= false) end)
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function clear_grid()
  local t = storage.loadtest
  if not t then return 0 end
  local n = 0
  for _, e in ipairs(t.hosts or {}) do
    if e.valid then
      entity.unregister(e.unit_number)
      e.destroy()
      n = n + 1
    end
  end
  for _, e in ipairs(t.sources or {}) do
    if e.valid then e.destroy() end
  end
  t.hosts, t.sources, t.kinds = {}, {}, {}
  return n
end

local function set_sources(t)
  local red = t.sources[1].get_control_behavior().get_section(1)
  for i, name in ipairs(programs.RED) do
    red.set_slot(i, { value = { type = "item", name = name, quality = "normal" }, min = 100 * i })
  end
  local green = t.sources[2].get_control_behavior().get_section(1)
  green.set_slot(1, { value = { type = "virtual", name = "signal-T", quality = "normal" }, min = 1 })
  for i, name in ipairs(programs.GREEN) do
    green.set_slot(i + 1, { value = { type = "item", name = name, quality = "normal" }, min = 50 * i })
  end
end

local function build_grid(t, player, n, kind)
  local s = player.surface
  local rows = math.ceil(n / COLUMNS)
  local ox, oy = math.floor(player.position.x) + 4, math.floor(player.position.y) - rows
  local area = { { ox - 2, oy - 1 }, { ox + COLUMNS + 1, oy + 2 * rows + 1 } }
  s.request_to_generate_chunks({ ox + COLUMNS / 2, oy + rows }, math.ceil(math.max(COLUMNS, 2 * rows) / 64) + 1)
  s.force_generate_chunk_requests()
  for _, e in ipairs(s.find_entities_filtered({ area = area })) do
    if e.valid and e.type ~= "character" and e.type ~= "resource" then e.destroy() end
  end
  local tiles = {}
  for x = area[1][1], area[2][1] do
    for y = area[1][2], area[2][2] do
      local water = false
      pcall(function() water = s.get_tile(x, y).collides_with("water_tile") end)
      if water then tiles[#tiles + 1] = { name = "landfill", position = { x, y } } end
    end
  end
  if #tiles > 0 then s.set_tiles(tiles) end

  t.surface = s
  t.sources = {}
  for i, y in ipairs({ oy + 0.5, oy + 1.5 }) do
    local cc = s.create_entity({ name = "constant-combinator", position = { ox - 1.5, y }, force = player.force })
    if not cc then error("could not place a source combinator") end
    cc.get_or_create_control_behavior()
    if cc.get_control_behavior().sections_count == 0 then cc.get_control_behavior().add_section() end
    t.sources[i] = cc
  end
  set_sources(t)

  t.hosts, t.kinds = {}, {}
  local first_in_row
  for i = 1, n do
    local col, row = (i - 1) % COLUMNS, math.floor((i - 1) / COLUMNS)
    local host = s.create_entity({ name = entity.HOST, position = { ox + col + 0.5, oy + 2 * row + 1 }, force = player.force })
    if not host then error("could not place combinator " .. i) end
    local k = kind == "mixed" and programs.mixed_kind(i) or kind
    entity.register(host, programs.programs[k])
    t.hosts[i], t.kinds[host.unit_number] = host, k
    -- Inputs: a chain along each row; each row's first joins the row above.
    local prev = col == 0 and first_in_row or t.hosts[i - 1]
    if i == 1 then
      t.sources[1].get_wire_connector(W.circuit_red, true).connect_to(host.get_wire_connector(W.combinator_input_red, true), false)
      t.sources[2].get_wire_connector(W.circuit_green, true).connect_to(host.get_wire_connector(W.combinator_input_green, true), false)
    else
      prev.get_wire_connector(W.combinator_input_red, true).connect_to(host.get_wire_connector(W.combinator_input_red, true), false)
      prev.get_wire_connector(W.combinator_input_green, true).connect_to(host.get_wire_connector(W.combinator_input_green, true), false)
    end
    if col == 0 then first_in_row = host end
  end
end

---------------------------------------------------------------------------
-- Stages: build -> warm up -> measure -> write
---------------------------------------------------------------------------
local function start_stage(t, player, n, kind, churn)
  clear_grid()
  local ok, err = pcall(build_grid, t, player, n, kind)
  if not ok then
    out("stage " .. n .. " " .. kind .. ": BUILD FAILED " .. tostring(err))
    return false
  end
  t.stage = { n = n, kind = kind, churn = churn, start = game.tick, phase = "warmup", ops = 0, writes = 0, over = 0, ticks = 0 }
  return true
end

-- The helpers' actual slots against what each program last emitted, for up
-- to `limit` combinators: checks that slot-by-slot updates stay correct.
local function verify_outputs(t, limit)
  local checked, bad = 0, 0
  for _, host in ipairs(t.hosts) do
    if checked >= limit then break end
    local rec = host.valid and storage.combinators[host.unit_number]
    if rec then
      checked = checked + 1
      for _, colour in ipairs({ "red", "green" }) do
        local helper = rec["out_" .. colour]
        local want = rec.last_out[colour] or {}
        local have = {}
        if helper and helper.valid then
          local cb = helper.get_control_behavior()
          for s = 1, cb.sections_count do
            for _, f in ipairs(cb.get_section(s).filters or {}) do
              if f.value and f.min and f.min ~= 0 then
                local key = (f.value.type or "item") .. "/" .. f.value.name .. "/" .. (f.value.quality or "normal")
                have[key] = (have[key] or 0) + f.min
              end
            end
          end
        end
        local ok = true
        for k, v in pairs(want) do if have[k] ~= v then ok = false end end
        for k, v in pairs(have) do if want[k] ~= v then ok = false end end
        if not ok then bad = bad + 1 end
      end
    end
  end
  return checked, bad
end

local function finish_stage(t)
  local st = t.stage
  P.wall.stop()
  -- divide does nothing on a running profiler; make sure both are stopped.
  P.total.stop()
  P.wall_total.stop()
  P.total.divide(st.ticks)
  local wall_ticks = math.max(1, st.ticks - 1)
  P.wall_total.divide(wall_ticks)
  local per = st.ops / st.ticks
  local checked, bad = verify_outputs(t, 200)
  out({ "", string.format("%-8s %5d: Ratio loop ", st.kind .. (st.churn and "*" or ""), st.n), P.total, " a tick; whole tick ", P.wall_total,
    string.format("; ops %.0f a tick (%.1f each); runs skipped %.0f%%; slot writes %.1f a tick; over budget %d; outputs checked %d, wrong %d",
      per, per / st.n, 100 * (st.skipped or 0) / (st.ticks * st.n), st.writes / st.ticks, st.over, checked, bad), "\n" })
  P = {}
  t.stage = nil
end

local function next_stage(t)
  local player = game.get_player(t.player_index)
  t.suite_index = (t.suite_index or 0) + 1
  local s = programs.SUITE[t.suite_index]
  if not s or not player then
    clear_grid()
    out("suite done at tick " .. game.tick .. "\n")
    if player then player.print("[Ratio] Load test done: script-output/" .. FILE) end
    t.suite = false
    return
  end
  if player then player.print("[Ratio] Load test stage " .. t.suite_index .. "/" .. #programs.SUITE .. ": " .. s[1] .. " " .. s[2] .. (s[3] and " (changing inputs)" or "")) end
  if not start_stage(t, player, s[1], s[2], s[3]) then next_stage(t) end
end

local function header(player, what)
  out("Ratio load test (" .. what .. "), mod " .. tostring(script.active_mods["ratio-combinator"]) .. ", game tick " .. game.tick ..
    ", budget " .. settings.global["ratio-op-budget"].value .. "\n" ..
    "Each line, as means over " .. MEASURE .. " ticks after " .. WARMUP .. " of warm-up: the time of Ratio's on_tick loop a tick, and the whole\n" ..
    "game tick (1000 / UPS ms; at most 60 UPS, so 16.7 ms means the game kept up). * = a red signal changes every tick as well.\n", false)
end

function M.command(player, param)
  param = (param or ""):gsub("^%s+", ""):gsub("%s+$", "")
  storage.loadtest = storage.loadtest or {}
  local t = storage.loadtest
  t.player_index = player.index
  if param == "clear" then
    t.suite, t.stage = false, nil
    player.print("[Ratio] Removed " .. clear_grid() .. " load-test combinators.")
    return
  end
  if t.stage then
    player.print("[Ratio] A load test is already running.")
    return
  end
  if param == "run" then
    header(player, "suite")
    t.suite, t.suite_index = true, 0
    player.print("[Ratio] Load test suite: " .. #programs.SUITE .. " stages of about " .. ((WARMUP + MEASURE) / 60) .. " s each. Keep the game unpaused and stay put.")
    next_stage(t)
    return
  end
  local n, kind = param:match("^(%d+)%s*(%a*)$")
  n = tonumber(n)
  kind = (kind == nil or kind == "") and "mixed" or kind
  if not n or n < 1 or (kind ~= "mixed" and not programs.programs[kind]) then
    player.print("[Ratio] Use /ratio-loadtest run, /ratio-loadtest <count> [mixed|idle|small|medium|temporal|heavy|every|pass] or /ratio-loadtest clear.")
    return
  end
  header(player, n .. " " .. kind)
  t.suite = false
  if start_stage(t, player, n, kind) then player.print("[Ratio] Measuring " .. n .. " " .. kind .. " combinators for " .. ((WARMUP + MEASURE) / 60) .. " s.") end
end

---------------------------------------------------------------------------
-- Hooks called from control.lua's on_tick
---------------------------------------------------------------------------
-- Before the programs: move the clock, and start timing when measuring.
function M.before_tick()
  local t = storage.loadtest
  local st = t and t.stage
  if not st then return false end
  if t.sources and t.sources[2] and t.sources[2].valid then
    t.sources[2].get_control_behavior().get_section(1).set_slot(1,
      { value = { type = "virtual", name = "signal-T", quality = "normal" }, min = game.tick % 100000 + 1 })
    if st.churn and t.sources[1].valid then
      -- copper-plate (slot 2) moves by one each tick: every red reader sees a change.
      t.sources[1].get_control_behavior().get_section(1).set_slot(2,
        { value = { type = "item", name = "copper-plate", quality = "normal" }, min = 200 + game.tick % 1000 })
    end
  end
  if st.phase == "warmup" and game.tick - st.start >= WARMUP then
    st.phase = "measure"
    P.total = helpers.create_profiler(true)
    P.run = helpers.create_profiler(true)
    P.wall_total = helpers.create_profiler(true)
    P.wall = helpers.create_profiler(true)
    P.wall_started = false
  end
  if st.phase == "measure" and not P.run then
    -- Loaded mid-measurement: the profilers were not saved, so start over.
    st.phase, st.start, st.ops, st.writes, st.over, st.ticks = "warmup", game.tick, 0, 0, 0, 0
  end
  if st.phase ~= "measure" then return false end
  -- The whole tick: from the start of the last tick's handler to this one's.
  if P.wall_started then
    P.wall.stop()
    P.wall_total.add(P.wall)
  end
  -- reset() zeroes and starts the clock; restart() only resumes it.
  P.wall.reset()
  P.wall_started = true
  P.run.reset()
  return true
end

-- After the programs: stop timing and count.
function M.after_tick(ops, writes, over, skipped)
  local t = storage.loadtest
  local st = t and t.stage
  if not (st and P.run) then return end
  P.run.stop()
  P.total.add(P.run)
  st.ops, st.writes, st.over, st.ticks = st.ops + ops, st.writes + writes, st.over + over, st.ticks + 1
  st.skipped = (st.skipped or 0) + (skipped or 0)
  if st.ticks >= MEASURE then
    finish_stage(t)
    if t.suite then next_stage(t) end
  end
end

return M
