-- Ratio combinator: entity lifecycle, running programs, blueprint tags,
-- settings paste and test commands (spec sections 3.3 and 13.5).
local entity = require("ratio/entity")
local program = require("ratio/program")
local blueprint = require("ratio/blueprint")
local selftest = require("ratio/selftest")
local compiler = require("ratio/compiler")
local examples = require("ratio/examples")
local library = require("ratio/library")
local resolver = require("ratio/resolver")
local gui = require("ratio/gui")
local display = require("ratio/display")
local probe = require("ratio/probe")
local probe_space = require("ratio/probe_space")
local buildtest = require("ratio/buildtest")
local buildtest_space = require("ratio/buildtest_space")
local showcase = require("ratio/showcase")
local loadtest = require("ratio/loadtest")

-- pcall availability is one of the things the self-test checks; don't depend on it.
local safe_call = pcall or function(f, ...) return true, f(...) end

------------------------------------------------------------------------
-- Lifecycle
------------------------------------------------------------------------
script.on_init(function()
  entity.init_storage()
  gui.init_storage()
end)

script.on_configuration_changed(function()
  entity.init_storage()
  gui.init_storage()
  display.reset_viewers()
  for unit, rec in pairs(storage.combinators) do
    if entity.ensure(rec) then
      -- A new mod version may number temporal call sites differently.
      program.reset_state(rec)
    else
      entity.unregister(unit)
    end
  end
end)

------------------------------------------------------------------------
-- Building and removing
------------------------------------------------------------------------
local function on_built(e)
  local ent = e.entity
  if not (ent and ent.valid and ent.name == entity.HOST) then return end
  local source = e.tags and e.tags[blueprint.TAG]
  entity.register(ent, source)
end

for _, ev in pairs({
  defines.events.on_built_entity,
  defines.events.on_robot_built_entity,
  defines.events.on_space_platform_built_entity,
  defines.events.script_raised_built,
  defines.events.script_raised_revive,
}) do
  script.on_event(ev, on_built)
end

script.on_event(defines.events.on_entity_cloned, function(e)
  local src, dst = e.source, e.destination
  if not (dst and dst.valid) then return end
  if dst.name == entity.HOST then
    local srec = entity.get(src)
    entity.register(dst, srec and srec.source)
  elseif entity.is_helper(dst.name) then
    dst.destroy() -- the cloned host gets fresh helpers of its own
  end
end)

local function remove(unit)
  local rec = storage.combinators[unit]
  if rec then display.forget(rec) end
  gui.forget(unit)
  entity.unregister(unit)
  program.forget(unit)
end

script.on_event(defines.events.on_object_destroyed, function(e)
  if e.type == defines.target_type.entity then
    remove(e.useful_id)
  end
end)

------------------------------------------------------------------------
-- Running programs
------------------------------------------------------------------------
script.on_event(defines.events.on_tick, function(e)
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

  -- /ratio-loadtest times exactly this loop (milestone 7).
  local timing = storage.loadtest and storage.loadtest.stage and loadtest.before_tick()
  local writes_before, skipped_before = program.writes, program.skipped

  local budget = settings.global["ratio-op-budget"].value
  local total = 0
  local over = 0
  for unit, rec in pairs(storage.combinators) do
    if rec.entity.valid then
      local ok, result = safe_call(program.run, rec, unit, rec.budget or budget, e.tick)
      if ok then
        total = total + result
        if rec.status == "over_budget" then over = over + 1 end
      else
        -- A bug in the mod's runtime: stop this combinator, keep the game running (spec 3.5).
        local message = "internal error: " .. tostring(result)
        if rec.error ~= message then log("[ratio] combinator " .. unit .. " " .. message) end
        rec.status = "error"
        rec.error = message
      end
    else
      remove(unit)
    end
  end
  storage.ops_last_tick = total
  if timing then loadtest.after_tick(total, program.writes - writes_before, over, program.skipped - skipped_before) end

  -- After the programs, so a change the probe makes shows in the next run.
  if storage.space_probe then safe_call(probe_space.tick) end
  if storage.space_test and storage.space_test.trip then safe_call(buildtest_space.tick) end
end)

