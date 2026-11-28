-- A stand-in for ratio/resolver.lua with a small, fixed catalogue of
-- prototypes, so the compiler can be tested outside Factorio.
local M = {}

local function set(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

local ITEMS = set({
  "iron-plate", "copper-plate", "steel-plate", "iron-gear-wheel", "electronic-circuit", "advanced-circuit",
  "iron-ore", "copper-ore", "coal", "stone", "inserter", "fast-inserter", "long-handed-inserter",
  "transport-belt", "underground-belt", "splitter", "small-electric-pole", "medium-electric-pole",
  "pipe", "pipe-to-ground", "assembling-machine-2", "assembling-machine-3", "quality-module-3",
  "speed-module-3", "piercing-rounds-magazine", "explosive-rocket", "low-density-structure",
})
local FLUIDS = set({ "water", "crude-oil", "heavy-oil", "light-oil", "petroleum-gas" })
local VIRTUAL = {}
for c in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"):gmatch(".") do VIRTUAL["signal-" .. c] = true end
local ENTITIES = set({ "assembling-machine-2", "assembling-machine-3", "rocket-silo" })
local LOCATIONS = set({ "nauvis", "vulcanus", "fulgora", "gleba", "aquilo" })
-- name -> { rank, level, next }
local QUALITIES = {
  normal = { 0, 0, "uncommon" },
  uncommon = { 1, 1, "rare" },
  rare = { 2, 2, "epic" },
  epic = { 3, 3, "legendary" },
  legendary = { 4, 5, nil },
}

local TABLES = {
  item = ITEMS, fluid = FLUIDS, virtual = VIRTUAL, recipe = ITEMS, entity = ENTITIES,
  location = LOCATIONS, asteroid = {}, quality = QUALITIES,
}
local TYPE = {
  item = "item", fluid = "fluid", virtual = "virtual", recipe = "recipe", entity = "entity",
  location = "space-location", asteroid = "asteroid-chunk", quality = "quality",
}
local SEARCH = { "item", "fluid", "virtual", "recipe", "entity", "location", "asteroid" }
local KIND_INDEX = { item = 1, fluid = 2, virtual = 3, recipe = 4, entity = 5, ["space-location"] = 6, ["asteroid-chunk"] = 7, quality = 8 }

function M.signal(kind, name, quality)
  if not kind and #name == 1 then
    kind = "virtual"
    name = "signal-" .. name
  end
  quality = quality or "normal"
  if not QUALITIES[quality] then return nil, "unknown quality '" .. quality .. "'" end
  if kind then
    if not TABLES[kind][name] then return nil, "unknown " .. kind .. " signal '" .. name .. "'" end
    return TYPE[kind] .. "/" .. name .. "/" .. quality
  end
  for _, k in ipairs(SEARCH) do
    if TABLES[k][name] then return TYPE[k] .. "/" .. name .. "/" .. quality end
  end
  return nil, "unknown signal '#" .. name .. "'"
end

function M.quality_exists(name) return QUALITIES[name] ~= nil end
function M.rank(q) return QUALITIES[q] and QUALITIES[q][1] or 0 end
function M.level(q) return QUALITIES[q] and QUALITIES[q][2] or 0 end
function M.next(q) return QUALITIES[q] and QUALITIES[q][3] or nil end

function M.order_string(key)
  local t, name, q = key:match("^([^/]+)/(.+)/([^/]+)$")
  return string.format("%d|%s|%03d", KIND_INDEX[t] or 9, name, M.rank(q))
end

return M
