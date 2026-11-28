-- /ratio-probe: writes the game data milestone 5 depends on to
-- script-output/ratio-probe.txt, so it can be checked against the spec
-- (13.6: Effect fields, the quality roll rule, statistics units).
local resolver = require("ratio/resolver")

local M = {}

local function line(v)
  local ok, s = pcall(function() return serpent.line(v, { comment = false, sortkeys = true }) end)
  return ok and s or tostring(v)
end

function M.run(player)
  local L = {}
  local function add(s) L[#L + 1] = s end
  local function try(label, f)
    local ok, v = pcall(f)
    add("  " .. label .. ": " .. (ok and line(v) or ("ERROR " .. tostring(v))))
  end

  add("Ratio probe, game tick " .. game.tick .. ", mod " .. tostring(script.active_mods["ratio-combinator"]))
  add("")

  add("== 1. Quality roll (spec 7.5) ==")
  add("get_roll_chances(effect) from normal, no force. The spec's chance 0.1 should give normal 0.9.")
  for _, e in ipairs({ 0.01, 0.1, 1, 2.48 }) do
    try("normal, effect " .. e, function() return prototypes.quality.normal.get_roll_chances(e) end)
  end
  try("rare, effect 2.48", function() return prototypes.quality.rare.get_roll_chances(2.48) end)
  for name, q in pairs(prototypes.quality) do
    try(name, function()
      return { level = q.level, next = q.next and q.next.name, next_probability = q.next_probability, chain_probability = q.chain_probability }
    end)
  end
  try("resolver.quality_odds(normal, 0.1) with scale " .. resolver.QUALITY_EFFECT_SCALE, function() return resolver.quality_odds("normal", 0.1) end)
  add("")

  add("== 2. Machines (spec 7.3) ==")
  for _, name in ipairs({ "assembling-machine-2", "assembling-machine-3", "foundry", "electromagnetic-plant", "biochamber", "cryogenic-plant", "recycler", "chemical-plant" }) do
    local p = prototypes.entity[name]
    if p then
      try(name .. " raw", function()
        return { type = p.type, speed_normal = p.get_crafting_speed("normal"), speed_rare = p.get_crafting_speed("rare"),
          module_inventory_size = p.module_inventory_size, base_effect = p.effect_receiver and p.effect_receiver.base_effect }
      end)
      try(name .. " resolver", function() return resolver.machine(name .. "/normal") end)
    else
      add("  " .. name .. ": not found")
    end
  end
  try("machine_of(item/assembling-machine-2/rare)", function() return resolver.machine_of("item/assembling-machine-2/rare") end)
  add("")

  add("== 3. Recipes (spec 7.3) ==")
  for _, name in ipairs({ "iron-gear-wheel", "speed-module-3", "advanced-oil-processing", "uranium-processing", "scrap-recycling" }) do
    local p = prototypes.recipe[name]
    if p then
      try(name .. " raw products", function() return p.products end)
      try(name .. " main_product", function() return p.main_product end)
      try(name .. " resolver", function() return resolver.recipe(name) end)
    else
      add("  " .. name .. ": not found")
    end
  end
  add("")

  add("== 4. Items (spec 7.2, 7.6) ==")
  try("default_rocket_lift_weight", function() return prototypes.utility_constants.default_rocket_lift_weight end)
  for _, key in ipairs({ "item/iron-plate/normal", "item/iron-gear-wheel/normal", "item/yumako/normal", "item/yumako/legendary", "item/rocket-part/normal" }) do
    try(key, function()
      local _, name = key:match("^([^/]+)/(.+)/([^/]+)$")
      local p = prototypes.item[name]
      return { weight = p and p.weight, stack = resolver.stack(key), per_rocket = resolver.per_rocket(key), spoil = resolver.spoil(key) }
    end)
  end
  add("")

  add("== 5. Production statistics (spec 7.4) ==")
  local force, surface = player.force, player.surface
  local items = force.get_item_production_statistics(surface)
  local fluids = force.get_fluid_production_statistics(surface)
  local P = defines.flow_precision_index.one_minute
  for _, name in ipairs({ "iron-plate", "iron-gear-wheel", "electronic-circuit" }) do
    try(name .. " made, name as table", function() return items.get_flow_count({ name = { name = name, quality = "normal" }, category = "input", precision_index = P }) end)
    try(name .. " made, name as string", function() return items.get_flow_count({ name = name, category = "input", precision_index = P }) end)
    try(name .. " used", function() return items.get_flow_count({ name = { name = name, quality = "normal" }, category = "output", precision_index = P }) end)
    try(name .. " made, count=true", function() return items.get_flow_count({ name = { name = name, quality = "normal" }, category = "input", precision_index = P, count = true }) end)
  end
  try("water made", function() return fluids.get_flow_count({ name = "water", category = "input", precision_index = P }) end)
  add("Compare with the production window (1 minute): the 'made' value should be the items per minute shown there.")
  add("")

  add("== 6. Logistic network and quality unlocks (spec 7.2, 7.5) ==")
  local net = surface.find_logistic_network_by_position(player.position, force)
  add("  network at your position: " .. tostring(net ~= nil))
  if net then
    try("all_logistic_robots", function() return net.all_logistic_robots end)
    try("available_logistic_robots", function() return net.available_logistic_robots end)
    try("get_contents (first 3)", function()
      local c = net.get_contents()
      return { #c, c[1], c[2], c[3] }
    end)
  end
  for name in pairs(prototypes.quality) do
    try("unlocked " .. name, function() return force.is_quality_unlocked(name) end)
  end

  local text = table.concat(L, "\n")
  log("\n" .. text)
  local written = pcall(function() helpers.write_file("ratio-probe.txt", text, false) end)
  player.print("[Ratio] Probe " .. (written and "written to script-output/ratio-probe.txt" or "in factorio-current.log"))
end

return M
