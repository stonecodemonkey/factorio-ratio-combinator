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
  "copper-cable", "speed-module-2", "processing-unit", "foundry", "yumako", "tungsten-carbide",
  "jellynut", "spoilage", "carbon", "ice", "metallic-asteroid-chunk", "carbonic-asteroid-chunk",
  "oxide-asteroid-chunk", "ratio-combinator", "flying-robot-frame", "bioflux", "nutrients",
  "biter-egg", "productivity-module-2", "productivity-module-3",
  "uranium-fuel-cell", "solid-fuel", "repair-pack", "stone-wall", "pentapod-egg", "uranium-235",
  "electric-mining-drill", "holmium-ore", "quality-module-2", "rail", "big-electric-pole", "holmium-plate",
  "superconductor", "artificial-yumako-soil", "yumako-seed", "overgrowth-yumako-soil",
})
local FLUIDS = set({ "water", "crude-oil", "heavy-oil", "light-oil", "petroleum-gas", "thruster-fuel", "thruster-oxidizer", "steam" })
local VIRTUAL = {}
for c in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"):gmatch(".") do VIRTUAL["signal-" .. c] = true end
VIRTUAL["signal-check"] = true
local ENTITIES = set({ "assembling-machine-2", "assembling-machine-3", "rocket-silo", "foundry" })
local LOCATIONS = set({ "nauvis", "vulcanus", "fulgora", "gleba", "aquilo" })
-- name -> { rank, level, next }
local QUALITIES = {
  normal = { 0, 0, "uncommon" },
  uncommon = { 1, 1, "rare" },
  rare = { 2, 2, "epic" },
  epic = { 3, 3, "legendary" },
  legendary = { 4, 5, nil },
}

local RECIPE_SIGNALS = set({ "basic-oil-processing", "metallic-asteroid-crushing", "carbonic-asteroid-crushing",
  "oxide-asteroid-crushing" })
