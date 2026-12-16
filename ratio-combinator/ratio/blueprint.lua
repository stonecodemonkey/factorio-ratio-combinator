-- Storing program source in blueprint entity tags (spec 3.3).
local entity = require("ratio/entity")
local game_alerts = require("ratio/game_alerts")

local M = {}

M.TAG = "ratio_source"

local function try(f)
  local ok, v = pcall(f)
  if ok then return v end
end

-- Find the blueprint this event is setting up. The docs list `stack` and `record`;
-- the player's blueprint_to_setup and cursor_stack are fallbacks.
local function find_blueprint(e, player)
  local candidates = {
    e.stack,
    e.record,
    try(function() return player.blueprint_to_setup end),
    try(function() return player.cursor_stack end),
  }
  for i = 1, 4 do
    local bp = candidates[i]
    if bp then
      local usable = try(function()
        if not bp.valid then return false end
        if bp.object_name == "LuaItemStack" and not bp.valid_for_read then return false end
        return bp.is_blueprint_setup()
      end)
      if usable then return bp, i end
    end
  end
end

local SOURCE_NAMES = { "event.stack", "event.record", "player.blueprint_to_setup", "player.cursor_stack" }

function M.on_setup_blueprint(e)
  local player = game.get_player(e.player_index)
  if not player then return end
  local mapping = try(function() return e.mapping.get() end)
  if not mapping then return end

  local bp, which
  local tagged = 0
  for index, ent in pairs(mapping) do
    local rec = entity.get(ent)
    if rec then
      if not bp then
        bp, which = find_blueprint(e, player)
        if not bp then
          log("[ratio] blueprint: no usable blueprint found for tagging")
          return
        end
      end
      bp.set_blueprint_entity_tag(index, M.TAG, rec.source or "")
      if rec.game_alerts then bp.set_blueprint_entity_tag(index, game_alerts.TAG, true) end
      tagged = tagged + 1
    end
  end
  if tagged > 0 then
    log("[ratio] blueprint: tagged " .. tagged .. " combinator(s) via " .. SOURCE_NAMES[which])
  end
end

return M
