-- Ratio compiler: source text -> runnable program (spec 3.5).
local lexer = require("ratio/lexer")
local parser = require("ratio/parser")
local check = require("ratio/check")
local codegen = require("ratio/codegen")
local runtime = require("ratio/runtime")

local M = {}

M.MAX_BYTES = 8192
M.MAX_LINES = 200
M.MIN_PERIOD = 2        -- ticks
M.MAX_PERIOD = 216000   -- 1h

-- How a wire colour is read: "full" (get_signals), a sorted list of the
-- keys the program indexes with literals (get_signal each), or nil.
local function wire_reads(info, colour)
  if info.port_full[colour] or info.port_full.both then return "full" end
  local set = {}
  for _, port in ipairs({ colour, "both" }) do
    for k in pairs(info.port_keys[port] or {}) do set[k] = true end
  end
  local keys = {}
  for k in pairs(set) do keys[#keys + 1] = k end
  if #keys == 0 then return nil end
  table.sort(keys)
  return keys
end

local function logistics_reads(info)
  if info.logistics_full then return "full" end
  local keys = {}
  for k in pairs(info.logistics_keys) do keys[#keys + 1] = k end
  if #keys == 0 then return nil end
  table.sort(keys)
  return keys
end

-- Ops a tick, statically: the checker's count plus the input reads, at 30
-- signals for a wire read in full (spec 8.3).
local function estimate(info)
  local n = info.est
  for _, colour in ipairs({ "red", "green" }) do
    local how = wire_reads(info, colour)
    if how == "full" then n = n + 30 elseif how then n = n + #how end
  end
  return n
end

-- No state, no clock, no randomness and no live game reads (milestone 7).
local function is_pure(info)
  return info.sites == 0 and #info.everys == 0 and #info.mems == 0 and not info.uses_random
    and not info.uses_time and not info.uses_silo and not info.uses_logistics and not info.uses_flow
    and not info.uses_best_quality and not info.uses_space and not info.uses_trains and not info.uses_spoiling
    and not info.uses_wagon and not info.uses_daylight
end

-- Returns a program table, or nil and an error { line, col, msg }.
-- opts.board: compile for a billboard, which refuses out (spec 14.3).
-- program.run(ctx) returns true when the tick committed, false when over budget.
function M.compile(source, resolver, opts)
  source = source or ""
  if #source > M.MAX_BYTES then
    return nil, { line = 1, col = 1, msg = "the program is longer than 8 KiB" }
  end
  local lines = 1
  for _ in source:gmatch("\n") do lines = lines + 1 end
  if lines > M.MAX_LINES then
    return nil, { line = M.MAX_LINES + 1, col = 1, msg = "a program can have at most " .. M.MAX_LINES .. " lines" }
  end

  runtime.set_resolver(resolver)
  local ok, result = pcall(function()
    local ast = parser.parse(lexer.lex(source))
    local info = check.check(ast, resolver, opts)
    return { info = info, code = codegen.generate(ast, info) }
  end)
  if not ok then
    if type(result) == "table" and result.msg then return nil, result end
    return nil, { line = 0, col = 0, msg = "internal compiler error: " .. tostring(result) }
  end

  local chunk, load_err = load(result.code, "=ratio", "t", { R = runtime })
  if not chunk then
    return nil, { line = 0, col = 0, msg = "internal code generation error: " .. tostring(load_err) }
  end
  local ok2, run, periods, windows = pcall(chunk)
  if not ok2 then
    return nil, { line = 0, col = 0, msg = "error while computing consts: " .. tostring(run) }
  end
  -- Spec 19.6: a max_over, min_over or avg_over window is 1s to 1h.
  for k, n in ipairs(result.info.windows) do
    local w = windows[k]
    if w < 60 or w > M.MAX_PERIOD then
      local at = n.args[2]
      return nil, { line = at.line, col = at.col, msg = "the window of '" .. n.name .. "' must be between 1s and 1h" }
    end
  end
  -- Spec 6.6 rule 7: every takes 2t to 1h, in whole ticks.
  for b, s in ipairs(result.info.everys) do
    local p = periods[b]
    if p ~= math.floor(p) then
      return nil, { line = s.line, col = s.col, msg = "the every period must be a whole number of ticks (1s is 60t)" }
    end
    if p < M.MIN_PERIOD or p > M.MAX_PERIOD then
      return nil, { line = s.line, col = s.col, msg = "the every period must be between 2t and 1h" }
    end
  end
  local warnings = {}
  for i, w in ipairs(result.info.warnings) do warnings[i] = M.format_error(w) end
  -- Names and display kinds of lets (in the order ctx.watch fills) and mems.
  local lets, mems = {}, {}
  for i, d in ipairs(result.info.lets) do
    lets[i] = { name = d.name, kind = check.kind(d.ty), line = d.line or 0 }
  end
  for i, d in ipairs(result.info.mems) do
    mems[i] = { name = d.name, kind = check.kind(d.ty), line = d.line or 0 }
  end
  return {
    run = run,
    lets = lets,
    mems = mems,
    mem_sigs = result.info.mem_sigs,
    estimate = estimate(result.info),
    uses_random = result.info.uses_random,
    uses_silo = result.info.uses_silo,
    uses_logistics = result.info.uses_logistics,
    -- How logistics.contents is read: "full", or the item keys the program names.
    read_logistics = logistics_reads(result.info),
    uses_flow = result.info.uses_flow,
    uses_best_quality = result.info.uses_best_quality,
    uses_space = result.info.uses_space,
    uses_trains = result.info.uses_trains,
    uses_spoiling = result.info.uses_spoiling,
    uses_wagon = result.info.uses_wagon,
    uses_daylight = result.info.uses_daylight,
    -- Which trains the editor's stuck list covers: all, or these groups.
    trains_all = result.info.trains_all,
    train_groups = result.info.train_groups,
    read_red = wire_reads(result.info, "red"),
    read_green = wire_reads(result.info, "green"),
    -- Every input use is inside an every block: inputs are needed only on
    -- the runs where a block fires.
    inputs_in_every_only = #result.info.everys > 0 and not result.info.port_outside_every,
    -- The outputs, shows and alerts depend only on the input wires (and
    -- prototype data): such a run can be skipped when no input changed.
    pure = is_pure(result.info),
    sites = result.info.sites,
    periods = periods,
    warnings = warnings,
    -- The same warnings as { line, col, msg }, for editors that underline them.
    warning_list = result.info.warnings,
    -- The program's own functions (spec 19.2): { name, params, line }, for the Reference panel.
    fns = result.info.fns,
    code = result.code,
  }
end

function M.format_error(e)
  if not e then return nil end
  if (e.line or 0) > 0 then
    return string.format("line %d, col %d: %s", e.line, e.col or 0, e.msg)
  end
  return e.msg
end

return M
