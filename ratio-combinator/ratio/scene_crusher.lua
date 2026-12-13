-- /ratio-scene crusher: the crusher quality feed built twice on a space
-- platform of its own (crushers need zero gravity), reading one belt:
--   left:  vanilla combinators only (11 of them), wired as a fair 2.1 design;
--   right: one Ratio combinator running the same job.
-- A belt loop carries metallic chunks of every quality plus some carbonic and
-- oxide chunks. Each side loads its own crusher through a filter inserter and
-- sets the crusher's recipe to the picked quality. Crusher output goes to an
-- infinity chest that voids it.
-- /ratio-scene report compares the two picks and recipes; /ratio-scene shots
-- takes screenshots of each side. Notes go to script-output/ratio-scene.txt.
local entity = require("ratio/entity")
local scripts = require("ratio/scene_scripts")

local M = {}

local W = defines.wire_connector_id
local D = defines.direction
local PLATFORM_NAME = "Ratio scene"
local AREA_W, AREA_H = 28, 20
local CHUNK = "metallic-asteroid-chunk"
local QUALITIES = { "normal", "uncommon", "rare", "epic", "legendary" }
-- What goes on the belt: enough of each quality that the pick changes within
-- a few minutes as the two crushers eat the belt down.
local BELT_MIX = {
  { CHUNK, "normal", 60 }, { CHUNK, "uncommon", 20 }, { CHUNK, "rare", 40 },
  { CHUNK, "epic", 15 }, { CHUNK, "legendary", 5 },
  { "carbonic-asteroid-chunk", "normal", 30 }, { "oxide-asteroid-chunk", "normal", 30 },
}

local function sig_virtual(c) return { type = "virtual", name = "signal-" .. c } end
local EACH, EVERYTHING = sig_virtual("each"), sig_virtual("everything")
local RED_ONLY, GREEN_ONLY = { red = true, green = false }, { red = false, green = true }

