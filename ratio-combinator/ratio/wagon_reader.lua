-- The wagon reader plate (spec section 18.2): building checks, the list of
-- plates, the alt-mode marker, and its window. The `wagon` built-in reads
-- through M.wagon_over.
--
-- The plate goes on a straight rail, centred on the track (probe: a search
-- at the track's centre line finds the wagon over it within 2 tiles of the
-- wagon's centre). Anywhere else it is taken back up and returned.
local M = {}

M.NAME = "ratio-wagon-reader"
local WAGONS = { "cargo-wagon", "fluid-wagon" }
local D = defines.direction

function M.init_storage()
  storage.wagon_readers = storage.wagon_readers or {}
end

local function box(p, half)
  return { { p.x - half, p.y - half }, { p.x + half, p.y + half } }
end

-- True when the plate's centre lies on the centre line of a straight rail, or
-- of a straight rail's ghost: a blueprint pasted with its track places the
-- plate before the rails are built, and robots may build it first too.
-- Orthogonal rails must line up exactly; diagonal ones only need to be there.
local RAIL_FILTERS = { { type = "straight-rail" }, { ghost_type = "straight-rail" } }
local function on_track(ent)
  local p = ent.position
  for _, f in ipairs(RAIL_FILTERS) do
    f.area = box(p, 0.05)
    for _, rail in ipairs(ent.surface.find_entities_filtered(f)) do
      local d, rp = rail.direction, rail.position
      if d == D.north or d == D.south then
        if math.abs(p.x - rp.x) < 0.01 then return true end
      elseif d == D.east or d == D.west then
        if math.abs(p.y - rp.y) < 0.01 then return true end
      else
        return true
      end
    end
  end
  return false
end

function M.register(ent)
  M.init_storage()
  storage.wagon_readers[ent.unit_number] = { entity = ent }
  script.register_on_object_destroyed(ent)
end

function M.forget(unit)
  local rec = storage.wagon_readers and storage.wagon_readers[unit]
  if not rec then return end
  if rec.marker and rec.marker.valid then rec.marker.destroy() end
  storage.wagon_readers[unit] = nil
end

-- The plate is a constant combinator underneath but sends nothing. Signals set
-- in a ghost's vanilla window (before that window was replaced for ghosts too)
-- travel into the built plate and its blueprints, so drop them on every build.
local function clear_signals(ent)
  local cb = ent.get_control_behavior()
  if not cb then return end
  for i = cb.sections_count, 1, -1 do
    cb.remove_section(i)
  end
end

-- Built by a player, a robot or a script: keep it on a straight track, or take
-- it back. A ghost off the track is removed.
function M.on_built(e)
  local ent = e.entity
  local ghost = ent.name == "entity-ghost"
  if on_track(ent) then
    if not ghost then
      clear_signals(ent)
      M.register(ent)
    end
    return
  end
  local surface, pos, force = ent.surface, ent.position, ent.force
  local quality = ent.quality and ent.quality.name or "normal"
  ent.destroy()
  local player = e.player_index and game.get_player(e.player_index)
  if player then
    player.create_local_flying_text({ text = { "ratio-wagon-reader.needs-track" }, position = pos, create_at_cursor = true })
  end
  if ghost then return end
  local stack = { name = M.NAME, count = 1, quality = quality }
  if player and player.insert(stack) > 0 then return end
  surface.spill_item_stack({ position = pos, stack = stack, force = force, allow_belts = false })
end

-- True for the plate or its ghost.
function M.is_reader(ent)
  return ent and ent.valid and (ent.name == M.NAME or (ent.name == "entity-ghost" and ent.ghost_name == M.NAME))
end

-- The cargo or fluid wagon standing still over the plate, or nil.
function M.wagon_over(reader)
  local found = reader.surface.find_entities_filtered({ type = WAGONS, area = box(reader.position, 0.05), limit = 1 })
  local w = found[1]
  if w and w.train and w.train.speed == 0 then return w end
  return nil
end

-- Which way the track under the plate runs: "vertical", "horizontal" or "diagonal".
local function axis(reader)
  local rails = reader.surface.find_entities_filtered({ type = "straight-rail", area = box(reader.position, 0.05), limit = 1 })
  local d = rails[1] and rails[1].direction
  if d == D.north or d == D.south then return "vertical" end
  if d == D.east or d == D.west then return "horizontal" end
  return "diagonal"
end

-- The marker sits beside the track, clear of the wagon's sides, so the wagon
-- never hides it and it never shows through the wagon.
local MARKER_SIDE = 1.35
local function marker_offset(reader)
  local a = axis(reader)
  if a == "vertical" then return { MARKER_SIDE, 0 } end
  if a == "horizontal" then return { 0, MARKER_SIDE } end
  return { MARKER_SIDE * 0.75, MARKER_SIDE * 0.75 }
end

local refresh_window

-- Once a second: the alt-mode marker shows on plates with a wagon over them,
-- and open reader windows are refreshed.
function M.update()
  if not storage.wagon_readers then return end
  for unit, rec in pairs(storage.wagon_readers) do
    local ent = rec.entity
    if not (ent and ent.valid) then
      M.forget(unit)
    else
      local here = M.wagon_over(ent) ~= nil
      local shown = rec.marker and rec.marker.valid
      if here and not shown then
        rec.marker = rendering.draw_sprite({
          sprite = "ratio-wagon-reader-on", target = { entity = ent, offset = marker_offset(ent) },
          surface = ent.surface, x_scale = 0.3, y_scale = 0.3,
          render_layer = "entity-info-icon", only_in_alt_mode = true,
        })
      elseif shown and not here then
        rec.marker.destroy()
        rec.marker = nil
      end
    end
  end
  for index, win in pairs(storage.wagon_reader_windows or {}) do
    local player = game.get_player(index)
    if player and win.frame.valid and win.reader.valid then
      refresh_window(win)
    else
      M.close(index)
    end
  end
end

------------------------------------------------------------------------
-- The window: what the plate reads, refreshed once a second. It replaces the
-- vanilla constant combinator window, which would let signals be set on it.
------------------------------------------------------------------------
local FRAME = "ratio_wagon_reader_frame"
local CLOSE = "ratio_wagon_reader_close"

refresh_window = function(win)
  local body = win.body
  body.clear()
  local w = M.wagon_over(win.reader)
  if not w then
    body.add({ type = "label", caption = { "ratio-wagon-reader.none" } })
    return
  end
  local place, cars = 0, #w.train.carriages
  for i, c in ipairs(w.train.carriages) do
    if c == w then place = i end
  end
  body.add({ type = "label", caption = { "ratio-wagon-reader.place", place, cars } })
  local grid = body.add({ type = "table", column_count = 8, style = "filter_slot_table" })
  if w.type == "fluid-wagon" then
    local name, amount = next(w.get_fluid_contents())
    body.add({ type = "label", caption = { "ratio-wagon-reader.fluid", math.floor(amount or 0) } })
    if name then
      grid.add({ type = "sprite-button", sprite = "fluid/" .. name, number = math.floor(amount), style = "slot_button" })
    end
  else
    local inv = w.get_inventory(defines.inventory.cargo_wagon)
    body.add({ type = "label", caption = { "ratio-wagon-reader.cargo", inv.get_item_count(), inv.count_empty_stacks(false, false), inv.get_bar() - 1 } })
    for _, it in ipairs(inv.get_contents()) do
      grid.add({
        type = "sprite-button", sprite = "item/" .. it.name, number = it.count, style = "slot_button",
        quality = it.quality, elem_tooltip = { type = "item-with-quality", name = it.name, quality = it.quality },
      })
    end
  end
end

function M.close(index)
  local wins = storage.wagon_reader_windows
  local win = wins and wins[index]
  if not win then return end
  if win.frame.valid then win.frame.destroy() end
  wins[index] = nil
end

function M.on_opened(player, reader)
  M.close(player.index)
  local frame = player.gui.screen.add({ type = "frame", name = FRAME, direction = "vertical" })
  local bar = frame.add({ type = "flow", direction = "horizontal" })
  bar.drag_target = frame
  bar.add({ type = "label", caption = { "entity-name.ratio-wagon-reader" }, style = "frame_title", ignored_by_interaction = true })
  local filler = bar.add({ type = "empty-widget", style = "draggable_space_header", ignored_by_interaction = true })
  filler.style.horizontally_stretchable = true
  filler.style.height = 24
  filler.style.minimal_width = 24
  bar.add({ type = "sprite-button", name = CLOSE, style = "frame_action_button", sprite = "utility/close" })
  local inside = frame.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  inside.style.minimal_width = 300
  storage.wagon_reader_windows = storage.wagon_reader_windows or {}
  local win = { frame = frame, body = inside, reader = reader }
  storage.wagon_reader_windows[player.index] = win
  refresh_window(win)
  frame.force_auto_center()
  player.opened = frame
end

-- Both return true when the event was the reader window's.
function M.on_closed(e)
  if e.element and e.element.valid and e.element.name == FRAME then
    M.close(e.player_index)
    return true
  end
end

function M.on_click(e)
  if e.element and e.element.valid and e.element.name == CLOSE then
    M.close(e.player_index)
    return true
  end
end

return M