-- Re-create a missing helper or wire once a second (spec 3.1).
script.on_nth_tick(60, function()
  for unit, rec in pairs(storage.combinators) do
    if not entity.ensure(rec) then remove(unit) end
  end
end)

-- Status, icons, alt-mode text and open editors (spec 3.3 on_nth_tick(10)).
script.on_nth_tick(10, function()
  for _, rec in pairs(storage.combinators) do
    display.refresh(rec)
  end
  gui.refresh_all()
end)

------------------------------------------------------------------------
-- GUI, blueprints and paste
------------------------------------------------------------------------
script.on_event(defines.events.on_gui_opened, function(e)
  local rec = entity.get(e.entity)
  if rec then
    gui.open(game.get_player(e.player_index), rec)
  end
end)

script.on_event(defines.events.on_gui_closed, gui.on_closed)
script.on_event(defines.events.on_gui_click, gui.on_click)
script.on_event(defines.events.on_gui_elem_changed, gui.on_elem_changed)
script.on_event(defines.events.on_gui_selection_state_changed, gui.on_selection_changed)

script.on_event(defines.events.on_player_removed, function(e)
  storage.editors[e.player_index] = nil
  display.reset_viewers()
end)

script.on_event(defines.events.on_player_created, function() display.reset_viewers() end)

script.on_event(defines.events.on_runtime_mod_setting_changed, function(e)
  if e.setting == "ratio-alt-text" then display.reset_viewers() end
end)

script.on_event(defines.events.on_player_setup_blueprint, blueprint.on_setup_blueprint)

script.on_event(defines.events.on_entity_settings_pasted, function(e)
  local drec = entity.get(e.destination)
  if not drec then return end
  local srec = entity.get(e.source)
  if srec then
    drec.source = srec.source
  else
    -- Settings from a vanilla combinator: clear them so the host emits nothing itself.
    local cb = e.destination.get_control_behavior()
    if cb then safe_call(function() cb.parameters = nil end) end
  end
end)

------------------------------------------------------------------------
-- Commands
------------------------------------------------------------------------
local function selected_record(player)
  local rec = entity.get(player.selected)
  if not rec then player.print("[Ratio] Hover over a Ratio combinator first.") end
  return rec
end

local function count_keys(map)
  local c = 0
  for _ in pairs(map or {}) do c = c + 1 end
  return c
end

commands.add_command("ratio-info", "Shows the program, status and values of the hovered Ratio combinator.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local rec = selected_record(player)
  if not rec then return end
  local unit = rec.entity.unit_number
  local function helper_state(h) return (h and h.valid) and "ok" or "MISSING" end
  local first_line = (rec.source or ""):match("^[^\n]*") or ""
  -- Every line goes to chat and to factorio-current.log.
  local real_player = player
  player = {
    print = function(text)
      real_player.print(text)
      log(text)
    end,
  }
  player.print(string.format("[Ratio] #%d  status=%s  ops last tick=%s (budget %d; rough estimate at 30 signals per wire: %s)  outputs red=%d green=%d  helpers %s/%s",
    unit, rec.status or "?", tostring(rec.last_ops or 0), rec.budget or settings.global["ratio-op-budget"].value,
    tostring(program.estimate(unit) or "?"), count_keys(rec.last_out.red), count_keys(rec.last_out.green),
    helper_state(rec.out_red), helper_state(rec.out_green)))
  player.print("[Ratio] source: " .. ((rec.source or "") == "" and "(empty)" or ("'" .. first_line .. "' ...")))
  if rec.error then player.print("[Ratio] error: " .. rec.error) end
  for _, w in ipairs(program.warnings(unit)) do player.print("[Ratio] warning: " .. w) end
  for _, s in ipairs(rec.shows or {}) do
    player.print("[Ratio]   " .. s[1] .. (s[2] and (": " .. s[2]) or ""))
  end
  for _, a in ipairs(rec.alerts or {}) do
    player.print("[Ratio]   " .. a[1] .. ": " .. a[2])
  end
  local total = storage.ops_last_tick or 0
  if total > settings.global["ratio-ops-warning"].value then
    player.print("[Ratio] All Ratio combinators used " .. total .. " ops last tick, above the warning threshold. Consider every blocks for heavy programs.")
  end
end)

