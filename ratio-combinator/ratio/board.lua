-- A billboard's screen (spec 14.4): its alerts, warnings and show lines drawn as rows of
-- text on the board. What the rows say comes from board_layout.lines (pure, tested); this
-- file draws them and keeps them up to date.
--
-- Cost (spec 14.6): setting a text costs about 9 µs, so a board refreshes only on the tick
-- where tick % 10 == unit % 10, only while a player is within 100 tiles of it, and only the
-- rows that changed are touched.
local layout = require("ratio/board_layout")
local entity = require("ratio/entity")

local M = {}

M.NEAR = 100   -- tiles
M.PERIOD = 10  -- ticks between a board's refreshes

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
      list[#list + 1] = player.position
    end
  end
  return near_list
end

local function is_near(host, tick)
  local list = positions(tick)[host.surface_index]
  if not list then return false end
  local p = host.position
  local r2 = M.NEAR * M.NEAR
  for _, q in ipairs(list) do
    local dx, dy = q.x - p.x, q.y - p.y
    if dx * dx + dy * dy <= r2 then return true end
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

-- Called every tick for each board, after its program ran. Refreshes on the board's own
-- tick in ten, and only while a player is near.
local function refresh(rec, tick)
  local host = rec.entity
  -- No power: the screen goes dark and its rows are hidden (spec 14.4).
  local powered = host.status ~= defines.entity_status.no_power
  if rec.screen then set_visible(rec.screen, powered) end
  if not powered then return end
  if not is_near(host, tick) and rec.screen then return end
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
