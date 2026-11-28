-- Ratio code generator: checked syntax tree -> Lua source (spec 3.5).
-- The generated chunk sees one global, R (ratio/runtime.lua). Running the chunk
-- computes the consts and returns the per-tick program function.
local check = require("ratio/check")

local M = {}
local fmt = string.format

local function lit_num(v)
  if v == math.floor(v) and v > -1e15 and v < 1e15 then return fmt("%d", v) end
  return fmt("%.17g", v)
end

local PREFIX = { const = "K_", let = "L_", mem = "M_" }
local MAP1 = { abs = true, sign = true, floor = true, ceil = true, round = true, sqrt = true }
local AGG = { sum = "R.sum", count = "R.count", avg = "R.avg", argmin = "R.argmin", argmax = "R.argmax", any = "R.any", all = "R.all" }

function M.generate(ast, info)
  local lines = {}
  local function emit(s) lines[#lines + 1] = s end
  local acc = { n = 0 } -- static (scalar) op count of the code being generated
  local function op1() acc.n = acc.n + 1 end
  local g

  local function num_of(n)
    local code = g(n)
    if n.ty.t == "bool" then return "R.b2n(" .. code .. ")" end
    return code
  end

  local function cmp_scalar(mode, op, a, b)
    if mode == "quality" then return fmt("R.qcmp(%q, %s, %s)", op, a, b) end
    if op == "!=" then op = "~=" end
    return fmt("(%s %s %s)", a, op, b)
  end

  local function gen_call(n)
    local name, a = n.name, n.args
    if MAP1[name] then return fmt("R.map1(ctx, %q, %s)", name, num_of(a[1])) end
    if name == "min" or name == "max" then
      if n.mode == "agg" then return fmt("R.%s(ctx, %s)", name == "min" and "amin" or "amax", g(a[1])) end
      local parts = {}
      for i, x in ipairs(a) do parts[i] = num_of(x) end
      return fmt("R.mm(ctx, %s, %s)", name == "max" and "true" or "false", table.concat(parts, ", "))
    end
    if name == "clamp" then return fmt("R.clamp(ctx, %s, %s, %s)", num_of(a[1]), num_of(a[2]), num_of(a[3])) end
    if name == "random" then return fmt("R.random(ctx, %s)", num_of(a[1])) end
    if name == "bit_and" or name == "bit_or" or name == "bit_xor" then
      return fmt("R.bit(ctx, %q, %s, %s)", name:sub(5), num_of(a[1]), num_of(a[2]))
    end
    if name == "shift" then return fmt("R.shift(ctx, %s, %s)", num_of(a[1]), num_of(a[2])) end
    if AGG[name] then return fmt("%s(ctx, %s)", AGG[name], g(a[1])) end
    if name == "top" or name == "bottom" then
      return fmt("R.top(ctx, %s, %s, %s)", g(a[1]), num_of(a[2]), name == "top" and "true" or "false")
    end
    op1()
    if name == "with_quality" then return fmt("R.withq(%s, %s)", g(a[1]), g(a[2])) end
    if name == "rank" then return fmt("R.rank(%s)", g(a[1])) end
    if name == "level" then return fmt("R.level(%s)", g(a[1])) end
    if name == "next" then return fmt("R.nextq(%s)", g(a[1])) end
    if name == "quality" then return fmt("%q", n.qname) end
    error("codegen: no generator for function " .. name)
  end

  g = function(n)
    local k = n.k
    if k == "num" then return lit_num(n.v) end
    if k == "bool" then return n.v and "true" or "false" end
    if k == "sig" then return fmt("%q", n.key) end
    if k == "none" then return '""' end
    if k == "qual" then return fmt("%q", n.name) end
    if k == "it" then return "it" end
    if k == "sigvar" then return "sig" end
    if k == "port" then return "P_" .. n.port end
    if k == "name" then
      if n.global then return "ctx.tick" end
      local d = n.decl
      if d.k == "input" then return "P_" .. d.port end
      return PREFIX[d.k] .. d.name
    end
    if k == "call" then return gen_call(n) end
    if k == "bundle" then
      local parts = {}
      for _, e in ipairs(n.entries) do
        parts[#parts + 1] = g(e.key)
        parts[#parts + 1] = num_of(e.val)
      end
      return fmt("R.lit(ctx, {%s})", table.concat(parts, ", "))
    end
    if k == "bin" then
      local op = n.op
      if op == "and" or op == "or" then
        if n.bundle then return fmt("R.blogic(ctx, %q, %s, %s)", op, g(n.a), g(n.b)) end
        op1()
        return fmt("(%s %s %s)", g(n.a), op, g(n.b))
      end
      if n.bundle then return fmt("R.bop(ctx, %q, %s, %s)", op, num_of(n.a), num_of(n.b)) end
      op1()
      local a, b = num_of(n.a), num_of(n.b)
      if op == "/" then return fmt("R.div(ctx, %s, %s)", a, b) end
      if op == "%" then return fmt("R.mod(ctx, %s, %s)", a, b) end
      if op == "^" then return fmt("R.pow(%s, %s)", a, b) end
      return fmt("(%s %s %s)", a, op, b)
    end
    if k == "un" then
      if n.op == "not" then
        if n.bundle then return fmt("R.bnot(ctx, %s)", g(n.a)) end
        op1()
        return fmt("(not %s)", g(n.a))
      end
      if n.bundle then return fmt("R.neg(ctx, %s)", num_of(n.a)) end
      op1()
      return fmt("(-%s)", num_of(n.a))
    end
    if k == "cmp" then
      if n.bundle then return fmt("R.bcmp(ctx, %q, %s, %s)", n.op, num_of(n.a), num_of(n.b)) end
      op1()
      return cmp_scalar(n.mode, n.op, g(n.a), g(n.b))
    end
    if k == "chain" then
      local values, params, checks = {}, {}, {}
      for i, item in ipairs(n.items) do
        values[i] = g(item)
        params[i] = "c" .. i
      end
      for i, op in ipairs(n.ops) do
        checks[i] = cmp_scalar(n.modes[i], op, "c" .. i, "c" .. (i + 1))
        op1()
      end
      return fmt("(function(%s) return %s end)(%s)", table.concat(params, ", "), table.concat(checks, " and "), table.concat(values, ", "))
    end
    if k == "if" then
      op1()
      return fmt("R.ite(%s, %s, %s)", g(n.c), g(n.a), g(n.b))
    end
    if k == "conv" then
      if n.bundle then return fmt("R.bop(ctx, \"*\", %s, %s)", g(n.a), lit_num(n.factor)) end
      op1()
      return fmt("(%s * %s)", g(n.a), lit_num(n.factor))
    end
    if k == "index" then
      op1()
      if n.elbool then return fmt("(R.idx(%s, %s) ~= 0)", g(n.a), g(n.i)) end
      return fmt("R.idx(%s, %s)", g(n.a), g(n.i))
    end
    if k == "prop" then
      op1()
      if n.name == "quality" then return fmt("R.squal(%s)", g(n.a)) end
      return fmt("R.sbase(%s)", g(n.a))
    end
    if k == "clause" then
      local saved = acc
      acc = { n = 0 }
      local body = g(n.body)
      if n.op == "by" and n.bykind == "quality" then body = "R.qsig(" .. body .. ")" end
      local per_entry = acc.n + 1
      acc = saved
      local fn = (n.op == "where" and "R.where") or (n.op == "each" and "R.each") or "R.by"
      local extra = n.op == "each" and fmt(", %s", n.boolbody and "true" or "false") or ""
      return fmt("%s(ctx, %s, function(it, sig) return %s end, %d, %s%s)",
        fn, g(n.a), body, per_entry, n.elbool and "true" or "false", extra)
    end
    error("codegen: unknown node " .. tostring(k))
  end

  local function checkpoint(indent)
    if acc.n > 0 then emit(fmt("%sctx.ops = ctx.ops + %d", indent, acc.n)) end
    emit(indent .. "if ctx.ops > ctx.budget then return false end")
    acc = { n = 0 }
  end

  -- Consts: computed once, when the chunk is loaded.
  emit("local ctx = { ops = 0, budget = 1e308, tick = 0, warn = false }")
  for _, d in ipairs(info.consts) do
    emit(fmt("local K_%s = %s", d.name, g(d.expr)))
  end

  emit("return function(ctx)")
  emit("  local st = ctx.state")
  emit("  local P_red, P_green = ctx.red, ctx.green")
  if info.ports.both then emit("  local P_both = R.bop(ctx, \"+\", P_red, P_green)") end

  -- Snapshot of mem cells; a missing cell gets its starting value.
  for _, d in ipairs(info.mems) do
    acc = { n = 0 }
    emit(fmt("  local M_%s = st[%q]", d.name, d.name))
    emit(fmt("  if M_%s == nil then M_%s = %s end", d.name, d.name, g(d.expr)))
  end

  -- Lets, in dependency order.
  for _, d in ipairs(info.lets) do
    acc = { n = 0 }
    emit(fmt("  local L_%s = %s", d.name, g(d.expr)))
    checkpoint("  ")
  end

  -- Live values for an open editor (spec 5.5): only when the editor asks.
  if #info.lets > 0 then
    emit("  local W = ctx.watch")
    emit("  if W then")
    for i, d in ipairs(info.lets) do emit(fmt("    W[%d] = L_%s", i, d.name)) end
    emit("  end")
  end

  -- Actions.
  emit("  local OR, OG = {}, {}")
  for _, d in ipairs(info.mems) do
    local u = info.updates[d.name]
    if u and u.assign > 0 then
      emit(fmt("  local N_%s = M_%s", d.name, d.name))
    elseif u and u.delta > 0 then
      emit(fmt("  local D_%s = nil", d.name))
    end
  end

  local function action(s, indent)
    acc = { n = 0 }
    if s.k == "when" then
      emit(indent .. "if " .. g(s.cond) .. " then")
      checkpoint(indent .. "  ")
      for _, b in ipairs(s.body) do action(b, indent .. "  ") end
      emit(indent .. "end")
      return
    end
    local body
    if s.k == "out" then
      if s.sig then
        local key, v = fmt("%q", s.sig.key), num_of(s.expr)
        if s.colour == "red" then
          body = fmt("R.acc1(OR, %s, %s)", key, v)
        elseif s.colour == "green" then
          body = fmt("R.acc1(OG, %s, %s)", key, v)
        else
          body = fmt("do local v = %s; R.acc1(OR, %s, v); R.acc1(OG, %s, v) end", v, key, key)
        end
      else
        local v = g(s.expr)
        if s.colour == "red" then
          body = fmt("R.acc(ctx, OR, %s)", v)
        elseif s.colour == "green" then
          body = fmt("R.acc(ctx, OG, %s)", v)
        else
          body = fmt("do local v = %s; R.acc(ctx, OR, v); R.acc(ctx, OG, v) end", v)
        end
      end
    elseif s.k == "update" then
      if s.op == ":=" then
        body = fmt("N_%s = %s", s.name, g(s.expr))
      else
        body = fmt("D_%s = R.addd(ctx, D_%s, %s, %d)", s.name, s.name, num_of(s.expr), s.op == "+=" and 1 or -1)
      end
    elseif s.k == "show" then
      local v = s.expr and fmt("R.show(%s, %q)", g(s.expr), check.kind(s.expr.ty)) or "nil"
      body = fmt("ctx.shows[#ctx.shows + 1] = { %q, %s }", s.label, v)
    elseif s.k == "alert" then
      body = fmt("ctx.alerts[#ctx.alerts + 1] = { %q, %q }", s.level, s.label)
    end
    if s.guard then
      emit(fmt("%sif %s then %s end", indent, g(s.guard), body))
    else
      emit(indent .. body)
    end
    checkpoint(indent)
  end

  for _, s in ipairs(ast.stmts) do
    if s.k ~= "input" and s.k ~= "const" and s.k ~= "let" and s.k ~= "mem" then action(s, "  ") end
  end

  -- Commit: every mem cell's new value, computed from the snapshot.
  for _, d in ipairs(info.mems) do
    local u = info.updates[d.name]
    if u and u.assign > 0 then
      emit(fmt("  st[%q] = N_%s", d.name, d.name))
    elseif u and u.delta > 0 then
      emit(fmt("  st[%q] = R.commit_delta(ctx, M_%s, D_%s)", d.name, d.name, d.name))
    else
      emit(fmt("  st[%q] = M_%s", d.name, d.name))
    end
  end
  emit("  ctx.out_red, ctx.out_green = OR, OG")
  emit("  return true")
  emit("end")
  return table.concat(lines, "\n")
end

return M