local function set_source(player, rec, source, label)
  rec.source = source
  rec.watch = nil
  program.forget(rec.entity.unit_number)
  local _, err = compiler.compile(source, resolver)
  if err then
    player.print("[Ratio] " .. label .. " loaded, but it does not compile: " .. compiler.format_error(err))
  else
    player.print("[Ratio] " .. label .. " loaded and running.")
  end
end

commands.add_command("ratio-set-source", "Sets the hovered Ratio combinator's program. Write \\n for a new line: /ratio-set-source out red red_in\\nout green green_in", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local rec = selected_record(player)
  if not rec then return end
  local source = (cmd.parameter or ""):gsub("\\n", "\n")
  set_source(player, rec, source, "Program")
end)

-- /ratio-load takes a library script's name or a spec example's name.
local LIBRARY_BY_NAME, LIBRARY_NAMES = {}, {}
for _, e in ipairs(library) do
  LIBRARY_BY_NAME[e.name] = e.source
  LIBRARY_NAMES[#LIBRARY_NAMES + 1] = e.name
end

commands.add_command("ratio-load", "Loads a library script or a spec example into the hovered Ratio combinator: /ratio-load <name>. /ratio-load alone lists the names.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local name = cmd.parameter
  local source = name and (LIBRARY_BY_NAME[name] or examples[name])
  if not source then
    local names = {}
    for n in pairs(examples) do names[#names + 1] = n end
    table.sort(names)
    player.print("[Ratio] Library: " .. table.concat(LIBRARY_NAMES, ", "))
    player.print("[Ratio] Spec examples: " .. table.concat(names, ", "))
    return
  end
  local rec = selected_record(player)
  if not rec then return end
  set_source(player, rec, source, "'" .. name .. "'")
end)

commands.add_command("ratio-selftest", "Builds a test rig to your right and measures latency, overflow and more. Add 'keep' to leave the rig.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  selftest.start(player, cmd.parameter == "keep")
end)

commands.add_command("ratio-probe", "Writes the game data Ratio reads (quality rolls, machines, recipes, statistics) to script-output/ratio-probe.txt. Stand in a logistic network for the full report. /ratio-probe space builds a platform and a silo and tests the hub, the silo and platform travel (script-output/ratio-probe-space.txt). /ratio-probe library compiles every library script against the game's prototypes (script-output/ratio-probe-library.txt).", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  if cmd.parameter == "space" then
    local ok, err = safe_call(probe_space.start, player)
    if not ok then player.print("[Ratio] Space probe failed: " .. tostring(err)) end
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
  { "constant-combinator", 5 },
  { "blueprint", 1 },
}

commands.add_command("ratio-loadtest", "Performance test (milestone 7): /ratio-loadtest run measures 100, 500 and 2000 combinators and each program kind; /ratio-loadtest <count> [mixed|idle|small|medium|temporal|heavy|every|pass] measures one grid; /ratio-loadtest clear removes it. Results: script-output/ratio-loadtest.txt.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local ok, err = safe_call(loadtest.command, player, cmd.parameter)
  if not ok then player.print("[Ratio] Load test failed: " .. tostring(err)) end
end)

-- Gives the test kit; used by /ratio-kit and /ratio-showcase.
local function give_kit(player)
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

  player.print(string.format("[Ratio] Kit given: legendary mech armor (%d of %d legendary equipment fitted)%s, 100 legendary construction robots, 10 Ratio combinators, 5 constant combinators, a blueprint. Robots are 51x faster.",
    placed, wanted, worn and ", worn" or " in your inventory"))
  if #missing > 0 then player.print("[Ratio] No room for: " .. table.concat(missing, ", ")) end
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
