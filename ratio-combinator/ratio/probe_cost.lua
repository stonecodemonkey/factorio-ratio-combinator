-- /ratio-probe cost [seconds]: read-only, safe in a real save. Times every Ratio combinator
-- (and billboard) for the given seconds (default 10) and writes one line each to
-- script-output/ratio-probe-cost.txt: average script time per tick, ops per tick, where it
-- is, its script's first comment line, the built-ins it reads, and for logistics readers
-- the network id and the items it reads by name ("full" for a whole-network read). Profilers can't be read
-- as numbers or saved, so state lives here, not in storage; a reload ends the run.
local program = require("ratio/program")

local M = {}

local FILE = "ratio-probe-cost.txt"
local FLAGS = { "uses_logistics", "uses_spoiling", "uses_flow", "uses_wagon", "uses_trains", "uses_silo", "uses_space" }
local run -- { player, stop, ticks, prof = {unit = profiler}, ops = {unit = n} }

-- Phases of one run, timed per surface through program.timer: total per tick, then per run.
local PHASES = { "setup", "inputs", "program", "commit", "outputs" }
local phase -- { by = {surface = {profs, runs, skipped}}, cur, now, group = {unit = surface} }
local timer = {}
function timer.begin(rec, unit)
  local g = phase.group[unit]
  if not g then
    g = rec.entity.surface.name
    phase.group[unit] = g
  end
  local b = phase.by[g]
  if not b then
    b = { profs = {}, runs = 0, skipped = 0, units = {} }
    for i = 1, #PHASES do
      b.profs[i] = helpers.create_profiler()
      b.profs[i].stop()
    end
    phase.by[g] = b
  end
  b.runs = b.runs + 1
  b.units[unit] = true
  phase.cur, phase.now = b, 1
  b.profs[1].restart()
end
function timer.mark(i)
  local b = phase.cur
  b.profs[phase.now].stop()
  phase.now = i
  b.profs[i].restart()
end
function timer.done(skipped)
  local b = phase.cur
  b.profs[phase.now].stop()
  if skipped then b.skipped = b.skipped + 1 end
end

function M.active() return run ~= nil end

function M.start(player, seconds)
  run = { player = player.index, stop = game.tick + seconds * 60, ticks = 0, prof = {}, ops = {} }
  phase = { by = {}, group = {} }
  program.timer = timer
  player.print("[Ratio] Cost probe: timing every Ratio combinator for " .. seconds .. " s.")
end

function M.before(unit)
  local p = run.prof[unit]
  if p then p.restart() else run.prof[unit] = helpers.create_profiler() end
end

function M.after(unit, ops)
  run.prof[unit].stop()
  run.ops[unit] = (run.ops[unit] or 0) + (ops or 0)
end

function M.tick()
  run.ticks = run.ticks + 1
  if game.tick < run.stop then return end
  local r = run
  run = nil
  program.timer = nil
  helpers.write_file(FILE, "unit | per tick | ops/tick | kind | where | built-ins | network | logistics items | first comment line\n", false)
  local n = 0
  for unit, p in pairs(r.prof) do
    local rec = storage.combinators[unit]
    local e = rec and rec.entity
    if e and e.valid then
      n = n + 1
      p.divide(r.ticks)
      local prog = program.program(unit)
      local uses = {}
      for _, f in ipairs(FLAGS) do
        if prog and prog[f] then uses[#uses + 1] = f:sub(6) end
      end
      local first = (rec.source or ""):match("^%s*%-%-%s*([^\n]*)") or "(no comment)"
      local how = prog and prog.uses_logistics and prog.read_logistics
      local items = type(how) == "table" and table.concat(how, ",") or (how and tostring(how)) or ""
      local net = rec.net and rec.net.valid and tostring(rec.net.network_id) or ""
      helpers.write_file(FILE, { "", tostring(unit), " | ", p, string.format(" | %.0f | %s | [gps=%.1f,%.1f,%s] | %s | %s | %s | %s\n",
        r.ops[unit] / r.ticks, rec.kind or "combinator", e.position.x, e.position.y, e.surface.name,
        table.concat(uses, ","), net, items, first:sub(1, 70)) }, true)
    end
  end
  -- Phases per surface: each line is the surface's total per tick; divide by its runs per
  -- tick for one run. Timing six phases adds about a microsecond to each run.
  helpers.write_file(FILE, "\nPHASES (surface | combinators | runs/tick | skipped/tick | setup | inputs | program | commit | outputs, each per tick)\n", true)
  for g, b in pairs(phase.by) do
    local parts = { "", "PHASE ", g, string.format(" | %d | %.1f | %.1f", table_size(b.units), b.runs / r.ticks, b.skipped / r.ticks) }
    for i = 1, #PHASES do
      b.profs[i].divide(r.ticks)
      parts[#parts + 1] = " | "
      parts[#parts + 1] = b.profs[i]
    end
    parts[#parts + 1] = "\n"
    -- A LocalisedString takes at most 20 parameters, so nest the profilers.
    helpers.write_file(FILE, { "", { "", parts[2], parts[3], parts[4] }, { "", table.unpack(parts, 5, 9) }, { "", table.unpack(parts, 10, #parts) } }, true)
  end
  phase = nil
  local player = game.get_player(r.player)
  if player then player.print("[Ratio] Cost probe: " .. n .. " combinators timed over " .. r.ticks .. " ticks. Results in script-output/" .. FILE .. ".") end
end

return M
