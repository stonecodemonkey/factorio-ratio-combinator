-- Ratio combinator: entity lifecycle, running programs, blueprint tags,
-- settings paste and player commands (spec sections 3.3 and 13.5).
local entity = require("ratio/entity")
local program = require("ratio/program")
local blueprint = require("ratio/blueprint")
local compiler = require("ratio/compiler")
local library = require("ratio/library")
local resolver = require("ratio/resolver")
local gui = require("ratio/gui")
local display = require("ratio/display")
local board = require("ratio/board")
local trains = require("ratio/trains")
local undo = require("ratio/undo")
local game_alerts = require("ratio/game_alerts")
local wagon_reader = require("ratio/wagon_reader")
-- Development tools: the test commands and their tick hooks. A release zip
-- replaces ratio/devtools.lua with a stub that returns an empty table
-- (tools/package.py), so the hooks are missing and devtools becomes nil.
local devtools = require("ratio/devtools")
if type(devtools) ~= "table" or not devtools.before_tick then devtools = nil end

-- pcall availability is one of the things the self-test checks; don't depend on it.
local safe_call = pcall or function(f, ...) return true, f(...) end

------------------------------------------------------------------------
-- Lifecycle
------------------------------------------------------------------------
script.on_init(function()
  entity.init_storage()
  gui.init_storage()
  wagon_reader.init_storage()
end)

-- A save that had researched the Ratio technology before the billboards existed gets their
-- recipes too (spec 14.2).
local function unlock_new_recipes()
  for _, force in pairs(game.forces) do
    local tech = force.technologies["ratio-combinator"]
    if tech and tech.researched then
      for _, effect in pairs(tech.prototype.effects) do
        if effect.type == "unlock-recipe" and force.recipes[effect.recipe] then
          force.recipes[effect.recipe].enabled = true
        end
      end
    end
  end
end

script.on_configuration_changed(function()
  entity.init_storage()
  unlock_new_recipes()
  gui.init_storage()
  wagon_reader.init_storage()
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
  if wagon_reader.is_reader(ent) then
    wagon_reader.on_built(e)
    return
  end
  if not (ent and ent.valid and entity.is_ratio(ent.name)) then return end
  local source = e.tags and e.tags[blueprint.TAG]
  local rec = entity.register(ent, source)
  if e.tags and e.tags[game_alerts.TAG] then game_alerts.set(rec, ent.unit_number, true) end
  if devtools and devtools.on_ratio_event then devtools.on_ratio_event("built", e) end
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
  if entity.is_ratio(dst.name) then
    local srec = entity.get(src)
    local rec = entity.register(dst, srec and srec.source)
    if srec and srec.game_alerts then game_alerts.set(rec, dst.unit_number, true) end
  elseif entity.is_helper(dst.name) then
    dst.destroy() -- the cloned host gets fresh helpers of its own
  elseif dst.name == wagon_reader.NAME then
    wagon_reader.register(dst)
  end
end)

local function remove(unit)
  local rec = storage.combinators[unit]
  if rec then
    display.forget(rec)
    board.forget(rec)
    game_alerts.stop(rec, unit)
  end
  gui.forget(unit)
  entity.unregister(unit)
  program.forget(unit)
end

-- Undo keeps the program (ratio/undo.lua).
script.on_event(defines.events.on_player_mined_entity, function(e)
  safe_call(undo.on_removed, e.player_index, e.entity)
end)
script.on_event(defines.events.on_marked_for_deconstruction, function(e)
  if e.player_index then safe_call(undo.on_removed, e.player_index, e.entity) end
end)
script.on_event(defines.events.on_undo_applied, function(e)
  safe_call(undo.on_undo_applied, e)
end)

script.on_event(defines.events.on_object_destroyed, function(e)
  if e.type == defines.target_type.entity then
    remove(e.useful_id)
    wagon_reader.forget(e.useful_id)
  end
end)

------------------------------------------------------------------------
-- Trains: stuck timers and arrivals for the trains built-in
------------------------------------------------------------------------
script.on_event(defines.events.on_train_changed_state, function(e)
  safe_call(trains.on_state, e)
  if devtools and devtools.on_train_state then devtools.on_train_state(e) end
end)
script.on_event(defines.events.on_train_created, function(e)
  safe_call(trains.on_created, e)
  if devtools and devtools.on_train_created then devtools.on_train_created(e) end
end)
script.on_event(defines.events.on_space_platform_changed_state, function(e)
  if devtools and devtools.on_platform_state then devtools.on_platform_state(e) end
end)

------------------------------------------------------------------------
-- Running programs
------------------------------------------------------------------------
script.on_event(defines.events.on_tick, function(e)
  -- /ratio-loadtest times exactly this loop (milestone 7).
  local timing = devtools and devtools.before_tick(e)
  local writes_before, skipped_before = program.writes, program.skipped

  local budget = settings.global["ratio-op-budget"].value
  local total = 0
  local over = 0
  -- /ratio-probe cost times each combinator; nil unless that probe is running.
  local cost = devtools and devtools.cost and devtools.cost()
  for unit, rec in pairs(storage.combinators) do
    if rec.entity.valid then
      if cost then cost.before(unit) end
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
      -- A billboard's screen, on its own tick in ten (spec 14.4, 14.6).
      if rec.kind == "board" then safe_call(board.tick, rec, unit, e.tick) end
      if cost then cost.after(unit, ok and result or 0) end
    else
      remove(unit)
    end
  end
  storage.ops_last_tick = total
  if storage.undo_pending and #storage.undo_pending > 0 then safe_call(undo.tick) end
  if devtools then
    devtools.after_tick(timing, total, program.writes - writes_before, over, program.skipped - skipped_before)
  end
end)

