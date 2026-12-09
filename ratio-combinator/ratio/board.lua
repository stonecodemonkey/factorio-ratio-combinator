-- A billboard's screen (spec 14.4): its alerts, warnings and show lines drawn as rows of
-- text on the board. What the rows say comes from board_layout.lines (pure, tested); this
-- file draws them and keeps them up to date.
--
-- Cost (spec 14.6): setting a text costs about 9 µs, so a board refreshes only on the tick
-- where tick % 30 == unit % 30, only while it is in a player's view (below), and only the
-- rows that changed are touched.
local layout = require("ratio/board_layout")
local entity = require("ratio/entity")

local M = {}

M.PERIOD = 30     -- ticks between a board's refreshes (twice a second; the user's choice, B4)
-- "In view" (B4, the user's rule: update what a player can read). A player's zoom is local
-- to their client and not in the game state, but the view's centre (the camera in remote
-- view) and the screen's resolution are. A board is in view inside the rectangle the
-- player's screen covers at READ_ZOOM, the zoom below which the text can't be read (the art
-- test: readable at 1, not at 0.5), widened by MARGIN for the board's own size.
M.READ_ZOOM = 0.7
M.MARGIN = 6      -- tiles
M.TILE_PX = 32

local COLOURS = {
  heading = { 1, 0.66, 0.2 },
  show = { 0.9, 0.9, 0.85 },
  value = { 1, 1, 1 },
  warn = { 1, 0.85, 0.2 },
  alert = { 1, 0.3, 0.25 },
  more = { 0.6, 0.6, 0.6 },
}

local function destroy(obj)
  if obj and obj.valid then obj.destroy() end
end

-- Removes a board's rows.
function M.forget(rec)
  local s = rec.screen
  if not s then return end
  for _, row in pairs(s.rows or {}) do
    destroy(row.label)
    destroy(row.value)
  end
  rec.screen = nil
end

-- Players' positions this tick, by surface index: { { x, y }, ... }. In remote view a
-- player's position is the camera's. Built at most once a tick.
local near_tick, near_list
local function positions(tick)
  if near_tick ~= tick then
    near_tick, near_list = tick, {}
    for _, player in pairs(game.connected_players) do
      local list = near_list[player.surface_index]
      if not list then
        list = {}
        near_list[player.surface_index] = list
      end
      local res = player.display_resolution
      local p = player.position
      list[#list + 1] = {
        p.x, p.y,
        res.width / (M.TILE_PX * M.READ_ZOOM) / 2 + M.MARGIN,
        res.height / (M.TILE_PX * M.READ_ZOOM) / 2 + M.MARGIN,
      }
    end
  end
  return near_list
end

-- Where a board stands: { surface index, x, y }, kept in its record so a far board costs no
-- API reads (B4 measured 2.5 µs a refresh with them). A board doesn't move; one moved by
-- another mod is picked up at its next drawn refresh.
local function where(rec)
  local w = rec.where
  if not w then
    local host = rec.entity
    local p = host.position
    w = { host.surface_index, p.x, p.y }
    rec.where = w
  end
  return w
end

local function is_near(rec, tick)
  local w = where(rec)
  local list = positions(tick)[w[1]]
  if not list then return false end
  local x, y = w[2], w[3]
  for _, v in ipairs(list) do
    if math.abs(v[1] - x) <= v[3] and math.abs(v[2] - y) <= v[4] then return true end
  end
  return false
end

local function draw(host, text, x, y, colour, align)
  return rendering.draw_text({
    text = text,
    surface = host.surface,
    target = { entity = host, offset = { x, y } },
    color = colour,
    font = layout.FONT,
    scale = layout.SCALE,
    alignment = align,
    vertical_alignment = "top",
    use_rich_text = true,
  })
end

-- Sets an object's text and colour where they changed. Returns the object, drawn again if
-- it had gone (a mod or command may clear render objects).
local function set(obj, host, text, x, y, colour, align, old)
  if not (obj and obj.valid) then return draw(host, text, x, y, colour, align) end
  if old.text ~= text then obj.text = text end
  if old.colour ~= colour then obj.color = colour end
  return obj
end

-- Draws a board's rows from its record. A row whose text and colour are unchanged is left
-- alone; a board whose row count changed draws its rows again.
function M.draw(rec)
  local host = rec.entity
  local size = entity.BOARDS[host.name]
  if not size then return end
  local lines = layout.lines(size, rec.shows, rec.alerts, rec.error)
  local s = rec.screen
  if s and s.n ~= #lines then
    M.forget(rec)
    s = nil
  end
  if not s then
    s = { n = #lines, rows = {}, visible = true }
    rec.screen = s
  end
  local x0, y0, x1 = layout.area(size)
  for i, line in ipairs(lines) do
    local y = y0 + (i - 1) * layout.ROW
    local row = s.rows[i] or {}
    s.rows[i] = row
    local colour = COLOURS[line[3]]
    row.label = set(row.label, host, line[1], x0, y, colour, "left", { text = row.label_text, colour = row.label_colour })
    row.label_text, row.label_colour = line[1], colour
    if line[2] then
      row.value = set(row.value, host, line[2], x1, y, COLOURS.value, "right", { text = row.value_text, colour = COLOURS.value })
      row.value_text = line[2]
    elseif row.value then
      destroy(row.value)
      row.value, row.value_text = nil, nil
    end
  end
end

local function set_visible(s, visible)
  if s.visible == visible then return end
  s.visible = visible
  for _, row in pairs(s.rows) do
    if row.label and row.label.valid then row.label.visible = visible end
    if row.value and row.value.valid then row.value.visible = visible end
  end
end

-- A board's refresh, on its own tick in thirty, only while it is in a player's view.
local function refresh(rec, tick)
  -- Out of view: the screen keeps what it shows, power included, until someone looks. A board
  -- not yet drawn waits too (an unpowered one never gets a screen, B4 found it checked forever).
  if not is_near(rec, tick) then return end
  if M.profiler then M.drawn = (M.drawn or 0) + 1 end
  local host = rec.entity
  rec.where = nil   -- read again next time, in case another mod moved the board
  -- No power: the screen goes dark and its rows are hidden (spec 14.4).
  local powered = host.status ~= defines.entity_status.no_power
  if rec.screen then set_visible(rec.screen, powered) end
  if not powered then return end
  M.draw(rec)
  set_visible(rec.screen, true)
end

-- A LuaProfiler the cost probe sets (/ratio-probe board cost); nil otherwise.
M.profiler = nil

function M.tick(rec, unit, tick)
  if (tick - unit) % M.PERIOD ~= 0 then return end
  local prof = M.profiler
  if prof then prof.restart() end
  refresh(rec, tick)
  if prof then prof.stop() end
end

return M