local function note(b, s) b.notes[#b.notes + 1] = s end

local function place(b, name, x, y, direction)
  local e = b.surface.create_entity({
    name = name, position = { b.o.x + x, b.o.y + y }, force = b.force,
    direction = direction or D.north, create_build_effect_smoke = false,
  })
  if not e then error("could not place " .. name .. " at " .. x .. ", " .. y) end
  pcall(function() e.destructible = false end)   -- no turrets: asteroids must not break the scene
  b.ents[#b.ents + 1] = e
  return e
end

local function wire(b, a, a_id, c, c_id, what)
  local ok = pcall(function()
    if not a.get_wire_connector(a_id, true).connect_to(c.get_wire_connector(c_id, true), false, defines.wire_origin.player) then
      error("refused")
    end
  end)
  if not ok then note(b, "could not wire " .. what) end
end

local function try(b, what, f)
  local ok, err = pcall(f)
  if not ok then note(b, what .. ": " .. tostring(err)) end
  return ok
end

---------------------------------------------------------------------------
-- The force: crushing recipes and every quality
---------------------------------------------------------------------------
local function prepare_force(b)
  local force = b.force
  for _, r in ipairs({ "metallic-asteroid-crushing", "carbonic-asteroid-crushing", "oxide-asteroid-crushing" }) do
    try(b, "enable " .. r, function() force.recipes[r].enabled = true end)
  end
  for _, q in ipairs(QUALITIES) do
    if q ~= "normal" then try(b, "unlock quality " .. q, function() force.unlock_quality(q) end) end
  end
  local tech = force.technologies["ratio-combinator"]
  if tech and not tech.researched then tech.researched = true end
end

---------------------------------------------------------------------------
-- Platform and ground
---------------------------------------------------------------------------
local function make_platform(b, player)
  for _, p in pairs(player.force.platforms) do
    if p.valid and p.name == PLATFORM_NAME then p.destroy() end
  end
  pcall(function() player.force.unlock_space_platforms() end)
  local p = player.force.create_space_platform({ name = PLATFORM_NAME, planet = "nauvis", starter_pack = "space-platform-starter-pack" })
  if not p then error("create_space_platform returned nil") end
  local hub = p.apply_starter_pack(true)
  if not hub then error("apply_starter_pack returned no hub") end
  hub.destructible = false
  b.platform, b.surface = p, p.surface
  local hx, hy = math.floor(hub.position.x), math.floor(hub.position.y)
  b.o = { x = hx - math.floor(AREA_W / 2), y = hy + 5 }
  local tiles = {}
  for x = 0, AREA_W - 1 do
    for y = -1, AREA_H - 1 do
      tiles[#tiles + 1] = { name = "space-platform-foundation", position = { b.o.x + x, b.o.y + y } }
    end
  end
  b.surface.set_tiles(tiles)
end

local function power(b)
  local eei = place(b, "electric-energy-interface", 25, 17)
  try(b, "power", function()
    eei.electric_buffer_size = 1e12
    eei.power_production = 1e9
  end)
  local sub = place(b, "substation", 11, 10)   -- covers x 2 to 20, y 1 to 19
  pcall(function() eei.get_wire_connector(W.pole_copper, true).connect_to(sub.get_wire_connector(W.pole_copper, true), false) end)
end

---------------------------------------------------------------------------
-- Belt loop, two tiles high: top row east, bottom row west.
---------------------------------------------------------------------------
local BELT_X0, BELT_X1, BELT_TOP, BELT_BOTTOM = 2, 21, 2, 3

local function belt_loop(b)
  local belts = {}
  local function put(x, y, dir) belts[#belts + 1] = place(b, "transport-belt", x + 0.5, y + 0.5, dir) end
  for x = BELT_X0, BELT_X1 - 1 do put(x, BELT_TOP, D.east) end
  put(BELT_X1, BELT_TOP, D.south)
  for x = BELT_X1, BELT_X0 + 1, -1 do put(x, BELT_BOTTOM, D.west) end
  put(BELT_X0, BELT_BOTTOM, D.north)
  return belts
end

-- Spreads the mix over the belt in a fixed shuffled order.
local function fill_belt(b, belts)
  local items = {}
  for _, m in ipairs(BELT_MIX) do
    for _ = 1, m[3] do items[#items + 1] = { name = m[1], quality = m[2], count = 1 } end
  end
  local seed = 12345
  for i = #items, 2, -1 do
    seed = (seed * 1103515245 + 12345) % 2147483648
    local j = seed % i + 1
    items[i], items[j] = items[j], items[i]
  end
  local n, placed = 1, 0
  for _, belt in ipairs(belts) do
    for line = 1, 2 do
      for k = 0, 3 do
        if n > #items then break end
        local ok, done = pcall(function() return belt.get_transport_line(line).insert_at(0.125 + 0.25 * k, items[n]) end)
        if ok and done then placed = placed + 1 end
        n = n + 1
      end
    end
  end
  if placed < #items then note(b, "belt: placed " .. placed .. " of " .. #items .. " chunks") end
  return placed
end

local function read_whole_belt(b, belt)
  try(b, "belt reader", function()
    local cb = belt.get_or_create_control_behavior()
    cb.read_contents = true
    cb.read_contents_mode = defines.control_behavior.transport_belt.content_read_mode.entire_belt_hold
  end)
end

---------------------------------------------------------------------------
-- One crusher with its feed inserter (from the belt's bottom row), an output
-- inserter and a voiding infinity chest. x is the crusher's left tile.
---------------------------------------------------------------------------
local function inserter_into(b, x, y, target)
  -- drop_target is not set on the tick an inserter is placed, so test where
  -- it drops: inside the target's box.
  local box = target.bounding_box
  for _, dir in ipairs({ D.north, D.south }) do
    local ins = place(b, "fast-inserter", x + 0.5, y + 0.5, dir)
    local p = ins.drop_position
    if p.x > box.left_top.x and p.x < box.right_bottom.x and p.y > box.left_top.y and p.y < box.right_bottom.y then
      return ins
    end
    b.ents[#b.ents] = nil
    ins.destroy()
  end
  note(b, "no inserter direction drops into " .. target.name .. " at " .. x .. ", " .. y)
end

local function crusher_station(b, x)
  local crusher = place(b, "crusher", x + 1, 6.5)            -- tiles x..x+1, y 5..7
  try(b, "crusher set recipe", function()
    crusher.get_or_create_control_behavior().circuit_set_recipe = true
  end)
  local feed = inserter_into(b, x, 4, crusher)                -- belt (y 3) -> crusher
  if feed then
    try(b, "feed inserter filters", function()
      feed.use_filters = true
      feed.inserter_filter_mode = "whitelist"
      feed.get_or_create_control_behavior().circuit_set_filters = true
    end)
  end
  local void = place(b, "infinity-chest", x + 0.5, 9.5)
  try(b, "void chest", function() void.remove_unfiltered_items = true end)
  local out = inserter_into(b, x, 8, void)                    -- crusher -> chest
  if not out then note(b, "crusher at " .. x .. " has no output inserter") end
  return crusher, feed
end

---------------------------------------------------------------------------
-- The vanilla build
---------------------------------------------------------------------------
local function decider(b, x, y, params, what)
  local e = place(b, "decider-combinator", x, y)
  try(b, what, function() e.get_or_create_control_behavior().parameters = params end)
  return e
end

local function arithmetic(b, x, y, params, what)
  local e = place(b, "arithmetic-combinator", x, y)
  try(b, what, function() e.get_or_create_control_behavior().parameters = params end)
  return e
end

local function selector(b, x, y, params, what)
  local e = place(b, "selector-combinator", x, y)
  try(b, what, function() e.get_or_create_control_behavior().parameters = params end)
  return e
end

local function vanilla(b, belt, crusher, feed)
  local v = {}
  -- K: which signals count as "a metallic chunk".
  v.K = place(b, "constant-combinator", 2.5, 12.5)
  try(b, "K mask", function()
    local cb = v.K.get_or_create_control_behavior()
    local section = cb.get_section(1) or cb.add_section()
    for i, q in ipairs(QUALITIES) do
      section.set_slot(i, { value = { type = "item", name = CHUNK, quality = q, comparator = "=" }, min = 1 })
    end
  end)
  -- F: chunks = belt where metallic (count from red, mask on green).
  v.F = decider(b, 4.5, 13, {
    conditions = { { first_signal = EACH, first_signal_networks = GREEN_ONLY, comparator = ">", constant = 0 } },
    outputs = { { signal = EACH, copy_count_from_input = true, networks = RED_ONLY } },
  }, "F filter")
  -- Sel: best = argmax(chunks).
  v.Sel = selector(b, 6.5, 13, { operation = "select", select_max = true, index_constant = 0 }, "Sel max")
  -- A2: X += best * 2.
  v.A2 = arithmetic(b, 8.5, 13, { first_signal = EACH, operation = "*", second_constant = 2, output_signal = sig_virtual("X") }, "A2")
  -- P: the pick's count on the belt (pick on green, chunks on red).
  v.P = decider(b, 10.5, 13, {
    conditions = { { first_signal = EACH, first_signal_networks = GREEN_ONLY, comparator = ">", constant = 0 } },
    outputs = { { signal = EACH, copy_count_from_input = true, networks = RED_ONLY } },
  }, "P pick count")
  -- A3: X += pick count * -3, so X = 2 best - 3 pick: X > 0 means best > 1.5 pick.
  v.A3 = arithmetic(b, 4.5, 16, { first_signal = EACH, operation = "*", second_constant = -3, output_signal = sig_virtual("X") }, "A3")
  -- Sw: S = 1 when X > 0, or when the pick has none left (nothing on green).
  v.Sw = decider(b, 6.5, 16, {
    conditions = {
      { first_signal = sig_virtual("X"), first_signal_networks = RED_ONLY, comparator = ">", constant = 0 },
      { first_signal = EVERYTHING, first_signal_networks = GREEN_ONLY, comparator = "=", constant = 0, compare_type = "or" },
    },
    outputs = { { signal = sig_virtual("S"), copy_count_from_input = false, constant = 1 } },
  }, "Sw switch")
  -- L: load. While S, output best as 1.
  v.L = decider(b, 8.5, 16, {
    conditions = {
      { first_signal = sig_virtual("S"), first_signal_networks = RED_ONLY, comparator = ">", constant = 0 },
      { first_signal = EACH, first_signal_networks = GREEN_ONLY, comparator = ">", constant = 0, compare_type = "and" },
    },
    outputs = { { signal = EACH, copy_count_from_input = false, constant = 1, networks = GREEN_ONLY } },
  }, "L load")
  -- H: hold. While not S, output its own output again.
  v.H = decider(b, 10.5, 16, {
    conditions = {
      { first_signal = sig_virtual("S"), first_signal_networks = RED_ONLY, comparator = "=", constant = 0 },
      { first_signal = EACH, first_signal_networks = GREEN_ONLY, comparator = ">", constant = 0, compare_type = "and" },
    },
    outputs = { { signal = EACH, copy_count_from_input = true, networks = GREEN_ONLY } },
  }, "H hold")
  -- Q: the crushing recipe at the pick's quality.
  v.Q = selector(b, 12.5, 16, {
    operation = "quality-transfer", select_quality_from_signal = true,
    quality_source_signal = { type = "item", name = CHUNK },
    quality_destination_signal = { type = "recipe", name = "metallic-asteroid-crushing" },
  }, "Q quality transfer")
  -- R: the recipe signal Q re-tags. Quality transfer changes the quality of a
  -- signal already on its input; it sends nothing when the target is absent.
  v.R = place(b, "constant-combinator", 14.5, 16.5)
  try(b, "R recipe", function()
    local cb = v.R.get_or_create_control_behavior()
    local section = cb.get_section(1) or cb.add_section()
    section.set_slot(1, { value = { type = "recipe", name = "metallic-asteroid-crushing", quality = "normal", comparator = "=" }, min = 1 })
  end)

  local IR, IG, OR, OG = W.combinator_input_red, W.combinator_input_green, W.combinator_output_red, W.combinator_output_green
  wire(b, belt, W.circuit_red, v.F, IR, "belt to F")
  wire(b, v.K, W.circuit_green, v.F, IG, "K to F")
  wire(b, v.F, OR, v.Sel, IR, "F to Sel")
  wire(b, v.F, OR, v.P, IR, "F to P")
  wire(b, v.Sel, OG, v.A2, IG, "Sel to A2")
  wire(b, v.Sel, OG, v.L, IG, "Sel to L")
  wire(b, v.P, OG, v.A3, IG, "P to A3")
  wire(b, v.P, OG, v.Sw, IG, "P to Sw")
  wire(b, v.A2, OR, v.Sw, IR, "A2 to Sw")
  wire(b, v.A3, OR, v.Sw, IR, "A3 to Sw")
  wire(b, v.Sw, OR, v.L, IR, "Sw to L")
  wire(b, v.Sw, OR, v.H, IR, "Sw to H")
  -- The pick network (green): L and H outputs, H's own input, P, Q, the inserter.
  wire(b, v.L, OG, v.H, OG, "L to H output")
  wire(b, v.H, OG, v.H, IG, "H loop")
  wire(b, v.H, IG, v.P, IG, "pick to P")
  wire(b, v.H, OG, v.Q, IG, "pick to Q")
  if feed then wire(b, v.H, OG, feed, W.circuit_green, "pick to the vanilla inserter") end
  wire(b, v.R, W.circuit_red, v.Q, IR, "R to Q")
  wire(b, v.Q, OR, crusher, W.circuit_red, "Q to the vanilla crusher")
  return v
end

---------------------------------------------------------------------------
-- Build, report, shots, clear
---------------------------------------------------------------------------
function M.exists()
  local t = storage.crusher_scene
  return t ~= nil and t.platform ~= nil and t.platform.valid
end

function M.build(player)
  if M.exists() then
    player.print("[Ratio] The crusher scene already exists. Run /ratio-scene clear first.")
    return
  end
  local b = { force = player.force, ents = {}, notes = {} }
  make_platform(b, player)
  prepare_force(b)
  power(b)
  local belts = belt_loop(b)
  local placed = fill_belt(b, belts)
  local reader = belts[10]                                     -- top row, middle
  read_whole_belt(b, reader)

  local v_crusher, v_feed = crusher_station(b, 5)              -- vanilla: left
  local r_crusher, r_feed = crusher_station(b, 16)             -- Ratio: right
  local v = vanilla(b, reader, v_crusher, v_feed)

  local ratio = place(b, entity.HOST, 18.5, 14)
  entity.register(ratio, scripts.crusher)
  wire(b, reader, W.circuit_red, ratio, W.combinator_input_red, "belt to the Ratio combinator")
  if r_feed then wire(b, ratio, W.combinator_output_green, r_feed, W.circuit_green, "Ratio to its inserter") end
  wire(b, ratio, W.combinator_output_red, r_crusher, W.circuit_red, "Ratio to its crusher")

  storage.crusher_scene = {
    platform = b.platform, ents = b.ents, v = v, ratio = ratio, reader = reader,
    v_crusher = v_crusher, r_crusher = r_crusher, o = b.o,
  }

  local lines = { "Crusher scene, built at tick " .. game.tick .. " with " .. #b.ents .. " entities and " .. placed .. " chunks on the belt." }
  if #b.notes == 0 then lines[#lines + 1] = "Everything was built." end
  for _, n in ipairs(b.notes) do lines[#lines + 1] = n end
  pcall(function() helpers.write_file("ratio-scene.txt", table.concat(lines, "\n") .. "\n", false) end)

  local view = { b.o.x + 12, b.o.y + 9 }
  local moved = pcall(function()
    player.set_controller({ type = defines.controllers.remote, surface = b.surface, position = view })
  end)
  pcall(function() player.game_view_settings.show_entity_info = true end)
  player.print("[Ratio] Crusher scene built on the platform '" .. PLATFORM_NAME .. "': vanilla on the left (11 combinators), Ratio on the right.")
  if not moved then player.print("[Ratio] Open the platform '" .. PLATFORM_NAME .. "' in remote view to see it.") end
  player.print("[Ratio] /ratio-scene report compares the two; /ratio-scene shots takes screenshots.")
  if #b.notes > 0 then player.print("[Ratio] " .. #b.notes .. " things need a look; see script-output/ratio-scene.txt.") end
end

local function signals_text(e, connector)
  local ok, out = pcall(function()
    local list = e.get_signals(connector) or {}
    local parts = {}
    for _, s in ipairs(list) do
      parts[#parts + 1] = (s.signal.type or "item") .. ":" .. s.signal.name .. "@" .. (s.signal.quality or "normal") .. "=" .. s.count
    end
    table.sort(parts)
    return #parts > 0 and table.concat(parts, ", ") or "(nothing)"
  end)
  return ok and out or ("(could not read: " .. tostring(out) .. ")")
end

local function recipe_text(crusher)
  local ok, r, q = pcall(function() return crusher.get_recipe() end)
  if not ok then return "(could not read)" end
  if not r then return "(none)" end
  return r.name .. "@" .. (q and (q.name or tostring(q)) or "normal")
end

function M.report(player)
  local t = storage.crusher_scene
  if not M.exists() then
    player.print("[Ratio] Build the crusher scene first: /ratio-scene crusher.")
    return
  end
  local v = t.v
  local belt = signals_text(v.F, W.combinator_output_red)
  local lines = {
    "", "Crusher scene report at tick " .. game.tick .. ":",
    "  metallic chunks on the belt (F output): " .. belt,
    "  vanilla pick (H output, green):  " .. signals_text(v.H, W.combinator_output_green),
    "  Ratio pick (output, green):      " .. signals_text(t.ratio, W.combinator_output_green),
    "  vanilla recipe signal (Q output): " .. signals_text(v.Q, W.combinator_output_red),
    "  Q input, green: " .. signals_text(v.Q, W.combinator_input_green) ..
      "; red: " .. signals_text(v.Q, W.combinator_input_red),
    "  Q parameters as the game keeps them: " .. (function()
      local ok, s = pcall(function() return serpent.line(v.Q.get_control_behavior().parameters) end)
      return ok and s or ("(could not read: " .. tostring(s) .. ")")
    end)(),
    "  Q status: " .. tostring(v.Q.status),
    "  Ratio recipe signal (output red): " .. signals_text(t.ratio, W.combinator_output_red),
    "  vanilla crusher recipe: " .. recipe_text(t.v_crusher) .. ", status " .. tostring(t.v_crusher.status),
    "  Ratio crusher recipe:   " .. recipe_text(t.r_crusher) .. ", status " .. tostring(t.r_crusher.status),
    "  vanilla switch S (Sw output): " .. signals_text(v.Sw, W.combinator_output_red) ..
      "; X: " .. signals_text(v.A2, W.combinator_output_red),
  }
  pcall(function() helpers.write_file("ratio-scene.txt", table.concat(lines, "\n") .. "\n", true) end)
  player.print("[Ratio] Report written to script-output/ratio-scene.txt.")
end

function M.shots(player)
  local t = storage.crusher_scene
  if not M.exists() then
    player.print("[Ratio] Build the crusher scene first: /ratio-scene crusher.")
    return
  end
  local s, o = t.platform.surface, t.o
  local list = {
    { "whole", o.x + 12, o.y + 9.5, 1 },
    { "vanilla", o.x + 7.5, o.y + 13, 2 },
    { "ratio", o.x + 17.5, o.y + 10, 2 },
  }
  for _, sh in ipairs(list) do
    game.take_screenshot({
      surface = s, position = { sh[2], sh[3] }, resolution = { 1600, 1000 }, zoom = sh[4],
      path = "ratio-scene/crusher-" .. sh[1] .. ".png",
      anti_alias = true, force_render = true, hide_clouds = true, show_entity_info = true,
    })
  end
  player.print("[Ratio] 3 screenshots to script-output/ratio-scene/ (crusher-whole, crusher-vanilla, crusher-ratio).")
end

function M.clear(player)
  local t = storage.crusher_scene
  if t and t.platform and t.platform.valid then t.platform.destroy() end
  storage.crusher_scene = nil
  player.print("[Ratio] Removed the crusher scene. The platform is deleted after a short delay.")
end

return M
