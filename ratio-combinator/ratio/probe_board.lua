-- /ratio-probe board: milestone B0 of the Ratio billboard (spec 14.8). TEST SAVES ONLY: it lays
-- refined concrete to the player's right and builds there. It answers the (probe) items of
-- spec section 14 for the lamp-type billboard prototypes and writes them to
-- script-output/ratio-probe-board.txt, with day and night screenshots in
-- script-output/ratio-probe-board/:
--   1. Boxes: the boards' bounding and selection boxes, and whether a belt fits behind, under
--      the screen and in front of a 5 x 1 footprint.
--   2. Power: status and energy of powered boards and of one with no pole; the screenshots
--      show whether picture_on (the screen light) is drawn only while powered.
--   3. Wires: the default control behavior of a wired lamp, its status, and whether it stays
--      on once circuit_enable_disable is false; get_signals on the lamp's red and green
--      connectors against two constant combinators.
--   4. Editor: player.opened = board raises on_gui_opened, and the lamp window can be
--      replaced by a frame (as the Ratio editor replaces the combinator's). Click a board
--      yourself afterwards: each click is appended to the report.
--   5. Rich text: a program with "[item=iron-plate]" in a show label compiles, round-trips
--      through the editor's text box, and reaches rec.shows unchanged.
--   6. Blueprints: a blueprinted board keeps a ratio_source tag through a ghost and revive.
--   7. Text cost: 200 draw_text objects created, changed and destroyed, timed.
-- The scene stays; /ratio-probe board clear removes it.
local entity = require("ratio/entity")
local compiler = require("ratio/compiler")
local resolver = require("ratio/resolver")
local gui = require("ratio/gui")
local board = require("ratio/board")

local M = {}

local FILE = "ratio-probe-board.txt"
local WAIT = 120          -- ticks before the checks that need the game to settle
local SIZES = { "medium", "large", "xl" }
local RICH = 'show "[item=iron-plate] Iron plates" 5\nshow "Plain" 7'
local TAG_SOURCE = 'show "From the tag" 1'

local function put(parts, append)
  helpers.write_file(FILE, parts, append ~= false)
  helpers.write_file(FILE, "\n", true)
end

local function line(...)
  put(table.concat({ ... }))
end

local STATUS = {}
for k, v in pairs(defines.entity_status) do STATUS[v] = k end
local GUI_TYPE = {}
for k, v in pairs(defines.gui_type) do GUI_TYPE[v] = k end

local function status(e)
  if not (e and e.valid) then return "(gone)" end
  return tostring(STATUS[e.status] or e.status)
end

local function is_board(e)
  return e and e.valid and e.name:find("^ratio%-billboard%-") ~= nil
end
M.is_board = is_board

local function signals_text(list)
  if not list then return "nil" end
  local parts = {}
  for _, s in ipairs(list) do
    parts[#parts + 1] = string.format("%s/%s=%d", s.signal.type or "item", s.signal.name, s.count)
  end
  return "{" .. table.concat(parts, ", ") .. "}"
end

local function box_text(b)
  return string.format("(%.2f, %.2f) to (%.2f, %.2f)", b.left_top.x, b.left_top.y, b.right_bottom.x, b.right_bottom.y)
end

function M.clear(player)
  local p = storage.board_probe
  if p then
    for _, e in pairs(p.entities or {}) do if e.valid then e.destroy() end end
    for _, f in pairs(p.frames or {}) do if f.valid then f.destroy() end end
    if p.unit then entity.unregister(p.unit) end
  end
  storage.board_probe = nil
  if player then player.print("[Ratio] Board probe removed (the concrete stays).") end
end

local function find(root, name)
  if root.name == name then return root end
  for _, child in pairs(root.children) do
    local hit = find(child, name)
    if hit then return hit end
  end
end

function M.start(player)
  M.clear()
  local s = player.surface
  local force = player.force
  local x0 = math.floor(player.position.x) + 4
  local y0 = math.floor(player.position.y)
  local area = { { x0 - 1, y0 - 10 }, { x0 + 48, y0 + 13 } }
  for _, e in pairs(s.find_entities_filtered({ area = area })) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  local tiles = {}
  for x = area[1][1], area[2][1] - 1 do
    for y = area[1][2], area[2][2] - 1 do tiles[#tiles + 1] = { name = "refined-concrete", position = { x, y } } end
  end
  s.set_tiles(tiles)

  local p = { tick0 = game.tick, player = player.index, entities = {}, frames = {}, x0 = x0, y0 = y0, surface = s.index }
  storage.board_probe = p
  local function make(key, spec)
    spec.force = force
    local e = s.create_entity(spec)
    p.entities[key] = e
    return e
  end

  put({ "", "Ratio billboard probe (B0), tick ", tostring(game.tick), ", surface ", s.name }, false)

  -- Boards on a 1-tile row (an odd width centres on a half tile), one with no pole in reach.
  local row = y0 + 0.5
  make("medium", { name = "ratio-billboard-medium", position = { x0 + 3.5, row } })
  make("large", { name = "ratio-billboard-large", position = { x0 + 13, row } })
  make("xl", { name = "ratio-billboard-xl", position = { x0 + 25, row } })
  make("unpowered", { name = "ratio-billboard-medium", position = { x0 + 42.5, row } })

  local iface = make("iface", { name = "electric-energy-interface", position = { x0 + 8, y0 + 6 } })
  iface.electric_buffer_size = 1e9
  iface.power_production = 1e8
  local a = make("pole1", { name = "substation", position = { x0 + 8, y0 + 3 } })
  local b = make("pole2", { name = "substation", position = { x0 + 24, y0 + 3 } })
  pcall(function()
    a.get_wire_connector(defines.wire_connector_id.pole_copper, true)
      .connect_to(b.get_wire_connector(defines.wire_connector_id.pole_copper, true))
  end)

  -- Two constant combinators wired to the medium board's red and green connectors.
  local W = defines.wire_connector_id
  local function source(key, x, slots)
    local cc = make(key, { name = "constant-combinator", position = { x, y0 + 3.5 } })
    local section = cc.get_or_create_control_behavior().get_section(1) or cc.get_control_behavior().add_section()
    for i, sl in ipairs(slots) do
      section.set_slot(i, { value = { type = sl[1], name = sl[2], quality = "normal", comparator = "=" }, min = sl[3] })
    end
    return cc
  end
  local red_cc = source("red_cc", x0 + 0.5, { { "item", "iron-plate", 5 }, { "virtual", "signal-A", 7 } })
  local green_cc = source("green_cc", x0 + 5.5, { { "virtual", "signal-B", 3 } })
  local board = p.entities.medium
  local wired_red = board.get_wire_connector(W.circuit_red, true).connect_to(red_cc.get_wire_connector(W.circuit_red, true))
  local wired_green = board.get_wire_connector(W.circuit_green, true).connect_to(green_cc.get_wire_connector(W.circuit_green, true))
  line("Wires connected by script: red ", tostring(wired_red), ", green ", tostring(wired_green))

  -- 3. The default control behavior of a lamp once wired.
  local cb = board.get_control_behavior()
  if cb then
    local cond = cb.circuit_condition
    line("Wired board control behavior: ", cb.object_name, "; circuit_enable_disable = ", tostring(cb.circuit_enable_disable),
      "; condition ", serpent.line(cond), "; use_colors = ", tostring(cb.use_colors))
  else
    line("Wired board: no control behavior after wiring")
  end

  -- 1. Boxes and what fits around a 5 x 1 footprint.
  line("")
  line("1. Boxes")
  for _, key in ipairs({ "medium", "large", "xl" }) do
    local e = p.entities[key]
    line("  ", key, ": bounding ", box_text(e.bounding_box), ", selection ", box_text(e.selection_box))
  end
  local fits = {}
  for _, t in ipairs({ { "behind (north)", -1 }, { "under the screen", -2.5 }, { "under the screen, 3 up", -3.5 }, { "in front (south)", 1.5 }, { "in the footprint", 0.5 } }) do
    local ok = s.can_place_entity({ name = "transport-belt", position = { x0 + 3.5, y0 + t[2] }, force = force })
    fits[#fits + 1] = t[1] .. " " .. (ok and "fits" or "blocked")
  end
  line("  A belt beside the medium board: ", table.concat(fits, "; "))

  -- 5. Rich text: compile, the editor's text box, and the shows a run makes.
  line("")
  line("5. Rich text")
  local prog, err = compiler.compile(RICH, resolver)
  line("  Compiles: ", prog and "yes" or ("no: " .. compiler.format_error(err)))
  local host = make("rich", { name = entity.HOST, position = { x0 + 1.5, y0 + 8 } })
  local rec = entity.register(host, RICH)
  p.unit = host.unit_number
  local ok_gui, why = pcall(function()
    gui.open(player, rec)
    local frame = player.gui.screen[gui.FRAME]
    local box = frame and find(frame, "ratio_source")
    line("  Editor text box holds the source unchanged: ", tostring(box and box.text == RICH), box and "" or " (no text box found)")
    gui.close(player)
  end)
  if not ok_gui then line("  Editor check failed: ", tostring(why)) end

  -- 6. Blueprint tags through a ghost.
  line("")
  line("6. Blueprints")
  local inv = game.create_inventory(1)
  local ok_bp, why_bp = pcall(function()
    inv.insert({ name = "blueprint" })
    local bp = inv[1]
    bp.create_blueprint({ surface = s, force = force, area = { { x0 + 1, y0 }, { x0 + 6, y0 + 1 } } })
    local found
    for i, be in ipairs(bp.get_blueprint_entities() or {}) do
      if be.name == "ratio-billboard-medium" then found = i end
    end
    line("  Board in the blueprint: ", tostring(found ~= nil))
    if not found then return end
    bp.set_blueprint_entity_tag(found, "ratio_source", TAG_SOURCE)
    local ghosts = bp.build_blueprint({ surface = s, force = force, position = { x0 + 3.5, y0 + 11.5 }, build_mode = defines.build_mode.forced })
    for _, g in ipairs(ghosts or {}) do
      if g.valid and g.name == "entity-ghost" and g.ghost_name == "ratio-billboard-medium" then
        line("  Ghost tags: ", serpent.line(g.tags))
        local _, built = g.revive({ raise_revive = false })
        line("  Revived: ", tostring(built and built.valid and built.name))
        if built and built.valid then p.entities.revived = built end
      elseif g.valid then
        p.entities["ghost" .. g.unit_number] = g
      end
    end
  end)
  inv.destroy()
  if not ok_bp then line("  Blueprint check failed: ", tostring(why_bp)) end

  -- 7. Text cost, on the extra-large board.
  line("")
  local xl = p.entities.xl
  local N = 200
  local objs = {}
  local t_make = helpers.create_profiler()
  for i = 1, N do
    objs[i] = rendering.draw_text({ text = "Row " .. i, surface = s, target = { entity = xl, offset = { 0, -3 } },
      color = { 1, 1, 1 }, font = "default-game", scale = 0.65, use_rich_text = true, visible = false })
  end
  t_make.stop()
  local t_text = helpers.create_profiler()
  for i = 1, N do objs[i].text = "Changed " .. i end
  t_text.stop()
  local t_colour = helpers.create_profiler()
  for i = 1, N do objs[i].color = { 1, 0.85, 0.2 } end
  t_colour.stop()
  local t_free = helpers.create_profiler()
  for i = 1, N do objs[i].destroy() end
  t_free.stop()
  put({ "", "7. Text objects, ", tostring(N), " each: created ", t_make, "; text set ", t_text, "; colour set ", t_colour, "; destroyed ", t_free })

  -- 4. The editor: opening a board by script. on_gui_opened (on_opened below) records it.
  line("")
  line("4. Opening a board")
  p.expect_open = true
  player.opened = board
  line("  After player.opened = board: opened_gui_type ", tostring(GUI_TYPE[player.opened_gui_type] or player.opened_gui_type),
    ", on_gui_opened seen ", tostring(p.open_seen or false))

  player.print("[Ratio] Board probe built; checks in " .. WAIT / 60 .. " s. Then click a board: each click is logged.")
end

-- /ratio-probe board b1 (milestone B1), TEST SAVES ONLY: researches the Ratio technology,
-- gives the kit (give_kit, from devtools), and builds on concrete to the player's right: a
-- medium board running a program and wired to a constant combinator with 50 iron plates on
-- red, a Ratio combinator with its own program (for settings paste), and a large and an
-- extra-large board. Built with raise_built, so the mod registers them as a player's build.
-- What only a player can do (blueprint, Shift-paste, mine and undo) is left to the player;
-- /ratio-probe board report then lists what happened.
local B1_SOURCE = 'input c = red_in\nshow "Iron" c[#iron-plate]'
local B1_COMBINATOR = 'show "From the combinator" 1'

function M.b1(player, give_kit, quiet)
  M.clear()
  local force = player.force
  local tech = force.technologies["ratio-combinator"]
  if tech and not tech.researched then tech.researched = true end
  if give_kit then give_kit(player) end
  local s = player.surface
  local x0 = math.floor(player.position.x) + 4
  local y0 = math.floor(player.position.y)
  local area = { { x0 - 1, y0 - 8 }, { x0 + 40, y0 + 8 } }
  for _, e in pairs(s.find_entities_filtered({ area = area })) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  local tiles = {}
  for x = area[1][1], area[2][1] - 1 do
    for y = area[1][2], area[2][2] - 1 do tiles[#tiles + 1] = { name = "refined-concrete", position = { x, y } } end
  end
  s.set_tiles(tiles)
  local p = { tick0 = game.tick, player = player.index, entities = {}, frames = {}, x0 = x0, y0 = y0, surface = s.index, done = true, shot = true }
  storage.board_probe = p
  local function make(key, name, x, y)
    local e = s.create_entity({ name = name, position = { x, y }, force = force, raise_built = true })
    p.entities[key] = e
    return e
  end
  local row = y0 + 0.5
  local board = make("medium", "ratio-billboard-medium", x0 + 3.5, row)
  make("large", "ratio-billboard-large", x0 + 13, row)
  make("xl", "ratio-billboard-xl", x0 + 25, row)
  local combinator = make("combinator", entity.HOST, x0 + 9.5, y0 + 5)
  local iface = make("iface", "electric-energy-interface", x0 + 18, y0 + 6)
  iface.electric_buffer_size = 1e9
  iface.power_production = 1e8
  local a = make("pole1", "substation", x0 + 8, y0 + 3)
  local b = make("pole2", "substation", x0 + 24, y0 + 3)
  pcall(function()
    a.get_wire_connector(defines.wire_connector_id.pole_copper, true)
      .connect_to(b.get_wire_connector(defines.wire_connector_id.pole_copper, true))
  end)
  local cc = make("red_cc", "constant-combinator", x0 + 0.5, y0 + 3.5)
  local section = cc.get_or_create_control_behavior().get_section(1) or cc.get_control_behavior().add_section()
  section.set_slot(1, { value = { type = "item", name = "iron-plate", quality = "normal", comparator = "=" }, min = 50 })
  local W = defines.wire_connector_id
  board.get_wire_connector(W.circuit_red, true).connect_to(cc.get_wire_connector(W.circuit_red, true))

  local brec = entity.get(board)
  local crec = entity.get(combinator)
  if brec then brec.source = B1_SOURCE end
  if crec then crec.source = B1_COMBINATOR end
  -- Each building its own program, so the log shows which way a paste went.
  for key, src in pairs({ large = 'show "Large" 1', xl = 'show "Extra-large" 1' }) do
    local r = entity.get(p.entities[key])
    if r then r.source = src end
  end
  put({ "", "B1 scene, tick ", tostring(game.tick), ". Events follow as they happen." }, false)
  local unlocked = 0
  for _, name in ipairs({ "ratio-billboard-medium", "ratio-billboard-large", "ratio-billboard-xl" }) do
    if force.recipes[name] and force.recipes[name].enabled then unlocked = unlocked + 1 end
  end
  if quiet then return p end
  player.print(string.format("[Ratio] B1 scene built: boards registered %s, recipes unlocked %d of 3. Now by hand: (1) Shift-copy the Ratio combinator onto the large board, and the medium board onto the combinator; (2) blueprint the medium board with its constant combinator and place it nearby (your robots build it); (3) mine the extra-large board, then Ctrl+Z. Then /ratio-probe board report.",
    tostring(brec ~= nil and brec.kind == "board"), unlocked))
end

-- B2: the B1 layout with programs that contain out. A board refuses out (spec 14.3);
-- the same program runs on the combinator.
local B2_BOARD_OUT = 'input c = red_in\nshow "Iron" c[#iron-plate]\nout #A = c[#iron-plate]'
local B2_COMBINATOR = B2_BOARD_OUT
local B2_BOARD_OK = 'input c = red_in\nshow "No out here" c[#iron-plate]'

function M.b2(player, give_kit)
  local p = M.b1(player, give_kit, true)
  local sources = { medium = B2_BOARD_OUT, large = B2_BOARD_OK, xl = 'show "Extra-large" 1', combinator = B2_COMBINATOR }
  put({ "", "B2 scene, tick ", tostring(game.tick), ": compile results as each building compiles its program." }, false)
  for key, src in pairs(sources) do
    local e = p.entities[key]
    local rec = e and entity.get(e)
    if rec then
      rec.source = src
      local _, err = compiler.compile(src, resolver, rec.kind == "board" and { board = true } or nil)
      line("  ", key, " (", rec.kind or "combinator", "): ", err and ("error: " .. compiler.format_error(err)) or "compiles")
    end
  end
  player.print("[Ratio] B2 scene built. Check by hand: (1) open the medium board: title 'Ratio billboard', the out error under the text box, and 'sends no signals' in the footer; (2) open the Ratio combinator: same program, no error; (3) Shift-copy the combinator onto the large board and open it: the out error; (4) Shift-copy the extra-large board onto the combinator: it runs. Then /ratio-probe board report.")
end

-- Builds and settings pastes of Ratio buildings while a board probe is on, logged as they
-- happen (from control.lua through devtools).
local function describe(e)
  if not (e and e.valid) then return "(gone)" end
  local rec = storage.combinators[e.unit_number]
  local src = rec and rec.source or (e.name == "entity-ghost" and (e.tags or {}).ratio_source) or nil
  return string.format("%s #%s at (%.1f, %.1f), program %s", e.name == "entity-ghost" and ("ghost of " .. e.ghost_name) or e.name,
    tostring(e.unit_number), e.position.x, e.position.y, serpent.line(src))
end

function M.on_event(kind, e)
  if kind == "built" then
    line("Event, tick ", tostring(e.tick), ": built (", tostring(e.name and (({ [defines.events.on_built_entity] = "by hand", [defines.events.on_robot_built_entity] = "by a robot", [defines.events.script_raised_built] = "by script", [defines.events.script_raised_revive] = "revived by script", [defines.events.on_space_platform_built_entity] = "by a platform" })[e.name]) or "?"),
      ") ", describe(e.entity), "; tags ", serpent.line(e.tags))
  elseif kind == "pasted" then
    line("Event, tick ", tostring(e.tick), ": pasted from ", describe(e.source), " onto ", describe(e.destination))
  end
end

-- A line in the log from another module (the undo module, through devtools).
function M.note(message)
  line("Event, tick ", tostring(game.tick), ": ", message)
end

-- /ratio-probe board report (milestone B1): every board the mod knows, as the player built,
-- blueprinted, pasted, mined and undid them by hand. Appends to the report file.
function M.report(player)
  line("")
  line("B1 report, tick ", tostring(game.tick))
  local force = player.force
  for _, name in ipairs({ "ratio-billboard-medium", "ratio-billboard-large", "ratio-billboard-xl" }) do
    local r = force.recipes[name]
    line("Recipe ", name, ": ", r and (r.enabled and "unlocked" or "locked") or "missing")
  end
  local tech = force.technologies["ratio-combinator"]
  line("Ratio technology researched: ", tostring(tech and tech.researched))
  local W = defines.wire_connector_id
  local n = 0
  for unit, rec in pairs(storage.combinators) do
    local e = rec.entity
    if e and e.valid and is_board(e) then
      n = n + 1
      local cb = e.get_control_behavior()
      line("")
      line(e.name, " #", tostring(unit), " at ", string.format("[gps=%.1f,%.1f,%s]", e.position.x, e.position.y, e.surface.name),
        ": kind ", tostring(rec.kind), ", status ", tostring(rec.status), ", entity status ", status(e),
        ", lamp switch ", cb and tostring(cb.circuit_enable_disable) or "no control behavior",
        ", helpers ", tostring(rec.out_red ~= nil or rec.out_green ~= nil))
      line("  source: ", serpent.line(rec.source))
      if rec.error then line("  error: ", serpent.line(rec.error)) end
      line("  shows: ", serpent.line(rec.shows), "; alerts: ", serpent.line(rec.alerts))
      line("  wires: red ", signals_text(e.get_signals(W.circuit_red)), ", green ", signals_text(e.get_signals(W.circuit_green)))
    end
  end
  -- Every Ratio building on the map, registered or not, and the combinators' programs.
  line("")
  for _, s in pairs(game.surfaces) do
    for _, e in pairs(s.find_entities_filtered({ name = { entity.HOST, "ratio-billboard-medium", "ratio-billboard-large", "ratio-billboard-xl" } })) do
      local rec = storage.combinators[e.unit_number]
      line("On the map: ", e.name, " #", tostring(e.unit_number), string.format(" [gps=%.1f,%.1f,%s]", e.position.x, e.position.y, s.name),
        rec and (" registered, source " .. serpent.line(rec.source)) or " NOT registered")
    end
  end
  local ghosts = 0
  for _, s in pairs(game.surfaces) do
    for _, g in pairs(s.find_entities_filtered({ type = "entity-ghost" })) do
      if is_board({ valid = true, name = g.ghost_name }) then
        ghosts = ghosts + 1
        line("Ghost of ", g.ghost_name, " tags ", serpent.line(g.tags))
      end
    end
  end
  line("")
  line(tostring(n), " boards, ", tostring(ghosts), " board ghosts")
  player.print("[Ratio] Board report: " .. n .. " boards, " .. ghosts .. " ghosts, in script-output/" .. FILE .. ".")
end

-- From control.lua's on_gui_opened, through devtools.
function M.on_opened(e)
  local p = storage.board_probe
  if not (p and is_board(e.entity)) then return end
  local player = game.get_player(e.player_index)
  p.open_seen = true
  local frame = player.gui.screen.add({ type = "frame", caption = "Board probe: the lamp window was replaced" })
  frame.add({ type = "label", caption = e.entity.name .. ". Close with E or Escape." })
  frame.auto_center = true
  player.opened = frame
  p.frames[#p.frames + 1] = frame
  line("  on_gui_opened for ", e.entity.name, " at tick ", tostring(e.tick), " (", p.expect_open and "script" or "a click",
    "); replaced: ", tostring(player.opened == frame))
  p.expect_open = false
end

local function finish(p)
  local s = game.surfaces[p.surface]
  local E = p.entities
  line("")
  line("2. Power, after ", tostring(WAIT), " ticks")
  for _, key in ipairs({ "medium", "large", "xl", "unpowered" }) do
    local e = E[key]
    if e and e.valid then
      line("  ", key, ": status ", status(e), ", energy ", string.format("%.0f", e.energy), " J, electric network ",
        tostring(e.is_connected_to_electric_network()), ", usage ", tostring(e.prototype.energy_usage * 60), " W")
    end
  end

  line("")
  line("3. Wires")
  local board = E.medium
  local W = defines.wire_connector_id
  line("  get_signals red ", signals_text(board.get_signals(W.circuit_red)), ", green ", signals_text(board.get_signals(W.circuit_green)))
  line("  get_signals_changed since the start: red ", tostring(board.get_signals_changed(W.circuit_red, p.tick0)),
    ", green ", tostring(board.get_signals_changed(W.circuit_green, p.tick0)))
  local cb = board.get_control_behavior()
  if cb then
    line("  With the default behavior: status ", status(board), ", circuit_enable_disable ", tostring(cb.circuit_enable_disable))
    cb.circuit_enable_disable = true
    cb.circuit_condition = { first_signal = { type = "virtual", name = "signal-Z" }, comparator = ">", constant = 0 }
    p.false_condition_tick = game.tick
  end

  line("")
  line("5. Rich text, after running")
  local rec = p.unit and storage.combinators[p.unit]
  local first = rec and rec.shows and rec.shows[1]
  line("  rec.shows[1] = ", serpent.line(first), "; label unchanged: ", tostring(first and first[1] == "[item=iron-plate] Iron plates"))
end

-- A false condition, then circuit_enable_disable = false: does the lamp stay on?
local function finish_wires(p)
  local board = p.entities.medium
  local cb = board.get_control_behavior()
  line("  With enable/disable on and a false condition: status ", status(board))
  cb.circuit_enable_disable = false
  p.ignore_tick = game.tick
end

local function finish_ignore(p)
  local board = p.entities.medium
  line("  Then circuit_enable_disable = false: status ", status(board))
  -- Screenshots: day, night, and night in alt-mode.
  local s = game.surfaces[p.surface]
  local centre = { p.x0 + 22, p.y0 - 1 }
  for _, t in ipairs({ { "day", 0, false }, { "night", 0.5, false }, { "night-alt", 0.5, true } }) do
    game.take_screenshot({ surface = s, position = centre, resolution = { 1920, 1080 }, zoom = 1, daytime = t[2],
      show_entity_info = t[3], path = "ratio-probe-board/" .. t[1] .. ".png", anti_alias = true, force_render = true, hide_clouds = true })
  end
  line("")
  line("Screenshots: script-output/ratio-probe-board/day.png, night.png, night-alt.png (the board at the far right has no power).")
  local player = game.get_player(p.player)
  if player then player.print("[Ratio] Board probe: report in script-output/" .. FILE .. ". Click a board to log the editor test.") end
end

-- From devtools.after_tick.
function M.tick()
  local p = storage.board_probe
  if not p then return end
  local t = game.tick - p.tick0
  if not p.done and t >= WAIT then
    p.done = true
    finish(p)
  elseif p.false_condition_tick and not p.ignore_tick and game.tick >= p.false_condition_tick + 30 then
    finish_wires(p)
  elseif p.ignore_tick and not p.shot and game.tick >= p.ignore_tick + 30 then
    p.shot = true
    finish_ignore(p)
  end
  -- A replacement frame goes when the player closes it.
  for i = #p.frames, 1, -1 do
    local f = p.frames[i]
    local player = game.get_player(p.player)
    if not f.valid then
      table.remove(p.frames, i)
    elseif player and player.opened ~= f then
      f.destroy()
      table.remove(p.frames, i)
    end
  end
end

---------------------------------------------------------------------------
-- /ratio-probe board cost (milestone B4, spec 14.6): 200 medium boards whose values change
-- every refresh, on a lab surface of their own. A profiler runs only around each board's
-- screen refresh (board.profiler), so programs are not counted. Ten seconds with the player
-- near every board, ten seconds 400 tiles away, then the player goes back.
-- Results: script-output/ratio-board-cost.txt.
---------------------------------------------------------------------------
local COST_FILE = "ratio-board-cost.txt"
local COST_SURFACE = "ratio-board-cost"
local COST_TICKS = 600
local COST_PROGRAM = 'mem n = 0\nn += 1\nshow "Cost test"\nshow "Ticks" n\nshow "Twice" n * 2\nshow "[item=iron-plate] Thrice" n * 3\nshow "Four times" n * 4'

-- The run's profilers and results. LuaProfiler can't be kept in storage, so a save and
-- load during a run loses them; the run then reports that.
local cost_results = {}

local function cost_place(s, force, name, x, y)
  local e = s.create_entity({ name = name, position = { x, y }, force = force, create_build_effect_smoke = false })
  if not e then error("could not place " .. name .. " at " .. x .. ", " .. y) end
  return e
end

local function cost_copper(a, b)
  a.get_wire_connector(defines.wire_connector_id.pole_copper, true)
    .connect_to(b.get_wire_connector(defines.wire_connector_id.pole_copper, true), false)
end

function M.cost(player)
  if storage.board_cost then return player.print("[Ratio] A board cost run is already going.") end
  local force = player.force
  local tech = force.technologies["ratio-combinator"]
  if tech and not tech.researched then tech.researched = true end
  -- A surface left by an earlier run is reused: delete_surface takes effect only at the end
  -- of the tick, so its name can't be taken again now. The area is cleared below either way.
  local s = game.surfaces[COST_SURFACE] or game.create_surface(COST_SURFACE)
  s.peaceful_mode = true
  s.request_to_generate_chunks({ 0, 0 }, 4)
  s.request_to_generate_chunks({ 0, 432 }, 1)
  s.force_generate_chunk_requests()
  local area = { { -70, -40 }, { 70, 45 } }
  for _, e in pairs(s.find_entities_filtered({ area = area })) do
    if e.valid and e.type ~= "character" then e.destroy() end
  end
  s.destroy_decoratives({ area = area })
  local tiles = {}
  for x = area[1][1], area[2][1] - 1 do
    for y = area[1][2], area[2][2] - 1 do tiles[#tiles + 1] = { name = "lab-dark-1", position = { x, y } } end
  end
  s.set_tiles(tiles)

  -- Power: substation rows between the board rows, linked down the middle column.
  local eei = cost_place(s, force, "electric-energy-interface", 6, 0)
  eei.electric_buffer_size = 1e12
  eei.power_production = 1e9
  local hub, centre
  for _, y in ipairs({ -20, -10, 0, 10, 20 }) do
    local prev
    local xs = (y == -10 or y == 10) and { 3 } or { -51, -33, -15, 3, 21, 39, 57 }
    for _, x in ipairs(xs) do
      local sub = cost_place(s, force, "substation", x, y)
      if prev then cost_copper(prev, sub) end
      if x == 3 then
        if hub then cost_copper(hub, sub) end
        hub = sub
        if y == 0 then centre = sub end
      end
      prev = sub
    end
  end
  -- The interface feeds the grid from inside the centre substation's supply area; it has no
  -- copper connector of its own.
  if not centre then error("no centre substation") end

  local n = 0
  for row = 0, 9 do
    for col = 0, 19 do
      local e = cost_place(s, force, "ratio-billboard-medium", -56.5 + 6 * col, -22.5 + 5 * row)
      entity.register(e, COST_PROGRAM)
      n = n + 1
    end
  end
  cost_results = {}
  storage.board_cost = {
    player = player.index, tick0 = game.tick, phase = "settle", n = n,
    back = { surface = player.surface.index, position = player.position },
  }
  pcall(function() player.exit_remote_view() end)
  player.teleport({ 0, 0 }, s)   -- the middle of the grid: a screen full of boards
  player.print("[Ratio] Board cost: " .. n .. " boards built on a lab surface. Measuring for about 25 s; stay put, and keep the map view closed.")
end

local function cost_finish(t, player)
  local lines = {
    "Board cost, " .. t.n .. " medium boards, 5 rows each, 4 values changing every refresh.",
    "Screen refresh only (board.tick on each board's own tick in " .. board.PERIOD .. "), averaged over " .. COST_TICKS .. " ticks.",
    "In view: the player's screen at zoom " .. board.READ_ZOOM .. " plus " .. board.MARGIN .. " tiles; screen " .. tostring(t.res) .. ".",
    "Targets (spec 14.6): boards in view 0.2 ms a tick; none in view 0.02 ms a tick.",
  }
  local parts = { "", table.concat(lines, "\n"), "\n" }
  for _, r in ipairs(cost_results) do
    parts[#parts + 1] = { "", r.what, ": ", r.profiler, " a tick; boards in view: ", tostring(r.in_view), "; rows on board 1: ", tostring(r.rows), "\n" }
  end
  parts[#parts + 1] = "Moved away for the far run: " .. tostring(t.far_ok) .. (t.far_at and string.format(" (at %.0f, %.0f)", t.far_at.x, t.far_at.y) or "") .. "\n"
  helpers.write_file(COST_FILE, parts, false)
  local back = game.surfaces[t.back.surface]
  if player and back then player.teleport(t.back.position, back) end
  local s = game.surfaces[COST_SURFACE]
  if s then game.delete_surface(s) end
  storage.board_cost = nil
  board.profiler = nil
  if player then player.print("[Ratio] Board cost done: script-output/" .. COST_FILE .. ". You are back where you started.") end
end

local cost_step

-- An error during the run is logged and printed, and the run stops: the player goes back
-- and the lab surface is deleted.
function M.cost_tick()
  local t = storage.board_cost
  if not t then return end
  local ok, err = pcall(cost_step, t)
  if ok then return end
  log("[ratio] board cost run failed: " .. tostring(err))
  local player = game.get_player(t.player)
  if player then player.print("[Ratio] Board cost run failed (logged): " .. tostring(err)) end
  pcall(function()
    local back = game.surfaces[t.back.surface]
    if player and back then player.teleport(t.back.position, back) end
  end)
  local s = game.surfaces[COST_SURFACE]
  if s then game.delete_surface(s) end
  storage.board_cost = nil
  board.profiler = nil
end

cost_step = function(t)
  local player = game.get_player(t.player)
  local s = game.surfaces[COST_SURFACE]
  local age = game.tick - t.tick0
  local function first_rows()
    local e = s and s.find_entities_filtered({ name = "ratio-billboard-medium", limit = 1 })[1]
    local rec = e and entity.get(e)
    return rec and rec.screen and rec.screen.n or 0
  end
  local function start(what)
    t.what, t.started = what, game.tick
    board.drawn = 0
    board.profiler = helpers.create_profiler(true)
  end
  local function stop()
    local p = board.profiler
    if not p then
      cost_results[#cost_results + 1] = { what = t.what, profiler = "lost (the game was saved and loaded)", rows = first_rows() }
      return
    end
    p.stop()
    p.divide(game.tick - t.started)
    local refreshes = (game.tick - t.started) / board.PERIOD
    cost_results[#cost_results + 1] = { what = t.what, profiler = p, rows = first_rows(), in_view = math.floor(board.drawn / refreshes + 0.5) }
    board.profiler = nil
  end
  if t.phase == "settle" and age >= 120 then
    t.phase = "near"
    if player then t.res = player.display_resolution.width .. " x " .. player.display_resolution.height end
    start("Player in the middle of the " .. t.n .. " boards")
  elseif t.phase == "near" and game.tick - t.started >= COST_TICKS then
    stop()
    t.far_ok = player and player.teleport({ 0, 432 }, s) or false
    t.far_at = player and player.position
    t.phase = "far"
    start("Player 400 tiles away")
  elseif t.phase == "far" and game.tick - t.started >= COST_TICKS then
    stop()
    cost_finish(t, player)
  end
end

return M
