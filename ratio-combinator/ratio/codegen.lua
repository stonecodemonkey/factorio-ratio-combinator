-- Ratio code generator: checked syntax tree -> Lua source (spec 3.5).
-- The generated chunk sees one global, R (ratio/runtime.lua). Running the chunk
-- computes the consts and returns the per-tick program function and the
-- every-block periods (in ticks).
--
-- Temporal state (spec 9.4): call site i reads ctx.hid[i] (last committed run)
-- and writes ctx.nhid[i]; program.lua keeps the writes only if the run commits.
-- Every blocks (spec 9.5): NB[b] exists when block b fires this run, HB[b] is
-- what it held from its last firing.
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
local TEMPORAL = {
  prev = true, delta = true, rose = true, fell = true, changed = true, since = true, held = true,
  pulse = true, latch = true, rate = true, smooth = true, integral = true,
  max_over = true, min_over = true, avg_over = true,
}
local GAME = {
  recipe = true, machine = true, machines = true, inputs_for = true, output_of = true, rockets_for = true,
  stacks = true, made = true, used = true, quality_odds = true, recycle = true, self_recycles = true,
  spoiling = true,
}
local SIGNAL_PROP = { quality = "R.squal", base = "R.sbase", stack = "R.sstack", per_rocket = "R.sper_rocket", spoil_time = "R.sspoil", kind = "R.skind" }

