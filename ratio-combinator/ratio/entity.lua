-- Building, removing and wiring the host and its hidden helpers (spec 3.1, 3.3), and the
-- Ratio billboards (spec 14), which run a program but have no helpers.
local M = {}

M.HOST = "ratio-combinator"
-- The billboard sizes (spec 14.2). A board's record has kind = "board".
M.BOARDS = { ["ratio-billboard-medium"] = "medium", ["ratio-billboard-large"] = "large", ["ratio-billboard-xl"] = "xl" }

-- True for the name of anything that runs a Ratio program: the combinator or a board.
function M.is_ratio(name)
  return name == M.HOST or M.BOARDS[name] ~= nil
end
M.HELPER = { red = "ratio-output-red", green = "ratio-output-green" }

local W = defines.wire_connector_id
local HOST_OUT = { red = W.combinator_output_red, green = W.combinator_output_green }
local HELPER_OUT = { red = W.circuit_red, green = W.circuit_green }

function M.init_storage()
  storage.combinators = storage.combinators or {}
end

function M.is_helper(name)
  return name == M.HELPER.red or name == M.HELPER.green
end

local function create_helper(host, colour)
  local helper = host.surface.create_entity({
    name = M.HELPER[colour],
    position = host.position,
    force = host.force,
    create_build_effect_smoke = false,
  })
  if not helper then return nil end
  helper.destructible = false
  local cb = helper.get_or_create_control_behavior()
  if cb.sections_count == 0 then cb.add_section() end
  return helper
end

local function wire_helper(host, helper, colour)
  local from = host.get_wire_connector(HOST_OUT[colour], true)
  local to = helper.get_wire_connector(HELPER_OUT[colour], true)
  if not from.is_connected_to(to, defines.wire_origin.script) then
    from.connect_to(to, false, defines.wire_origin.script)
  end
end

-- A board is a lamp. Its own circuit condition could switch it off; players never see the
-- lamp window, so the condition stays off (spec 14.2, measured in B0).
function M.keep_board_on(board)
  local cb = board.get_or_create_control_behavior()
  if cb and cb.circuit_enable_disable then cb.circuit_enable_disable = false end
end

-- Make sure both helpers exist and are wired. Returns false if the host is gone.
-- A board has no helpers; its lamp is kept on instead.
function M.ensure(rec)
  local host = rec.entity
  if not (host and host.valid) then return false end
  if rec.kind == "board" then
    M.keep_board_on(host)
    return true
  end
  for colour in pairs(M.HELPER) do
    local key = "out_" .. colour
    local helper = rec[key]
    if not (helper and helper.valid) then
      helper = create_helper(host, colour)
      rec[key] = helper
      rec.last_out[colour] = nil -- force a full rewrite next tick
    end
    if helper then wire_helper(host, helper, colour) end
  end
  return true
end

function M.register(host, source)
  local rec = storage.combinators[host.unit_number]
  if not rec then
    rec = { entity = host, source = source or "", status = "ok", last_out = {} }
    if M.BOARDS[host.name] then rec.kind = "board" end
    storage.combinators[host.unit_number] = rec
    script.register_on_object_destroyed(host)
  elseif source then
    rec.source = source
  end
  M.ensure(rec)
  return rec
end

function M.unregister(unit_number)
  local rec = storage.combinators[unit_number]
  if not rec then return end
  for colour in pairs(M.HELPER) do
    local helper = rec["out_" .. colour]
    if helper and helper.valid then helper.destroy() end
  end
  storage.combinators[unit_number] = nil
end

function M.get(entity)
  if entity and entity.valid and M.is_ratio(entity.name) then
    return storage.combinators[entity.unit_number]
  end
end

-- True for a ghost of a Ratio combinator or board. Its program is in its tags
-- (blueprint.TAG) until it is built.
function M.is_ghost(entity)
  return entity ~= nil and entity.valid and entity.name == "entity-ghost" and M.is_ratio(entity.ghost_name)
end

return M
