-- The game side of the trains built-in: trains counted by state on a surface,
-- how long each train has been stuck, and arrivals at stations.
-- Findings behind it: docs/trains-research.md ("Confirmed in game").
--
-- Everything is kept in storage.trains, so every multiplayer client computes
-- the same values and they survive saving and loading:
--   since[train_id]  the tick the train entered its current state
--   arrivals         { tick, surface, force, group } for the last minute
--   cache[key]       counts per surface, force and group, refreshed once a second
local M = {}

local S = defines.train_state
local STUCK = { [S.wait_signal] = true, [S.no_path] = true }
local REFRESH = 60     -- ticks between recounts
local TOP = 10         -- stuck trains kept for the editor's list
local WINDOW = 3600    -- arrivals are counted over the last minute
local CLEAN = 3600     -- ticks between removing entries for trains that are gone

local function data()
  local d = storage.trains
  if not d then
    d = { since = {}, arrivals = {}, cache = {}, cleaned = game.tick }
    storage.trains = d
  end
  return d
end

local function where(train)
  local stock = train.front_stock or train.carriages[1]
  if stock and stock.valid then return stock.surface.index, stock.force.index end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
function M.on_state(e)
  local train = e.train
  if not (train and train.valid) then return end
  local d = data()
  d.since[train.id] = e.tick
  if train.state == S.wait_station then
    local surface, force = where(train)
    if surface then
      d.arrivals[#d.arrivals + 1] = { tick = e.tick, surface = surface, force = force, group = train.group }
    end
  end
end

function M.on_created(e)
  local train = e.train
  if not (train and train.valid) then return end
  local d = data()
  if e.old_train_id_1 then d.since[e.old_train_id_1] = nil end
  if e.old_train_id_2 then d.since[e.old_train_id_2] = nil end
  d.since[train.id] = e.tick
end

---------------------------------------------------------------------------
-- Counting
---------------------------------------------------------------------------
local function prune_arrivals(d, tick)
  local list = d.arrivals
  local first = 1
  while list[first] and list[first].tick <= tick - WINDOW do first = first + 1 end
  if first > 1 then
    local kept = {}
    for i = first, #list do kept[#kept + 1] = list[i] end
    d.arrivals = kept
  end
end

local function clean(d, tick)
  local tm = game.train_manager
  for id in pairs(d.since) do
    if not tm.get_train_by_id(id) then d.since[id] = nil end
  end
  for key, entry in pairs(d.cache) do
    if tick - entry.at > CLEAN then d.cache[key] = nil end   -- no combinator reads it any more
  end
  d.cleaned = tick
end

local function count(d, surface, force, group, tick)
  local filter = { surface = surface, force = force }
  if group then filter.group = group end
  local c = {
    count = 0, moving = 0, at_signal = 0, no_path = 0, full = 0, no_schedule = 0, manual = 0,
    stuck = 0, longest_stuck = 0, arrivals = 0,
  }
  local stuck = {}
  for _, train in ipairs(game.train_manager.get_trains(filter)) do
    local state = train.state
    c.count = c.count + 1
    if train.speed ~= 0 then c.moving = c.moving + 1 end
    if state == S.wait_signal then c.at_signal = c.at_signal + 1
    elseif state == S.no_path then c.no_path = c.no_path + 1
    elseif state == S.destination_full then c.full = c.full + 1
    elseif state == S.no_schedule then c.no_schedule = c.no_schedule + 1
    elseif state == S.manual_control or state == S.manual_control_stop then c.manual = c.manual + 1 end
    if STUCK[state] then
      c.stuck = c.stuck + 1
      -- A train stuck since before the mod was added has no tick yet: it
      -- starts counting now.
      local since = d.since[train.id]
      if not since then
        since = tick
        d.since[train.id] = tick
      end
      if tick - since > c.longest_stuck then c.longest_stuck = tick - since end
      stuck[#stuck + 1] = { id = train.id, since = since }
    end
  end
  table.sort(stuck, function(a, b)
    if a.since ~= b.since then return a.since < b.since end
    return a.id < b.id
  end)
  for i = TOP + 1, #stuck do stuck[i] = nil end
  c.top = stuck
  prune_arrivals(d, tick)
  local n = 0
  local si, fi = surface.index, force.index
  for _, a in ipairs(d.arrivals) do
    if a.surface == si and a.force == fi and (not group or a.group == group) then n = n + 1 end
  end
  c.arrivals = n / WINDOW     -- a Rate, per tick
  return c
end

local function entry_for(d, surface, force, group, tick)
  local key = surface.index .. ":" .. force.index .. ":" .. (group or "")
  local entry = d.cache[key]
  if not entry or tick - entry.at >= REFRESH then
    entry = { at = tick, c = count(d, surface, force, group, tick) }
    d.cache[key] = entry
  end
  return entry
end

-- The longest-stuck trains for the editor's list: all trains on the surface
-- (groups == nil), or those in any of the named groups. Longest first, at
-- most TOP. Each: { train = LuaTrain, stuck = ticks }.
function M.stuck_trains(surface, force, groups)
  local d = data()
  local tick = game.tick
  local found, seen = {}, {}
  local function take(group)
    for _, s in ipairs(entry_for(d, surface, force, group, tick).c.top or {}) do
      if not seen[s.id] then
        seen[s.id] = true
        local train = game.train_manager.get_train_by_id(s.id)
        if train and train.valid then found[#found + 1] = { train = train, stuck = tick - s.since } end
      end
    end
  end
  if groups then
    for g in pairs(groups) do take(g) end
  else
    take(nil)
  end
  table.sort(found, function(a, b)
    if a.stuck ~= b.stuck then return a.stuck > b.stuck end
    return a.train.id < b.train.id
  end)
  for i = TOP + 1, #found do found[i] = nil end
  return found
end

-- One field of the trains record for a combinator's surface and force, and
-- optionally one train group.
function M.read(surface, force, field, group)
  local d = data()
  local tick = game.tick
  if tick - d.cleaned >= CLEAN then clean(d, tick) end
  return entry_for(d, surface, force, group, tick).c[field]
end

return M
