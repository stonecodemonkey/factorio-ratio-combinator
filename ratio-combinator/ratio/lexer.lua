-- Ratio lexer: source text -> tokens, applying the off-side rule (spec 6.1).
-- Errors are raised as { line, col, msg } tables.
local M = {}

local KEYWORDS = {}
for w in ([[input const let mem out request show alert warn when every if then else and or not
  where each by in true false none it sig red green red_in green_in both_in
  normal uncommon rare epic legendary]]):gmatch("%S+") do
  KEYWORDS[w] = true
end
M.KEYWORDS = KEYWORDS

-- A line starting with one of these continues the previous line.
local CONTINUE = { where = true, each = true, by = true, ["and"] = true, ["or"] = true, ["then"] = true, ["else"] = true }
local SIG_KINDS = { item = true, fluid = true, virtual = true, recipe = true, entity = true, location = true, asteroid = true, quality = true }
local TICKS = { t = 1, s = 60, min = 3600, h = 216000 }
M.TICKS = TICKS
local MAGNITUDE = { k = 1e3, M = 1e6, G = 1e9 }
local TWO_CHAR = { ["=="] = true, ["!="] = true, ["<="] = true, [">="] = true, [":="] = true, ["+="] = true, ["-="] = true }
local ONE_CHAR = "+-*/%^<>=:,.()[]{}"

local function fail(line, col, msg)
  error({ line = line, col = col, msg = msg }, 0)
end

