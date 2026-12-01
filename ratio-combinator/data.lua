-- Ratio combinator prototypes (spec section 3.1).
require("util")

local TINT = { r = 0.55, g = 0.80, b = 1.00, a = 1 }

-- Tint every non-shadow sprite layer inside a sprite definition.
local function tint_sprites(t, seen)
  if type(t) ~= "table" then return end
  seen = seen or {}
  if seen[t] then return end
  seen[t] = true
  if (t.filename or t.filenames) and not (t.draw_as_shadow or t.draw_as_light or t.draw_as_glow) then
    t.tint = TINT
  end
  for _, v in pairs(t) do
    tint_sprites(v, seen)
  end
end

local function tinted_icons(proto)
  if proto.icons then
    local icons = table.deepcopy(proto.icons)
    for _, icon in pairs(icons) do icon.tint = TINT end
    return icons
  end
  return { { icon = proto.icon, icon_size = proto.icon_size or 64, tint = TINT } }
end

------------------------------------------------------------------------
-- Host: the visible entity. Arithmetic-combinator type, so it has separate
-- input and output connectors. Its own parameters stay empty, so the engine
-- adds nothing to its output.
------------------------------------------------------------------------
local base_arith = data.raw["arithmetic-combinator"]["arithmetic-combinator"]
local host = table.deepcopy(base_arith)
host.name = "ratio-combinator"
host.minable = { mining_time = 0.1, result = "ratio-combinator" }
host.fast_replaceable_group = nil
host.next_upgrade = nil
host.icons = tinted_icons(base_arith)
host.icon = nil
tint_sprites(host.sprites)

------------------------------------------------------------------------
-- Helpers: hidden constant combinators, one per output colour.
------------------------------------------------------------------------
local base_const = data.raw["constant-combinator"]["constant-combinator"]

local function make_helper(name)
  local cc = table.deepcopy(base_const)
  cc.name = name
  cc.hidden = true
  cc.hidden_in_factoriopedia = true
  cc.minable = nil
  cc.flags = {
    "placeable-off-grid",
    "not-on-map",
    "not-blueprintable",
    "not-deconstructable",
    "not-upgradable",
    "hide-alt-info",
    "not-in-kill-statistics",
    "not-repairable",
    "not-in-made-in",
  }
  cc.selectable_in_game = false
  cc.allow_copy_paste = false
  cc.selection_box = nil
  cc.collision_box = nil
  cc.collision_mask = { layers = {} }
  cc.fast_replaceable_group = nil
  cc.next_upgrade = nil
  cc.corpse = nil
  cc.dying_explosion = nil
  cc.damaged_trigger_effect = nil
  cc.placeable_by = nil
  cc.icons = tinted_icons(base_const)
  cc.icon = nil
  cc.sprites = util.empty_sprite()
  cc.activity_led_sprites = util.empty_sprite()
  cc.activity_led_light = nil
  return cc
end

------------------------------------------------------------------------
-- Item, recipe and technology.
------------------------------------------------------------------------
local item = table.deepcopy(data.raw.item["arithmetic-combinator"])
item.name = "ratio-combinator"
item.place_result = "ratio-combinator"
item.icons = tinted_icons(data.raw.item["arithmetic-combinator"])
item.icon = nil
item.order = (item.order or "c") .. "-z"
-- 20 kg (weights are in grams), so 50 fit in a rocket like vanilla combinators.
-- Without it the weight comes from the recipe, which holds two whole
-- combinators, and only 44 fit. The selector combinator does the same.
item.weight = 20000

local recipe = {
  type = "recipe",
  name = "ratio-combinator",
  enabled = false,
  energy_required = 1,
  ingredients = {
    { type = "item", name = "arithmetic-combinator", amount = 1 },
    { type = "item", name = "decider-combinator", amount = 1 },
    { type = "item", name = "advanced-circuit", amount = 5 },
  },
  results = { { type = "item", name = "ratio-combinator", amount = 1 } },
}

-- The spec names the vanilla advanced-combinators technology; fall back to
-- circuit-network if that name does not exist (spec 13.6, item 13).
local prereq = data.raw.technology["advanced-combinators"] and "advanced-combinators" or "circuit-network"
local prereq_tech = data.raw.technology[prereq]

local technology = {
  type = "technology",
  name = "ratio-combinator",
  icons = tinted_icons(prereq_tech),
  prerequisites = { prereq },
  effects = { { type = "unlock-recipe", recipe = "ratio-combinator" } },
  unit = prereq_tech.unit and table.deepcopy(prereq_tech.unit) or {
    count = 100,
    ingredients = { { "automation-science-pack", 1 }, { "logistic-science-pack", 1 } },
    time = 15,
  },
}

data:extend({
  host,
  make_helper("ratio-output-red"),
  make_helper("ratio-output-green"),
  item,
  recipe,
  technology,
})
