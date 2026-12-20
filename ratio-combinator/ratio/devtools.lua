-- Development tools: the test commands (/ratio-selftest, /ratio-probe,
-- /ratio-buildtest, /ratio-loadtest, /ratio-kit, /ratio-showcase, /ratio-scene) and the tick
-- hooks they need. control.lua calls before_tick and after_tick.
--
-- Not shipped: tools/package.py replaces this file with a stub that returns
-- {}, and leaves out every module required below.
local entity = require("ratio/entity")
local compiler = require("ratio/compiler")
local resolver = require("ratio/resolver")
local library = require("ratio/library")
local examples = require("ratio/examples")
local selftest = require("ratio/selftest")
local probe = require("ratio/probe")
local probe_space = require("ratio/probe_space")
local probe_trains = require("ratio/probe_trains")
local probe_scenarios = require("ratio/probe_scenarios")
local probe_board = require("ratio/probe_board")
local probe_export = require("ratio/probe_export")
local probe_logistics = require("ratio/probe_logistics")
local probe_gleba = require("ratio/probe_gleba")
local probe_cost = require("ratio/probe_cost")
local probe_alerts = require("ratio/probe_alerts")
local probe_spoil = require("ratio/probe_spoil")
local probe_daylight = require("ratio/probe_daylight")
local probe_overgrowth = require("ratio/probe_overgrowth")
local probe_scripts = require("ratio/probe_scripts")
local probe_wagonbp = require("ratio/probe_wagonbp")
local probe_wirereads = require("ratio/probe_wirereads")
local probe_eggburn = require("ratio/probe_eggburn")
local probe_splitter = require("ratio/probe_splitter")
local probe_wagon = require("ratio/probe_wagon")
local probe_platforms = require("ratio/probe_platforms")
local undo = require("ratio/undo")

-- The undo module reports to the board probe's log while a board probe is on.
undo.log = function(message)
  -- pcall, not safe_call: that local is defined further down this file.
  if storage.board_probe then pcall(probe_board.note, message) end
end
local buildtest = require("ratio/buildtest")
local buildtest_space = require("ratio/buildtest_space")
local showcase = require("ratio/showcase")
local scenes = require("ratio/scenes")
local scene_balance = require("ratio/scene_balance")
local scene_unload = require("ratio/scene_unload")
local scene_cargo = require("ratio/scene_cargo")
local scene_overgrowth = require("ratio/scene_overgrowth")
local railnet = require("ratio/railnet")
local loadtest = require("ratio/loadtest")

local safe_call = pcall or function(f, ...) return true, f(...) end

local M = {}

-- control.lua's tick loop asks for this: the cost probe while it runs, else nil.
function M.cost() return probe_cost.active() and probe_cost or nil end

-- The spec's example programs, offered by /ratio-load next to the library.
M.examples = examples

-- Runs before the programs. Returns the load test's timing token, if any.
function M.before_tick(e)
  if storage.gleba_watch then safe_call(probe_gleba.before) end
  if storage.selftest then
    local ok, err = safe_call(selftest.before, e.tick)
    if not ok then
      local t = storage.selftest
      local player = game.get_player(t.player_index)
      if player then player.print("[Ratio] Self-test aborted: " .. tostring(err)) end
      selftest.cleanup(t)
      storage.selftest = nil
    end
  end
  return storage.loadtest and storage.loadtest.stage and loadtest.before_tick()
end

