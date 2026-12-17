-- /ratio-probe cost [seconds]: read-only, safe in a real save. Times every Ratio combinator
-- (and billboard) for the given seconds (default 10) and writes one line each to
-- script-output/ratio-probe-cost.txt: average script time per tick, ops per tick, where it
-- is, its script's first comment line and the built-ins it reads. Profilers can't be read
-- as numbers or saved, so state lives here, not in storage; a reload ends the run.
local program = require("ratio/program")

local M = {}

local FILE = "ratio-probe-cost.txt"
local FLAGS = { "uses_logistics", "uses_spoiling", "uses_flow", "uses_wagon", "uses_trains", "uses_silo", "uses_space" }
local run -- { player, stop, ticks, prof = {unit = profiler}, ops = {unit = n} }

function M.active() return run ~= nil end

function M.start(player, seconds)
  run = { player = player.index, stop = game.tick + seconds * 60, ticks = 0, prof = {}, ops = {} }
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
  helpers.write_file(FILE, "unit | per tick | ops/tick | kind | where | built-ins | first comment line\n", false)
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
      helpers.write_file(FILE, { "", tostring(unit), " | ", p, string.format(" | %.0f | %s | [gps=%.1f,%.1f,%s] | %s | %s\n",
        r.ops[unit] / r.ticks, rec.kind or "combinator", e.position.x, e.position.y, e.surface.name,
        table.concat(uses, ","), first:sub(1, 70)) }, true)
    end
  end
  local player = game.get_player(r.player)
  if player then player.print("[Ratio] Cost probe: " .. n .. " combinators timed over " .. r.ticks .. " ticks. Results in script-output/" .. FILE .. ".") end
end

return M
