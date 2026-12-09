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

return M