for name in pairs(ITEMS) do RECIPE_SIGNALS[name] = true end
local TABLES = {
  item = ITEMS, fluid = FLUIDS, virtual = VIRTUAL, recipe = RECIPE_SIGNALS, entity = ENTITIES,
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

---------------------------------------------------------------------------
-- Game data (milestone 5)
---------------------------------------------------------------------------
local function I(n) return "item/" .. n .. "/normal" end
local function F(n) return "fluid/" .. n .. "/normal" end
-- name -> { ingredients, products, seconds, main product key }
local RECIPES = {
  ["iron-gear-wheel"] = { { [I("iron-plate")] = 2 }, { [I("iron-gear-wheel")] = 1 }, 0.5 },
  ["electronic-circuit"] = { { [I("iron-plate")] = 1, [I("copper-cable")] = 3 }, { [I("electronic-circuit")] = 1 }, 0.5 },
  ["transport-belt"] = { { [I("iron-plate")] = 1, [I("iron-gear-wheel")] = 1 }, { [I("transport-belt")] = 2 }, 0.5 },
  ["inserter"] = { { [I("electronic-circuit")] = 1, [I("iron-gear-wheel")] = 1, [I("iron-plate")] = 1 }, { [I("inserter")] = 1 }, 0.5 },
  ["speed-module-3"] = { { [I("speed-module-2")] = 4, [I("advanced-circuit")] = 5, [I("processing-unit")] = 5, [I("tungsten-carbide")] = 1 }, { [I("speed-module-3")] = 1 }, 60 },
  ["overgrowth-yumako-soil"] = { { [I("artificial-yumako-soil")] = 2, [I("yumako-seed")] = 5, [I("biter-egg")] = 10, [I("spoilage")] = 50, [F("water")] = 100 }, { [I("overgrowth-yumako-soil")] = 1 }, 10 },
  ["basic-oil-processing"] = { { [F("crude-oil")] = 100 }, { [F("petroleum-gas")] = 45 }, 5, F("petroleum-gas") },
}
-- entity -> { crafting speed, module slots, base productivity }
local MACHINES = {
  ["assembling-machine-2"] = { 0.75, 2, 0 },
  ["assembling-machine-3"] = { 1.25, 4, 0 },
  ["foundry"] = { 4, 4, 0.5 },
}
local STACK = { ["iron-plate"] = 100, ["iron-gear-wheel"] = 100, coal = 50, inserter = 50, ["transport-belt"] = 100, ["speed-module-3"] = 50, ["iron-ore"] = 50 }
local PER_ROCKET = { ["iron-plate"] = 1000, ["iron-gear-wheel"] = 400, coal = 1000, ["piercing-rounds-magazine"] = 400, ["explosive-rocket"] = 100 }
local SPOIL = { yumako = 216000 }

local function parse(key) return key:match("^([^/]+)/(.+)/([^/]+)$") end

local recipe_cache = {}
function M.recipe_of(key)
  local t, name = parse(key)
  if (t == "item" or t == "fluid" or t == "recipe") and RECIPES[name] then return name end
end
function M.recipe(name)
  local r = RECIPES[name]
  if not r then return nil end
  if not recipe_cache[name] then
    local main = r[4] or I(name)
    recipe_cache[name] = { ingredients = r[1], products = r[2], time = r[3] * 60, main_amount = r[2][main] or 0 }
  end
  return recipe_cache[name]
end

function M.machine_of(key)
  local t, name, q = parse(key)
  if (t == "item" or t == "entity") and MACHINES[name] then return name .. "/" .. q end
end
function M.machine(mkey)
  local name, q = mkey:match("^(.+)/([^/]+)$")
  local m = MACHINES[name]
  if not m then return nil end
  -- +30% crafting speed per quality level, as the game's tiers do
  return { speed = m[1] * (1 + 0.3 * M.level(q)), slots = m[2], base_prod = m[3] }
end

local function item_value(tbl, key)
  local t, name = parse(key)
  if t ~= "item" then return 0 end
  return tbl[name] or 0
end
function M.stack(key) return item_value(STACK, key) end
function M.per_rocket(key) return item_value(PER_ROCKET, key) end
function M.spoil(key) return item_value(SPOIL, key) end

-- Recycling recipes, as in the game's data: plates recycle into themselves
-- at 25%, intermediates into a quarter of their ingredients.
local RECYCLING = {
  ["iron-plate"] = { [I("iron-plate")] = 0.25 },
  ["steel-plate"] = { [I("steel-plate")] = 0.25 },
  ["iron-gear-wheel"] = { [I("iron-plate")] = 0.5 },
  ["copper-cable"] = { [I("copper-plate")] = 0.125 },
  ["electronic-circuit"] = { [I("iron-plate")] = 0.25, [I("copper-cable")] = 0.75 },
  ["speed-module-3"] = { [I("speed-module-2")] = 1, [I("advanced-circuit")] = 1.25, [I("processing-unit")] = 1.25, [I("tungsten-carbide")] = 0.25 },
}
function M.recycling(key)
  local t, name, q = parse(key)
  local r = t == "item" and RECYCLING[name]
  if not r then return nil end
  local out = { products = {}, self = false }
  for k, v in pairs(r) do
    local _, pname = parse(k)
    out.products["item/" .. pname .. "/" .. q] = v
    if pname == name then out.self = true end
  end
  return out
end

-- The 2.0 roll rule: one tier up with the chance, then 10% for each further tier.
function M.quality_odds(from, chance)
  if chance < 0 then chance = 0 elseif chance > 1 then chance = 1 end
  local out = {}
  if not M.next(from) then
    out[from] = 1
    return out
  end
  out[from] = 1 - chance
  local q, p = M.next(from), chance
  while q do
    local up = M.next(q) and 0.1 or 0
    out[q] = p * (1 - up)
    p = p * up
    q = M.next(q)
  end
  return out
end

function M.order_string(key)
  local t, name, q = key:match("^([^/]+)/(.+)/([^/]+)$")
  return string.format("%d|%s|%03d", KIND_INDEX[t] or 9, name, M.rank(q))
end

return M