local function lex_number(s, p, ln, toks)
  local start = p
  local q = p
  while s:sub(q, q):match("[%d_]") do q = q + 1 end
  if s:sub(q, q) == "." and s:sub(q + 1, q + 1):match("%d") then
    q = q + 1
    while s:sub(q, q):match("%d") do q = q + 1 end
  end
  local digits = s:sub(start, q - 1)
  local v = tonumber((digits:gsub("_", "")))
  if not v then fail(ln, start, "'" .. digits .. "' is not a number") end
  local dim = "n"
  local suffix = s:match("^%a+", q)
  if suffix then
    if MAGNITUDE[suffix] then
      v = v * MAGNITUDE[suffix]
    elseif TICKS[suffix] then
      v = v * TICKS[suffix]
      dim = "t"
    else
      fail(ln, q, "unknown number suffix '" .. suffix .. "' (use k, M or G for size, or t, s, min or h for time)")
    end
    q = q + #suffix
  end
  if dim == "n" and s:sub(q, q) == "/" then
    local unit = s:match("^%a+", q + 1)
    if unit and TICKS[unit] and not s:sub(q + 1 + #unit, q + 1 + #unit):match("[%w_]") then
      v = v / TICKS[unit]
      dim = "r"
      q = q + 1 + #unit
    end
  end
  if s:sub(q, q):match("[%w_]") then fail(ln, q, "unexpected character right after a number") end
  toks[#toks + 1] = { k = "NUM", v = v, dim = dim, text = s:sub(start, q - 1), line = ln, col = start }
  return q
end

local NAME = "^[%w_][%w_%-]*"

local function lex_signal(s, p, ln, toks)
  local start = p
  p = p + 1
  local part = s:match(NAME, p)
  if not part then fail(ln, start, "expected a signal name after '#'") end
  p = p + #part
  local kind, name = nil, part
  if s:sub(p, p) == ":" and SIG_KINDS[part] and s:sub(p + 1, p + 1):match("[%w_]") then
    kind = part
    name = s:match(NAME, p + 1)
    p = p + 1 + #name
  end
  if name:sub(-1) == "-" then fail(ln, start, "a signal name cannot end with '-'") end
  local quality
  if s:sub(p, p) == "@" then
    quality = s:match(NAME, p + 1)
    if not quality then fail(ln, p, "expected a quality name after '@'") end
    p = p + 1 + #quality
  end
  toks[#toks + 1] = { k = "SIG", kind = kind, name = name, quality = quality, text = s:sub(start, p - 1), line = ln, col = start }
  return p
end

local function lex_string(s, p, ln, toks)
  local start = p
  p = p + 1
  local buf = {}
  while true do
    local c = s:sub(p, p)
    if c == "" then fail(ln, start, "this text has no closing quote") end
    if c == "\\" and s:sub(p + 1, p + 1) == '"' then
      buf[#buf + 1] = '"'
      p = p + 2
    elseif c == '"' then
      p = p + 1
      break
    else
      buf[#buf + 1] = c
      p = p + 1
    end
  end
  toks[#toks + 1] = { k = "STR", v = table.concat(buf), line = ln, col = start }
  return p
end

-- Returns the line's tokens and the column just after the last one.
local function lex_line(s, ln)
  local toks = {}
  local p, n = 1, #s
  local stop = 1
  while p <= n do
    local before = #toks
    local c = s:sub(p, p)
    if c == " " then
      p = p + 1
    elseif c == "\t" then
      fail(ln, p, "tabs are not allowed; indent with spaces")
    elseif s:sub(p, p + 1) == "--" then
      break
    elseif c:match("%d") then
      p = lex_number(s, p, ln, toks)
    elseif c:match("[%a_]") then
      local word = s:match("^[%a_][%w_]*", p)
      toks[#toks + 1] = { k = KEYWORDS[word] and "KW" or "IDENT", v = word, line = ln, col = p }
      p = p + #word
    elseif c == "#" then
      p = lex_signal(s, p, ln, toks)
    elseif c == '"' then
      p = lex_string(s, p, ln, toks)
    else
      local two = s:sub(p, p + 1)
      if TWO_CHAR[two] then
        toks[#toks + 1] = { k = "OP", v = two, line = ln, col = p }
        p = p + 2
      elseif ONE_CHAR:find(c, 1, true) then
        toks[#toks + 1] = { k = "OP", v = c, line = ln, col = p }
        p = p + 1
      else
        fail(ln, p, "unexpected character '" .. c .. "'")
      end
    end
    if #toks > before then stop = p end
  end
  return toks, stop
end

-- Returns a token list ending in EOF. Logical lines end with NEWLINE; blocks
-- are marked with INDENT and DEDENT. Lines inside brackets, and lines that
-- start with a continuation keyword, join the previous line.
function M.lex(src)
  src = src:gsub("\r\n", "\n"):gsub("\r", "\n")
  local out = {}
  local indents = { 0 }
  local depth = 0
  local any = false
  local ln = 0
  -- Where the last line with tokens ended: a NEWLINE belongs to the line it ends, so an
  -- error such as "found the end of the line" points there, not at the next line.
  local end_ln, end_col = 1, 1
  for line in (src .. "\n"):gmatch("([^\n]*)\n") do
    ln = ln + 1
    local toks, stop = lex_line(line, ln)
    if #toks > 0 then
      local first = toks[1]
      local continues = depth > 0 or (any and first.k == "KW" and CONTINUE[first.v])
      if not continues then
        if any then out[#out + 1] = { k = "NEWLINE", line = end_ln, col = end_col } end
        local indent = #line:match("^ *")
        if indent > indents[#indents] then
          indents[#indents + 1] = indent
          out[#out + 1] = { k = "INDENT", line = ln, col = 1 }
        else
          while indent < indents[#indents] do
            indents[#indents] = nil
            out[#out + 1] = { k = "DEDENT", line = ln, col = 1 }
          end
          if indent ~= indents[#indents] then
            fail(ln, 1, "this line's indentation does not line up with any block above it")
          end
        end
      end
      for _, t in ipairs(toks) do
        if t.k == "OP" then
          if t.v == "(" or t.v == "[" or t.v == "{" then
            depth = depth + 1
          elseif t.v == ")" or t.v == "]" or t.v == "}" then
            depth = depth - 1
            if depth < 0 then fail(t.line, t.col, "this '" .. t.v .. "' has no matching opening bracket") end
          end
        end
        out[#out + 1] = t
      end
      any = true
      end_ln, end_col = ln, stop
    end
  end
  if depth > 0 then fail(ln, 1, "a bracket is still open at the end of the program") end
  if any then out[#out + 1] = { k = "NEWLINE", line = end_ln, col = end_col } end
  while #indents > 1 do
    indents[#indents] = nil
    out[#out + 1] = { k = "DEDENT", line = ln, col = 1 }
  end
  out[#out + 1] = { k = "EOF", line = ln + 1, col = 1 }
  return out
end

return M
