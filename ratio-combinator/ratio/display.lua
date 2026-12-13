-- What a Ratio combinator shows in the world (spec 13.1 "Display", "Status"):
-- the entity status, an icon over the entity when something is wrong, and up
-- to 4 `show` lines as alt-mode text. Refreshed every 10 ticks. A billboard gets the
-- status and icon only: its screen shows its lines (spec 14.4).
local geometry = require("ratio/billboard_geometry")
local BOARDS = { ["ratio-billboard-medium"] = "medium", ["ratio-billboard-large"] = "large", ["ratio-billboard-xl"] = "xl" }

local M = {}

M.MAX_LINES = 4
local LINE_HEIGHT = 0.5
local TOP = -0.9 -- offset of the lowest text line from the entity centre

local DIODE = {
  ok = "green",
  warn = "yellow",
  over_budget = "yellow",
  error = "red",
}

local ICON = {
  error = { sprite = "utility/danger_icon", alt_only = false },
  over_budget = { sprite = "utility/warning_icon", alt_only = false },
  warn = { sprite = "utility/warning_icon", alt_only = true },
}

local function destroy(obj)
  if obj and obj.valid then obj.destroy() end
end

-- Player indices who see alt-mode text, or nil for everyone.
local viewers_cache
local function viewers()
  if viewers_cache == nil then
    local list, all = {}, true
    for _, player in pairs(game.players) do
      local s = settings.get_player_settings(player)["ratio-alt-text"]
      if s and s.value then list[#list + 1] = player.index else all = false end
    end
    viewers_cache = all and false or list
  end
  return viewers_cache or nil
end

-- Drop every text line so they are drawn again for the current viewers.
function M.reset_viewers()
  viewers_cache = nil
  for _, rec in pairs(storage.combinators or {}) do
    local r = rec.render
    if r then
      for _, obj in pairs(r.lines or {}) do destroy(obj) end
      r.lines, r.texts, r.n = {}, {}, nil
    end
  end
end

function M.forget(rec)
  local r = rec.render
  if not r then return end
  for _, obj in pairs(r.lines or {}) do destroy(obj) end
  destroy(r.icon)
  rec.render = nil
end

-- A board's icon sits just above its frame, clear of the rows on its screen.
local function icon_offset(host)
  local g = geometry[BOARDS[host.name]]
  if not g then return { 0, 0 } end
  return { 0, g.frame[2] - 0.35 }
end

local function update_status(rec, host, r)
  local status = rec.status or "ok"
  if r.status == status then return end
  r.status = status
  host.custom_status = {
    diode = defines.entity_status_diode[DIODE[status] or "yellow"],
    label = { "ratio-status." .. status },
  }
  destroy(r.icon)
  r.icon = nil
  local icon = ICON[status]
  if icon then
    r.icon = rendering.draw_sprite({
      sprite = icon.sprite,
      surface = host.surface,
      target = { entity = host, offset = icon_offset(host) },
      x_scale = 0.6,
      y_scale = 0.6,
      only_in_alt_mode = icon.alt_only,
    })
  end
end

local function show_text(s)
  if s[2] then return s[1] .. ": " .. s[2] end
  return s[1]
end

-- A template line (spec 15) is drawn with rich text, so its signals show as icons; other
-- lines keep plain text, as before templates.
local function is_template(rec, i)
  local s = rec.shows and rec.shows[i]
  return s and s[3] ~= nil or false
end

local function update_lines(rec, host, r)
  r.lines = r.lines or {}
  r.texts = r.texts or {}
  local shows = rec.shows or {}
  local who = viewers()
  local n = (who and #who == 0) and 0 or math.min(#shows, M.MAX_LINES)
  if r.n ~= n then
    -- The block's height changed, so every line moves.
    for i, obj in pairs(r.lines) do destroy(obj) end
    r.lines, r.texts, r.n = {}, {}, n
  end
  for i = 1, M.MAX_LINES do
    local text = i <= n and show_text(shows[i]) or nil
    if text ~= r.texts[i] or (text and not (r.lines[i] and r.lines[i].valid)) then
      destroy(r.lines[i])
      r.lines[i] = nil
      r.texts[i] = text
      if text then
        -- Line 1 is at the top; the block sits just above the entity.
        r.lines[i] = rendering.draw_text({
          text = text,
          surface = host.surface,
          target = { entity = host, offset = { 0, TOP - (n - i) * LINE_HEIGHT } },
          color = { 1, 1, 1 },
          scale = 1,
          alignment = "center",
          vertical_alignment = "middle",
          only_in_alt_mode = true,
          players = who,
          use_rich_text = is_template(rec, i),
        })
      end
    end
  end
end

function M.refresh(rec)
  local host = rec.entity
  if not (host and host.valid) then return end
  rec.render = rec.render or {}
  update_status(rec, host, rec.render)
  if rec.kind ~= "board" then update_lines(rec, host, rec.render) end
end

return M
