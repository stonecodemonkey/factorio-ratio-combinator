-- Ratio functions (spec 19.2): fn definitions are checked here, then every call
-- is replaced by the function's body before type checking, so the checker and
-- the code generator only ever see the expanded program.
--
-- A call becomes a "fncall" node. Each parameter either has its argument pasted
-- in where the body names it, or, when that would compute the argument more than
-- once or move it into the function's own where/each/by, is bound once: its uses
-- become "local" nodes that point at one binding { id, val, ty }. Block lets are
-- handled the same way. Errors are raised as { line, col, msg } tables.
local M = {}

M.MAX_NODES = 5000

local function fail(node, msg)
  error({ line = node.line, col = node.col, msg = msg }, 0)
end

-- The children of an expression node, as (holder, key) pairs, in source order.
local function each_child(n, f)
  local k = n.k
  if k == "un" or k == "conv" or k == "prop" then
    f(n, "a")
  elseif k == "bin" or k == "cmp" then
    f(n, "a"); f(n, "b")
  elseif k == "index" then
    f(n, "a"); f(n, "i")
  elseif k == "clause" then
    f(n, "a"); f(n, "body")
  elseif k == "if" then
    f(n, "c"); f(n, "a"); f(n, "b")
  elseif k == "chain" then
    for i = 1, #n.items do f(n.items, i) end
  elseif k == "call" then
    for i = 1, #n.args do f(n.args, i) end
    local keys = {}
    for key in pairs(n.named) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do f(n.named, key) end
  elseif k == "bundle" then
    for _, e in ipairs(n.entries) do f(e, "key"); f(e, "val") end
  elseif k == "fncall" then
    for _, b in ipairs(n.binds) do f(b, "val") end
    for _, b in ipairs(n.lets) do f(b, "val") end
    f(n, "body")
  end
end
M.each_child = each_child

-- Kinds of argument that are pasted in wherever the body names them: naming
-- them costs nothing and means the same everywhere. `it` and `sig` aren't here:
-- inside the function's own where they would mean that where's entry.
local PASTE = { num = true, bool = true, none = true, sig = true, qual = true, str = true, port = true, name = true, ["local"] = true }