-- Re-create a missing helper or wire once a second (spec 3.1), and keep game
-- alerts up (spec 16.2).
script.on_nth_tick(60, function(e)
  for unit, rec in pairs(storage.combinators) do
    if not entity.ensure(rec) then remove(unit) end
  end
  if storage.game_alert_hosts then safe_call(game_alerts.refresh, e.tick) end
  safe_call(wagon_reader.update)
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
  if wagon_reader.is_reader(e.entity) then   -- its ghost too: never the constant combinator's window
    wagon_reader.on_opened(game.get_player(e.player_index), e.entity)
    return
  end
  local rec = entity.get(e.entity)
  if rec then
    gui.open(game.get_player(e.player_index), rec)
  elseif entity.is_ghost(e.entity) then
    gui.open_ghost(game.get_player(e.player_index), e.entity)
  elseif devtools and devtools.on_gui_opened then
    devtools.on_gui_opened(e)
  end
end)

script.on_event(defines.events.on_gui_closed, function(e)
  if wagon_reader.on_closed(e) then return end
  gui.on_closed(e)
end)
script.on_event(defines.events.on_gui_click, function(e)
  if wagon_reader.on_click(e) then return end
  gui.on_click(e)
end)
script.on_event(defines.events.on_gui_elem_changed, gui.on_elem_changed)
script.on_event(defines.events.on_gui_selection_state_changed, gui.on_selection_changed)
script.on_event(defines.events.on_gui_checked_state_changed, gui.on_checked)

script.on_event(defines.events.on_player_removed, function(e)
  storage.editors[e.player_index] = nil
  display.reset_viewers()
end)

script.on_event(defines.events.on_player_created, function() display.reset_viewers() end)

script.on_event(defines.events.on_runtime_mod_setting_changed, function(e)
  if e.setting == "ratio-alt-text" then display.reset_viewers() end
end)

script.on_event(defines.events.on_player_setup_blueprint, blueprint.on_setup_blueprint)

-- The program of a Ratio combinator, or of its ghost (from its tags), and
-- whether it raises game alerts.
local function source_of(ent)
  local rec = entity.get(ent)
  if rec then return rec.source or "", rec.game_alerts == true end
  if entity.is_ghost(ent) then
    local tags = ent.tags or {}
    return tags[blueprint.TAG] or "", tags[game_alerts.TAG] == true
  end
end

local function on_pasted(e)
  local source, alerts = source_of(e.source)
  if entity.is_ghost(e.destination) then
    if source then
      local tags = e.destination.tags or {}
      tags[blueprint.TAG] = source
      tags[game_alerts.TAG] = alerts or nil
      e.destination.tags = tags
    end
    return
  end
  local drec = entity.get(e.destination)
  if not drec then return end
  if source then game_alerts.set(drec, e.destination.unit_number, alerts) end
  if drec.kind == "board" then
    -- Lamp settings may have come with the paste; a board's lamp stays on (spec 14.2).
    entity.keep_board_on(e.destination)
    if source then drec.source = source end
    return
  end
  if source then
    drec.source = source
  else
    -- Settings from a vanilla combinator: clear them so the host emits nothing itself.
    local cb = e.destination.get_control_behavior()
    if cb then safe_call(function() cb.parameters = nil end) end
  end
end

script.on_event(defines.events.on_entity_settings_pasted, function(e)
  on_pasted(e)
  if devtools and devtools.on_ratio_event then devtools.on_ratio_event("pasted", e) end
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
  local _, err = compiler.compile(source, resolver, program.compile_opts(rec))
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

-- /ratio-load takes a library script's name, or with the dev tools a spec example's name.
local LIBRARY_BY_NAME, LIBRARY_NAMES = {}, {}
for _, e in ipairs(library) do
  LIBRARY_BY_NAME[e.name] = e.source
  LIBRARY_NAMES[#LIBRARY_NAMES + 1] = e.name
end

commands.add_command("ratio-load", "Loads a library script into the hovered Ratio combinator: /ratio-load <name>. /ratio-load alone lists the names.", function(cmd)
  local player = cmd.player_index and game.get_player(cmd.player_index)
  if not player then return end
  local name = cmd.parameter
  local examples = devtools and devtools.examples or {}
  local source = name and (LIBRARY_BY_NAME[name] or examples[name])
  if not source then
    player.print("[Ratio] Library: " .. table.concat(LIBRARY_NAMES, ", "))
    local names = {}
    for n in pairs(examples) do names[#names + 1] = n end
    if #names > 0 then
      table.sort(names)
      player.print("[Ratio] Spec examples: " .. table.concat(names, ", "))
    end
    return
  end
  local rec = selected_record(player)
  if not rec then return end
  set_source(player, rec, source, "'" .. name .. "'")
end)
