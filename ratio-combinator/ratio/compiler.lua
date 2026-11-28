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

-- Returns a program table, or nil and an error { line, col, msg }.
-- program.run(ctx) returns true when the tick committed, false when over budget.
function M.compile(source, resolver)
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
    local info = check.check(ast, resolver)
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
  local ok2, run, periods = pcall(chunk)
  if not ok2 then
    return nil, { line = 0, col = 0, msg = "error while computing consts: " .. tostring(run) }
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
    estimate = result.info.est,
    uses_random = result.info.uses_random,
    uses_silo = result.info.uses_silo,
    uses_logistics = result.info.uses_logistics,
    uses_flow = result.info.uses_flow,
    uses_best_quality = result.info.uses_best_quality,
    uses_space = result.info.uses_space,
    sites = result.info.sites,
    periods = periods,
    warnings = warnings,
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
