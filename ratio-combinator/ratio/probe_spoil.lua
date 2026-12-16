-- /ratio-probe spoil: how a stack of pentapod eggs spoils in a chest (the
-- egg-burning scenario). The API docs give one spoil_tick per stack but say
-- nothing about stacks of more than one item or about merging. Three chests:
--   A. 20 eggs in one stack, set to spoil in 10 s: do they hatch at once or
--      one by one?
--   B. 10 eggs set to spoil in 10 s, then 10 fresh eggs inserted: do they
--      merge into one stack, and what spoil tick does the stack get?
--   C. 20 eggs set to spoil in 10 s (a full stack), then 20 fresh: a second
--      stack, and only the first should hatch.
-- Logs each chest's slots (count and ticks to spoil) whenever they change,
-- and how many pentapods hatched each tick; each one is removed at once.
-- Writes script-output/ratio-probe-spoil.txt. TEST SAVES ONLY.
local M = {}

local EGG = "pentapod-egg"
local HATCHLING = "big-wriggler-pentapod-premature"
local SOON = 600            -- ticks: the stale eggs spoil 10 s after the start
local RUN = 60 * 20
local LOG_FILE = "ratio-probe-spoil.txt"

local function add(t, s) t.lines[#t.lines + 1] = string.format("[%5.2f s] ", (game.tick - t.t0) / 60) .. s end

local function slots(t, chest)
  if not chest.valid then return "chest gone" end
  local inv = chest.get_inventory(defines.inventory.chest)
  local parts = {}
  for i = 1, #inv do
    local st = inv[i]
    if st.valid_for_read then
      parts[#parts + 1] = string.format("slot %d: %d %s, spoils in %.2f s (%.4f spoiled)", i, st.count, st.name,
        (st.spoil_tick - game.tick) / 60, st.spoil_percent)
    end
  end
  return #parts > 0 and table.concat(parts, "; ") or "empty"
end

local function stale(t, chest, count)
  local inv = chest.get_inventory(defines.inventory.chest)
  inv.insert({ name = EGG, count = count })
  local st = inv[1]
  st.spoil_tick = t.t0 + SOON
end

function M.start(player)
  if storage.spoil_probe then
    player.print("[Ratio] The spoil probe is already running.")
    return
  end
  local s = player.surface
  local t = { player_index = player.index, t0 = game.tick, lines = {}, chests = {}, last = {}, hatched = 0 }
  t.lines[1] = "Ratio spoil probe (pentapod eggs in chests), game tick " .. game.tick
  t.lines[2] = "Egg spoil time from the prototype: " .. (prototypes.item[EGG].get_spoil_ticks() / 60) .. " s"
  for i, label in ipairs({ "A", "B", "C" }) do
    local pos = s.find_non_colliding_position("steel-chest", { player.position.x + 6 + i * 3, player.position.y }, 20, 1)
    local chest = s.create_entity({ name = "steel-chest", position = pos, force = player.force })
    t.chests[i] = { label = label, entity = chest }
  end
  local A, B, C = t.chests[1].entity, t.chests[2].entity, t.chests[3].entity

  stale(t, A, 20)
  add(t, "A after 20 stale eggs: " .. slots(t, A))

  stale(t, B, 10)
  add(t, "B after 10 stale eggs: " .. slots(t, B))
  B.get_inventory(defines.inventory.chest).insert({ name = EGG, count = 10 })
  add(t, "B after 10 fresh eggs: " .. slots(t, B))
  t.merged_expect = string.format("if merged by averaging the time left, B's stack would spoil in about %.1f s",
    ((SOON + prototypes.item[EGG].get_spoil_ticks()) / 2) / 60)
  add(t, t.merged_expect)

  stale(t, C, 20)
  C.get_inventory(defines.inventory.chest).insert({ name = EGG, count = 20 })
  add(t, "C after 20 stale and 20 fresh eggs: " .. slots(t, C))

  for i, c in ipairs(t.chests) do t.last[i] = slots(t, c.entity) end
  storage.spoil_probe = t
  storage.spoil_chests = { A, B, C } -- kept after the run, for clear
  player.print("[Ratio] Spoil probe running for " .. (RUN / 60) .. " s; stale eggs hatch after 10 s and each pentapod is removed at once. Stand still and keep the game unpaused.")
end

local function finish(t)
  for i, c in ipairs(t.chests) do add(t, "at the end, " .. c.label .. ": " .. slots(t, c.entity)) end
  add(t, "pentapods hatched in all: " .. t.hatched)
  local text = table.concat(t.lines, "\n")
  log("\n" .. text)
  local ok = pcall(function() helpers.write_file(LOG_FILE, text .. "\n", false) end)
  storage.spoil_probe = nil
  local player = game.get_player(t.player_index)
  if player then
    player.print("[Ratio] Spoil probe done: " .. (ok and ("script-output/" .. LOG_FILE) or "see factorio-current.log")
      .. ". /ratio-probe spoil clear removes the chests.")
  end
end

function M.tick()
  local t = storage.spoil_probe
  if not t then return end
  -- Hatchlings near the chests: count them, then remove them.
  local first = t.chests[1].entity
  if first.valid then
    local found = first.surface.find_entities_filtered({ name = HATCHLING, position = first.position, radius = 25 })
    if #found > 0 then
      t.hatched = t.hatched + #found
      add(t, #found .. " pentapod(s) hatched this tick (removed)")
      for _, e in ipairs(found) do e.destroy() end
    end
  end
  for i, c in ipairs(t.chests) do
    local now = slots(t, c.entity)
    -- Ticks-to-spoil change every tick; log only when the counts change.
    local counts, before = now:gsub(", spoils in [^;]*", ""), t.last[i]:gsub(", spoils in [^;]*", "")
    if counts ~= before then add(t, c.label .. " changed: " .. now) end
    t.last[i] = now
  end
  if game.tick - t.t0 >= RUN then finish(t) end
end

-- Removes only the chests the probe placed.
function M.clear(player)
  storage.spoil_probe = nil
  local n = 0
  for _, e in ipairs(storage.spoil_chests or {}) do
    if e.valid then
      e.get_inventory(defines.inventory.chest).clear()
      e.destroy()
      n = n + 1
    end
  end
  storage.spoil_chests = nil
  player.print("[Ratio] Removed " .. n .. " probe chests.")
end

return M