-- A copy of one node without its children (they're filled in by the caller).
local function shallow(n, count)
  count.n = count.n + 1
  if count.n > M.MAX_NODES then error(count, 0) end
  local c = {}
  for key, v in pairs(n) do
    if type(v) ~= "table" or key == "entry" then c[key] = v end
  end
  return c
end

local PORT_WORD = { red = "red_in", green = "green_in", both = "both_in" }

-- h: helpers from the checker: decls (the program's names), is_builtin(name),
-- globals, records and temporal (name sets), impure (functions that read the game
-- or the clock).
-- Returns the definitions in source order and the warnings.
function M.expand(ast, h)
  local decls = h.decls
  local fns, order, keep = {}, {}, {}
  for _, s in ipairs(ast.stmts) do
    if s.k == "fn" then
      if fns[s.name] then fail(s, "the function '" .. s.name .. "' is already defined on line " .. fns[s.name].line) end
      if h.is_builtin(s.name) then fail(s, "'" .. s.name .. "' is a built-in name; choose another") end
      if decls[s.name] then fail(s, "'" .. s.name .. "' is already declared on line " .. decls[s.name].line) end
      fns[s.name] = s
      order[#order + 1] = s
    else
      keep[#keep + 1] = s
    end
  end
  ast.stmts = keep
  if #order == 0 then return {}, {} end

  -- Names: every parameter and block let is new (19.2.3).
  local function new_name(f, at, name, locals, what)
    if locals[name] then fail(at, "'" .. name .. "' is already a " .. locals[name] .. " of " .. f.name) end
    if fns[name] then fail(at, "'" .. name .. "' is the name of a function; choose another " .. what .. " name") end
    if decls[name] then fail(at, "'" .. name .. "' is already declared on line " .. decls[name].line .. "; choose another " .. what .. " name") end
    if h.is_builtin(name) then fail(at, "'" .. name .. "' is a built-in name; choose another " .. what .. " name") end
  end

  -- Purity (19.2.2) and the calls each function makes.
  for _, f in ipairs(order) do
    local locals = {}
    f.uses, f.in_clause, f.calls = {}, {}, {}
    for _, p in ipairs(f.params) do
      new_name(f, p, p.name, locals, "parameter")
      locals[p.name] = "parameter"
    end
    local function walk(n, depth)
      local k = n.k
      if k == "port" then
        fail(n, "a function can't read " .. PORT_WORD[n.port] .. ": pass it in as an argument")
      elseif (k == "it" or k == "sigvar") and depth == 0 then
        local w = k == "it" and "it" or "sig"
        fail(n, "a function can't read " .. w .. ": pass it in as an argument")
      elseif k == "name" then
        local name = n.name
        if locals[name] then
          f.uses[name] = (f.uses[name] or 0) + 1
          if depth > 0 then f.in_clause[name] = true end
        elseif fns[name] then
          fail(n, "'" .. name .. "' is a function; call it with ( )")
        elseif decls[name] then
          if decls[name].k ~= "const" then
            fail(n, "a function can't read the " .. decls[name].k .. " '" .. name .. "': pass it in as an argument")
          end
        elseif h.globals[name] or h.records[name] then
          fail(n, "a function can't read " .. name .. ": pass it in as an argument")
        end
        return
      elseif k == "prop" and n.a.k == "name" and h.records[n.a.name] and not locals[n.a.name] and not decls[n.a.name] then
        fail(n.a, "a function can't read " .. n.a.name .. ": pass it in as an argument")
      elseif k == "call" then
        local name = n.name
        if fns[name] then
          local g = fns[name]
          if next(n.named) then fail(n, "the function '" .. name .. "' takes no named arguments") end
          if #n.args ~= #g.params then
            fail(n, name .. " takes " .. #g.params .. (#g.params == 1 and " argument" or " arguments") .. ", got " .. #n.args)
          end
          f.calls[#f.calls + 1] = n
        elseif not decls[name] then
          if h.temporal[name] then
            fail(n, "a function can't use " .. name .. ": compute it outside and pass the result in")
          elseif h.impure[name] or h.records[name] then
            fail(n, "a function can't use " .. name .. ": pass the result in as an argument")
          end
        end
      end
      local inner = depth
      if k == "clause" then
        walk(n.a, depth)
        walk(n.body, depth + 1)
        return
      end
      each_child(n, function(holder, key) walk(holder[key], inner) end)
    end
    for _, l in ipairs(f.lets) do
      walk(l.expr, 0)
      new_name(f, l, l.name, locals, "let")
      locals[l.name] = "let"
    end
    walk(f.body, 0)
  end

  -- No function may call itself, directly or through others (19.2.4).
  local state = {}
  local function visit(f, path)
    if state[f.name] == "done" then return end
    if state[f.name] == "busy" then
      local i = 1
      while path[i] ~= f.name do i = i + 1 end
      if i == #path then fail(f, "fn " .. f.name .. " calls itself") end
      local via = {}
      for j = i + 1, #path do via[#via + 1] = path[j] end
      fail(fns[path[i]], "fn " .. f.name .. " calls itself through " .. table.concat(via, ", "))
    end
    state[f.name] = "busy"
    path[#path + 1] = f.name
    for _, c in ipairs(f.calls) do visit(fns[c.name], path) end
    path[#path] = nil
    state[f.name] = "done"
  end
  for _, f in ipairs(order) do visit(f, {}) end

  -- Expansion (19.2.5).
  local used = {}
  local count = { n = 0 }
  local next_id = 0
  local expand

  local function instance(f, call, args)
    local entries, binds, lets = {}, {}, {}
    local function bind(name, val, list)
      next_id = next_id + 1
      local e = { id = next_id, name = name, val = val }
      list[#list + 1] = e
      entries[name] = e
    end
    local paste = {}
    for i, p in ipairs(f.params) do
      local a = args[i]
      local uses = f.uses[p.name] or 0
      if uses > 0 and (PASTE[a.k] or (uses == 1 and not f.in_clause[p.name])) then
        paste[p.name] = a
      else
        bind(p.name, a, binds)
      end
    end
    -- The body with its parameters and lets filled in. A pasted argument used
    -- once is put in as it is; a leaf used several times is copied.
    local function subst(n)
      if n.k == "name" then
        local a = paste[n.name]
        if a then
          if (f.uses[n.name] or 0) == 1 then return a end
          return shallow(a, count)
        end
        local e = entries[n.name]
        if e then
          count.n = count.n + 1
          return { k = "local", entry = e, line = n.line, col = n.col }
        end
      end
      local c = shallow(n, count)
      if n.k == "chain" then
        c.ops, c.items = {}, {}
        for i, op in ipairs(n.ops) do c.ops[i] = op end
        for i, x in ipairs(n.items) do c.items[i] = subst(x) end
      elseif n.k == "call" then
        c.args, c.named = {}, {}
        for i, x in ipairs(n.args) do c.args[i] = subst(x) end
        for key, x in pairs(n.named) do c.named[key] = subst(x) end
      elseif n.k == "bundle" then
        c.entries = {}
        for i, e in ipairs(n.entries) do c.entries[i] = { key = subst(e.key), val = subst(e.val) } end
      else
        each_child(n, function(_, key) c[key] = subst(n[key]) end)
      end
      return c
    end
    for _, l in ipairs(f.lets) do
      local val = expand(subst(l.expr))
      local uses = f.uses[l.name] or 0
      if uses > 0 and (PASTE[val.k] or (uses == 1 and not f.in_clause[l.name])) then
        paste[l.name] = val
      else
        bind(l.name, val, lets)
      end
    end
    local body = expand(subst(f.body))
    return { k = "fncall", fn = f.name, def = f, binds = binds, lets = lets, body = body, line = call.line, col = call.col }
  end

  expand = function(n)
    if n.k == "name" and fns[n.name] and not decls[n.name] then
      fail(n, "'" .. n.name .. "' is a function; call it with ( )")
    end
    if n.k == "call" and fns[n.name] and not decls[n.name] then
      local f = fns[n.name]
      used[f.name] = true
      if next(n.named) then fail(n, "the function '" .. f.name .. "' takes no named arguments") end
      if #n.args ~= #f.params then
        fail(n, f.name .. " takes " .. #f.params .. (#f.params == 1 and " argument" or " arguments") .. ", got " .. #n.args)
      end
      local args = {}
      for i, a in ipairs(n.args) do args[i] = expand(a) end
      return instance(f, n, args)
    end
    each_child(n, function(holder, key) holder[key] = expand(holder[key]) end)
    return n
  end

  local function expand_stmt(s)
    for _, key in ipairs({ "guard", "cond", "period" }) do
      if s[key] then s[key] = expand(s[key]) end
    end
    if s.exprs then
      for i, e in ipairs(s.exprs) do s.exprs[i] = expand(e) end
      s.expr = s.exprs[1]
    elseif s.expr then
      s.expr = expand(s.expr)
    end
    if s.body then for _, b in ipairs(s.body) do expand_stmt(b) end end
  end

  local outer
  local ok, err = pcall(function()
    for _, s in ipairs(ast.stmts) do
      outer = s
      expand_stmt(s)
    end
  end)
  if not ok then
    if err == count then
      fail(outer, "functions expand to more than " .. M.MAX_NODES .. " nodes; call fewer of them inside each other")
    end
    error(err, 0)
  end

  -- Functions only other unused functions call still count as used: they're
  -- written in a function's text. A function no text calls gets a warning.
  for _, f in ipairs(order) do
    for _, c in ipairs(f.calls) do used[c.name] = true end
  end
  local warnings = {}
  for _, f in ipairs(order) do
    if not used[f.name] then
      warnings[#warnings + 1] = { line = f.line, col = f.col, msg = "fn " .. f.name .. " is never used" }
    end
  end
  return order, warnings
end

return M
