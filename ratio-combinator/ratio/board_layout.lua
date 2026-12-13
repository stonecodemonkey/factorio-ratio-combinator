-- The billboard's screen layout (spec 14.2, 14.4): text size, rows and characters per row for
-- each size, from the geometry tools/billboard_art.py writes. Pure Lua, so the tests check the
-- row counts the spec promises.
local geometry = require("ratio/billboard_geometry")

local M = {}

M.FONT = "default-game"
M.FONT_PX = 18          -- default-game's size (the prototype dump)
M.SCALE = 0.65          -- decided Dec 9, 2026, from the art test
M.SPACING = 1.15        -- line height as a share of the text size
M.CHAR = 0.5            -- average character width as a share of the text size (art test)
M.PAD = 0.1             -- tiles between the screen's edge and the text
M.TILE_PX = 32          -- screen pixels a tile at zoom 1

M.ROW = M.FONT_PX * M.SCALE * M.SPACING / M.TILE_PX    -- about 0.42 tile
M.CHAR_W = M.FONT_PX * M.SCALE * M.CHAR / M.TILE_PX    -- about 0.18 tile

-- The text area of a size, in tiles from the board's position: x0, y0, x1, y1.
function M.area(size)
  local s = geometry[size].screen
  return s[1] + M.PAD, s[2] + M.PAD, s[3] - M.PAD, s[4] - M.PAD
end

function M.rows(size)
  local _, y0, _, y1 = M.area(size)
  return math.floor((y1 - y0) / M.ROW + 1e-9)
end

function M.chars(size)
  local x0, _, x1 = M.area(size)
  return math.floor((x1 - x0) / M.CHAR_W + 1e-9)
end

-- A label's pieces: a rich-text tag ([item=iron-plate]) is one piece about two characters
-- wide, drawn as an icon; any other UTF-8 character is one piece one character wide.
local function pieces(text)
  local list, i, n = {}, 1, #text
  while i <= n do
    local tag = text:match("^%[[%w%-]+=[^%]]*%]", i)
    if tag then
      list[#list + 1] = { tag, 2 }
      i = i + #tag
    else
      local ch = text:match("^[^\128-\191][\128-\191]*", i) or text:sub(i, i)
      list[#list + 1] = { ch, 1 }
      i = i + #ch
    end
  end
  return list
end

-- The width of a text in characters, counting a rich-text tag as two.
function M.width(text)
  local w = 0
  for _, p in ipairs(pieces(text)) do w = w + p[2] end
  return w
end

-- Cuts a text to n characters, ending it with "…" when it was cut (spec 14.4). Never cuts
-- inside a tag or a UTF-8 character; spaces before the "…" are dropped.
function M.fit(text, n)
  if M.width(text) <= n then return text end
  local out, w = {}, 0
  for _, p in ipairs(pieces(text)) do
    if w + p[2] > n - 1 then break end
    out[#out + 1] = p[1]
    w = w + p[2]
  end
  return (table.concat(out):gsub("%s+$", "")) .. "…"
end

-- Splits a text into lines of at most n characters at spaces; a word longer than a line is cut.
function M.wrap(text, n)
  local lines, cur = {}, ""
  for word in text:gmatch("%S+") do
    local next_line = cur == "" and word or (cur .. " " .. word)
    if M.width(next_line) <= n then
      cur = next_line
    else
      if cur ~= "" then lines[#lines + 1] = cur end
      cur = M.fit(word, n)
    end
  end
  if cur ~= "" then lines[#lines + 1] = cur end
  return lines
end

-- What a board's screen shows (spec 14.4): a list of rows { label, value or nil, colour },
-- where colour is heading, show, warn, alert or more. Alerts and warnings come first, then
-- the show lines, each in program order. A board whose program doesn't compile shows its
-- error instead of the rows of its last good run.
--   shows:  { { label, value or nil, template or nil }, ... } (rec.shows); a template line's
--           label is its filled-in text (spec 15)
--   alerts: { { "alert" or "warn", label }, ... } (rec.alerts)
--   err:    the error text, or nil
function M.lines(size, shows, alerts, err)
  local rows, chars = M.rows(size), M.chars(size)
  local out = {}
  if err then
    out[1] = { M.fit("Program error", chars), nil, "alert" }
    for _, l in ipairs(M.wrap(err, chars)) do
      if #out == rows then
        out[rows][1] = M.fit(out[rows][1] .. " …", chars)
        break
      end
      out[#out + 1] = { l, nil, "alert" }
    end
    return out
  end
  local all = {}
  for _, a in ipairs(alerts or {}) do all[#all + 1] = { a[2], nil, a[1] == "alert" and "alert" or "warn" } end
  for _, s in ipairs(shows or {}) do all[#all + 1] = { s[1], s[2], (s[2] or s[3]) and "show" or "heading" } end
  local keep = #all <= rows and #all or rows - 1
  for i = 1, keep do
    local label, value, colour = all[i][1], all[i][2], all[i][3]
    local room = value and (chars - M.width(value) - 1) or chars
    out[i] = { M.fit(label, math.max(room, 0)), value, colour }
  end
  if keep < #all then out[#out + 1] = { "+" .. (#all - keep) .. " more", nil, "more" } end
  return out
end

return M
