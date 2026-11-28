-- Resolves signal names, qualities and signal order against the game's
-- prototypes (spec 6.1 "Signal resolution", 4.3). The test suite swaps this
-- for a mock with the same functions.
local M = {}

-- Ratio kind word -> SignalID type and LuaPrototypes table name.
local TYPE = {
  item = "item", fluid = "fluid", virtual = "virtual", recipe = "recipe", entity = "entity",
  location = "space-location", asteroid = "asteroid-chunk", quality = "quality",
}
local SOURCE = {
  item = "item", fluid = "fluid", virtual = "virtual_signal", recipe = "recipe", entity = "entity",
  location = "space_location", asteroid = "asteroid_chunk", quality = "quality",
}
local KIND_OF_TYPE = {}
for kind, t in pairs(TYPE) do KIND_OF_TYPE[t] = kind end
local SEARCH = { "item", "fluid", "virtual", "recipe", "entity", "location", "asteroid" }
local KIND_INDEX = { item = 1, fluid = 2, virtual = 3, recipe = 4, entity = 5, location = 6, asteroid = 7, quality = 8 }

local function proto(kind, name)
  local ok, p = pcall(function() return prototypes[SOURCE[kind]][name] end)
  if ok then return p end
end

-- Returns a signal key "type/name/quality", or nil and a message.
function M.signal(kind, name, quality)
  if not kind and #name == 1 then
    kind = "virtual"
    name = "signal-" .. name
  end
  quality = quality or "normal"
  if not proto("quality", quality) then return nil, "unknown quality '" .. quality .. "'" end
  if kind then
    if not proto(kind, name) then return nil, "unknown " .. kind .. " signal '" .. name .. "'" end
    return TYPE[kind] .. "/" .. name .. "/" .. quality
  end
  for _, k in ipairs(SEARCH) do
    if proto(k, name) then return TYPE[k] .. "/" .. name .. "/" .. quality end
  end
  return nil, "unknown signal '#" .. name .. "'"
end

local rank_of
local function ranks()
  if not rank_of then
    rank_of = {}
    local i = 0
    local q = proto("quality", "normal")
    while q do
      rank_of[q.name] = i
      i = i + 1
      q = q.next
    end
    for name, p in pairs(prototypes.quality) do
      if rank_of[name] == nil then rank_of[name] = 100 + (p.level or 0) end
    end
  end
  return rank_of
end

function M.quality_exists(name)
  return proto("quality", name) ~= nil
end

function M.rank(q) return ranks()[q] or 0 end

function M.level(q)
  local p = proto("quality", q)
  return p and p.level or 0
end

function M.next(q)
  local p = proto("quality", q)
  return p and p.next and p.next.name or nil
end

-- A string that sorts signal keys in the game's signal order (spec 2.6).
local order_cache = {}
function M.order_string(key)
  local s = order_cache[key]
  if s then return s end
  local t, name, q = key:match("^([^/]+)/(.+)/([^/]+)$")
  local kind = KIND_OF_TYPE[t] or "item"
  local g, sg, o = "", "", ""
  local p = proto(kind, name)
  if p then
    pcall(function()
      g = p.group.order
      sg = p.subgroup.order
      o = p.order
    end)
  end
  s = string.format("%d|%s|%s|%s|%s|%03d", KIND_INDEX[kind] or 9, g, sg, o, name, ranks()[q] or 0)
  order_cache[key] = s
  return s
end

return M
