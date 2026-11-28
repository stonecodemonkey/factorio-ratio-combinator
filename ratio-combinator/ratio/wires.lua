-- Reading input wires and writing outputs through constant combinator sections (spec 2.2, 2.4).
local M = {}

local W = defines.wire_connector_id
local HOST_IN = { red = W.combinator_input_red, green = W.combinator_input_green }

-- A stable string key for a SignalID.
function M.key(id)
  return (id.type or "item") .. "/" .. id.name .. "/" .. (id.quality or "normal")
end

-- All signals on one input colour, as an array of { signal = SignalID, count = n }.
function M.read(host, colour)
  return host.get_signals(HOST_IN[colour]) or {}
end

-- Slots per logistic section. Read from the game; 1000 if unavailable.
local section_size
function M.section_size()
  if not section_size then
    local ok, v = pcall(function() return prototypes.utility_constants.max_logistic_filter_count end)
    section_size = (ok and type(v) == "number" and v > 0) and v or 1000
  end
  return section_size
end

local function to_filter(id, count)
  return {
    value = { type = id.type or "item", name = id.name, quality = id.quality or "normal", comparator = "=" },
    min = count,
  }
end

-- Set the slot at a 1-based position across sections, as M.write lays them
-- out. (Caching the section objects was measured in milestone 7 and saved
-- nothing: the cost of a slot write is inside the game.)
function M.set_slot(cc, index, id, count)
  local size = M.section_size()
  local s = math.floor((index - 1) / size) + 1
  local section = cc.get_or_create_control_behavior().get_section(s)
  section.set_slot(index - (s - 1) * size, to_filter(id, count))
end

-- Write an array of { signal = SignalID, count = n } into a constant combinator,
-- spilling into further sections when one is full. Unused sections are emptied.
function M.write(cc, signals)
  local cb = cc.get_or_create_control_behavior()
  local size = M.section_size()
  local n = #signals
  local needed = math.max(1, math.ceil(n / size))
  while cb.sections_count < needed do
    if not cb.add_section() then break end
  end
  for s = 1, cb.sections_count do
    local section = cb.get_section(s)
    if section and section.is_manual then
      local filters = {}
      local first = (s - 1) * size
      for i = 1, math.max(0, math.min(size, n - first)) do
        local sig = signals[first + i]
        filters[i] = to_filter(sig.signal, sig.count)
      end
      section.filters = filters
    end
  end
end

return M
