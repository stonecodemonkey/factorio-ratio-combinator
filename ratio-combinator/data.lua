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
-- No power. The program runs in script and the outputs go through constant
-- combinators, so it never depended on power; an electric source only drew 1 kW
-- and showed a false "no power" icon (/ratio-scene power, Dec 14, 2026).
host.energy_source = { type = "void" }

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

------------------------------------------------------------------------
-- The Ratio billboard (spec section 14): three sizes of a lamp-type sign.
-- picture_off is the frame, screen and legs with their shadow; picture_on
-- is drawn over it while powered (as the vanilla lamp's lit lens is) and is
-- only the screen-shaped light. Boxes and sprites come from the geometry
-- that tools/billboard_art.py writes. The Ratio technology unlocks the
-- recipes (spec 14.2).
------------------------------------------------------------------------
local geometry = require("ratio/billboard_geometry")
local GFX = "__ratio-combinator__/graphics/billboard/"
local BOARD_POWER = { medium = "15kW", large = "30kW", xl = "50kW" }
local BOARD_SIZES = { "medium", "large", "xl" }
-- Display panels, advanced circuits, steel plates (spec 14.2).
local BOARD_RECIPE = { medium = { 2, 5, 5 }, large = { 4, 10, 10 }, xl = { 6, 15, 20 } }
-- Stack size, and a weight (in grams) that lets one full stack fill a rocket's
-- 1,000 kg. Without a weight the game works one out from the recipe.
local BOARD_STACK = { medium = 50, large = 20, xl = 10 }
-- Settings paste (the program) between any two Ratio buildings (spec 14.2).
local RATIO_NAMES = { "ratio-combinator", "ratio-billboard-medium", "ratio-billboard-large", "ratio-billboard-xl" }
host.additional_pastable_entities = RATIO_NAMES
local BOARD_FEET = 0.2   -- the ground line, as in billboard_art.py
local BOARD_LEGS = 1.0

local function board_sprite(file, bounds, px, kind)
  return {
    filename = GFX .. file,
    width = px[1], height = px[2], scale = 0.5,
    shift = { (bounds[1] + bounds[3]) / 2, (bounds[2] + bounds[4]) / 2 },
    draw_as_shadow = kind == "shadow" or nil,
    draw_as_light = kind == "light" or nil,
    priority = "high",
  }
end

-- Where wires attach: the tops of the red and green terminals on the frame,
-- and their shadows on the ground, falling east as the sprite's shadow does.
local function board_connector(g)
  local top = g.frame[2] - 0.3
  local z = BOARD_FEET - top
  local function shadow(x) return { x + z * 0.9, BOARD_FEET + z * 0.12 - 0.1 } end
  local red_x, green_x = g.frame[1] + 0.35, g.frame[3] - 0.35
  return {
    points = {
      wire = { red = { red_x, top }, green = { green_x, top } },
      shadow = { red = shadow(red_x), green = shadow(green_x) },
    },
  }
end

for _, size in ipairs(BOARD_SIZES) do
  local g = geometry[size]
  local name = "ratio-billboard-" .. size
  data:extend({
    {
      type = "lamp",
      name = name,
      icon = GFX .. "billboard-" .. size .. "-icon.png",
      icon_size = 64,
      flags = { "placeable-neutral", "player-creation", "not-rotatable" },
      minable = { mining_time = 0.3, result = name },
      max_health = 250,
      corpse = "small-remnants",
      collision_box = { { -g.w / 2 + 0.1, -0.4 }, { g.w / 2 - 0.1, 0.4 } },
      selection_box = { { -g.w / 2, g.frame[2] }, { g.w / 2, 0.5 } },
      energy_source = { type = "electric", usage_priority = "lamp" },
      energy_usage_per_tick = BOARD_POWER[size],
      always_on = true,
      picture_off = { layers = {
        board_sprite("billboard-" .. size .. ".png", g.body, g.body_px),
        board_sprite("billboard-" .. size .. "-shadow.png", g.shadow, g.shadow_px, "shadow"),
      } },
      picture_on = board_sprite("billboard-" .. size .. "-light.png", g.body, g.body_px, "light"),
      circuit_connector = board_connector(g),
      circuit_wire_max_distance = 9,
      additional_pastable_entities = RATIO_NAMES,
      map_color = { 0.29, 0.36, 0.41 },
      open_sound = data.raw.lamp["small-lamp"].open_sound,
      close_sound = data.raw.lamp["small-lamp"].close_sound,
    },
    {
      type = "item",
      name = name,
      icon = GFX .. "billboard-" .. size .. "-icon.png",
      icon_size = 64,
      subgroup = item.subgroup,
      order = item.order .. "-b[billboard]-" .. ({ medium = "a", large = "b", xl = "c" })[size],
      place_result = name,
      stack_size = BOARD_STACK[size],
      weight = 1000000 / BOARD_STACK[size],
    },
    {
      type = "recipe",
      name = name,
      enabled = false,
      energy_required = 2,
      ingredients = {
        { type = "item", name = "display-panel", amount = BOARD_RECIPE[size][1] },
        { type = "item", name = "advanced-circuit", amount = BOARD_RECIPE[size][2] },
        { type = "item", name = "steel-plate", amount = BOARD_RECIPE[size][3] },
      },
      results = { { type = "item", name = name, amount = 1 } },
    },
  })
  table.insert(data.raw.technology["ratio-combinator"].effects, { type = "unlock-recipe", recipe = name })
end
-- The game alert sound (spec 16.1): the programmable speaker's alarm-2, as a
-- sound prototype so script can play it, in the alert category so the
-- game's alert volume applies. Picked by the user by ear, Dec 16, 2026.
data:extend({ {
  type = "sound",
  name = "ratio-alert",
  filename = "__base__/sound/programmable-speaker/alarm-2.ogg",
  category = "alert",
} })

------------------------------------------------------------------------
-- The wagon reader (spec section 18.2): a small round sensor cap that lies
-- between the rails of a straight track, under where a wagon stops, wired to a Ratio combinator
-- whose `wagon` built-in reads the wagon standing over it. A constant
-- combinator for its wire connectors, with no sprites of its own: the cap
-- is its integration patch, drawn on the floor-mechanics layer, above the
-- rails and under trains. Its own collision layer keeps it off other plates
-- and nothing else; ratio/wagon_reader.lua refuses it off a straight rail.
-- Its collision box is 2 x 2 so it snaps to a tile corner, where an
-- orthogonal track's centre line runs; its selection box is only the cap.
-- It sends no signals (its sections stay empty) and its window is replaced.
-- Art: tools/wagon_reader_art.py.
------------------------------------------------------------------------
local WR = "__ratio-combinator__/graphics/wagon-reader/"
local WR_CONNECTION = {
  wire = { red = { 0.12, -0.3 }, green = { 0.28, -0.22 } },
  shadow = { red = { 0.3, -0.12 }, green = { 0.46, -0.04 } },
}
local reader = table.deepcopy(base_const)
reader.name = "ratio-wagon-reader"
reader.icon = WR .. "wagon-reader-icon.png"
reader.icon_size = 64
reader.icons = nil
-- Rotatable, though it looks the same every way: a rotated blueprint drops a
-- not-rotatable entity that has a direction (/ratio-probe wagonbp, Dec 17, 2026).
reader.flags = { "placeable-neutral", "player-creation" }
reader.minable = { mining_time = 0.2, result = "ratio-wagon-reader" }
reader.collision_box = { { -0.9, -0.9 }, { 0.9, 0.9 } }
reader.selection_box = { { -0.45, -0.45 }, { 0.45, 0.45 } }
reader.collision_mask = { layers = { ratio_wagon_reader = true } }
reader.selection_priority = 55       -- above the rail it lies on
reader.fast_replaceable_group = nil
reader.next_upgrade = nil
reader.allow_copy_paste = false
reader.sprites = util.empty_sprite()
reader.activity_led_sprites = util.empty_sprite()
reader.activity_led_light = nil
reader.integration_patch = {
  filename = WR .. "wagon-reader.png", width = 128, height = 128, scale = 0.5, priority = "high",
}
reader.integration_patch_render_layer = "floor-mechanics"
reader.circuit_wire_connection_points = { WR_CONNECTION, WR_CONNECTION, WR_CONNECTION, WR_CONNECTION }
reader.circuit_wire_max_distance = 9
reader.water_reflection = nil
reader.map_color = { 0.77, 0.59, 0.16 }

local reader_item = {
  type = "item",
  name = "ratio-wagon-reader",
  icon = WR .. "wagon-reader-icon.png",
  icon_size = 64,
  subgroup = item.subgroup,
  order = item.order .. "-c[wagon-reader]",
  place_result = "ratio-wagon-reader",
  stack_size = 50,
  weight = 20000,
}

data:extend({
  { type = "collision-layer", name = "ratio_wagon_reader" },
  reader,
  reader_item,
  {
    type = "recipe",
    name = "ratio-wagon-reader",
    enabled = false,
    energy_required = 1,
    ingredients = {
      { type = "item", name = "steel-plate", amount = 5 },
      { type = "item", name = "advanced-circuit", amount = 2 },
    },
    results = { { type = "item", name = "ratio-wagon-reader", amount = 1 } },
  },
  {
    type = "sprite",
    name = "ratio-wagon-reader-on",
    filename = WR .. "wagon-reader-on.png",
    size = 64,
    flags = { "icon" },
  },
})
table.insert(data.raw.technology["ratio-combinator"].effects, { type = "unlock-recipe", recipe = "ratio-wagon-reader" })