-- Runs after the programs, so a change a probe makes shows in the next run.
function M.after_tick(timing, total, writes, over, skipped)
  if storage.gleba_watch then safe_call(probe_gleba.after) end
  if probe_cost.active() then safe_call(probe_cost.tick) end
  if timing then loadtest.after_tick(total, writes, over, skipped) end
  if storage.space_probe then safe_call(probe_space.tick) end
  if storage.train_probe then safe_call(probe_trains.tick) end
  if storage.alerts_probe then safe_call(probe_alerts.tick) end
  if storage.spoil_probe then safe_call(probe_spoil.tick) end
  if storage.daylight_probe then safe_call(probe_daylight.tick) end
  if storage.overgrowth_probe then safe_call(probe_overgrowth.tick) end
  if storage.wirereads_probe then safe_call(probe_wirereads.tick) end
  if storage.eggburn_probe then safe_call(probe_eggburn.tick) end
  if storage.splitter_probe then safe_call(probe_splitter.tick) end
  if storage.wagon_probe then safe_call(probe_wagon.tick) end
  if storage.platform_watch then
    local ok, err = safe_call(probe_platforms.tick)
    if not ok then
      storage.platform_watch = nil
      log("[ratio] Platform watch failed: " .. tostring(err))
      game.print("[Ratio] Platform watch failed and stopped: " .. tostring(err))
    end
  end
  if storage.gleba_watch then
    local ok, err = safe_call(probe_gleba.tick)
    if not ok then
      storage.gleba_watch = nil
      log("[ratio] Gleba watch failed: " .. tostring(err))
      game.print("[Ratio] Gleba watch failed and stopped: " .. tostring(err))
    end
  end
  if storage.scenario_probe then safe_call(probe_scenarios.tick) end
  if storage.scene and storage.scene.start then safe_call(scenes.tick) end
  if storage.balance_scene and not storage.balance_scene.done then safe_call(scene_balance.tick) end
  if storage.unload_scene and not storage.unload_scene.done then safe_call(scene_unload.tick) end
  if storage.cargo_scene and not storage.cargo_scene.done then safe_call(scene_cargo.tick) end
  if storage.overgrowth_scene and not storage.overgrowth_scene.done then safe_call(scene_overgrowth.tick) end
  if storage.board_probe then safe_call(probe_board.tick) end
  if storage.board_cost then safe_call(probe_board.cost_tick) end
  if storage.railnet and storage.railnet.measure then safe_call(railnet.tick) end
  if storage.space_test and storage.space_test.trip then safe_call(buildtest_space.tick) end
end

-- control.lua's on_train_changed_state handler passes each event here, for
-- the train probe.
function M.on_train_created(e)
  if storage.railnet then safe_call(railnet.on_created, e) end
end

-- control.lua's on_gui_opened passes events for entities that aren't Ratio combinators here,
-- for the board probe.
-- control.lua passes Ratio builds and settings pastes here, for the board probe's log.
function M.on_ratio_event(kind, e)
  if storage.board_probe then safe_call(probe_board.on_event, kind, e) end
end

function M.on_gui_opened(e)
  if storage.board_probe then safe_call(probe_board.on_opened, e) end
end

-- Space platform state changes, for /ratio-probe platforms.
function M.on_platform_state(e)
  if storage.platform_watch then safe_call(probe_platforms.on_state, e) end
end

function M.on_train_state(e)
  if storage.train_probe then safe_call(probe_trains.on_state, e) end
  if storage.railnet then safe_call(railnet.count_event, e) end
end

-- The kit for /ratio-probe board b1; give_kit is defined further down.
local give_kit
local function give_kit_for_probe(player) return give_kit(player) end
-- Every test that builds something kits the player first (once per save) and
-- makes the surface daylit and peaceful; defined further down.
local ensure_kit
-- Probe and scene options that only read, report or remove: no kit for them.
-- Plain /ratio-probe, logistics, gleba, export and library are also safe in a real save.
local NO_KIT = { [""] = true, logistics = true, gleba = true, export = true, library = true, scripts = true, clear = true, shots = true, report = true }
local function wants_kit(param)
  param = param or ""
  if NO_KIT[param] or param:match("^gleba") or param:match("^cost") or param:match("^platforms") then return false end
  local last = param:match("(%S+)$")
  return not (last == "clear" or last == "report")
end

commands.add_command("ratio-selftest", "Builds a test rig to your right and measures latency, overflow and more. Add 'keep' to leave the rig.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  selftest.start(player, cmd.parameter == "keep")
end)

