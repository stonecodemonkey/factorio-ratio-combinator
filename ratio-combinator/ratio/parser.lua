-- Ratio parser: tokens -> syntax tree, by recursive descent (spec 6.2-6.4).
-- Errors are raised as { line, col, msg } tables.
local M = {}

local function fail(tok, msg)
  error({ line = tok.line, col = tok.col, msg = msg }, 0)
end

local function describe(t)
  if t.k == "EOF" then return "the end of the program" end
  if t.k == "NEWLINE" then return "the end of the line" end
  if t.k == "INDENT" then return "an indented line" end
  if t.k == "DEDENT" then return "the end of a block" end
  if t.k == "NUM" then return "the number " .. t.text end
  if t.k == "SIG" then return "the signal " .. t.text end
  if t.k == "STR" then return "a quoted text" end
  return "'" .. tostring(t.v) .. "'"
end

local QUALITIES = { normal = true, uncommon = true, rare = true, epic = true, legendary = true }
local PORTS = { red_in = "red", green_in = "green", both_in = "both" }
local UNITS = { t = true, s = true, min = true, h = true }
local CMP = { ["=="] = true, ["!="] = true, ["<"] = true, ["<="] = true, [">"] = true, [">="] = true }

function M.parse(tokens)
  local pos = 1

  local function peek(offset)
    return tokens[pos + (offset or 0)] or tokens[#tokens]
  end
  local function is(k, v)
    local t = peek()
    return t.k == k and (v == nil or t.v == v)
  end
  local function accept(k, v)
    if is(k, v) then
      pos = pos + 1
      return tokens[pos - 1]
    end
  end
  local function expect(k, v, what)
    local t = accept(k, v)
    if not t then
      fail(peek(), "expected " .. (what or ("'" .. tostring(v) .. "'")) .. " but found " .. describe(peek()))
    end
    return t
  end
  local function node(k, tok, fields)
    fields.k = k
    fields.line = tok.line
    fields.col = tok.col
    return fields
  end
  local function sig_node(t)
    return node("sig", t, { name = t.name, kind = t.kind, quality = t.quality, text = t.text })
  end

  local expr, unary

  local function call_args()
    local args, named = {}, {}
    expect("OP", "(")
    if not accept("OP", ")") then
      repeat
        if is("OP", ")") then break end
        local t = peek()
        local after = peek(1)
        if t.k == "IDENT" and after.k == "OP" and after.v == ":" then
          pos = pos + 2
          if named[t.v] then fail(t, "the argument '" .. t.v .. "' is given twice") end
          named[t.v] = expr()
        else
          if next(named) then fail(t, "plain arguments must come before named ones") end
          if t.k == "STR" then
            pos = pos + 1
            args[#args + 1] = node("str", t, { v = t.v })
          else
            args[#args + 1] = expr()
          end
        end
      until not accept("OP", ",")
      expect("OP", ")", "')' to close the argument list")
    end
    return args, named
  end

  local function primary()
    local t = peek()
    if t.k == "NUM" then
      pos = pos + 1
      return node("num", t, { v = t.v, dim = t.dim })
    end
    if t.k == "SIG" then
      pos = pos + 1
      return sig_node(t)
    end
    if t.k == "KW" then
      if QUALITIES[t.v] then pos = pos + 1; return node("qual", t, { name = t.v }) end
      if t.v == "true" or t.v == "false" then pos = pos + 1; return node("bool", t, { v = t.v == "true" }) end
      if t.v == "none" then pos = pos + 1; return node("none", t, {}) end
      if t.v == "it" then pos = pos + 1; return node("it", t, {}) end
      if t.v == "sig" then pos = pos + 1; return node("sigvar", t, {}) end
      if PORTS[t.v] then pos = pos + 1; return node("port", t, { port = PORTS[t.v] }) end
    end
    if t.k == "IDENT" then
      pos = pos + 1
      if is("OP", "(") then
        local args, named = call_args()
        return node("call", t, { name = t.v, args = args, named = named })
      end
      return node("name", t, { name = t.v })
    end
    if accept("OP", "(") then
      local e = expr()
      expect("OP", ")", "')'")
      return e
    end
    if accept("OP", "{") then
      local entries = {}
      if not accept("OP", "}") then
        repeat
          if is("OP", "}") then break end
          local key = expr()
          expect("OP", ":", "':' between a signal and its value")
          entries[#entries + 1] = { key = key, val = expr() }
        until not accept("OP", ",")
        expect("OP", "}", "'}' to close the bundle")
      end
      return node("bundle", t, { entries = entries })
    end
    fail(t, "expected a value but found " .. describe(t))
  end

  local function postfix()
    local e = primary()
    while true do
      local t = peek()
      if accept("OP", "[") then
        local i = expr()
        expect("OP", "]", "']'")
        e = node("index", t, { a = e, i = i })
      elseif accept("OP", ".") then
        local name = peek()
        if name.k ~= "IDENT" and name.k ~= "KW" then fail(name, "expected a property name after '.'") end
        pos = pos + 1
        e = node("prop", t, { a = e, name = name.v })
      else
        return e
      end
    end
  end

  local function pow()
    local e = postfix()
    local t = peek()
    if accept("OP", "^") then
      return node("bin", t, { op = "^", a = e, b = unary() })
    end
    return e
  end

  unary = function()
    local t = peek()
    if accept("OP", "-") then return node("un", t, { op = "-", a = unary() }) end
    return pow()
  end

  local function left_assoc(next_level, ops)
    return function()
      local e = next_level()
      while true do
        local t = peek()
        if t.k == "OP" and ops[t.v] then
          pos = pos + 1
          e = node("bin", t, { op = t.v, a = e, b = next_level() })
        else
          return e
        end
      end
    end
  end
  local mul = left_assoc(unary, { ["*"] = true, ["/"] = true, ["%"] = true })
  local add = left_assoc(mul, { ["+"] = true, ["-"] = true })

  local function conv()
    local e = add()
    local t = peek()
    if accept("KW", "in") then
      local per = accept("OP", "/") ~= nil
      local u = peek()
      if not (u.k == "IDENT" and UNITS[u.v]) then
        fail(u, "expected a unit after 'in': t, s, min or h, or /t, /s, /min or /h for a rate")
      end
      pos = pos + 1
      return node("conv", t, { a = e, per = per, unit = u.v })
    end
    return e
  end

  local function cmp()
    local first = conv()
    local items, ops = { first }, {}
    while true do
      local t = peek()
      if t.k == "OP" and CMP[t.v] then
        pos = pos + 1
        ops[#ops + 1] = t.v
        items[#items + 1] = conv()
      else
        break
      end
    end
    if #ops == 0 then return first end
    if #ops == 1 then return node("cmp", first, { op = ops[1], a = items[1], b = items[2] }) end
    return node("chain", first, { ops = ops, items = items })
  end

  local function not_expr()
    local t = peek()
    if accept("KW", "not") then return node("un", t, { op = "not", a = not_expr() }) end
    return cmp()
  end

  local function and_expr()
    local e = not_expr()
    while true do
      local t = peek()
      if accept("KW", "and") then e = node("bin", t, { op = "and", a = e, b = not_expr() }) else return e end
    end
  end

  local function or_expr()
    local e = and_expr()
    while true do
      local t = peek()
      if accept("KW", "or") then e = node("bin", t, { op = "or", a = e, b = and_expr() }) else return e end
    end
  end

  local function cond()
    local t = peek()
    if accept("KW", "if") then
      local c = expr()
      expect("KW", "then", "'then'")
      local a = expr()
      expect("KW", "else", "'else' (an if needs both branches)")
      return node("if", t, { c = c, a = a, b = cond() })
    end
    return or_expr()
  end

  expr = function()
    local e = cond()
    while true do
      local t = peek()
      if t.k == "KW" and (t.v == "where" or t.v == "each" or t.v == "by") then
        pos = pos + 1
        e = node("clause", t, { op = t.v, a = e, body = cond() })
      else
        return e
      end
    end
  end

  ---------------------------------------------------------------------------
  -- Statements
  ---------------------------------------------------------------------------
  local function guard()
    if accept("KW", "when") then return expr() end
  end

  local function end_line()
    if not accept("NEWLINE") then
      fail(peek(), "expected the end of the line but found " .. describe(peek()))
    end
  end

  local block

  -- Spec 19.2: fn name(params) = expr, or a block of let lines ending in
  -- return expr. fn and return are ordinary names everywhere else, so scripts
  -- that already use them as names keep compiling (19.2.8).
  local function last_line() return tokens[pos - 1].line end
  local function fn_def(t)
    pos = pos + 1
    local name = expect("IDENT", nil, "the function's name")
    expect("OP", "(")
    if is("OP", ")") then
      fail(name, "a function needs at least one parameter; a value without any is a const or a let")
    end
    local params = {}
    repeat
      local p = expect("IDENT", nil, "a parameter name")
      params[#params + 1] = { name = p.v, line = p.line, col = p.col }
    until not accept("OP", ",")
    expect("OP", ")", "')' to close the parameter list")
    local f = node("fn", t, { name = name.v, params = params, lets = {} })
    if accept("OP", "=") then
      f.body = expr()
      f.last_line = last_line()
      end_line()
      return f
    end
    if not accept("OP", ":") then
      fail(peek(), "expected '=' and the function's value, or ':' to start a block, but found " .. describe(peek()))
    end
    expect("NEWLINE", nil, "the end of the line after ':'")
    expect("INDENT", nil, "the function's indented lines")
    while true do
      local l = peek()
      if l.k == "IDENT" and l.v == "return" then
        pos = pos + 1
        f.body = expr()
        f.last_line = last_line()
        end_line()
        if not accept("DEDENT") then fail(peek(), "return must be the last line of the function") end
        return f
      elseif l.k == "KW" and l.v == "let" then
        pos = pos + 1
        local ln = expect("IDENT", nil, "a name")
        expect("OP", "=", "'='")
        f.lets[#f.lets + 1] = node("let", l, { name = ln.v, expr = expr() })
        end_line()
      elseif l.k == "DEDENT" then
        fail(l, "the function '" .. name.v .. "' must end with a return line: return followed by its value")
      else
        fail(l, "a function block holds only let lines and one return line at the end")
      end
    end
  end

  -- where: "top", "when" or "every" (what kind of block the statement is in)
  local function statement(where)
    local t = peek()
    if t.k == "IDENT" and t.v == "fn" and peek(1).k == "IDENT" and peek(2).k == "OP" and peek(2).v == "(" then
      if where ~= "top" then fail(t, "functions are defined at the top level, not inside a when or every block") end
      return fn_def(t)
    end
    if t.k == "KW" then
      local v = t.v
      if v == "input" or v == "const" or v == "let" or v == "mem" then
        if where == "when" or (where == "every" and v ~= "let") then
          fail(t, "'" .. v .. "' cannot be declared inside " .. (where == "when" and "a when block" or "an every block"))
        end
        pos = pos + 1
        local name = expect("IDENT", nil, "a name")
        expect("OP", "=", "'='")
        local s
        if v == "input" then
          local p = peek()
          if not (p.k == "KW" and PORTS[p.v]) then fail(p, "an input must be red_in, green_in or both_in") end
          pos = pos + 1
          s = node("input", t, { name = name.v, port = PORTS[p.v] })
        else
          s = node(v, t, { name = name.v, expr = expr() })
        end
        end_line()
        return s
      elseif v == "when" then
        pos = pos + 1
        local c = expr()
        if not accept("OP", ":") then
          fail(t, "a line cannot start with 'when'. Put the condition after the action (out x when c), or end the line with ':' to open a block")
        end
        expect("NEWLINE", nil, "the end of the line after ':'")
        return node("when", t, { cond = c, body = block("when") })
      elseif v == "every" then
        if where ~= "top" then fail(t, "'every' blocks cannot be nested") end
        pos = pos + 1
        local period = expr()
        expect("OP", ":", "':' after the every period")
        expect("NEWLINE", nil, "the end of the line after ':'")
        return node("every", t, { period = period, body = block("every") })
      elseif v == "out" then
        pos = pos + 1
        local colour
        local c = peek()
        if c.k == "KW" and (c.v == "red" or c.v == "green") then
          colour = c.v
          pos = pos + 1
        end
        local s
        local after = peek(1)
        if is("SIG") and after.k == "OP" and after.v == "=" then
          local sg = peek()
          pos = pos + 2
          s = node("out", t, { colour = colour, sig = sig_node(sg), expr = expr() })
        else
          s = node("out", t, { colour = colour, expr = expr() })
        end
        s.guard = guard()
        end_line()
        return s
      elseif v == "request" then
        pos = pos + 1
        local s = node("request", t, { expr = expr() })
        s.guard = guard()
        end_line()
        return s
      elseif v == "show" then
        pos = pos + 1
        local label = expect("STR", nil, "a label in quotes")
        local s = node("show", t, { label = label.v, label_tok = label })
        if not (is("NEWLINE") or is("KW", "when")) then
          -- Spec 15: a template label takes several values, separated by commas.
          s.exprs = {}
          repeat s.exprs[#s.exprs + 1] = expr() until not accept("OP", ",")
          s.expr = s.exprs[1]
        end
        s.guard = guard()
        end_line()
        return s
      elseif v == "alert" or v == "warn" then
        pos = pos + 1
        local label = expect("STR", nil, "a message in quotes")
        local s = node("alert", t, { level = v, label = label.v })
        s.guard = guard()
        end_line()
        return s
      end
    elseif t.k == "IDENT" then
      local o = peek(1)
      if o.k == "OP" and (o.v == ":=" or o.v == "+=" or o.v == "-=") then
        pos = pos + 2
        local s = node("update", t, { name = t.v, op = o.v, expr = expr() })
        s.guard = guard()
        end_line()
        return s
      end
    elseif t.k == "INDENT" then
      fail(t, "unexpected indentation: only lines inside a 'when ...:' or 'every ...:' block are indented")
    end
    fail(t, "expected a statement (let, const, mem, input, out, show, warn, an update such as x := ..., or a when block) but found " .. describe(t))
  end

  block = function(where)
    expect("INDENT", nil, "an indented block")
    local body = {}
    while not accept("DEDENT") do
      if is("EOF") then fail(peek(), "the program ended inside a block") end
      body[#body + 1] = statement(where)
    end
    return body
  end

  local stmts = {}
  while not is("EOF") do
    stmts[#stmts + 1] = statement("top")
  end
  return { stmts = stmts }
end

return M
