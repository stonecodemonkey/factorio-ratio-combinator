-- The Ratio program editor (spec 5.5, 3.3): a custom frame that replaces the
-- arithmetic combinator window. Edits do nothing until Apply.
local entity = require("ratio/entity")
local program = require("ratio/program")
local compiler = require("ratio/compiler")
local resolver = require("ratio/resolver")
local runtime = require("ratio/runtime")
local library = require("ratio/library")
local builtins = require("ratio/builtins")
local blueprint = require("ratio/blueprint")
local trains = require("ratio/trains")
local game_alerts = require("ratio/game_alerts")

local M = {}

M.FRAME = "ratio_editor"
local PREFIX = "ratio_"
local WIDTH, HEIGHT, SIDE = 560, 440, 300
local RED, GREY, YELLOW = { 1, 0.45, 0.4 }, { 0.7, 0.7, 0.7 }, { 1, 0.85, 0.4 }


function M.init_storage()
  storage.editors = storage.editors or {}
  storage.watched = storage.watched or {}
  storage.ghost_records = storage.ghost_records or {}
end

-- The record an editor shows: a built combinator's, or a ghost's. A ghost
-- record lives only while an editor has it open; the ghost's tags hold the
-- program, so Apply writes there and the program runs once it is built.
local function record(unit)
  return storage.combinators[unit] or (storage.ghost_records and storage.ghost_records[unit])
end

-- Units with at least one open editor; program.run fills rec.watch for these.
local function recount()
  local w = {}
  for _, ed in pairs(storage.editors) do w[ed.unit] = true end
  storage.watched = w
end

------------------------------------------------------------------------
-- Formatting
------------------------------------------------------------------------
local KIND_WORD = {
  item = "item", fluid = "fluid", virtual = "virtual", recipe = "recipe", entity = "entity",
  ["space-location"] = "location", ["asteroid-chunk"] = "asteroid", quality = "quality",
}

-- The shortest Ratio literal that names this signal, such as #iron-plate@rare.
function M.literal(id)
  local t, name, q = id.type or "item", id.name, id.quality or "normal"
  local key = t .. "/" .. name .. "/" .. q
  local suffix = q == "normal" and "" or ("@" .. q)
  if t == "virtual" and name:match("^signal%-%w$") then
    local short = name:sub(-1)
    if resolver.signal(nil, short, q) == key then return "#" .. short .. suffix end
  end
  if resolver.signal(nil, name, q) == key then return "#" .. name .. suffix end
  return "#" .. (KIND_WORD[t] or t) .. ":" .. name .. suffix
end

local function signal_name(key)
  local _, name, q = runtime.parse(key)
  if not name then return key end
  if q == "normal" then return name end
  return name .. "@" .. q
end

local BUNDLE_SHOWN = 6

