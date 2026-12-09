-- /ratio-probe export (vscode-spec 4.3): writes the prototype data resolver.lua reads, as
-- the running game reports it, to script-output/ratio-vscode-data.json. The VS Code
-- extension builds its `prototypes` table from this file, so values the game works out at
-- runtime (item weight, crafting speed and spoil time by quality, quality rolls) come from
-- the game, not from rules copied out of it.
--
-- It also records the real resolver's answers to a fixed set of questions ("answers"), so
-- the extension's test can check its copy against the game, answer for answer.
local resolver = require("ratio/resolver")

local M = {}

local KINDS = {
  item = "item", fluid = "fluid", virtual = "virtual_signal", recipe = "recipe", entity = "entity",
  location = "space_location", asteroid = "asteroid_chunk", quality = "quality",
}
local ROLL_CHANCES = { 0, 0.01, 0.062, 0.1, 0.248, 0.5, 1 }

local function orders(p)
  local g, sg = "", ""
  pcall(function() g = p.group.order end)
  pcall(function() sg = p.subgroup.order end)
  return g, sg, p.order or ""
end

local function product(p)
  return {
    type = p.type, name = p.name, amount = p.amount, amount_min = p.amount_min, amount_max = p.amount_max,
    independent_probability = p.independent_probability, extra_count_fraction = p.extra_count_fraction,
    shared_probability = p.shared_probability,
  }
end

function M.run(player)
  local qualities = {}
  for name in pairs(prototypes.quality) do qualities[#qualities + 1] = name end
  table.sort(qualities)

  local data = { game_version = script.active_mods.base, mods = script.active_mods, kinds = {} }
  data.rocket_lift_weight = prototypes.utility_constants.default_rocket_lift_weight

  for kind, source in pairs(KINDS) do
    local list = {}
    for name, p in pairs(prototypes[source]) do
      local e = { name = name }
      e.group_order, e.subgroup_order, e.order = orders(p)
      if kind == "quality" then
        e.level = p.level
        e.next = p.next and p.next.name or nil
        e.rolls = {}
        for i, c in ipairs(ROLL_CHANCES) do
          local ok, r = pcall(function() return p.get_roll_chances(c) end)
          e.rolls[i] = { chance = c, result = ok and r or nil }
        end
      elseif kind == "item" then
        e.stack_size = p.stack_size
        e.weight = p.weight
        e.place_result = p.place_result and p.place_result.name or nil
        local spoil = {}
        for _, q in ipairs(qualities) do
          local ok, t = pcall(function() return p.get_spoil_ticks(q) end)
          if ok and t and t > 0 then spoil[q] = t end
        end
        if next(spoil) then e.spoil_ticks = spoil end
      elseif kind == "recipe" then
        e.energy = p.energy
        e.ingredients = {}
        for i, ing in ipairs(p.ingredients or {}) do e.ingredients[i] = { type = ing.type, name = ing.name, amount = ing.amount } end
        e.products = {}
        for i, pr in ipairs(p.products or {}) do e.products[i] = product(pr) end
        e.main_product = p.main_product and product(p.main_product) or nil
      elseif kind == "entity" then
        e.type = p.type
        local speeds = {}
        for _, q in ipairs(qualities) do
          local ok, s = pcall(function() return p.get_crafting_speed(q) end)
          if ok and type(s) == "number" and s > 0 then speeds[q] = s end
        end
        if next(speeds) then
          e.crafting_speed = speeds
          e.module_inventory_size = p.module_inventory_size
          pcall(function()
            local b = p.effect_receiver and p.effect_receiver.base_effect
            if b and type(b.productivity) == "number" then e.base_productivity = b.productivity end
          end)
        end
      end
      list[#list + 1] = e
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    data.kinds[kind] = list
  end

  -- The real resolver's answers, for the extension's parity test.
  local ans = { signal = {}, item = {}, machine = {}, recipe = {}, odds = {}, order = {} }
  for kind, list in pairs(data.kinds) do
    for _, e in ipairs(list) do
      local key = resolver.signal(kind, e.name, "normal")
      if key then ans.order[key] = resolver.order_string(key) end
      if kind == "item" then
        for _, q in ipairs(qualities) do
          local k = "item/" .. e.name .. "/" .. q
          ans.item[k] = { resolver.stack(k), resolver.per_rocket(k), resolver.spoil(k), resolver.machine_of(k) or false }
          local r = resolver.recycling(k)
          if r and q == "rare" then ans.item[k][5] = r end
        end
      elseif kind == "entity" and e.crafting_speed then
        for _, q in ipairs(qualities) do ans.machine[e.name .. "/" .. q] = resolver.machine(e.name .. "/" .. q) or false end
      elseif kind == "recipe" then
        ans.recipe[e.name] = resolver.recipe(e.name) or false
      end
    end
  end
  for _, q in ipairs(qualities) do
    for _, c in ipairs(ROLL_CHANCES) do ans.odds[q .. "@" .. c] = resolver.quality_odds(q, c) end
  end
  -- Names without a kind: the search order and single letters.
  for _, n in ipairs({ "A", "Z", "0", "iron-plate", "water", "signal-A", "assembling-machine-1", "nauvis", "metallic-asteroid-chunk", "iron-gear-wheel", "rail", "no-such-thing" }) do
    local key, err = resolver.signal(nil, n, "normal")
    ans.signal[n] = key or ("ERR " .. tostring(err))
  end
  data.answers = ans

  helpers.write_file("ratio-vscode-data.json", helpers.table_to_json(data), false)
  local count = 0
  for _, list in pairs(data.kinds) do count = count + #list end
  player.print("[Ratio] Exported " .. count .. " prototypes to script-output/ratio-vscode-data.json.")
end

return M
