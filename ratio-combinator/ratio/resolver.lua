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

---------------------------------------------------------------------------
-- Game data (spec 7.2-7.5). Read once per name and cached; the cache is
-- rebuilt after each load, from the same prototypes on every client.
---------------------------------------------------------------------------
local function parse(key) return key:match("^([^/]+)/(.+)/([^/]+)$") end

local function product_key(p)
  if p.type == "item" then return "item/" .. p.name .. "/normal" end
  if p.type == "fluid" then return "fluid/" .. p.name .. "/normal" end
end

-- Expected amount of one product per craft: amount, or the middle of
-- amount_min..amount_max, times its independent probability and the width of
-- its shared-probability band, plus the extra fraction (LuaRecipePrototype
-- products: ItemProduct / FluidProduct). Shared bands split one roll between
-- products: scrap gives gears for 0.0-0.2, uranium-235 for 0.0-0.007 (probed).
local function expected(p)
  local a = p.amount
  if a == nil then a = ((p.amount_min or 0) + (p.amount_max or 0)) / 2 end
  a = a * (p.independent_probability or 1)
  local s = p.shared_probability
  if s and s.max and s.min then a = a * (s.max - s.min) end
  return a + (p.extra_count_fraction or 0)
end

local recipe_cache = {}
function M.recipe_of(key)
  local t, name = parse(key)
  if (t == "item" or t == "fluid" or t == "recipe") and proto("recipe", name) then return name end
end

function M.recipe(name)
  local c = recipe_cache[name]
  if c ~= nil then return c or nil end
  local p = proto("recipe", name)
  if not p then
    recipe_cache[name] = false
    return nil
  end
  local ing, prod = {}, {}
  for _, i in ipairs(p.ingredients or {}) do
    local k = product_key(i)
    if k then ing[k] = (ing[k] or 0) + i.amount end
  end
  local first
  for _, pr in ipairs(p.products or {}) do
    local k = product_key(pr)
    if k then
      prod[k] = (prod[k] or 0) + expected(pr)
      first = first or k
    end
  end
  -- Main product: the recipe's own, else the product named like the recipe,
  -- else the first.
  local main = p.main_product and product_key(p.main_product)
  if not main then
    main = (prod["item/" .. name .. "/normal"] and "item/" .. name .. "/normal")
      or (prod["fluid/" .. name .. "/normal"] and "fluid/" .. name .. "/normal")
      or first
  end
  c = { ingredients = ing, products = prod, time = (p.energy or 0) * 60, main_amount = main and prod[main] or 0 }
  recipe_cache[name] = c
  return c
end

local machine_cache = {}
local function crafting_speed(p, quality)
  local ok, s = pcall(function() return p.get_crafting_speed(quality) end)
  if ok and type(s) == "number" and s > 0 then return s end
end

function M.machine_of(key)
  local t, name, q = parse(key)
  local ename
  if t == "entity" then
    ename = name
  elseif t == "item" then
    local item = proto("item", name)
    ename = item and item.place_result and item.place_result.name
  end
  if not ename then return nil end
  local p = proto("entity", ename)
  if p and p.type ~= "character" and crafting_speed(p, q) then return ename .. "/" .. q end
end

function M.machine(mkey)
  local c = machine_cache[mkey]
  if c ~= nil then return c or nil end
  local name, q = mkey:match("^(.+)/([^/]+)$")
  local p = name and proto("entity", name)
  local speed = p and crafting_speed(p, q)
  if not speed then
    machine_cache[mkey] = false
    return nil
  end
  local base_prod = 0
  pcall(function()
    local e = p.effect_receiver and p.effect_receiver.base_effect
    if e and type(e.productivity) == "number" then base_prod = e.productivity end
  end)
  c = { speed = speed, slots = p.module_inventory_size or 0, base_prod = base_prod }
  machine_cache[mkey] = c
  return c
end

local item_cache = {}
local function item_data(key)
  local c = item_cache[key]
  if c then return c end
  local t, name, q = parse(key)
  c = { stack = 0, per_rocket = 0, spoil = 0 }
  local p = t == "item" and proto("item", name)
  if p then
    c.stack = p.stack_size or 0
    pcall(function()
      local lift = prototypes.utility_constants.default_rocket_lift_weight
      if p.weight and p.weight > 0 then c.per_rocket = math.floor(lift / p.weight) end
    end)
    pcall(function() c.spoil = p.get_spoil_ticks(q) or 0 end)
  end
  item_cache[key] = c
  return c
end
function M.stack(key) return item_data(key).stack end
function M.per_rocket(key) return item_data(key).per_rocket end
function M.spoil(key) return item_data(key).spoil end

-- Recycling (spec 7.6). Every recyclable item has a recipe named
-- <item>-recycling (scrap's is scrap-recycling); the recycler keeps the
-- item's quality, so the products are re-keyed to it. Returns
-- { products, self } or nil.
local recycling_cache = {}
function M.recycling(key)
  local c = recycling_cache[key]
  if c ~= nil then return c or nil end
  local t, name, q = parse(key)
  local r = t == "item" and M.recipe(name .. "-recycling")
  if not r then
    recycling_cache[key] = false
    return nil
  end
  c = { products = {}, self = false }
  for k, v in pairs(r.products) do
    local pt, pname = parse(k)
    if v ~= 0 then c.products[pt .. "/" .. pname .. "/" .. q] = v end
    if pt == "item" and pname == name then c.self = true end
  end
  recycling_cache[key] = c
  return c
end

-- The game's own roll (LuaQualityPrototype.get_roll_chances), with no force,
-- so every tier counts as unlocked. QUALITY_EFFECT_SCALE converts the
-- spec's chance (0.248 = 24.8%) into the API's quality effect. /ratio-probe
-- measured it as 1: effect 0.1 leaves 0.9 at normal (spec 13.6).
M.QUALITY_EFFECT_SCALE = 1
function M.quality_odds(from, chance)
  local p = proto("quality", from)
  if not p then return {} end
  local ok, r = pcall(function() return p.get_roll_chances(chance * M.QUALITY_EFFECT_SCALE) end)
  if ok and type(r) == "table" then return r end
  return {}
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