commands.add_command("ratio-probe", "Writes the game data Ratio reads (quality rolls, machines, recipes, statistics) to script-output/ratio-probe.txt. Stand in a logistic network for the full report. /ratio-probe space builds a platform and a silo and tests the hub, the silo and platform travel (script-output/ratio-probe-space.txt). /ratio-probe logistics checks and times logistics.contents reads on this surface, read-only (script-output/ratio-probe-logistics.txt). /ratio-probe gleba reads Gleba's production and kill statistics and its Ratio combinators, read-only (script-output/ratio-probe-gleba.txt and .csv); /ratio-probe gleba watch [minutes] logs every new premature wriggler on Gleba and whether eggs were beside it, plus eggs made and losses each minute, read-only (script-output/ratio-probe-gleba-watch.txt); /ratio-probe gleba stop ends it. /ratio-probe cost [seconds] times every Ratio combinator, read-only (script-output/ratio-probe-cost.txt). /ratio-probe platforms [minutes] watches every platform of your force (default 30 min): states and their events, renames, each trip's ETA predictions against the real arrival, and the cost of reading the fleet, read-only (script-output/ratio-probe-platforms.txt); /ratio-probe platforms stop ends it. /ratio-probe library compiles every library script against the game's prototypes (script-output/ratio-probe-library.txt). /ratio-probe trains builds test tracks and records train states and events (script-output/ratio-probe-trains.txt); /ratio-probe trains clear removes them. /ratio-probe scenarios answers the open questions of the planned scenario guides on its own surfaces (script-output/ratio-probe-scenarios.txt); /ratio-probe scenarios clear removes it. /ratio-probe board builds Ratio billboards and checks their prototypes, wires, editor and blueprints (script-output/ratio-probe-board.txt); /ratio-probe board clear removes them; /ratio-probe board b1 researches Ratio, gives the kit and builds the B1 check scene (TEST SAVES); /ratio-probe board report lists every board the mod knows. /ratio-probe gamealerts raises custom alerts on Nauvis and moves you to a platform and Fulgora to see whether they follow, one step per /ratio-probe gamealerts next (script-output/ratio-probe-gamealerts.txt; TEST SAVES); /ratio-probe gamealerts clear removes it. /ratio-probe spoil puts pentapod eggs set to spoil in 10 s into three chests and logs how they hatch and merge (script-output/ratio-probe-spoil.txt; TEST SAVES); /ratio-probe spoil clear removes the chests. /ratio-probe eggburn moves you to Gleba if needed (TEST SAVES), builds three chest-inserter-heating tower lanes and logs which eggs the inserters take and when the towers stop (script-output/ratio-probe-eggburn.txt; TEST SAVES); /ratio-probe eggburn clear removes it. /ratio-probe splitter builds twelve splitters with script-fed belts and logs where items go under each circuit setting (script-output/ratio-probe-splitter.txt; TEST SAVES); /ratio-probe splitter clear removes them. /ratio-probe wagon builds a station and a train of four wagons and logs where wagons stop, what a search at each point of the track finds, and each wagon's reads and their cost (script-output/ratio-probe-wagon.txt; TEST SAVES); /ratio-probe wagon clear removes it. /ratio-probe daylight builds a solar panel and an accumulator on each planet and on a platform, sweeps daytime and logs darkness and solar output (script-output/ratio-probe-daylight.txt; TEST SAVES); /ratio-probe daylight clear removes them. /ratio-probe overgrowth builds universe-mode radars on Gleba, Nauvis and a platform over Gleba, a landing pad with wire-set requests and a platform schedule interrupt on a radar signal, and logs what crosses and when (script-output/ratio-probe-overgrowth.txt; TEST SAVES); /ratio-probe overgrowth clear removes it. /ratio-probe wagonbp blueprints a track with a wagon reader wired to a Ratio combinator and pastes it onto empty ground, onto existing track and rotated, then builds the ghosts in both orders and logs which readers survive (script-output/ratio-probe-wagonbp.txt; TEST SAVES); /ratio-probe wagonbp clear removes it. /ratio-probe wirereads builds a wall with a gate and a stocked lab, both set to read, and logs signal G and signal L for 40 s while it opens the gate and starts research (script-output/ratio-probe-wirereads.txt; TEST SAVES); /ratio-probe wirereads clear removes it. /ratio-probe scripts writes the source of every Ratio combinator and billboard, grouped, read-only (script-output/ratio-probe-scripts.txt). /ratio-probe export writes the prototype data the VS Code extension needs (script-output/ratio-vscode-data.json).", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  if wants_kit(cmd.parameter) then ensure_kit(player) end
  if cmd.parameter == "space" then
    local ok, err = safe_call(probe_space.start, player)
    if not ok then player.print("[Ratio] Space probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "scenarios" or cmd.parameter == "scenarios clear" then
    local f = cmd.parameter == "scenarios" and probe_scenarios.start or probe_scenarios.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Scenario probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "trains" or cmd.parameter == "trains clear" then
    local f = cmd.parameter == "trains" and probe_trains.start or probe_trains.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Train probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "board" or cmd.parameter == "board clear" or cmd.parameter == "board report" or cmd.parameter == "board b1" or cmd.parameter == "board b2" or cmd.parameter == "board cost" then
    local f = ({ board = probe_board.start, ["board clear"] = probe_board.clear, ["board report"] = probe_board.report, ["board b1"] = probe_board.b1, ["board b2"] = probe_board.b2, ["board cost"] = probe_board.cost })[cmd.parameter]
    local ok, err = safe_call(f, player, give_kit_for_probe)
    if not ok then
      log("[ratio] board probe failed: " .. tostring(err))
      player.print("[Ratio] Board probe failed (logged): " .. tostring(err))
    end
    return
  end
  if cmd.parameter == "gamealerts" or cmd.parameter == "gamealerts next" or cmd.parameter == "gamealerts clear" then
    local f = ({ gamealerts = probe_alerts.start, ["gamealerts next"] = probe_alerts.next, ["gamealerts clear"] = probe_alerts.clear })[cmd.parameter]
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Alerts probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "eggburn" or cmd.parameter == "eggburn clear" then
    local f = cmd.parameter == "eggburn" and probe_eggburn.start or probe_eggburn.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Egg burner probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "wagon" or cmd.parameter == "wagon clear" then
    local f = cmd.parameter == "wagon" and probe_wagon.start or probe_wagon.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Wagon probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "splitter" or cmd.parameter == "splitter clear" then
    local f = cmd.parameter == "splitter" and probe_splitter.start or probe_splitter.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Splitter probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "wirereads" or cmd.parameter == "wirereads clear" then
    local f = cmd.parameter == "wirereads" and probe_wirereads.start or probe_wirereads.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Wire reads probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "wagonbp" or cmd.parameter == "wagonbp clear" then
    local f = cmd.parameter == "wagonbp" and probe_wagonbp.start or probe_wagonbp.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Wagon blueprint probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "scripts" then
    local ok, err = safe_call(probe_scripts.run, player)
    if not ok then player.print("[Ratio] Scripts probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "overgrowth" or cmd.parameter == "overgrowth clear" then
    local f = cmd.parameter == "overgrowth" and probe_overgrowth.start or probe_overgrowth.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Overgrowth probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "daylight" or cmd.parameter == "daylight clear" then
    local f = cmd.parameter == "daylight" and probe_daylight.start or probe_daylight.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Daylight probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "spoil" or cmd.parameter == "spoil clear" then
    local f = cmd.parameter == "spoil" and probe_spoil.start or probe_spoil.clear
    local ok, err = safe_call(f, player)
    if not ok then player.print("[Ratio] Spoil probe failed: " .. tostring(err)) end
    return
  end
  local watch = cmd.parameter and cmd.parameter:match("^gleba watch%s*(%d*)$")
  if watch then
    local ok, err = safe_call(probe_gleba.watch_start, player, tonumber(watch) or 60)
    if not ok then player.print("[Ratio] Gleba watch failed: " .. tostring(err)) end
    return
  end
  local pw = cmd.parameter and cmd.parameter:match("^platforms%s*(%d*)$")
  if pw then
    local ok, err = safe_call(probe_platforms.start, player, tonumber(pw) or 30)
    if not ok then player.print("[Ratio] Platform watch failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "platforms stop" then
    local ok, err = safe_call(probe_platforms.stop, player)
    if not ok then player.print("[Ratio] Platform watch stop failed: " .. tostring(err)) end
    return
  end
  local cost_s = cmd.parameter and cmd.parameter:match("^cost%s*(%d*)$")
  if cost_s then
    local ok, err = safe_call(probe_cost.start, player, tonumber(cost_s) or 10)
    if not ok then player.print("[Ratio] Cost probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "gleba stop" then
    local ok, err = safe_call(probe_gleba.watch_stop, player)
    if not ok then player.print("[Ratio] Gleba watch stop failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "gleba" then
    local ok, err = safe_call(probe_gleba.run, player)
    if not ok then player.print("[Ratio] Gleba probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "logistics" then
    local ok, err = safe_call(probe_logistics.run, player)
    if not ok then player.print("[Ratio] Logistics probe failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "export" then
    local ok, err = safe_call(probe_export.run, player)
    if not ok then player.print("[Ratio] Export failed: " .. tostring(err)) end
    return
  end
  if cmd.parameter == "library" then
    -- Compile every library script against the real prototypes.
    local lines, bad = {}, 0
    for _, e in ipairs(library) do
      local prog, err = compiler.compile(e.source, resolver)
      if not prog then
        bad = bad + 1
        lines[#lines + 1] = "ERROR " .. e.name .. ": " .. compiler.format_error(err)
      else
        local w = prog.warnings or {}
        lines[#lines + 1] = "ok    " .. e.name .. (#w > 0 and ("  warnings: " .. table.concat(w, " | ")) or "")
      end
    end
    lines[#lines + 1] = string.format("%d scripts, %d failed", #library, bad)
    helpers.write_file("ratio-probe-library.txt", table.concat(lines, "\n") .. "\n", false)
    player.print("[Ratio] Library: " .. lines[#lines] .. ". Details in script-output/ratio-probe-library.txt.")
    return
  end
  local ok, err = safe_call(probe.run, player)
  if not ok then player.print("[Ratio] Probe failed: " .. tostring(err)) end
end)

local SPACE_TEST = {
  space = function(p) buildtest_space.build(p) end,
  ["space clear"] = function(p) buildtest_space.clear(p) end,
  travel = function(p) buildtest_space.travel(p) end,
  deliver = function(p) buildtest_space.deliver(p) end,
  fill = function(p) buildtest_space.fill(p) end,
  report = function(p) buildtest_space.report(p) end,
  ["goto fulgora"] = function(p) buildtest_space.move(p, "fulgora") end,
  ["goto nauvis"] = function(p) buildtest_space.move(p, "nauvis") end,
}

commands.add_command("ratio-buildtest", "Builds a powered, stocked test factory to your right for the game-data tests (examples 6, 7 and 10). /ratio-buildtest clear removes it. Space Age tests: space (a platform and a Fulgora station), space clear, travel, deliver, fill, report, goto fulgora, goto nauvis.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local param = cmd.parameter and cmd.parameter:gsub("^%s+", ""):gsub("%s+$", "") or ""
  local space_cmd = SPACE_TEST[param]
  if space_cmd then
    local ok, err = safe_call(space_cmd, player)
    if not ok then player.print("[Ratio] /ratio-buildtest " .. param .. " failed: " .. tostring(err)) end
  elseif param == "clear" then
    buildtest.clear(player)
  elseif param == "" then
    buildtest.build(player)
  else
    player.print("[Ratio] Unknown option '" .. param .. "'. Use clear, space, space clear, travel, deliver, fill, report, goto fulgora or goto nauvis.")
  end
end)

-- Test kit for the robot-ghost test (spec 13.6). A mod command, so unlike /c
-- it does not disable achievements.
local KIT_EQUIPMENT = {
  { "fusion-reactor-equipment", 2 },
  { "exoskeleton-equipment", 4 },
  { "personal-roboport-mk2-equipment", 4 },
  { "battery-mk3-equipment", 8 },
}
-- The armor, equipment and robots are legendary. Ratio combinators stay normal:
-- a legendary one would read as #ratio-combinator@legendary in chests.
local KIT_QUALITY = "legendary"
local KIT_ITEMS = {
  { "construction-robot", 100, KIT_QUALITY },
  { entity.HOST, 10 },
  { "ratio-billboard-medium", 5 },
  { "ratio-billboard-large", 5 },
  { "ratio-billboard-xl", 5 },
  { "ratio-wagon-reader", 10 },
  { "constant-combinator", 5 },
  { "arithmetic-combinator", 10 },
  { "decider-combinator", 10 },
  { "selector-combinator", 10 },
  { "blueprint", 1 },
  { "deconstruction-planner", 1 },
  { "upgrade-planner", 1 },
  { "radar", 5, KIT_QUALITY },
  -- Building supplies, so a test can be extended without fetching anything.
  { "substation", 20 },
  { "medium-electric-pole", 50 },
  { "turbo-transport-belt", 200 },
  { "turbo-underground-belt", 20 },
  { "turbo-splitter", 20 },
  { "fast-inserter", 50 },
  { "bulk-inserter", 20 },
  { "steel-chest", 20 },
  { "pipe", 50 },
  { "landfill", 200 },
  { "rail", 200 },
  { "rail-signal", 20 },
  { "rail-chain-signal", 20 },
  { "train-stop", 5 },
  { "locomotive", 2 },
  { "cargo-wagon", 4 },
  { "fluid-wagon", 2 },
  { "nuclear-fuel", 5 },
}

commands.add_command("ratio-loadtest", "Performance test (milestone 7): /ratio-loadtest run measures 100, 500 and 2000 combinators and each program kind; /ratio-loadtest <count> [mixed|idle|small|medium|temporal|heavy|every|pass] measures one grid; /ratio-loadtest clear removes it. Results: script-output/ratio-loadtest.txt.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local ok, err = safe_call(loadtest.command, player, cmd.parameter)
  if not ok then player.print("[Ratio] Load test failed: " .. tostring(err)) end
end)

-- Gives the test kit; used by /ratio-kit, /ratio-showcase and /ratio-probe board b1.
function give_kit(player)
  if not player.character then
    player.print("[Ratio] You need a character for the kit. Leave remote view or the map editor first.")
    return
  end

  -- Wear the armor if the armor slot is free; otherwise it goes in the main inventory.
  local armor_inv = player.get_inventory(defines.inventory.character_armor)
  local main = player.get_inventory(defines.inventory.character_main)
  local armor, worn = nil, false
  if armor_inv and armor_inv.is_empty() then
    armor_inv.insert({ name = "mech-armor", quality = KIT_QUALITY })
    armor, worn = armor_inv[1], true
  elseif main.insert({ name = "mech-armor", quality = KIT_QUALITY }) > 0 then
    armor = main.find_item_stack("mech-armor")
  end
  if not (armor and armor.valid_for_read) then
    player.print("[Ratio] No room for the armor.")
    return
  end
  local grid = armor.grid or armor.create_grid()
  local placed, wanted = 0, 0
  for _, eq in ipairs(KIT_EQUIPMENT) do
    for _ = 1, eq[2] do
      wanted = wanted + 1
      if grid.put({ name = eq[1], quality = KIT_QUALITY }) then placed = placed + 1 end
    end
  end

  local missing = {}
  for _, it in ipairs(KIT_ITEMS) do
    local got = player.insert({ name = it[1], count = it[2], quality = it[3] or "normal" })
    if got < it[2] then missing[#missing + 1] = it[1] .. " x" .. (it[2] - got) end
  end

  -- Very fast robots for test saves. Robots have no speed cap and the research
  -- is infinite, so this is simply high: +5000% speed (51x). A robot uses
  -- energy per tile, so the battery gets the same boost to keep its range.
  -- Only ever raised, so research above this is kept.
  local force = player.force
  force.worker_robots_speed_modifier = math.max(force.worker_robots_speed_modifier, 50)
  force.worker_robots_battery_modifier = math.max(force.worker_robots_battery_modifier, 50)

  player.print(string.format("[Ratio] Kit given: legendary mech armor (%d of %d legendary equipment fitted)%s, 100 legendary construction robots, Ratio combinators and billboards, vanilla combinators, planners, radars, belts, inserters, chests, power, rails and trains. Robots are 51x faster.",
    placed, wanted, worn and ", worn" or " in your inventory"))
  if #missing > 0 then player.print("[Ratio] No room for: " .. table.concat(missing, ", ")) end
end

-- Before every test that builds: the kit once per player per save, then
-- daylight, peace with the enemy and the map charted around the player each time.
function ensure_kit(player)
  storage.ratio_kit_given = storage.ratio_kit_given or {}
  if not storage.ratio_kit_given[player.index] and player.character then
    give_kit(player)
    storage.ratio_kit_given[player.index] = true
  end
  local surface = player.surface
  pcall(function() surface.always_day = true end)
  pcall(function() surface.peaceful_mode = true end)
  pcall(function()
    local enemy = game.forces.enemy
    player.force.set_cease_fire(enemy, true)
    enemy.set_cease_fire(player.force, true)
  end)
  pcall(function()
    local p = player.position
    player.force.chart(surface, { { p.x - 160, p.y - 160 }, { p.x + 160, p.y + 160 } })
  end)
end

commands.add_command("ratio-kit", "Gives you a mech armor with fusion reactors, roboports, exoskeletons and batteries, plus robots and Ratio combinators for testing.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  give_kit(player)
end)

commands.add_command("ratio-showcase", "Builds six scenes for screenshots to your right, on concrete with brick borders, and gives you the test kit. /ratio-showcase clear removes them. Notes: script-output/ratio-showcase.txt.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local ok, err
  if cmd.parameter == "clear" then ok, err = safe_call(showcase.clear, player)
  else ok, err = safe_call(showcase.build, player, give_kit) end
  if not ok then player.print("[Ratio] Showcase failed: " .. tostring(err)) end
end)

commands.add_command("ratio-scene", "Builds the setup from a scenario guide to your right, ready for its screenshot: /ratio-scene alarms (logistics stock alarms), /ratio-scene trains (stuck train alarm), /ratio-scene billboard (billboard screens; then /ratio-scene shots), /ratio-scene crusher (vanilla vs Ratio crusher feed on a platform; then report or shots), /ratio-scene steam, nuclear, aquilo, belt, ore, priority, outpost, sorter, scrap, mall (the new guides; then shots), /ratio-scene power (Ratio with no, low and cut power beside vanilla; then report), /ratio-scene eggs (the egg burner, on Gleba; moves you there in a test save), /ratio-scene split (the steered belt split guide: a turbo belt split three ways), /ratio-scene merge (the steered belt merge guide: three turbo belts merged evenly onto one), /ratio-scene balance (steered splitter chains against vanilla splitter trees on all four belt tiers; writes script-output/ratio-scene-balance.txt after 2 minutes), /ratio-scene drain (steered merges against vanilla ones on all four belt tiers, three sources onto one belt; writes script-output/ratio-scene-drain.txt), /ratio-scene unload (even train unloading: four stations, vanilla and Ratio, equal and uneven loads; writes script-output/ratio-scene-unload.txt when the trains are empty), /ratio-scene cargo (two-way cargo: one wagon unloads and loads mixed items at a landing pad and an outpost; writes script-output/ratio-scene-cargo.txt), /ratio-scene gamealerts (five combinators raising game alerts: a switch, joined lines, a timer, a flicker, one switched off). /ratio-scene overgrowth (the overgrowth soil guide: a Gleba combinator that orders biter eggs by radar from a platform when a batch is ready, with scripted trips and Nauvis supply; writes script-output/ratio-scene-overgrowth.txt; TEST SAVES). /ratio-scene clear removes it. Notes: script-output/ratio-scene.txt.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local param = cmd.parameter and cmd.parameter:gsub("^%s+", ""):gsub("%s+$", "") or ""
  if wants_kit(param) then ensure_kit(player) end
  local ok, err
  if param == "clear" then ok, err = safe_call(scenes.clear, player)
  elseif param == "shots" then ok, err = safe_call(scenes.shots, player)
  elseif param == "report" then ok, err = safe_call(scenes.report, player)
  else ok, err = safe_call(scenes.build, player, param) end
  if not ok then player.print("[Ratio] Scene failed: " .. tostring(err)) end
end)

commands.add_command("ratio-railnet", "Large rail networks for testing the trains built-in, on a separate lab surface. /ratio-railnet build [size] [percent] builds size x size roundabouts with stations, and trains on that percentage of them (defaults 8 and 40). /ratio-railnet report measures for 60 s. /ratio-railnet visit goes there and back. /ratio-railnet clear deletes the surface. /ratio-railnet probe checks the track-laying turtle.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local param = cmd.parameter and cmd.parameter:gsub("^%s+", ""):gsub("%s+$", "") or ""
  local word, arg = param:match("^(%S*)%s*(.*)$")
  local f = ({ probe = railnet.probe, visit = railnet.visit, build = railnet.build, report = railnet.report, clear = railnet.clear })[word]
  if not f then
    player.print("[Ratio] Use /ratio-railnet build [size] [percent], report, visit, clear or probe.")
    return
  end
  local ok, err = safe_call(f, player, arg)
  if not ok then player.print("[Ratio] /ratio-railnet " .. param .. " failed: " .. tostring(err)) end
end)

return M
