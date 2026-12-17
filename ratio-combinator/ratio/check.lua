-- Ratio checker: names, types, units, cycles and static rules (spec 4, 6.5, 6.6).
-- Annotates the syntax tree for the code generator. Errors are raised as
-- { line, col, msg } tables; checking stops at the first one.
local TICKS = require("ratio/lexer").TICKS
local builtins = require("ratio/builtins")
local functions = require("ratio/functions")

local M = {}

local function fail(node, msg)
  error({ line = node.line, col = node.col, msg = msg }, 0)
end

local function num(dim) return { t = "num", dim = dim } end

-- Spec 15: a show label with {} or {1}, {2}, ... is a template. Returns nil for a plain
-- label (which is never changed, so labels written before templates keep their text), or
-- the parts: strings and { n = value number }, plus whether it used {} and {n}.
-- In a template, {{ and }} are a literal brace. Raises { msg } for a stray brace.
function M.template(label)
  if not (label:find("{}", 1, true) or label:find("{%d+}")) then return nil end
  local parts, buf, i, auto, numbered = {}, {}, 1, 0, false
  local function flush()
    if #buf > 0 then parts[#parts + 1] = table.concat(buf) end
    buf = {}
  end
  while i <= #label do
    local c = label:sub(i, i)
    if c == "{" and label:sub(i + 1, i + 1) == "{" then
      buf[#buf + 1] = "{"
      i = i + 2
    elseif c == "{" then
      local digits, after = label:match("^{(%d*)}()", i)
      if not after then
        error({ msg = "a '{' in this label starts a {} or {1} for a value; write {{ for a brace" }, 0)
      end
      flush()
      if digits == "" then
        auto = auto + 1
        parts[#parts + 1] = { n = auto }
      else
        numbered = true
        parts[#parts + 1] = { n = tonumber(digits) }
      end
      i = after
    elseif c == "}" and label:sub(i + 1, i + 1) == "}" then
      buf[#buf + 1] = "}"
      i = i + 2
    elseif c == "}" then
      error({ msg = "a '}' in this label closes a {} for a value; write }} for a brace" }, 0)
    else
      buf[#buf + 1] = c
      i = i + 1
    end
  end
  flush()
  return parts, auto > 0, numbered
end
local N, DUR = num("n"), num("t")
local BOOL, SIGNAL, QUAL = { t = "bool" }, { t = "signal" }, { t = "quality" }
local RECIPE, MACHINE, KIND = { t = "recipe" }, { t = "machine" }, { t = "kind" }
local OTHER_NAME = { recipe = "Recipe", machine = "Machine", kind = "Kind" }
local function bundle(el) return { t = "bundle", el = el } end
local EMPTY_EL = { t = "num", dim = "n", empty = true }

local DIM_NAME = { n = "Number", t = "Duration", r = "Rate" }

local function tname(ty)
  if ty.t == "num" then return DIM_NAME[ty.dim] end
  if ty.t == "bool" then return "Bool" end
  if ty.t == "signal" then return "Signal" end
  if ty.t == "quality" then return "Quality" end
  if ty.t == "bundle" then
    return "Bundle of " .. (ty.el.t == "bool" and "Bools" or (DIM_NAME[ty.el.dim] .. "s"))
  end
  return OTHER_NAME[ty.t] or ty.t
end
M.tname = tname

-- Short type names used by `show` formatting.
function M.kind(ty)
  if ty.t == "num" then return DIM_NAME[ty.dim] end
  if ty.t == "bool" then return "Bool" end
  if ty.t == "signal" then return "Signal" end
  if ty.t == "quality" then return "Quality" end
  if OTHER_NAME[ty.t] then return OTHER_NAME[ty.t] end
  return "Bundle"
end

local function el_of(ty) if ty.t == "bundle" then return ty.el end return ty end
local function numlike(ty) return ty.t == "num" or ty.t == "bool" end
local function numdim(ty) if ty.t == "bool" then return "n" end return ty.dim end
local function plain(el) if el.empty or el.t == "bool" then return N end return el end
local function as_num(ty)
  if ty.t == "bool" then return N end
  if ty.t == "bundle" then return bundle(plain(ty.el)) end
  return ty
end
local function shape(ty, el) if ty.t == "bundle" then return bundle(el) end return el end

-- Built-ins that belong to later milestones come from the catalogue.
local function later(kind, name) return builtins.later(kind, name) end
local GLOBALS = { tick = N, now = DUR, best_quality = QUAL, here = SIGNAL }
local RECORDS = {
  silo = { exists = BOOL, ready = BOOL },
  logistics = { exists = BOOL, contents = bundle(N), robots = N, idle_robots = N },
  platform = { exists = BOOL, at = SIGNAL, destination = SIGNAL, moving = BOOL, progress = N, speed = num("r") },
  daylight = { darkness = N, night = BOOL, solar = N, until_dusk = DUR, until_dawn = DUR, day_length = DUR },
  wagon = {
    exists = BOOL, contents = bundle(N), free = N, size = N, fluid = BOOL, place = N, cars = N, at_station = BOOL,
  },
  trains = {
    count = N, moving = N, at_signal = N, no_path = N, full = N, no_schedule = N, manual = N,
    stuck = N, longest_stuck = DUR, arrivals = num("r"),
  },
}
-- Fields of Recipe and Machine values, and properties of a Signal (spec 7.3, 4.3).
local FIELDS = {
  recipe = { ingredients = bundle(N), products = bundle(N), time = DUR },
  machine = { speed = N, slots = N, base_prod = N },
}
local SIGNAL_PROPS = { quality = QUAL, base = SIGNAL, stack = N, per_rocket = N, spoil_time = DUR, kind = KIND }
-- The kinds a signal_of prefix may start with, as in "fluid:" (spec 19.5): the resolver's words.
local KIND_PREFIX = {
  item = "item", fluid = "fluid", virtual = "virtual", recipe = "recipe", entity = "entity",
  location = "location", asteroid = "asteroid", quality = "quality",
}
-- The words sig.kind is compared with, and the SignalID type each stands for.
local KIND_WORDS = {
  item = "item", fluid = "fluid", virtual = "virtual", recipe = "recipe", entity = "entity",
  location = "space-location", asteroid = "asteroid-chunk", quality = "quality",
}
M.KIND_WORDS = KIND_WORDS
-- Named arguments some functions take, and their types.
local NAMED = {
  machines = { speed = N, prod = N },
  output_of = { speed = N, prod = N },
  quality_odds = { from = QUAL },
}

local function arith_dim(op, a, b)
  if op == "+" or op == "-" then return a == b and a or nil end
  if op == "*" then
    if a == "n" then return b end
    if b == "n" then return a end
    if (a == "r" and b == "t") or (a == "t" and b == "r") then return "n" end
    return nil
  end
  if op == "/" then
    if b == "n" then return a end
    if a == b then return "n" end
    if a == "n" and b == "t" then return "r" end
    if a == "n" and b == "r" then return "t" end
    return nil
  end
  if op == "%" then
    if b == "n" or a == b then return a end
    return nil
  end
  if op == "^" then
    if a == "n" and b == "n" then return "n" end
    return nil
  end
end

local VERB = { ["+"] = "add", ["-"] = "subtract", ["*"] = "multiply", ["/"] = "divide", ["%"] = "take the remainder of", ["^"] = "raise" }

local function emit_msg(el)
  if el.dim == "r" then return "cannot emit a Rate. Convert it first, for example: x in /min" end
  return "cannot emit a Duration. Convert it first, for example: x in s"
end

---------------------------------------------------------------------------
-- Built-in functions. Each takes (node, arg_types, env) and returns a type.
---------------------------------------------------------------------------
local function nargs(node, tys, lo, hi)
  hi = hi or lo
  if #tys < lo or #tys > hi then
    local want = lo == hi and tostring(lo) or (lo .. " to " .. hi)
    fail(node, "'" .. node.name .. "' takes " .. want .. " argument" .. (hi == 1 and "" or "s") .. ", not " .. #tys)
  end
end
local function want_numeric(node, tys, i)
  if not numlike(el_of(tys[i])) then
    fail(node.args[i], "'" .. node.name .. "' needs a number or a Bundle here, not a " .. tname(tys[i]))
  end
end
local function want_scalar(node, tys, i, dim)
  local ty = tys[i]
  if ty.t == "bundle" or not numlike(ty) then
    fail(node.args[i], "'" .. node.name .. "' needs a single number here, not a " .. tname(ty))
  end
  if dim and numdim(ty) ~= dim then
    fail(node.args[i], "'" .. node.name .. "' needs a " .. DIM_NAME[dim] .. " here, not a " .. tname(ty))
  end
end
local function want_bundle(node, tys, i)
  if tys[i].t ~= "bundle" then
    fail(node.args[i], "'" .. node.name .. "' needs a Bundle here, not a " .. tname(tys[i]))
  end
end
local function want_type(node, tys, i, t)
  if tys[i].t ~= t.t then
    fail(node.args[i], "'" .. node.name .. "' needs a " .. tname(t) .. " here, not a " .. tname(tys[i]))
  end
end

local B = {}
local function elementwise1(node, tys)
  nargs(node, tys, 1)
  want_numeric(node, tys, 1)
  return as_num(tys[1])
end
B.abs, B.floor, B.ceil, B.round = elementwise1, elementwise1, elementwise1, elementwise1
B.sign = function(node, tys)
  nargs(node, tys, 1)
  want_numeric(node, tys, 1)
  return shape(tys[1], N)
end
B.sqrt = function(node, tys)
  nargs(node, tys, 1)
  want_numeric(node, tys, 1)
  if numdim(el_of(tys[1])) ~= "n" then fail(node.args[1], "'sqrt' needs a plain Number") end
  return as_num(tys[1])
end
local function minmax(node, tys)
  if #tys == 0 then fail(node, "'" .. node.name .. "' needs at least one argument") end
  if #tys == 1 then
    if tys[1].t ~= "bundle" then
      fail(node, "'" .. node.name .. "' of a single value needs a Bundle; give two or more numbers to compare them")
    end
    node.mode = "agg"
    return plain(tys[1].el)
  end
  local dim, any_bundle
  for i, ty in ipairs(tys) do
    want_numeric(node, tys, i)
    local d = numdim(el_of(ty))
    if dim and d ~= dim then fail(node.args[i], "all arguments of '" .. node.name .. "' must have the same unit") end
    dim = dim or d
    any_bundle = any_bundle or ty.t == "bundle"
  end
  node.mode = any_bundle and "elem" or "scalar"
  if any_bundle then return bundle(num(dim)) end
  return num(dim)
end
B.min, B.max = minmax, minmax
B.clamp = function(node, tys)
  nargs(node, tys, 3)
  want_numeric(node, tys, 1)
  local d = numdim(el_of(tys[1]))
  want_scalar(node, tys, 2, d)
  want_scalar(node, tys, 3, d)
  return as_num(tys[1])
end
B.random = function(node, tys, env)
  nargs(node, tys, 1)
  want_scalar(node, tys, 1, "n")
  env.info.uses_random = true
  return N
end
local function bits(node, tys)
  nargs(node, tys, 2)
  for i = 1, 2 do
    want_numeric(node, tys, i)
    if numdim(el_of(tys[i])) ~= "n" then fail(node.args[i], "bitwise functions need plain Numbers") end
  end
  if tys[1].t == "bundle" or tys[2].t == "bundle" then return bundle(N) end
  return N
end
B.bit_and, B.bit_or, B.bit_xor = bits, bits, bits
B.shift = function(node, tys)
  nargs(node, tys, 2)
  want_numeric(node, tys, 1)
  if numdim(el_of(tys[1])) ~= "n" then fail(node.args[1], "'shift' needs a plain Number") end
  want_scalar(node, tys, 2, "n")
  return shape(tys[1], N)
end
local function agg_value(node, tys)
  nargs(node, tys, 1)
  want_bundle(node, tys, 1)
  return plain(tys[1].el)
end
B.sum, B.avg = agg_value, agg_value
B.count = function(node, tys) nargs(node, tys, 1); want_bundle(node, tys, 1); return N end
local function arg_pick(node, tys) nargs(node, tys, 1); want_bundle(node, tys, 1); return SIGNAL end
B.argmin, B.argmax = arg_pick, arg_pick
local function topk(node, tys)
  nargs(node, tys, 2)
  want_bundle(node, tys, 1)
  want_scalar(node, tys, 2, "n")
  return tys[1]
end
B.top, B.bottom = topk, topk
local function anyall(node, tys) nargs(node, tys, 1); want_bundle(node, tys, 1); return BOOL end
B.any, B.all = anyall, anyall
B.with_quality = function(node, tys)
  nargs(node, tys, 2)
  want_type(node, tys, 1, SIGNAL)
  want_type(node, tys, 2, QUAL)
  return SIGNAL
end
local function of_quality(result)
  return function(node, tys)
    nargs(node, tys, 1)
    want_type(node, tys, 1, QUAL)
    return result
  end
end
B.rank, B.level, B.next = of_quality(N), of_quality(N), of_quality(QUAL)

-- Game data (spec 7.2-7.5). A signal literal is checked against the prototypes
-- now; a signal computed at runtime that names no recipe or machine gives an
-- empty one.
B.recipe = function(node, tys, env)
  nargs(node, tys, 1)
  want_type(node, tys, 1, SIGNAL)
  local a = node.args[1]
  if a.k == "sig" and not env.res.recipe_of(a.key) then fail(a, "there is no recipe called '" .. a.name .. "'") end
  return RECIPE
end
B.machine = function(node, tys, env)
  nargs(node, tys, 1)
  want_type(node, tys, 1, SIGNAL)
  local a = node.args[1]
  if a.k == "sig" and not env.res.machine_of(a.key) then fail(a, "'" .. a.name .. "' is not a crafting machine") end
  return MACHINE
end
B.machines = function(node, tys)
  nargs(node, tys, 3)
  want_type(node, tys, 1, RECIPE)
  want_scalar(node, tys, 2, "r")
  want_type(node, tys, 3, MACHINE)
  return N
end
B.inputs_for = function(node, tys)
  nargs(node, tys, 2)
  want_type(node, tys, 1, RECIPE)
  want_scalar(node, tys, 2, "r")
  return bundle(num("r"))
end
B.output_of = function(node, tys)
  nargs(node, tys, 3)
  want_type(node, tys, 1, RECIPE)
  want_scalar(node, tys, 2, "n")
  want_type(node, tys, 3, MACHINE)
  return bundle(num("r"))
end
local function counts(node, tys)
  nargs(node, tys, 1)
  want_bundle(node, tys, 1)
  if numdim(el_of(tys[1])) ~= "n" then fail(node.args[1], "'" .. node.name .. "' needs a Bundle of counts, not a " .. tname(tys[1])) end
end
B.rockets_for = function(node, tys) counts(node, tys); return N end
B.stacks = function(node, tys) counts(node, tys); return bundle(N) end
local function flow(node, tys, env)
  counts(node, tys)
  env.info.uses_flow = true
  return bundle(num("r"))
end
B.made, B.used = flow, flow
-- Spec 17: items in the wired chests' stacks that spoil within d.
B.spoiling = function(node, tys, env)
  nargs(node, tys, 1)
  want_scalar(node, tys, 1, "t")
  env.info.uses_spoiling = true
  return bundle(N)
end
-- Recycling (spec 7.6): the item's <name>-recycling recipe.
local function recyclable(node, tys, env)
  nargs(node, tys, 1)
  want_type(node, tys, 1, SIGNAL)
  local a = node.args[1]
  if a.k == "sig" and not env.res.recycling(a.key) then fail(a, "'" .. a.name .. "' has no recycling recipe") end
end
B.recycle = function(node, tys, env) recyclable(node, tys, env); return bundle(N) end
B.self_recycles = function(node, tys, env) recyclable(node, tys, env); return BOOL end
B.quality_odds = function(node, tys)
  nargs(node, tys, 1)
  want_scalar(node, tys, 1, "n")
  return bundle(N)
end

-- Built-ins whose arguments are not ordinary values.
local RAW = {}
RAW.quality = function(node, env)
  local a = node.args[1]
  if #node.args ~= 1 or a.k ~= "sig" or (a.kind and a.kind ~= "quality") or a.quality then
    fail(node, "write quality(#name), for example quality(#legendary)")
  end
  if not env.res.quality_exists(a.name) then fail(a, "unknown quality '" .. a.name .. "'") end
  node.qname = a.name
  return QUAL
end

-- signal_of (spec 19.5) is checked in check_inner, which types its number argument;
-- listed here so the catalogue test and the editor know it is implemented.
RAW.signal_of = function(node) fail(node, "internal: signal_of is checked in check_inner") end

-- Temporal built-ins (spec 9.3, 9.4, 7.4). Each call site keeps its own hidden
-- state, so these are checked with the call-site rules in check_inner.
local T = {}
local function want_bool(node, tys, i)
  if tys[i].t ~= "bool" then
    fail(node.args[i], "'" .. node.name .. "' needs a single Bool here (a condition such as x > 5), not a " .. tname(tys[i]))
  end
end
T.prev = function(node, tys) nargs(node, tys, 1); return tys[1] end
T.delta = function(node, tys)
  nargs(node, tys, 1)
  want_numeric(node, tys, 1)
  return as_num(tys[1])
end
local function edge(node, tys) nargs(node, tys, 1); want_bool(node, tys, 1); return BOOL end
T.rose, T.fell = edge, edge
T.changed = function(node, tys) nargs(node, tys, 1); return BOOL end
T.since = function(node, tys) nargs(node, tys, 1); want_bool(node, tys, 1); return DUR end
T.held = function(node, tys)
  nargs(node, tys, 2)
  want_bool(node, tys, 1)
  want_scalar(node, tys, 2, "t")
  return BOOL
end
T.pulse = function(node, tys) nargs(node, tys, 1); want_scalar(node, tys, 1, "t"); return BOOL end
T.latch = function(node, tys)
  nargs(node, tys, 2)
  want_bool(node, tys, 1)
  want_bool(node, tys, 2)
  return BOOL
end
T.rate = function(node, tys)
  nargs(node, tys, 2)
  want_numeric(node, tys, 1)
  if numdim(el_of(tys[1])) ~= "n" then
    fail(node.args[1], "'rate' measures how fast a count changes, so it needs a Number or a Bundle of Numbers, not a " .. tname(tys[1]))
  end
  want_scalar(node, tys, 2, "t")
  return shape(tys[1], num("r"))
end
T.smooth = function(node, tys)
  nargs(node, tys, 2)
  want_numeric(node, tys, 1)
  want_scalar(node, tys, 2, "t")
  return as_num(tys[1])
end
-- Spec 19.3: the running total of x over time, optionally kept between lo and hi.
T.integral = function(node, tys)
  nargs(node, tys, 1, 3)
  if #tys == 2 then fail(node, "'integral' takes 1 argument, or 3 with limits: integral(x, lo, hi)") end
  want_numeric(node, tys, 1)
  local d = numdim(el_of(tys[1]))
  if d == "t" then
    fail(node.args[1], "'integral' adds up a Number or a Rate over time, not a " .. tname(tys[1]))
  end
  node.rate = d == "r"
  if #tys == 3 then
    want_scalar(node, tys, 2, "n")
    want_scalar(node, tys, 3, "n")
  end
  return shape(tys[1], N)
end
-- Spec 19.6: the largest, smallest and average of one value over a sliding window.
local function window_stat(node, tys)
  nargs(node, tys, 2)
  if tys[1].t ~= "num" then
    fail(node.args[1], "'" .. node.name .. "' needs a single Number, Duration or Rate here, not a " .. tname(tys[1])
      .. (tys[1].t == "bundle" and "; take one value first, such as sum(b) or b[#item]" or ""))
  end
  want_scalar(node, tys, 2, "t")
  return tys[1]
end
T.max_over, T.min_over, T.avg_over = window_stat, window_stat, window_stat
local WINDOW = { max_over = true, min_over = true, avg_over = true }
-- Edge detectors can miss a short pulse when they only run once per every-block sample.
local EDGE = { rose = true, fell = true, changed = true }
M.MAX_SITES = 64

-- Built-ins added after 1.0 that a program may still use as its own name, so
-- scripts written before them keep compiling. The program's name wins, and
-- the built-in is unavailable in that program.
local SHADOWABLE = {
  trains = true, spoiling = true, wagon = true, integral = true, signal_of = true,
  max_over = true, min_over = true, avg_over = true, daylight = true,
}

-- Built-ins a function body may not call (spec 19.2.2): they read the game or the clock.
local IMPURE = { random = true, made = true, used = true, spoiling = true }

local function is_builtin_name(name)
  return B[name] or RAW[name] or T[name] or GLOBALS[name] or RECORDS[name]
    or builtins.by_kind.fn[name] or builtins.by_kind.global[name]
end

-- Names the checker implements, for the catalogue consistency test.
function M.implemented(kind, name)
  if kind == "fn" then return (B[name] or RAW[name] or T[name]) ~= nil end
  if kind == "global" then return (GLOBALS[name] or RECORDS[name]) ~= nil end
  if kind == "prop" then return SIGNAL_PROPS[name] ~= nil end
  return false
end

-- Every function the checker implements, sorted.
function M.function_names()
  local names = {}
  for _, t in ipairs({ B, RAW, T }) do
    for name in pairs(t) do names[#names + 1] = name end
  end
  table.sort(names)
  return names
end

---------------------------------------------------------------------------
-- The checker
---------------------------------------------------------------------------
-- The message for an out line on a billboard (spec 14.3).
M.BOARD_OUT = "A billboard has no output wires. Remove the out line, or use a Ratio combinator to send signals."

-- opts.board: the program runs on a billboard, which refuses out (spec 14.3).
function M.check(ast, res, opts)
  opts = opts or {}
  local info = {
    lets = {}, consts = {}, mems = {}, mem_sigs = {}, ports = {}, updates = {}, uses_random = false, est = 0,
    sites = 0, everys = {}, windows = {}, warnings = {}, uses_silo = false, uses_logistics = false, uses_trains = false, uses_spoiling = false, uses_wagon = false, uses_daylight = false,
    trains_all = false, train_groups = {},
    -- How each wire is read (milestone 7): port_keys[port] = { key = true } for
    -- uses of the form port[#literal], port_full[port] for any other use.
    port_keys = {}, port_full = {}, port_outside_every = false,
    -- How logistics.contents is read: logistics_keys = { key = true } for uses of
    -- the form logistics.contents[#literal], logistics_full for any other use.
    logistics_keys = {}, logistics_full = false,
  }
  local env = { info = info, res = res }
  -- Set while checking the Bundle of an index `x[#literal]`: the literal's key.
  local index_key
  -- Set while checking `let c = logistics.contents`: the let's own uses decide how the
  -- network is read, so c[#literal] alone still reads only the named items.
  local alias_def = false
  local function use_port(port, scope)
    info.ports[port] = true
    if index_key then
      info.port_keys[port] = info.port_keys[port] or {}
      info.port_keys[port][index_key] = true
    else
      info.port_full[port] = true
    end
    if not scope.every then info.port_outside_every = true end
  end
  local decls, ndecls = {}, 0
  local busy = {}
  local mult = 1
  local ex

  -- Literals, consts and arithmetic on them: values known before the program runs.
  local function is_constant(n)
    if n.k == "num" then return true end
    if n.k == "name" then
      local d = decls[n.name]
      return d ~= nil and d.k == "const"
    end
    if n.k == "bin" then return is_constant(n.a) and is_constant(n.b) end
    if n.k == "un" or n.k == "conv" then return is_constant(n.a) end
    -- Spec 19.2.4: a function's value is constant when its expansion is.
    if n.k == "local" then return is_constant(n.entry.val) end
    if n.k == "fncall" then return is_constant(n.body) end
    return false
  end

  local function unify(a, b, node, what)
    if a.t == "bundle" and b.t == "bundle" then
      if a.el.empty then return b end
      if b.el.empty then return a end
      if a.el.t == "bool" and b.el.t == "bool" then return a end
      if numdim(a.el) ~= numdim(b.el) then fail(node, what .. ": " .. tname(a) .. " and " .. tname(b) .. " do not match") end
      return bundle(plain(a.el))
    end
    if a.t ~= b.t or (a.t == "num" and a.dim ~= b.dim) then
      fail(node, what .. ": " .. tname(a) .. " and " .. tname(b) .. " do not match")
    end
    return a
  end

  -- Node kinds that only name a value: no ops of their own.
  local FREE = { num = true, bool = true, none = true, sig = true, qual = true, it = true, sigvar = true, port = true, name = true,
    ["local"] = true, fncall = true }

  local function decl_type(name, ref)
    local d = decls[name]
    if d.k == "input" then return bundle(N) end
    if d.ty then return d.ty end
    if busy[name] then
      fail(ref, "'" .. name .. "' depends on itself; a let cannot refer to itself, directly or through other lets")
    end
    busy[name] = true
    local saved, saved_est = mult, info.est
    mult = 1
    local saved_alias = alias_def
    alias_def = d.logistics_alias or false
    local ok_ty, ty = pcall(ex, d.expr, { const = d.k ~= "let", what = d.k, every = d.every })
    alias_def = saved_alias
    if not ok_ty then error(ty, 0) end
    mult = saved
    -- A const or a mem's starting value is computed once, not every tick.
    if d.k ~= "let" then info.est = saved_est end
    if d.k == "mem" and ty.t == "bundle" and ty.el.empty then ty = bundle(N) end
    if d.k == "mem" and (ty.t == "bundle" and ty.el.t == "bool") then ty = bundle(N) end
    if d.k == "mem" and OTHER_NAME[ty.t] then
      fail(d, "a mem cell cannot hold a " .. tname(ty) .. "; keep the Signal in the mem and look it up in a let")
    end
    d.ty = ty
    busy[name] = nil
    if d.k == "let" then info.lets[#info.lets + 1] = d
    elseif d.k == "const" then info.consts[#info.consts + 1] = d
    else info.mems[#info.mems + 1] = d end
    return ty
  end

  local function cmp_type(n, op, ta, tb)
    if ta.t == "bundle" or tb.t == "bundle" then
      local ea, eb = el_of(ta), el_of(tb)
      if not (numlike(ea) and numlike(eb)) then
        fail(n, "cannot compare a " .. tname(ta) .. " with a " .. tname(tb))
      end
      if numdim(ea) ~= numdim(eb) then
        fail(n, "cannot compare a " .. tname(ta) .. " with a " .. tname(tb) .. ": the units differ")
      end
      n.bundle = true
      return bundle(BOOL)
    end
    if ta.t ~= tb.t then fail(n, "cannot compare a " .. tname(ta) .. " with a " .. tname(tb)) end
    if ta.t == "num" then
      if ta.dim ~= tb.dim then fail(n, "cannot compare a " .. tname(ta) .. " with a " .. tname(tb) .. ": the units differ") end
      return BOOL, "num"
    end
    if ta.t == "quality" then return BOOL, "quality" end
    if ta.t == "signal" or ta.t == "bool" or ta.t == "kind" then
      if op ~= "==" and op ~= "!=" then fail(n, tname(ta) .. " values can only be compared with == and !=") end
      return BOOL, "eq"
    end
    fail(n, "cannot compare " .. tname(ta) .. " values")
  end

  local function check_inner(n, scope)
    local k = n.k
    if k == "num" then return num(n.dim) end
    if k == "bool" then return BOOL end
    if k == "none" then return SIGNAL end
    if k == "sig" then
      local key, e = res.signal(n.kind, n.name, n.quality)
      if not key then fail(n, e) end
      n.key = key
      return SIGNAL
    end
    if k == "qual" then
      if not res.quality_exists(n.name) then fail(n, "the quality '" .. n.name .. "' does not exist in this game") end
      return QUAL
    end
    if k == "it" then
      if not scope.it then fail(n, "'it' can only be used inside where, each or by") end
      return scope.it
    end
    if k == "sigvar" then
      if not scope.sig then fail(n, "'sig' can only be used inside where, each or by") end
      return SIGNAL
    end
    if k == "port" then
      if scope.const then fail(n, "a const or a mem's starting value cannot read the wires") end
      use_port(n.port, scope)
      return bundle(N)
    end
    if k == "local" then return n.entry.ty end
    if k == "fncall" then
      -- Spec 19.2.5-19.2.6: the arguments bound once are checked where the call is;
      -- an error in the function's own text names both places.
      for _, e in ipairs(n.binds) do e.ty = ex(e.val, scope) end
      local ok, ty = pcall(function()
        for _, e in ipairs(n.lets) do e.ty = ex(e.val, scope) end
        return ex(n.body, scope)
      end)
      if not ok then
        local d = n.def
        if type(ty) == "table" and ty.msg and ty.line and ty.line >= d.line and ty.line <= d.last_line then
          ty.msg = "line " .. ty.line .. " in " .. d.name .. ", called on line " .. n.line .. ": " .. ty.msg
          ty.line, ty.col = n.line, n.col
        end
        error(ty, 0)
      end
      return ty
    end
    if k == "name" then
      local d = decls[n.name]
      if not d then
        if GLOBALS[n.name] then
          if scope.const then fail(n, "a const or a mem's starting value cannot use '" .. n.name .. "'") end
          n.global = n.name
          if n.name == "best_quality" then info.uses_best_quality = true end
          if n.name == "here" then info.uses_space = true end
          if n.name == "tick" or n.name == "now" then info.uses_time = true end
          return GLOBALS[n.name]
        end
        if later("global", n.name) then fail(n, "'" .. n.name .. "' arrives in milestone " .. later("global", n.name)) end
        if RECORDS[n.name] then
          local fields = {}
          for f in pairs(RECORDS[n.name]) do fields[#fields + 1] = n.name .. "." .. f end
          table.sort(fields)
          fail(n, "'" .. n.name .. "' is a record; read one of its fields: " .. table.concat(fields, ", "))
        end
        if B[n.name] or RAW[n.name] or T[n.name] or builtins.by_kind.fn[n.name] then
          fail(n, "'" .. n.name .. "' is a function; call it with ( )")
        end
        fail(n, "unknown name '" .. n.name .. "'")
      end
      if scope.const and d.k ~= "const" then
        fail(n, "a const or a mem's starting value can only use literals and other consts, not the " .. d.k .. " '" .. n.name .. "'")
      end
      if d.k == "input" then use_port(d.port, scope) end
      if d.logistics_alias then
        if index_key then info.logistics_keys[index_key] = true else info.logistics_full = true end
      end
      n.decl = d
      return decl_type(n.name, n)
    end
    if k == "call" then
      local name = n.name
      if decls[name] then fail(n, "'" .. name .. "' is a name in this program, not a function") end
      if name == "trains" then
        fail(n, "trains(\"group\") needs a field: trains(\"Ore\").stuck, .longest_stuck, .at_signal and so on")
      end
      if later("fn", name) then fail(n, "'" .. name .. "' arrives in milestone " .. later("fn", name)) end
      if T[name] then
        if scope.it then
          fail(n, "'" .. name .. "' cannot be used inside where, each or by: each call keeps its own history, so it cannot run once per signal. Compute it in a let first")
        end
        if scope.const then
          fail(n, "'" .. name .. "' cannot be used in a const, a mem's starting value or an every period: those are computed once, before the program runs")
        end
        if name == "latch" then
          if next(n.named) then
            if #n.args > 0 then fail(n, "write latch(on: a, off: b) or latch(a, b), not a mix") end
            for k in pairs(n.named) do
              if k ~= "on" and k ~= "off" then fail(n, "'latch' takes the named arguments on: and off:, not " .. k .. ":") end
            end
            if not (n.named.on and n.named.off) then fail(n, "'latch' needs both on: and off:") end
            n.args = { n.named.on, n.named.off }
            n.named = {}
          end
        elseif next(n.named) then
          fail(n, "'" .. name .. "' takes no named arguments")
        end
        local tys = {}
        for i, a in ipairs(n.args) do tys[i] = ex(a, scope) end
        local ty = T[name](n, tys)
        if name == "rate" and not is_constant(n.args[2]) then
          fail(n.args[2], "the window of 'rate' must be a constant Duration, such as 1min or a const")
        end
        if WINDOW[name] then
          if not is_constant(n.args[2]) then
            fail(n.args[2], "the window of '" .. name .. "' must be a constant Duration, such as 1h or a const")
          end
          -- Worked out once, like an every period; compiler.lua checks its range.
          info.windows[#info.windows + 1] = n
          n.window_index = #info.windows
        end
        info.sites = info.sites + 1
        if info.sites > M.MAX_SITES then
          fail(n, "a program can have at most " .. M.MAX_SITES .. " temporal calls (prev, rose, held, rate, ...)")
        end
        n.site = info.sites
        -- The every block it runs in: its first step is the block's period (integral).
        n.every_index = scope.every and scope.every.index or nil
        if scope.every and EDGE[name] then
          info.warnings[#info.warnings + 1] = {
            line = n.line, col = n.col,
            msg = "'" .. name .. "' inside an every block only looks once per sample, so changes between samples are missed",
          }
        end
        return ty
      end
      if name == "signal_of" then
        -- Spec 19.5: a prefix in quotes, written in the call, and a whole number.
        if next(n.named) then fail(n, "'signal_of' takes no named arguments") end
        if #n.args ~= 2 then fail(n, "'signal_of' takes 2 arguments, not " .. #n.args .. ": signal_of(\"signal-\", n)") end
        local p = n.args[1]
        if p.k ~= "str" then fail(p, "write the prefix in quotes, as in signal_of(\"signal-\", n)") end
        local kind, rest = p.v:match("^(%a+):(.*)$")
        if kind and KIND_PREFIX[kind] then
          n.sigkind, n.prefix = KIND_PREFIX[kind], rest
        else
          n.prefix = p.v
        end
        if n.prefix == "" then fail(p, "the prefix is empty: write the start of the signal's name, such as \"signal-\"") end
        local tn = ex(n.args[2], scope)
        if tn.t ~= "num" or tn.dim ~= "n" then
          fail(n.args[2], "'signal_of' needs a Number here, not a " .. tname(tn))
        end
        return SIGNAL
      end
      local allowed = NAMED[name]
      if next(n.named) and not allowed then fail(n, "'" .. name .. "' takes no named arguments") end
      if RAW[name] then return RAW[name](n, env) end
      local b = B[name]
      if not b then fail(n, "unknown function '" .. name .. "'") end
      local tys = {}
      for i, a in ipairs(n.args) do tys[i] = ex(a, scope) end
      local ty = b(n, tys, env)
      if allowed then
        for key, e in pairs(n.named) do
          local want = allowed[key]
          if not want then fail(e, "'" .. name .. "' has no argument called " .. key .. ":") end
          local got = ex(e, scope)
          if got.t ~= want.t or got.dim ~= want.dim then
            fail(e, "'" .. key .. ":' needs a " .. tname(want) .. ", not a " .. tname(got))
          end
        end
      end
      return ty
    end
    if k == "bundle" then
      local el
      for _, e in ipairs(n.entries) do
        local kt = ex(e.key, scope)
        if kt.t ~= "signal" then fail(e.key, "a bundle key must be a Signal, such as #iron-plate") end
        local vt = ex(e.val, scope)
        if vt.t ~= "num" and vt.t ~= "bool" then fail(e.val, "a bundle value must be a number, not a " .. tname(vt)) end
        local vel = plain(vt)
        if el and el.dim ~= vel.dim then fail(e.val, "all values in a bundle must have the same unit") end
        el = el or vel
      end
      return bundle(el or EMPTY_EL)
    end
    if k == "bin" then
      local op = n.op
      local ta, tb = ex(n.a, scope), ex(n.b, scope)
      if op == "and" or op == "or" then
        if ta.t == "bool" and tb.t == "bool" then return BOOL end
        if (ta.t == "bundle" or tb.t == "bundle") and numlike(el_of(ta)) and numlike(el_of(tb)) then
          n.bundle = true
          return bundle(BOOL)
        end
        fail(n, "'" .. op .. "' needs Bools, not a " .. tname(ta) .. " and a " .. tname(tb))
      end
      local ea, eb = el_of(ta), el_of(tb)
      if not numlike(ea) or not numlike(eb) then
        fail(n, "cannot use '" .. op .. "' on a " .. tname(ta) .. " and a " .. tname(tb))
      end
      local da, db = numdim(ea), numdim(eb)
      local d = arith_dim(op, da, db)
      if not d then
        fail(n, "cannot " .. VERB[op] .. " a " .. DIM_NAME[da] .. " and a " .. DIM_NAME[db] .. ": the units do not fit together")
      end
      if ta.t == "bundle" or tb.t == "bundle" then
        n.bundle = true
        return bundle(num(d))
      end
      return num(d)
    end
    if k == "un" then
      local ta = ex(n.a, scope)
      if n.op == "not" then
        if ta.t == "bool" then return BOOL end
        if ta.t == "bundle" and numlike(ta.el) then n.bundle = true; return bundle(BOOL) end
        fail(n, "'not' needs a Bool, not a " .. tname(ta))
      end
      if not numlike(el_of(ta)) then fail(n, "cannot negate a " .. tname(ta)) end
      if ta.t == "bundle" then n.bundle = true; return bundle(plain(ta.el)) end
      return plain(ta)
    end
    if k == "cmp" then
      -- A bare kind word (item, fluid, ...) is a Kind value only next to a Kind:
      -- check the other side first, then decide.
      local function word(x) return x.k == "name" and not decls[x.name] and KIND_WORDS[x.name] end
      local function side(x, other_ty)
        if other_ty.t == "kind" and word(x) then
          x.kindlit = KIND_WORDS[x.name]
          x.ty = KIND
          return KIND
        end
        return ex(x, scope)
      end
      local ta, tb
      if word(n.a) and not word(n.b) then
        tb = ex(n.b, scope)
        ta = side(n.a, tb)
      else
        ta = ex(n.a, scope)
        tb = side(n.b, ta)
      end
      local ty, mode = cmp_type(n, n.op, ta, tb)
      n.mode = mode
      return ty
    end
    if k == "chain" then
      local tys = {}
      for i, item in ipairs(n.items) do
        tys[i] = ex(item, scope)
        if tys[i].t == "bundle" then fail(item, "chained comparisons such as a < b < c work on single values, not Bundles") end
      end
      n.modes = {}
      for i, op in ipairs(n.ops) do
        local _, mode = cmp_type(n, op, tys[i], tys[i + 1])
        n.modes[i] = mode
      end
      return BOOL
    end
    if k == "if" then
      local tc = ex(n.c, scope)
      if tc.t ~= "bool" then
        fail(n.c, "an if condition must be a single Bool, not a " .. tname(tc) .. " (use where to filter a Bundle)")
      end
      return unify(ex(n.a, scope), ex(n.b, scope), n, "both branches of an if must have the same type")
    end
    if k == "conv" then
      local ta = ex(n.a, scope)
      local el = el_of(ta)
      local want = n.per and "r" or "t"
      if el.t ~= "num" or el.dim ~= want then
        fail(n, "'in " .. (n.per and "/" or "") .. n.unit .. "' converts a " .. DIM_NAME[want] .. ", not a " .. tname(ta))
      end
      local ticks = TICKS[n.unit]
      n.factor = n.per and ticks or (1 / ticks)
      if ta.t == "bundle" then n.bundle = true; return bundle(N) end
      return N
    end
    if k == "index" then
      local ti = ex(n.i, scope)
      local a = n.a
      local direct = n.i.k == "sig" and (a.k == "port" or (a.k == "name" and decls[a.name]
          and (decls[a.name].k == "input" or decls[a.name].logistics_alias))
        or (a.k == "prop" and a.name == "contents" and a.a.k == "name" and a.a.name == "logistics" and not decls.logistics))
      if direct then index_key = n.i.key end
      local ok, ta = pcall(ex, a, scope)
      index_key = nil
      if not ok then error(ta, 0) end
      if ta.t ~= "bundle" then fail(n, "only a Bundle can be indexed with [ ], not a " .. tname(ta)) end
      if ti.t ~= "signal" then fail(n.i, "the index must be a Signal, not a " .. tname(ti)) end
      if ta.el.t == "bool" then n.elbool = true; return BOOL end
      return plain(ta.el)
    end
    if k == "str" then
      fail(n, "text in quotes can only be a label (show, alert, warn), a train group, trains(\"Ore\").stuck, or the prefix of signal_of(\"signal-\", n)")
    end
    if k == "prop" and n.a.k == "call" and n.a.name == "trains" and not decls.trains then
      -- trains("group").field: the trains record for one train group.
      local c = n.a
      if next(c.named) or #c.args ~= 1 or c.args[1].k ~= "str" then
        fail(c, "write the train group's name in quotes: trains(\"Ore\")." .. n.name)
      end
      if scope.const then fail(n, "a const or a mem's starting value cannot use 'trains'") end
      if not RECORDS.trains[n.name] then fail(n, "'trains' has no field '" .. n.name .. "'") end
      n.record, n.group = "trains", c.args[1].v
      info.uses_trains = true
      info.train_groups[n.group] = true
      return RECORDS.trains[n.name]
    end
    if k == "prop" then
      local rec = n.a.k == "name" and not decls[n.a.name] and RECORDS[n.a.name]
      if rec then
        if scope.const then fail(n, "a const or a mem's starting value cannot use '" .. n.a.name .. "'") end
        if not rec[n.name] then fail(n, "'" .. n.a.name .. "' has no field '" .. n.name .. "'") end
        n.record = n.a.name
        info.uses_silo = info.uses_silo or n.record == "silo"
        info.uses_logistics = info.uses_logistics or n.record == "logistics"
        if n.record == "logistics" and n.name == "contents" then
          if alias_def then
            -- let c = logistics.contents: counted at c's uses instead.
          elseif index_key then info.logistics_keys[index_key] = true else info.logistics_full = true end
        end
        info.uses_space = info.uses_space or n.record == "platform"
        info.uses_trains = info.uses_trains or n.record == "trains"
        if n.record == "trains" then info.trains_all = true end
        info.uses_wagon = info.uses_wagon or n.record == "wagon"
        info.uses_daylight = info.uses_daylight or n.record == "daylight"
        return rec[n.name]
      end
      local ta = ex(n.a, scope)
      local fields = FIELDS[ta.t]
      if fields then
        if not fields[n.name] then
          local names = {}
          for f in pairs(fields) do names[#names + 1] = "." .. f end
          table.sort(names)
          fail(n, "a " .. tname(ta) .. " has no field '." .. n.name .. "'; it has " .. table.concat(names, ", "))
        end
        return fields[n.name]
      end
      if ta.t == "signal" then
        if later("prop", n.name) then fail(n, "'." .. n.name .. "' arrives in milestone " .. later("prop", n.name)) end
        if SIGNAL_PROPS[n.name] then return SIGNAL_PROPS[n.name] end
        fail(n, "'." .. n.name .. "' is not a property of a Signal")
      end
      fail(n, "'." .. n.name .. "' needs a Signal, a Recipe or a Machine on its left, not a " .. tname(ta))
    end
    if k == "clause" then
      local tb = ex(n.a, scope)
      if tb.t ~= "bundle" then fail(n, "'" .. n.op .. "' needs a Bundle on its left, not a " .. tname(tb)) end
      n.elbool = tb.el.t == "bool"
      local inner = { const = scope.const, it = tb.el.empty and N or tb.el, sig = true, every = scope.every }
      local saved = mult
      mult = mult * 30
      local body = ex(n.body, inner)
      mult = saved
      if n.op == "where" then
        if body.t ~= "bool" then fail(n.body, "a where condition must be a single Bool, not a " .. tname(body)) end
        return tb
      elseif n.op == "each" then
        if body.t ~= "num" and body.t ~= "bool" then fail(n.body, "each needs a number for every entry, not a " .. tname(body)) end
        n.boolbody = body.t == "bool"
        return bundle(body)
      else
        if body.t == "signal" then n.bykind = "signal"
        elseif body.t == "quality" then n.bykind = "quality"
        else fail(n.body, "by needs a Signal or a Quality to group by, not a " .. tname(body)) end
        return tb
      end
    end
    fail(n, "internal: unknown node " .. tostring(k))
  end

  ex = function(n, scope)
    local sites = info.sites
    local ty = check_inner(n, scope)
    n.ty = ty
    -- Contains a temporal call: and/or around it must not short-circuit (spec 6.5).
    if info.sites > sites then n.has_t = true end
    -- Static cost (spec 2.7, 8.3), assuming 30 signals a Bundle. Naming a
    -- value or a wire costs nothing; operations cost their size.
    if not FREE[n.k] then
      local size = ty.t == "bundle" and 30 or 1
      if n.k == "bundle" then size = #n.entries end
      info.est = info.est + size * mult
    end
    return ty
  end

  ---------------------------------------------------------------------------
  -- Statements
  ---------------------------------------------------------------------------
  local function check_guard(g, scope)
    if not g then return end
    local ty = ex(g, scope)
    if ty.t ~= "bool" then fail(g, "a when condition must be a single Bool, not a " .. tname(ty)) end
  end

  local check_stmt
  check_stmt = function(s, scope)
    local k = s.k
    if k == "out" then
      if opts.board then fail(s, M.BOARD_OUT) end
      local ty = ex(s.expr, scope)
      if s.sig then
        local key, e = res.signal(s.sig.kind, s.sig.name, s.sig.quality)
        if not key then fail(s.sig, e) end
        s.sig.key = key
        if ty.t == "num" then
          if ty.dim ~= "n" then fail(s.expr, emit_msg(ty)) end
        elseif ty.t ~= "bool" then
          fail(s.expr, "'out #signal =' needs a number, not a " .. tname(ty))
        end
      else
        if ty.t ~= "bundle" then
          if ty.t == "num" or ty.t == "bool" then
            fail(s.expr, "out needs a Bundle. To emit a single number, name its signal: out #A = value")
          end
          fail(s.expr, "out needs a Bundle, not a " .. tname(ty))
        end
        if ty.el.t == "num" and ty.el.dim ~= "n" then fail(s.expr, emit_msg(ty.el)) end
      end
      check_guard(s.guard, scope)
    elseif k == "update" then
      local d = decls[s.name]
      if not d then fail(s, "unknown name '" .. s.name .. "'") end
      if d.k ~= "mem" then fail(s, "only mem cells can be updated; '" .. s.name .. "' is a " .. d.k) end
      local mt = decl_type(s.name, s)
      local ty = ex(s.expr, scope)
      local u = info.updates[s.name]
      if not u then
        u = { assign = 0, delta = 0 }
        info.updates[s.name] = u
      end
      if s.op == ":=" then
        u.assign = u.assign + 1
        if u.assign > 1 then
          fail(s, "'" .. s.name .. "' already has a := update. A mem cell can have only one; combine them with if ... then ... else")
        end
        unify(mt, ty, s.expr, "the new value must match the mem cell's type")
      else
        u.delta = u.delta + 1
        if mt.t == "bundle" then
          if ty.t ~= "bundle" then fail(s.expr, s.op .. " on a Bundle mem cell needs a Bundle") end
          unify(mt, ty, s.expr, "the change must match the mem cell's type")
        elseif mt.t == "num" then
          if ty.t == "bundle" or not numlike(ty) or numdim(ty) ~= mt.dim then
            fail(s.expr, "the change must be a " .. tname(mt) .. ", not a " .. tname(ty))
          end
        else
          fail(s, "+= and -= work on numbers and Bundles, not on a " .. tname(mt))
        end
      end
      if u.assign > 0 and u.delta > 0 then
        fail(s, "'" .. s.name .. "' mixes := with += or -=; a mem cell uses one or the other")
      end
      check_guard(s.guard, scope)
    elseif k == "show" then
      local vals = s.exprs or {}
      for _, e in ipairs(vals) do ex(e, scope) end
      local at = s.label_tok or s
      local ok, parts, auto, numbered = pcall(M.template, s.label)
      if not ok then fail(at, parts.msg) end
      if parts then
        local holes = 0
        for _, p in ipairs(parts) do if type(p) == "table" then holes = holes + 1 end end
        if #vals == 0 then
          fail(at, "this label has " .. holes .. (holes == 1 and " {} " or " {}s ")
            .. "but no values: put them after the label, separated by commas (write {{ and }} for braces)")
        end
        if auto and numbered then fail(at, "use either {} or {1}, {2}, ... in one label, not both") end
        if auto and holes ~= #vals then
          fail(holes < #vals and vals[holes + 1] or at, "the label has " .. holes .. (holes == 1 and " {}" or " {}s")
            .. " but there " .. (#vals == 1 and "is 1 value" or "are " .. #vals .. " values") .. ": give each value its own {}")
        end
        if numbered then
          local used = {}
          for _, p in ipairs(parts) do
            if type(p) == "table" then
              if p.n < 1 or p.n > #vals then
                fail(at, "{" .. p.n .. "} has no value: this show line has " .. #vals .. (#vals == 1 and " value" or " values"))
              end
              used[p.n] = true
            end
          end
          for i, e in ipairs(vals) do
            if not used[i] then fail(e, "value " .. i .. " is not used: put {" .. i .. "} in the label") end
          end
        end
        s.parts = parts
      elseif #vals > 1 then
        fail(vals[2], "a show line has one value; to show several, put a {} in the label for each")
      end
      check_guard(s.guard, scope)
    elseif k == "alert" then
      check_guard(s.guard, scope)
    elseif k == "when" then
      check_guard(s.cond, scope)
      for _, b in ipairs(s.body) do check_stmt(b, scope) end
    elseif k == "request" then
      fail(s, "Ratio has no 'request': wire an out to the hub and tick its 'Set requests' (spec 7.6)")
    elseif k == "every" then
      -- Spec 9.5, 6.6 rule 7: a constant Duration; its range is checked once
      -- the consts are computed (compiler.lua).
      if not is_constant(s.period) then
        fail(s.period, "the every period must be a constant Duration, such as 1s, 10t or a const")
      end
      local ty = ex(s.period, { const = true })
      if not (ty.t == "num" and ty.dim == "t") then
        fail(s.period, "every needs a Duration, such as 1s or 10t, not a " .. tname(ty))
      end
      local inner = { every = s }
      for _, b in ipairs(s.body) do
        if b.k == "let" then decl_type(b.name, b) else check_stmt(b, inner) end
      end
    else
      fail(s, "internal: unknown statement " .. tostring(k))
    end
  end

  local function declare(s)
    if decls[s.name] then fail(s, "'" .. s.name .. "' is already declared on line " .. decls[s.name].line) end
    if is_builtin_name(s.name) and not SHADOWABLE[s.name] then fail(s, "'" .. s.name .. "' is a built-in name; choose another") end
    decls[s.name] = s
    ndecls = ndecls + 1
  end
  for _, s in ipairs(ast.stmts) do
    if s.k == "input" or s.k == "const" or s.k == "let" or s.k == "mem" then
      declare(s)
    elseif s.k == "every" then
      info.everys[#info.everys + 1] = s
      s.index = #info.everys
      -- Lets inside the block are program-wide names whose values are held
      -- between samples (spec 9.5).
      for _, b in ipairs(s.body) do
        if b.k == "let" then
          b.every = s
          declare(b)
        end
      end
    end
  end
  if ndecls > 120 then fail(ast.stmts[1], "a program can declare at most 120 names") end
  -- `let c = logistics.contents` (the record, not a name the program declared itself).
  if not decls.logistics then
    for _, d in pairs(decls) do
      local e = d.k == "let" and d.expr
      if e and e.k == "prop" and e.name == "contents" and e.a.k == "name" and e.a.name == "logistics" then
        d.logistics_alias = true
      end
    end
  end

  -- Spec 19.2: replace every call to a fn by its body before anything is typed.
  local fns, fn_warnings = functions.expand(ast, {
    decls = decls, is_builtin = is_builtin_name, globals = GLOBALS, records = RECORDS, temporal = T, impure = IMPURE,
  })
  info.fns = {}
  for i, f in ipairs(fns) do
    local params = {}
    for j, p in ipairs(f.params) do params[j] = p.name end
    info.fns[i] = { name = f.name, params = params, line = f.line }
  end
  for _, w in ipairs(fn_warnings) do info.warnings[#info.warnings + 1] = w end

  local top = {}
  local mems = 0
  for _, s in ipairs(ast.stmts) do
    if decls[s.name] == s then
      decl_type(s.name, s)
      if s.k == "mem" then
        mems = mems + 1
        if mems > 32 then fail(s, "a program can have at most 32 mem cells") end
      end
    else
      check_stmt(s, top)
    end
  end
  for _, d in ipairs(info.mems) do info.mem_sigs[d.name] = tname(d.ty) end
  return info
end

return M
