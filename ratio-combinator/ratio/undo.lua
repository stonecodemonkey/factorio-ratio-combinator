-- Keeping a Ratio building's program through undo (spec 3.3; found in billboard milestone B1,
-- Dec 9, 2026: Ctrl+Z after mining rebuilt the ghost with no tags, so the program was lost, for
-- combinators and boards alike).
--
-- When a player mines a Ratio building or marks it for deconstruction, the game adds a
-- "removed-entity" action to the player's undo stack. The mod tags that action with the
-- program (LuaUndoRedoStack.set_undo_tag). When the player undoes it, on_undo_applied
-- carries the action with its tags, and the mod puts the program into the ghost the undo
-- made (or into the building, if it was rebuilt at once).
--
-- The action may not be on the stack yet while the mining event runs, so a removal that
-- isn't found at once is tried again on the next ticks (storage.undo_pending).
local entity = require("ratio/entity")
local blueprint = require("ratio/blueprint")
local game_alerts = require("ratio/game_alerts")

local M = {}

local TAG = blueprint.TAG
local SEARCH_ITEMS = 3      -- the newest undo items to look through
local TRIES = 3             -- ticks to keep looking for a removal's action

-- For the board probe's log; set by devtools.
M.log = nil

local function near(a, b)
  return math.abs(a.x - b.x) < 0.01 and math.abs(a.y - b.y) < 0.01
end

-- Tags the removed-entity action for this building. Returns true when found.
local function tag_action(p)
  local player = game.get_player(p.player)
  if not player then return true end
  local stack = player.undo_redo_stack
  for i = 1, math.min(SEARCH_ITEMS, stack.get_undo_item_count()) do
    local actions = stack.get_undo_item(i)
    for a, action in ipairs(actions) do
      local t = action.target
      if action.type == "removed-entity" and t and t.name == p.name and t.position and near(t.position, p.position)
        and (not action.surface_index or action.surface_index == p.surface) then
        stack.set_undo_tag(i, a, TAG, p.source)
        if p.game_alerts then stack.set_undo_tag(i, a, game_alerts.TAG, true) end
        return true
      end
    end
  end
  return false
end

-- A player removed (mined or marked) a Ratio building.
function M.on_removed(player_index, ent)
  if not (player_index and ent and ent.valid and entity.is_ratio(ent.name)) then return end
  local rec = entity.get(ent)
  local source = rec and rec.source or ""
  if source == "" then return end
  local p = { player = player_index, name = ent.name, position = ent.position, surface = ent.surface.index, source = source, game_alerts = rec.game_alerts, tries = 0 }
  if tag_action(p) then
    if M.log then M.log("undo tag set during the event for " .. ent.name) end
    return
  end
  storage.undo_pending = storage.undo_pending or {}
  table.insert(storage.undo_pending, p)
end

-- Removals whose undo action wasn't on the stack yet. Cheap when there are none.
function M.tick()
  local list = storage.undo_pending
  if not list or #list == 0 then return end
  for i = #list, 1, -1 do
    local p = list[i]
    p.tries = p.tries + 1
    local found = tag_action(p)
    if found or p.tries >= TRIES then
      table.remove(list, i)
      if M.log then M.log((found and "undo tag set " or "undo action NOT found ") .. p.tries .. " tick(s) after the removal of " .. p.name) end
    end
  end
end

-- The player pressed undo: put the program back where the building was.
function M.on_undo_applied(e)
  for _, action in ipairs(e.actions or {}) do
    local source = action.tags and action.tags[TAG]
    local alerts = action.tags and action.tags[game_alerts.TAG] == true
    local t = action.target
    if action.type == "removed-entity" and source and t and t.position then
      local surface = game.surfaces[action.surface_index or 1]
      local restored = "nothing found"
      if surface then
        for _, g in pairs(surface.find_entities_filtered({ position = t.position, ghost_name = t.name })) do
          local tags = g.tags or {}
          tags[TAG] = source
          tags[game_alerts.TAG] = alerts or nil
          g.tags = tags
          restored = "ghost"
        end
        for _, b in pairs(surface.find_entities_filtered({ position = t.position, name = t.name })) do
          local rec = entity.get(b)
          if rec and (rec.source or "") == "" then
            rec.source = source
            if alerts then game_alerts.set(rec, b.unit_number, true) end
            restored = "building"
          end
        end
      end
      if M.log then M.log("undo applied for " .. t.name .. ": program restored into " .. restored) end
    end
  end
end

return M
