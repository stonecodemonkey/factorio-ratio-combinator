-- Building, removing and wiring the host and its hidden helpers (spec 3.1, 3.3).
local M = {}

M.HOST = "ratio-combinator"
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

-- Make sure both helpers exist and are wired. Returns false if the host is gone.
function M.ensure(rec)
  local host = rec.entity
  if not (host and host.valid) then return false end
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
  if entity and entity.valid and entity.name == M.HOST then
    return storage.combinators[entity.unit_number]
  end
end

-- True for a ghost of a Ratio combinator. Its program is in its tags
-- (blueprint.TAG) until it is built.
function M.is_ghost(entity)
  return entity ~= nil and entity.valid and entity.name == "entity-ghost" and entity.ghost_name == M.HOST
end

return M