function M.generate(ast, info)
  local lines = {}
  local out = lines -- where emit() writes; swapped while building action blocks
  local function emit(s) out[#out + 1] = s end
  local acc = { n = 0 } -- static (scalar) op count of the code being generated
  local function op1() acc.n = acc.n + 1 end
  -- While generating actions, temporal calls are moved into this list so they
  -- run whatever the guards around them (spec 13.2 rule 8). nil: generate inline.
  local hoist = nil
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

  local function gen_temporal(n)
    local name, a, i = n.name, n.args, n.site
    if name == "prev" then return fmt("R.prev(ctx, %d, %s)", i, g(a[1])) end
    if name == "delta" then return fmt("R.delta(ctx, %d, %s)", i, num_of(a[1])) end
    if name == "rose" or name == "fell" or name == "changed" or name == "since" then
      return fmt("R.%s(ctx, %d, %s)", name, i, g(a[1]))
    end
    if name == "held" then return fmt("R.held(ctx, %d, %s, %s)", i, g(a[1]), num_of(a[2])) end
    if name == "pulse" then return fmt("R.pulse(ctx, %d, %s)", i, num_of(a[1])) end
    if name == "latch" then return fmt("R.latch(ctx, %d, %s, %s)", i, g(a[1]), g(a[2])) end
    if name == "max_over" or name == "min_over" or name == "avg_over" then
      return fmt("R.%s(ctx, %d, %s, WW_%d)", name, i, g(a[1]), n.window_index)
    end
    if name == "integral" then
      local first = n.every_index and ("EP_" .. n.every_index) or "1"
      local x = a[1].ty.t == "bundle" and g(a[1]) or num_of(a[1])
      return fmt("R.integral(ctx, %d, %s, %s, %s, %s, %s)", i, x, n.rate and "true" or "false",
        a[2] and num_of(a[2]) or "nil", a[3] and num_of(a[3]) or "nil", first)
    end
    -- rate, smooth
    return fmt("R.%s(ctx, %d, %s, %s)", name, i, num_of(a[1]), num_of(a[2]))
  end

  local GAME_GEN -- gen_game, defined below
  local function gen_call(n)
    local name, a = n.name, n.args
    if GAME[name] then return GAME_GEN(n) end
    if TEMPORAL[name] then
      local code = gen_temporal(n)
      if hoist then
        hoist[#hoist + 1] = fmt("T[%d] = %s", n.site, code)
        return fmt("T[%d]", n.site)
      end
      return code
    end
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
    if name == "signal_of" then
      return fmt("R.signal_of(%s, %q, %s)", n.sigkind and fmt("%q", n.sigkind) or "nil", n.prefix, num_of(a[2]))
    end
    if name == "with_quality" then return fmt("R.withq(%s, %s)", g(a[1]), g(a[2])) end
    if name == "rank" then return fmt("R.rank(%s)", g(a[1])) end
    if name == "level" then return fmt("R.level(%s)", g(a[1])) end
    if name == "next" then return fmt("R.nextq(%s)", g(a[1])) end
    if name == "quality" then return fmt("%q", n.qname) end
    error("codegen: no generator for function " .. name)
  end

  -- Game data (spec 7.2-7.5); these count their own ops.
  local function gen_game(n)
    local name, a, named = n.name, n.args, n.named
    local function opt(key, default)
      if named[key] then return num_of(named[key]) end
      return default
    end
    if name == "recipe" or name == "machine" then return fmt("R.%s(%s)", name, g(a[1])) end
    if name == "machines" then
      return fmt("R.machines(ctx, %s, %s, %s, %s, %s)", g(a[1]), num_of(a[2]), g(a[3]), opt("speed", "0"), opt("prod", "0"))
    end
    if name == "inputs_for" then return fmt("R.inputs_for(ctx, %s, %s)", g(a[1]), num_of(a[2])) end
    if name == "output_of" then
      return fmt("R.output_of(ctx, %s, %s, %s, %s, %s)", g(a[1]), num_of(a[2]), g(a[3]), opt("speed", "0"), opt("prod", "0"))
    end
    if name == "recycle" or name == "self_recycles" then return fmt("R.%s(ctx, %s)", name, g(a[1])) end
    if name == "rockets_for" or name == "stacks" then return fmt("R.%s(ctx, %s)", name, g(a[1])) end
    if name == "made" then return fmt("R.flow(ctx, %s, \"input\")", g(a[1])) end
    if name == "used" then return fmt("R.flow(ctx, %s, \"output\")", g(a[1])) end
    if name == "spoiling" then return fmt("R.spoiling(ctx, %s)", num_of(a[1])) end
    if name == "quality_odds" then
      return fmt("R.quality_odds(ctx, %s, %s)", num_of(a[1]), named.from and g(named.from) or '"normal"')
    end
  end
  GAME_GEN = gen_game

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
      if n.kindlit then return fmt("%q", n.kindlit) end
      if n.global == "best_quality" then return "R.best_quality(ctx)" end
      if n.global == "here" then return "R.here(ctx)" end
      if n.global then return "ctx.tick" end
      local d = n.decl
      if d.k == "input" then return "P_" .. d.port end
      return PREFIX[d.k] .. d.name
    end
    if k == "call" then return gen_call(n) end
    -- Spec 19.2.5: a function's body, with its bound arguments and lets computed
    -- once each, in a small Lua function of its own.
    if k == "local" then return "V" .. n.entry.id end
    if k == "fncall" then
      if #n.binds == 0 and #n.lets == 0 then return g(n.body) end
      local names, vals, lets = {}, {}, {}
      for i, e in ipairs(n.binds) do
        names[i] = "V" .. e.id
        vals[i] = g(e.val)
      end
      for _, e in ipairs(n.lets) do lets[#lets + 1] = fmt("local V%d = %s; ", e.id, g(e.val)) end
      return fmt("(function(%s) %sreturn %s end)(%s)", table.concat(names, ", "), table.concat(lets), g(n.body), table.concat(vals, ", "))
    end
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
        -- No short-circuit when the right side has a temporal call (spec 6.5).
        if n.b.has_t then return fmt("R.%s(%s, %s)", op == "and" and "land" or "lor", g(n.a), g(n.b)) end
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
      if n.group then return fmt("R.trains(ctx, %q, %q)", n.name, n.group) end
      if n.record then return fmt("R.%s(ctx, %q)", n.record, n.name) end
      local t = n.a.ty.t
      if t == "recipe" then return fmt("R.rfield(%s, %q)", g(n.a), n.name) end
      if t == "machine" then return fmt("R.mfield(%s, %q)", g(n.a), n.name) end
      return fmt("%s(%s)", SIGNAL_PROP[n.name], g(n.a))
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

  -- Consts and every periods: computed once, when the chunk is loaded.
  emit("local ctx = { ops = 0, budget = 1e308, tick = 0, warn = false }")
  for _, d in ipairs(info.consts) do
    emit(fmt("local K_%s = %s", d.name, g(d.expr)))
  end
  local periods = {}
  for b, s in ipairs(info.everys) do
    emit(fmt("local EP_%d = %s", b, g(s.period)))
    periods[b] = "EP_" .. b
  end
  -- Windows of max_over, min_over and avg_over (spec 19.6): constants, like periods.
  local windows = {}
  for k, n in ipairs(info.windows) do
    emit(fmt("local WW_%d = %s", k, g(n.args[2])))
    windows[k] = "WW_" .. k
  end

  emit("return function(ctx)")
  emit("  local st = ctx.state")
  emit("  local P_red, P_green = ctx.red, ctx.green")
  if info.ports.both then emit("  local P_both = R.bop(ctx, \"+\", P_red, P_green)") end
  if info.sites > 0 then emit("  local T = {}") end

  -- Which every blocks fire this run.
  if #info.everys > 0 then
    emit("  local HB, NB = ctx.held, ctx.nheld")
    for b in ipairs(info.everys) do
      emit(fmt("  if R.fire(ctx, %d, EP_%d) then NB[%d] = R.new_held(ctx) end", b, b, b))
    end
  end

  -- Snapshot of mem cells; a missing cell gets its starting value.
  for _, d in ipairs(info.mems) do
    acc = { n = 0 }
    emit(fmt("  local M_%s = st[%q]", d.name, d.name))
    emit(fmt("  if M_%s == nil then M_%s = %s end", d.name, d.name, g(d.expr)))
  end

  -- Lets, in dependency order. A let in an every block is computed when the
  -- block fires and held otherwise.
  for _, d in ipairs(info.lets) do
    acc = { n = 0 }
    if d.every then
      local b = d.every.index
      emit(fmt("  local L_%s", d.name))
      emit(fmt("  if NB[%d] then", b))
      emit(fmt("    L_%s = %s", d.name, g(d.expr)))
      emit(fmt("    NB[%d].lets[%q] = L_%s", b, d.name, d.name))
      emit("  else")
      emit(fmt("    L_%s = HB[%d].lets[%q]", d.name, b, d.name))
      emit("  end")
    else
      emit(fmt("  local L_%s = %s", d.name, g(d.expr)))
    end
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

  local TOP = { red = "OR", green = "OG", shows = "ctx.shows", alerts = "ctx.alerts" }

  local action
  action = function(s, indent, tgt)
    acc = { n = 0 }
    if s.k == "when" then
      emit(indent .. "if " .. g(s.cond) .. " then")
      checkpoint(indent .. "  ")
      for _, b in ipairs(s.body) do action(b, indent .. "  ", tgt) end
      emit(indent .. "end")
      return
    end
    if s.k == "every" then
      local b = s.index
      local nb = fmt("NB[%d]", b)
      local inner = { red = nb .. ".red", green = nb .. ".green", shows = nb .. ".shows", alerts = nb .. ".alerts" }
      local saved_out, saved_hoist = out, hoist
      local body, body_hoist = {}, {}
      out, hoist = body, body_hoist
      for _, x in ipairs(s.body) do
        if x.k ~= "let" then action(x, indent .. "  ", inner) end
      end
      out, hoist = saved_out, saved_hoist
      emit(indent .. "if " .. nb .. " then")
      for _, h in ipairs(body_hoist) do emit(indent .. "  " .. h) end
      for _, l in ipairs(body) do emit(l) end
      emit(indent .. "end")
      emit(fmt("%sR.held_out(ctx, OR, OG, %s or HB[%d])", indent, nb, b))
      acc = { n = 0 }
      checkpoint(indent)
      return
    end
    local body
    if s.k == "out" then
      if s.sig then
        local key, v = fmt("%q", s.sig.key), num_of(s.expr)
        if s.colour == "red" then
          body = fmt("R.acc1(%s, %s, %s)", tgt.red, key, v)
        elseif s.colour == "green" then
          body = fmt("R.acc1(%s, %s, %s)", tgt.green, key, v)
        else
          body = fmt("do local v = %s; R.acc1(%s, %s, v); R.acc1(%s, %s, v) end", v, tgt.red, key, tgt.green, key)
        end
      else
        local v = g(s.expr)
        if s.colour == "red" then
          body = fmt("R.acc(ctx, %s, %s)", tgt.red, v)
        elseif s.colour == "green" then
          body = fmt("R.acc(ctx, %s, %s)", tgt.green, v)
        else
          body = fmt("do local v = %s; R.acc(ctx, %s, v); R.acc(ctx, %s, v) end", v, tgt.red, tgt.green)
        end
      end
    elseif s.k == "update" then
      if s.op == ":=" then
        body = fmt("N_%s = %s", s.name, g(s.expr))
      else
        body = fmt("D_%s = R.addd(ctx, D_%s, %s, %d)", s.name, s.name, num_of(s.expr), s.op == "+=" and 1 or -1)
      end
    elseif s.k == "show" then
      if s.parts then
        -- Spec 15: the filled-in text, no value column, and the template (the row's key).
        local pieces = {}
        for _, p in ipairs(s.parts) do
          if type(p) == "string" then
            pieces[#pieces + 1] = fmt("%q", p)
          else
            local e = s.exprs[p.n]
            pieces[#pieces + 1] = fmt("R.tshow(%s, %q)", g(e), check.kind(e.ty))
          end
        end
        body = fmt("%s[#%s + 1] = { %s, nil, %q }", tgt.shows, tgt.shows, table.concat(pieces, " .. "), s.label)
      else
        local v = s.expr and fmt("R.show(%s, %q)", g(s.expr), check.kind(s.expr.ty)) or "nil"
        body = fmt("%s[#%s + 1] = { %q, %s }", tgt.shows, tgt.shows, s.label, v)
      end
    elseif s.k == "alert" then
      body = fmt("%s[#%s + 1] = { %q, %q }", tgt.alerts, tgt.alerts, s.level, s.label)
    end
    if s.guard then
      emit(fmt("%sif %s then %s end", indent, g(s.guard), body))
    else
      emit(indent .. body)
    end
    checkpoint(indent)
  end

  -- Build the actions first, so the temporal calls they contain can be placed
  -- before all of them.
  local actions, top_hoist = {}, {}
  out, hoist = actions, top_hoist
  for _, s in ipairs(ast.stmts) do
    if s.k ~= "input" and s.k ~= "const" and s.k ~= "let" and s.k ~= "mem" then action(s, "  ", TOP) end
  end
  out, hoist = lines, nil
  for _, h in ipairs(top_hoist) do emit("  " .. h) end
  for _, l in ipairs(actions) do emit(l) end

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
  emit("end, { " .. table.concat(periods, ", ") .. " }, { " .. table.concat(windows, ", ") .. " }")
  return table.concat(lines, "\n")
end

return M
