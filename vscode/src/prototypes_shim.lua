-- Builds the `prototypes` global resolver.lua reads (vscode-spec 4.3), from the game's
-- export (data/prototypes.lua, made by tools/build_data.py). Only the fields and methods
-- resolver.lua uses are here; the values are the running game's.
local SOURCE = {
  item = "item", fluid = "fluid", virtual = "virtual_signal", recipe = "recipe", entity = "entity",
  location = "space_location", asteroid = "asteroid_chunk", quality = "quality",
}

return function(data, opts)
  local P = { utility_constants = { default_rocket_lift_weight = data.rocket_lift_weight } }
  for kind, source in pairs(SOURCE) do P[source] = {} end
  local quality = P.quality

  for kind, list in pairs(data.kinds) do
    local t = P[SOURCE[kind]]
    for _, e in ipairs(list) do
      local p = {
        name = e.name, type = e.type, order = e.order,
        group = { order = e.group_order }, subgroup = { order = e.subgroup_order },
      }
      if kind == "quality" then
        p.level, p.next_probability = e.level, e.next_probability
        local exact = {}
        for _, r in ipairs(e.rolls) do exact[r.chance] = r.result end
        p._next, p._exact = e.next, exact
      elseif kind == "item" then
        p.stack_size, p.weight = e.stack_size, e.weight
        if e.place_result then p.place_result = { name = e.place_result } end
        local spoil = e.spoil_ticks or {}
        p.get_spoil_ticks = function(q) return spoil[q or "normal"] or 0 end
      elseif kind == "recipe" then
        p.energy, p.ingredients, p.products, p.main_product = e.energy, e.ingredients, e.products, e.main_product
      elseif kind == "entity" then
        local speeds = e.crafting_speed
        p.get_crafting_speed = function(q)
          if not speeds then error("not a crafting machine") end
          return speeds[q or "normal"]
        end
        p.module_inventory_size = e.module_inventory_size
        if e.base_productivity then p.effect_receiver = { base_effect = { productivity = e.base_productivity } } end
      end
      t[e.name] = p
    end
  end

  -- Quality links and rolls. A roll keeps 1 - chance at this tier; the rest moves up, and
  -- each tier above keeps (1 - its next_probability) of what reaches it. The export's own
  -- results are used for the chances it sampled.
  for _, p in pairs(quality) do
    p.next = p._next and quality[p._next] or nil
    local exact = p._exact
    p._next, p._exact = nil, nil
    p.get_roll_chances = function(chance)
      if exact[chance] and not (opts and opts.rule_only) then return exact[chance] end
      local r = {}
      local stay = 1 - math.min(math.max(chance, 0), 1)
      if stay > 0 then r[p.name] = stay end
      local q, left = p.next, 1 - stay
      if not q then return { [p.name] = 1 } end
      while q and left > 0 do
        local keep = q.next and left * (1 - (q.next_probability or 0)) or left
        r[q.name] = (r[q.name] or 0) + keep
        left = left - keep
        q = q.next
      end
      return r
    end
  end
  return P
end
