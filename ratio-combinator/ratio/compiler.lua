-- Ratio compiler: source text -> runnable program (spec 3.5).
local lexer = require("ratio/lexer")
local parser = require("ratio/parser")
local check = require("ratio/check")
local codegen = require("ratio/codegen")
local runtime = require("ratio/runtime")

local M = {}

M.MAX_BYTES = 8192
M.MAX_LINES = 200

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
  local ok2, run = pcall(chunk)
  if not ok2 then
    return nil, { line = 0, col = 0, msg = "error while computing consts: " .. tostring(run) }
  end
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