local function format_value(v, kind)
  if v == nil then return "–" end
  if type(v) ~= "table" then return runtime.show(v, kind) end
  local entries = {}
  for k, n in pairs(v) do entries[#entries + 1] = { k, n } end
  if #entries == 0 then return "(empty)" end
  table.sort(entries, function(a, b)
    if math.abs(a[2]) ~= math.abs(b[2]) then return math.abs(a[2]) > math.abs(b[2]) end
    return a[1] < b[1]
  end)
  local parts = {}
  for i = 1, math.min(#entries, BUNDLE_SHOWN) do
    local n = entries[i][2]
    if type(n) == "boolean" then n = n and 1 or 0 end
    parts[i] = signal_name(entries[i][1]) .. " " .. runtime.show(n, "Number")
  end
  local text = table.concat(parts, "\n")
  if #entries > BUNDLE_SHOWN then
    text = text .. "\n… " .. (#entries - BUNDLE_SHOWN) .. " more"
  end
  return text
end

-- Character range of a 1-based line in text, for text-box.select.
local function line_range(text, line)
  local start, n = 1, 1
  while n < line do
    local nl = text:find("\n", start, true)
    if not nl then return nil end
    start = nl + 1
    n = n + 1
  end
  local stop = (text:find("\n", start, true) or (#text + 1)) - 1
  return start, math.max(stop, start)
end

------------------------------------------------------------------------
-- Building the window
------------------------------------------------------------------------
local function titlebar(frame, unit, board)
  local bar = frame.add({ type = "flow", direction = "horizontal" })
  bar.drag_target = frame
  bar.style.horizontal_spacing = 8
  bar.add({ type = "label", style = "frame_title", caption = { board and "ratio-gui.board-title" or "ratio-gui.title", unit }, ignored_by_interaction = true })
  local drag = bar.add({ type = "empty-widget", style = "draggable_space_header", ignored_by_interaction = true })
  drag.style.horizontally_stretchable = true
  drag.style.height = 24
  bar.add({
    type = "sprite-button", name = PREFIX .. "close", style = "frame_action_button",
    sprite = "utility/close", tooltip = { "ratio-gui.close" },
  })
end

local function toolbar(parent, rec)
  local bar = parent.add({ type = "flow", direction = "horizontal" })
  bar.style.vertical_align = "center"
  bar.style.horizontal_spacing = 8
  bar.add({ type = "button", name = PREFIX .. "apply", caption = { "ratio-gui.apply" }, tooltip = { "ratio-gui.apply-tooltip" } })
  bar.add({ type = "button", name = PREFIX .. "revert", caption = { "ratio-gui.revert" }, tooltip = { "ratio-gui.revert-tooltip" } })
  bar.add({ type = "choose-elem-button", name = PREFIX .. "pick", elem_type = "signal", tooltip = { "ratio-gui.pick-tooltip" } })
  local items = { { "ratio-gui.examples" } }
  for i, e in ipairs(library) do items[i + 1] = e.title end
  bar.add({ type = "drop-down", name = PREFIX .. "example", items = items, selected_index = 1, tooltip = { "ratio-gui.examples-tooltip" } })
  bar.add({ type = "button", name = PREFIX .. "reference", caption = { "ratio-gui.reference" }, tooltip = { "ratio-gui.reference-tooltip" } })
  -- Takes effect at once, like a building setting; not part of the program (spec 16.1).
  return bar.add({ type = "checkbox", name = PREFIX .. "game_alerts", state = rec.game_alerts == true,
    caption = { "ratio-gui.game-alerts" }, tooltip = { "ratio-gui.game-alerts-tooltip" } })
end

-- The reference panel (spec 5.5), drawn from the built-in catalogue. Returns the
-- flow at its top that lists the program's own functions (spec 19.2.7).
local function build_reference(pane)
  local mine = pane.add({ type = "flow", direction = "vertical" })
  mine.style.vertical_spacing = 2
  mine.visible = false
  local list = pane.add({ type = "flow", direction = "vertical" })
  list.style.vertical_spacing = 2
  for _, group in ipairs(builtins.GROUPS) do
    local h = list.add({ type = "label", style = "caption_label", caption = group })
    h.style.top_margin = 8
    for _, e in ipairs(builtins.list) do
      if e.group == group then
        local later = e.m > builtins.CURRENT
        local sig = list.add({
          type = "label",
          caption = later and { "ratio-gui.ref-later", e.sig, e.m } or e.sig,
          tooltip = { "ratio-gui.ref-example", e.example },
        })
        sig.style.font = "default-semibold"
        if later then sig.style.font_color = GREY end
        local desc = list.add({ type = "label", caption = e.desc, tooltip = { "ratio-gui.ref-example", e.example } })
        desc.style.single_line = false
        desc.style.maximal_width = SIDE - 16
        desc.style.left_padding = 8
        desc.style.bottom_margin = 4
        if later then desc.style.font_color = GREY end
      end
    end
  end
  return mine
end

-- Spec 19.2.7: the "This script" group, rebuilt when the program's functions change.
local function refresh_script_ref(ed, prog)
  local flow = ed.script_ref
  if not (flow and flow.valid) then return end
  local fns = prog and prog.fns or {}
  local parts = {}
  for i, f in ipairs(fns) do parts[i] = f.name .. "(" .. table.concat(f.params, ", ") .. ")@" .. f.line end
  local key = table.concat(parts, ";")
  if key == ed.script_ref_key then return end
  ed.script_ref_key = key
  flow.clear()
  flow.visible = #fns > 0
  if #fns == 0 then return end
  local h = flow.add({ type = "label", style = "caption_label", caption = { "ratio-gui.ref-this-script" } })
  h.style.top_margin = 8
  for _, f in ipairs(fns) do
    local sig = flow.add({ type = "label", caption = "fn " .. f.name .. "(" .. table.concat(f.params, ", ") .. ")" })
    sig.style.font = "default-semibold"
    local where = flow.add({ type = "label", caption = { "ratio-gui.ref-fn-line", f.line } })
    where.style.left_padding = 8
    where.style.bottom_margin = 4
  end
end

function M.close(player)
  local ed = storage.editors[player.index]
  if ed then
    local rec = record(ed.unit)
    if rec and ed.source and ed.source.valid then
      -- Keep unapplied edits so closing the window by accident loses nothing.
      rec.drafts = rec.drafts or {}
      local text = ed.source.text
      rec.drafts[player.index] = (text ~= (rec.source or "")) and text or nil
    end
    storage.editors[player.index] = nil
    recount()
    -- A ghost record goes when its last editor closes; its tags keep the program.
    if rec and rec.ghost and not storage.watched[ed.unit] then storage.ghost_records[ed.unit] = nil end
  end
  local frame = player.gui.screen[M.FRAME]
  if frame then frame.destroy() end
end

function M.open(player, rec)
  M.close(player)
  local unit = rec.entity.unit_number
  local frame = player.gui.screen.add({ type = "frame", name = M.FRAME, direction = "vertical" })
  frame.auto_center = true
  titlebar(frame, unit, rec.kind == "board")

  local body = frame.add({ type = "flow", direction = "horizontal" })
  body.style.horizontal_spacing = 12

  local left = body.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  local alerts_box = toolbar(left, rec)
  local draft = rec.drafts and rec.drafts[player.index]
  local box = left.add({ type = "text-box", name = PREFIX .. "source", text = draft or rec.source or "" })
  box.word_wrap = false
  box.style.width = WIDTH
  box.style.height = HEIGHT
  box.style.top_margin = 8
  local err = left.add({ type = "label", name = PREFIX .. "error" })
  err.style.single_line = false
  err.style.maximal_width = WIDTH
  err.style.top_margin = 4

  local right = body.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  local show_ref = storage.show_reference and storage.show_reference[player.index] or false
  local side_title = right.add({ type = "label", style = "caption_label", caption = { show_ref and "ratio-gui.reference" or "ratio-gui.values" } })
  local pane = right.add({ type = "scroll-pane", horizontal_scroll_policy = "never" })
  pane.style.width = SIDE
  pane.style.height = HEIGHT + 36
  pane.visible = not show_ref
  local values = pane.add({ type = "table", column_count = 2, draw_horizontal_line_after_headers = false })
  values.style.horizontal_spacing = 12
  values.style.vertical_spacing = 4
  -- Stuck trains, for programs that read the trains built-in.
  local stuck = pane.add({ type = "flow", direction = "vertical" })
  stuck.style.vertical_spacing = 2
  stuck.style.top_margin = 8
  stuck.visible = false
  local ref = right.add({ type = "scroll-pane", horizontal_scroll_policy = "never" })
  ref.style.width = SIDE
  ref.style.height = HEIGHT + 36
  ref.visible = show_ref
  local script_ref = build_reference(ref)

  local footer = frame.add({ type = "label" })
  footer.style.top_margin = 6

  storage.editors[player.index] = {
    unit = unit, frame = frame, source = box, error = err, values = values, footer = footer, stuck = stuck,
    side_title = side_title, values_pane = pane, ref_pane = ref, alerts_box = alerts_box, script_ref = script_ref,
    note = draft and { "ratio-gui.draft-note" } or (rec.ghost and { "ratio-gui.ghost-note" }) or nil,
  }
  recount()
  player.opened = frame
  M.refresh(player.index)
end

-- Opens the editor on a ghost of a Ratio combinator, showing the program in
-- its tags.
function M.open_ghost(player, ghost)
  M.close(player)
  storage.ghost_records = storage.ghost_records or {}
  local unit = ghost.unit_number
  local rec = storage.ghost_records[unit]
  if not (rec and rec.entity.valid) then
    rec = {
      entity = ghost, ghost = true, status = "ghost",
      kind = entity.BOARDS[ghost.ghost_name] and "board" or nil,
      source = (ghost.tags or {})[blueprint.TAG] or "",
      game_alerts = (ghost.tags or {})[game_alerts.TAG] == true or nil,
      last_out = { red = {}, green = {} },
    }
    storage.ghost_records[unit] = rec
  end
  M.open(player, rec)
end

------------------------------------------------------------------------
-- Refreshing (every 10 ticks while open)
------------------------------------------------------------------------
local function add_row(values, name, colour)
  local a = values.add({ type = "label", caption = name })
  a.style.font = "default-semibold"
  if colour then a.style.font_color = colour end
  local b = values.add({ type = "label", caption = "" })
  b.style.single_line = false
  b.style.maximal_width = SIDE - 110
  return b, a
end

local function heading(values, caption)
  local h = values.add({ type = "label", style = "caption_label", caption = caption })
  h.style.top_margin = 6
  values.add({ type = "empty-widget" })
end

-- Rebuild the rows when the running program or its shows/alerts list changes
-- shape. The key uses the source text, not the program: storage cannot hold functions.
local function rows(ed, rec, prog)
  local parts = { prog and "ok" or "none", rec.source or "" }
  for _, s in ipairs(rec.shows or {}) do parts[#parts + 1] = "s" .. (s[3] or s[1]) end
  for _, a in ipairs(rec.alerts or {}) do parts[#parts + 1] = "a" .. a[1] .. a[2] end
  local key = table.concat(parts, "\n|")
  if ed.rows_key == key and ed.values.valid then return ed.rows end

  ed.values.clear()
  local r = { lets = {}, mems = {}, shows = {}, show_names = {}, alerts = {} }
  if prog then
    if #prog.lets > 0 then
      heading(ed.values, { "ratio-gui.lets" })
      for i, d in ipairs(prog.lets) do r.lets[i] = add_row(ed.values, d.name) end
    end
    if #prog.mems > 0 then
      heading(ed.values, { "ratio-gui.mems" })
      for i, d in ipairs(prog.mems) do r.mems[i] = add_row(ed.values, d.name) end
    end
  end
  if rec.shows and #rec.shows > 0 then
    heading(ed.values, { "ratio-gui.shows" })
    for i, s in ipairs(rec.shows) do r.shows[i], r.show_names[i] = add_row(ed.values, s[1]) end
  end
  if rec.alerts and #rec.alerts > 0 then
    heading(ed.values, { "ratio-gui.alerts" })
    for i, a in ipairs(rec.alerts) do
      r.alerts[i] = add_row(ed.values, a[2], a[1] == "alert" and RED or YELLOW)
    end
  end
  if not prog or (#prog.lets == 0 and #prog.mems == 0 and #r.shows == 0 and #r.alerts == 0) then
    local l = ed.values.add({ type = "label", caption = { "ratio-gui.no-values" } })
    l.style.font_color = GREY
    l.style.single_line = false
  end
  ed.rows, ed.rows_key = r, key
  return r
end

local function set_caption(el, caption)
  if el.valid and el.caption ~= caption then el.caption = caption end
end

local function duration(ticks)
  local s = math.floor(ticks / 60)
  if s < 60 then return s .. " s" end
  if s < 3600 then return math.floor(s / 60) .. " min " .. (s % 60) .. " s" end
  return math.floor(s / 3600) .. " h " .. math.floor(s % 3600 / 60) .. " min"
end

local function destination(train)
  local ok, name = pcall(function()
    if train.path_end_stop then return train.path_end_stop.backer_name end
    local sched = train.schedule
    local r = sched and sched.records and sched.records[sched.current]
    return r and r.station
  end)
  return ok and name or "?"
end

local function stuck_caption(item)
  local train = item.train
  local why = train.state == defines.train_state.no_path and "ratio-gui.stuck-no-path" or "ratio-gui.stuck-signal"
  local group = train.group
  return { "", { "ratio-gui.stuck-row", duration(item.stuck), { why }, destination(train) },
    (group and group ~= "") and { "ratio-gui.stuck-group", group } or "" }
end

-- The list of stuck trains under the live values: rebuilt when the trains in
-- it change, otherwise only the captions are updated.
local function refresh_stuck(ed, rec, prog)
  local box = ed.stuck
  if not (box and box.valid) then return end
  if not (prog and prog.uses_trains) then
    if box.visible then box.visible = false; box.clear(); ed.stuck_key = nil end
    return
  end
  local host = rec.entity
  local list = trains.stuck_trains(host.surface, host.force, (not prog.trains_all) and prog.train_groups or nil)
  local ids = {}
  for i, item in ipairs(list) do ids[i] = item.train.id end
  local key = table.concat(ids, ",")
  if ed.stuck_key ~= key or not ed.stuck_rows then
    box.clear()
    box.visible = true
    box.add({ type = "label", style = "caption_label", caption = { "ratio-gui.stuck-trains" } })
    ed.stuck_rows = {}
    if #list == 0 then
      local l = box.add({ type = "label", caption = { "ratio-gui.stuck-none" } })
      l.style.font_color = GREY
    end
    for i, item in ipairs(list) do
      local row = box.add({ type = "flow", direction = "horizontal" })
      row.style.vertical_align = "center"
      local l = row.add({ type = "label", caption = "" })
      l.style.single_line = false
      l.style.maximal_width = SIDE - 80
      l.style.minimal_width = SIDE - 80
      local b = row.add({ type = "button", name = PREFIX .. "train_" .. item.train.id,
        caption = { "ratio-gui.show-train" }, tooltip = { "ratio-gui.show-train-tooltip" } })
      b.style.minimal_width = 56
      b.style.height = 24
      ed.stuck_rows[i] = l
    end
    ed.stuck_key = key
  end
  for i, item in ipairs(list) do
    local l = ed.stuck_rows[i]
    if l and l.valid then l.caption = stuck_caption(item) end
  end
end

-- Remote view, centred on and following the train.
local function show_train(player, id)
  local train = game.train_manager.get_train_by_id(id)
  if not (train and train.valid) then return end
  local loco = train.front_stock or train.carriages[1]
  if not (loco and loco.valid) then return end
  M.close(player)
  local ok = pcall(function() player.centered_on = loco end)
  if not ok then
    pcall(function()
      player.set_controller({ type = defines.controllers.remote, position = loco.position, surface = loco.surface })
    end)
  end
end

local function count_keys(map)
  local c = 0
  for _ in pairs(map or {}) do c = c + 1 end
  return c
end

function M.refresh(player_index)
  local ed = storage.editors[player_index]
  if not ed then return end
  local player = game.get_player(player_index)
  local rec = record(ed.unit)
  if not (player and ed.frame.valid) then
    storage.editors[player_index] = nil
    recount()
    return
  end
  if not (rec and rec.entity.valid) then
    M.close(player)
    return
  end

  -- Another player, a paste or an undo may have changed the setting.
  if ed.alerts_box and ed.alerts_box.valid then ed.alerts_box.state = rec.game_alerts == true end
  local prog = not rec.ghost and program.program(ed.unit) or nil
  local r = rows(ed, rec, prog)
  refresh_script_ref(ed, prog)
  if prog then
    -- Live values belong to the source they were made for: a paste, undo or
    -- re-register changes the source without clearing them, and an old Boolean
    -- shown as a new Number crashed the editor.
    local w = (rec.watch_source == rec.source and rec.watch) or {}
    for i, d in ipairs(prog.lets) do
      if r.lets[i] then set_caption(r.lets[i], format_value(w[i], d.kind)) end
    end
    for i, d in ipairs(prog.mems) do
      if r.mems[i] then set_caption(r.mems[i], format_value((rec.mem or {})[d.name], d.kind)) end
    end
  end
  for i, s in ipairs(rec.shows or {}) do
    if r.shows[i] then set_caption(r.shows[i], s[2] or "") end
    -- A template line's text changes with its values (spec 15).
    if s[3] and r.show_names[i] then set_caption(r.show_names[i], s[1]) end
  end
  for i, a in ipairs(rec.alerts or {}) do
    if r.alerts[i] then set_caption(r.alerts[i], a[1]) end
  end
  local ok, err = pcall(refresh_stuck, ed, rec, prog)
  if not ok then log("[Ratio] stuck trains list: " .. tostring(err)) end

  -- Error line: the running program's error, or else its compile warnings and
  -- a note from the last action.
  local warnings = program.warnings(ed.unit)
  if rec.error then
    ed.error.caption = { "ratio-gui.error", rec.error }
    ed.error.style.font_color = RED
  elseif #warnings > 0 then
    local text = "Warning: " .. table.concat(warnings, "\nWarning: ")
    ed.error.caption = ed.note and { "", ed.note, "\n", text } or text
    ed.error.style.font_color = YELLOW
  elseif ed.note then
    ed.error.caption = ed.note
    ed.error.style.font_color = GREY
  else
    ed.error.caption = ""
  end

  local budget = rec.budget or settings.global["ratio-op-budget"].value
  local unapplied = ed.source.text ~= (rec.source or "")
  if rec.ghost then
    ed.footer.caption = { "", { "ratio-status.ghost" }, unapplied and { "", "   ", { "ratio-gui.unapplied" } } or "" }
    return
  end
  ed.footer.caption = {
    "", { "ratio-status." .. (rec.status or "ok") },
    "   ", { "ratio-gui.ops", tostring(rec.last_ops or 0), tostring(budget) },
    "   ", rec.kind == "board" and { "ratio-gui.board-no-out" }
      or { "ratio-gui.outputs", count_keys(rec.last_out.red), count_keys(rec.last_out.green) },
    unapplied and { "", "   ", { "ratio-gui.unapplied" } } or "",
  }
end

function M.refresh_all()
  for index in pairs(storage.editors) do M.refresh(index) end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local function editor_of(e)
  local ed = storage.editors[e.player_index]
  if not ed then return end
  local rec = record(ed.unit)
  if not (rec and rec.entity.valid) then return end
  return ed, rec, game.get_player(e.player_index)
end

local function apply(ed, rec, player)
  local text = ed.source.text:gsub("\r", "")
  local _, err = compiler.compile(text, resolver, program.compile_opts(rec))
  rec.source = text
  rec.watch = nil
  if rec.drafts then rec.drafts[player.index] = nil end
  if rec.ghost then
    -- Saved in the ghost's tags; the built combinator picks it up from there.
    local tags = rec.entity.tags or {}
    tags[blueprint.TAG] = text
    rec.entity.tags = tags
  else
    program.forget(ed.unit)
    -- Compile now so the status and values are right before the next tick runs.
    program.compiled(ed.unit, rec)
  end
  if err then
    if not rec.ghost then rec.status = "error" end
    rec.error = compiler.format_error(err)
    ed.note = nil
    local a, b
    if (err.line or 0) > 0 then a, b = line_range(text, err.line) end
    if a then
      ed.source.focus()
      ed.source.select(a, b)
    end
  else
    rec.error = nil
    ed.note = { rec.ghost and "ratio-gui.ghost-applied" or "ratio-gui.applied" }
  end
end

function M.on_click(e)
  local name = e.element.valid and e.element.name
  if not (name and name:sub(1, #PREFIX) == PREFIX) then return end
  if name == PREFIX .. "close" then
    M.close(game.get_player(e.player_index))
    return
  end
  local train_id = tonumber(name:match("^" .. PREFIX .. "train_(%d+)$"))
  if train_id then
    show_train(game.get_player(e.player_index), train_id)
    return
  end
  local ed, rec, player = editor_of(e)
  if not ed then return end
  if name == PREFIX .. "apply" then
    apply(ed, rec, player)
  elseif name == PREFIX .. "revert" then
    ed.source.text = rec.source or ""
    if rec.drafts then rec.drafts[player.index] = nil end
    ed.note = { "ratio-gui.reverted" }
  elseif name == PREFIX .. "reference" then
    if not (ed.ref_pane and ed.ref_pane.valid) then return end
    local show = not ed.ref_pane.visible
    ed.ref_pane.visible = show
    ed.values_pane.visible = not show
    ed.side_title.caption = { show and "ratio-gui.reference" or "ratio-gui.values" }
    storage.show_reference = storage.show_reference or {}
    storage.show_reference[player.index] = show or nil
  else
    return
  end
  M.refresh(e.player_index)
end

function M.on_elem_changed(e)
  if not (e.element.valid and e.element.name == PREFIX .. "pick") then return end
  local ed = editor_of(e)
  local id = e.element.elem_value
  if not (ed and id) then return end
  local text = ed.source.text
  local sep = (text == "" or text:match("%s$")) and "" or " "
  ed.source.text = text .. sep .. M.literal(id)
  e.element.elem_value = nil
  ed.source.focus()
  ed.note = { "ratio-gui.picked" }
  M.refresh(e.player_index)
end

function M.on_selection_changed(e)
  if not (e.element.valid and e.element.name == PREFIX .. "example") then return end
  local ed = editor_of(e)
  local i = e.element.selected_index
  e.element.selected_index = 1
  if not ed or i < 2 then return end
  local entry = library[i - 1]
  if not entry then return end
  ed.source.text = entry.source
  ed.note = { "ratio-gui.example-loaded", entry.title }
  M.refresh(e.player_index)
end

function M.on_checked(e)
  if not (e.element.valid and e.element.name == PREFIX .. "game_alerts") then return end
  local ed, rec = editor_of(e)
  if not ed then return end
  local on = e.element.state
  if rec.ghost then
    -- Saved in the ghost's tags, like its program.
    rec.game_alerts = on or nil
    local tags = rec.entity.tags or {}
    tags[game_alerts.TAG] = on or nil
    rec.entity.tags = tags
  else
    game_alerts.set(rec, ed.unit, on)
  end
  ed.note = { on and "ratio-gui.game-alerts-on" or "ratio-gui.game-alerts-off" }
  M.refresh(e.player_index)
end

function M.on_closed(e)
  if e.element and e.element.valid and e.element.name == M.FRAME then
    M.close(game.get_player(e.player_index))
  end
end

-- Close every editor showing this unit (the combinator was removed).
function M.forget(unit)
  for index, ed in pairs(storage.editors or {}) do
    if ed.unit == unit then
      local player = game.get_player(index)
      if player then M.close(player) else storage.editors[index] = nil end
    end
  end
  recount()
end

return M
