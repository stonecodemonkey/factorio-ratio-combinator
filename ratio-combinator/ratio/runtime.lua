-- Ratio runtime: the only functions generated programs can call (spec 3.5, 4, 8).
-- A Bundle is a table from signal key ("type/name/quality") to number.
-- Every function counts its work in ctx.ops (spec 2.7, 8.3).
local R = {}

local floor, ceil, abs, sqrt = math.floor, math.ceil, math.abs, math.sqrt
-- Remainder with the sign of the dividend, like the vanilla combinator's %.
local fmod = math.fmod or function(a, b)
  local q = a / b
  if q >= 0 then q = floor(q) else q = ceil(q) end
  return a - b * q
end
local HUGE = math.huge
local TWO32, TWO31 = 4294967296, 2147483648

---------------------------------------------------------------------------
-- Signal keys, ordering and qualities (resolver supplied by the caller)
---------------------------------------------------------------------------
local res
local ord_cache = {}

function R.set_resolver(r)
  res = r
  ord_cache = {}
end

local function parse(key)
  return key:match("^([^/]+)/(.+)/([^/]+)$")
end
R.parse = parse

local function ord(key)
  local s = ord_cache[key]
  if not s then
    s = (res and res.order_string(key)) or key
    ord_cache[key] = s
  end
  return s
end

-- True if signal key a comes before b in the game's signal order.
local function before(a, b)
  local oa, ob = ord(a), ord(b)
  if oa ~= ob then return oa < ob end
  return a < b
end
R.before = before

function R.squal(k)
  if k == "" then return "normal" end
  local _, _, q = parse(k)
  return q
end
function R.sbase(k)
  if k == "" then return "" end
  local t, n = parse(k)
  return t .. "/" .. n .. "/normal"
end
function R.withq(k, q)
  if k == "" then return "" end
  local t, n = parse(k)
  return t .. "/" .. n .. "/" .. q
end
function R.qsig(q) return "quality/" .. q .. "/normal" end
function R.rank(q) return res.rank(q) end
function R.level(q) return res.level(q) end
function R.nextq(q) return res.next(q) or q end

local CMP = {
  ["=="] = function(a, b) return a == b end,
  ["!="] = function(a, b) return a ~= b end,
  ["<"] = function(a, b) return a < b end,
  ["<="] = function(a, b) return a <= b end,
  [">"] = function(a, b) return a > b end,
  [">="] = function(a, b) return a >= b end,
}
function R.qcmp(op, a, b) return CMP[op](res.rank(a), res.rank(b)) end

---------------------------------------------------------------------------
-- Scalars
---------------------------------------------------------------------------
function R.b2n(v)
  if v == true then return 1 end
  if v == false then return 0 end
  return v
end

function R.div(ctx, a, b)
  if b == 0 then
    ctx.warn = true
    return 0
  end
  return a / b
end

function R.mod(ctx, a, b)
  if b == 0 then
    ctx.warn = true
    return 0
  end
  return fmod(a, b)
end

function R.pow(a, b)
  local r = a ^ b
  if r ~= r or r == HUGE or r == -HUGE then return 0 end
  return r
end

function R.ite(c, a, b)
  if c then return a end
  return b
end

function R.idx(b, k)
  if k == "" then return 0 end
  return b[k] or 0
end

-- Round toward zero, then wrap to a signed 32-bit integer (spec 2.4).
-- A value within 1e-9 of a whole number is taken as that number first, so
-- unit maths such as 10/s * 3s (29.999... in doubles) emits 30.
local function i32(v)
  if v ~= v or v == HUGE or v == -HUGE then return 0 end
  local nearest = floor(v + 0.5)
  if abs(v - nearest) < 1e-9 then
    v = nearest
  elseif v >= 0 then
    v = floor(v)
  else
    v = ceil(v)
  end
  v = v % TWO32
  if v >= TWO31 then v = v - TWO32 end
  return v
end
R.i32 = i32

local function u32(v)
  local x = i32(v)
  if x < 0 then x = x + TWO32 end
  return x
end

local function bitop(op, a, b)
  local x, y = u32(a), u32(b)
  local r, bit = 0, 1
  for _ = 1, 32 do
    local xa, yb = x % 2, y % 2
    local set
    if op == "and" then set = xa == 1 and yb == 1
    elseif op == "or" then set = xa == 1 or yb == 1
    else set = xa ~= yb end
    if set then r = r + bit end
    x = (x - xa) / 2
    y = (y - yb) / 2
    bit = bit * 2
  end
  return i32(r)
end

-- Shift like the vanilla combinator: count taken modulo 32, arithmetic right shift.
local function shift(x, n)
  x = i32(x)
  n = i32(n)
  if n >= 0 then
    for _ = 1, n % 32 do x = i32(x * 2) end
    return x
  end
  return floor(x / 2 ^ ((-n) % 32))
end

---------------------------------------------------------------------------
-- Element-wise helpers
---------------------------------------------------------------------------
local function truth(v)
  if v == true then return true end
  if v == false or v == nil then return false end
  return v ~= 0
end

-- Apply f(x, y) over the union of keys (missing = 0), or over the keys both
-- have when `intersect` is set. Scalars broadcast. Zero results are dropped
-- unless keep_zero is set.
local function zip(ctx, f, a, b, intersect, keep_zero)
  local out, n = {}, 0
  local ta, tb = type(a) == "table", type(b) == "table"
  if ta and tb then
    if intersect then
      for k, va in pairs(a) do
        local vb = b[k]
        if vb ~= nil then
          local v = f(va, vb)
          if keep_zero or v ~= 0 then out[k] = v end
        end
        n = n + 1
      end
    else
      for k, va in pairs(a) do
        local v = f(va, b[k] or 0)
        if keep_zero or v ~= 0 then out[k] = v end
        n = n + 1
      end
      for k, vb in pairs(b) do
        if a[k] == nil then
          local v = f(0, vb)
          if keep_zero or v ~= 0 then out[k] = v end
        end
        n = n + 1
      end
    end
  elseif ta then
    for k, va in pairs(a) do
      local v = f(va, b)
      if keep_zero or v ~= 0 then out[k] = v end
      n = n + 1
    end
  elseif tb then
    for k, vb in pairs(b) do
      local v = f(a, vb)
      if keep_zero or v ~= 0 then out[k] = v end
      n = n + 1
    end
  else
    ctx.ops = ctx.ops + 1
    return f(a, b)
  end
  ctx.ops = ctx.ops + n
  return out
end

local function map(ctx, b, f)
  local out, n = {}, 0
  for k, v in pairs(b) do
    local r = f(v)
    if r ~= 0 then out[k] = r end
    n = n + 1
  end
  ctx.ops = ctx.ops + n
  return out
end

---------------------------------------------------------------------------
-- Bundle arithmetic, comparison and logic
---------------------------------------------------------------------------
function R.bop(ctx, op, a, b)
  local f
  if op == "+" then f = function(x, y) return x + y end
  elseif op == "-" then f = function(x, y) return x - y end
  elseif op == "*" then f = function(x, y) return x * y end
  elseif op == "/" then f = function(x, y) return R.div(ctx, x, y) end
  elseif op == "%" then f = function(x, y) return R.mod(ctx, x, y) end
  else f = R.pow end
  -- Bundle / Bundle and Bundle % Bundle only cover keys present in both (spec 4.2).
  return zip(ctx, f, a, b, op == "/" or op == "%", false)
end

function R.neg(ctx, b)
  return map(ctx, b, function(v) return -v end)
end

-- Comparisons keep false entries as 0 (spec 4.2).
function R.bcmp(ctx, op, a, b)
  local f = CMP[op]
  return zip(ctx, function(x, y) return f(x, y) and 1 or 0 end, a, b, false, true)
end

function R.blogic(ctx, op, a, b)
  local f
  if op == "and" then
    f = function(x, y) return (truth(x) and truth(y)) and 1 or 0 end
  else
    f = function(x, y) return (truth(x) or truth(y)) and 1 or 0 end
  end
  return zip(ctx, f, a, b, false, true)
end

function R.bnot(ctx, b)
  local out, n = {}, 0
  for k, v in pairs(b) do
    out[k] = truth(v) and 0 or 1
    n = n + 1
  end
  ctx.ops = ctx.ops + n
  return out
end

---------------------------------------------------------------------------
-- Clauses: where, each, by
---------------------------------------------------------------------------
function R.where(ctx, b, fn, per_entry, elbool)
  local out, n = {}, 0
  for k, v in pairs(b) do
    local it = v
    if elbool then it = v ~= 0 end
    if fn(it, k) then out[k] = v end
    n = n + 1
  end
  ctx.ops = ctx.ops + n * per_entry
  return out
end

function R.each(ctx, b, fn, per_entry, elbool, boolbody)
  local out, n = {}, 0
  for k, v in pairs(b) do
    local it = v
    if elbool then it = v ~= 0 end
    local r = fn(it, k)
    if boolbody then
      out[k] = r and 1 or 0
    elseif r ~= 0 then
      out[k] = r
    end
    n = n + 1
  end
  ctx.ops = ctx.ops + n * per_entry
  return out
end

function R.by(ctx, b, fn, per_entry, elbool)
  local out, n = {}, 0
  for k, v in pairs(b) do
    local it = v
    if elbool then it = v ~= 0 end
    local nk = fn(it, k)
    if nk ~= "" then out[nk] = (out[nk] or 0) + v end
    n = n + 1
  end
  ctx.ops = ctx.ops + n * per_entry
  return out
end

---------------------------------------------------------------------------
-- Building Bundles and outputs
---------------------------------------------------------------------------
function R.lit(ctx, arr)
  local out = {}
  for i = 1, #arr, 2 do
    local k, v = arr[i], R.b2n(arr[i + 1])
    if k ~= "" then out[k] = (out[k] or 0) + v end
  end
  for k, v in pairs(out) do
    if v == 0 then out[k] = nil end
  end
  ctx.ops = ctx.ops + #arr / 2
  return out
end

function R.acc(ctx, out, b)
  local n = 0
  for k, v in pairs(b) do
    out[k] = (out[k] or 0) + v
    n = n + 1
  end
  ctx.ops = ctx.ops + n
end

function R.acc1(out, k, v)
  if k ~= "" then out[k] = (out[k] or 0) + R.b2n(v) end
end

-- Running sum of += / -= deltas for one mem cell (spec 9.1).
function R.addd(ctx, d, x, sign)
  if type(x) == "table" then
    d = d or {}
    local n = 0
    for k, v in pairs(x) do
      d[k] = (d[k] or 0) + sign * v
      n = n + 1
    end
    ctx.ops = ctx.ops + n
    return d
  end
  ctx.ops = ctx.ops + 1
  return (d or 0) + sign * x
end

function R.commit_delta(ctx, m, d)
  if d == nil then return m end
  if type(m) == "table" then return R.bop(ctx, "+", m, d) end
  return m + d
end

-- Output Bundle -> (array of { signal = SignalID, count } in signal order, map of
-- the same values). Values are wrapped to int32 and zeros dropped (spec 2.4).
function R.emit(out)
  local keys, map_out = {}, {}
  for k, v in pairs(out or {}) do
    local w = i32(v)
    if w ~= 0 then
      keys[#keys + 1] = k
      map_out[k] = w
    end
  end
  table.sort(keys, before)
  local arr = {}
  for i, k in ipairs(keys) do
    local t, name, q = parse(k)
    arr[i] = { signal = { type = t, name = name, quality = q }, count = map_out[k] }
  end
  return arr, map_out
end

---------------------------------------------------------------------------
-- Maths built-ins
---------------------------------------------------------------------------
local F1 = {
  abs = abs,
  sign = function(v)
    if v > 0 then return 1 elseif v < 0 then return -1 end
    return 0
  end,
  floor = floor,
  ceil = ceil,
  round = function(v)
    if v >= 0 then return floor(v + 0.5) end
    return -floor(-v + 0.5)
  end,
  sqrt = function(v)
    if v > 0 then return sqrt(v) end
    return 0
  end,
}

function R.map1(ctx, name, x)
  local f = F1[name]
  if type(x) == "table" then return map(ctx, x, f) end
  ctx.ops = ctx.ops + 1
  return f(x)
end

function R.clamp(ctx, x, lo, hi)
  local function f(v)
    if v < lo then return lo elseif v > hi then return hi end
    return v
  end
  if type(x) == "table" then return map(ctx, x, f) end
  ctx.ops = ctx.ops + 1
  return f(x)
end

-- min/max over two or more values; any Bundle makes it element-wise.
function R.mm(ctx, is_max, ...)
  local args = { ... }
  local pick = is_max and math.max or math.min
  local any_bundle = false
  for i = 1, #args do
    if type(args[i]) == "table" then any_bundle = true end
  end
  if not any_bundle then
    local r = args[1]
    for i = 2, #args do r = pick(r, args[i]) end
    ctx.ops = ctx.ops + #args
    return r
  end
  local seen, keys = {}, {}
  for i = 1, #args do
    local a = args[i]
    if type(a) == "table" then
      for k in pairs(a) do
        if not seen[k] then
          seen[k] = true
          keys[#keys + 1] = k
        end
      end
    end
  end
  local out = {}
  for _, k in ipairs(keys) do
    local r
    for i = 1, #args do
      local a = args[i]
      local v = a
      if type(a) == "table" then v = a[k] or 0 end
      if r == nil then r = v else r = pick(r, v) end
    end
    if r ~= 0 then out[k] = r end
  end
  ctx.ops = ctx.ops + #keys * #args
  return out
end

function R.random(ctx, n)
  ctx.ops = ctx.ops + 1
  n = floor(n)
  if n < 1 then return 0 end
  return ctx.rand(n)
end

function R.bit(ctx, op, a, b)
  return zip(ctx, function(x, y) return bitop(op, x, y) end, a, b, false, false)
end

function R.shift(ctx, x, n)
  if type(x) == "table" then return map(ctx, x, function(v) return shift(v, n) end) end
  ctx.ops = ctx.ops + 1
  return shift(x, n)
end

---------------------------------------------------------------------------
-- Aggregates (spec 8.1)
---------------------------------------------------------------------------
function R.sum(ctx, b)
  local s, n = 0, 0
  for _, v in pairs(b) do
    s = s + v
    n = n + 1
  end
  ctx.ops = ctx.ops + n
  return s
end

function R.count(ctx, b)
  local c, n = 0, 0
  for _, v in pairs(b) do
    if v ~= 0 then c = c + 1 end
    n = n + 1
  end
  ctx.ops = ctx.ops + n
  return c
end

function R.avg(ctx, b)
  local s, c, n = 0, 0, 0
  for _, v in pairs(b) do
    if v ~= 0 then
      s = s + v
      c = c + 1
    end
    n = n + 1
  end
  ctx.ops = ctx.ops + n
  if c == 0 then return 0 end
  return s / c
end

local function extreme(ctx, b, is_max)
  local best, n = nil, 0
  for _, v in pairs(b) do
    if best == nil or (is_max and v > best) or (not is_max and v < best) then best = v end
    n = n + 1
  end
  ctx.ops = ctx.ops + n
  return best or 0
end
function R.amin(ctx, b) return extreme(ctx, b, false) end
function R.amax(ctx, b) return extreme(ctx, b, true) end

local function arg_extreme(ctx, b, is_max)
  local best, bv, n = "", nil, 0
  for k, v in pairs(b) do
    if bv == nil or (is_max and v > bv) or (not is_max and v < bv) or (v == bv and before(k, best)) then
      best, bv = k, v
    end
    n = n + 1
  end
  ctx.ops = ctx.ops + n
  return best
end
function R.argmin(ctx, b) return arg_extreme(ctx, b, false) end
function R.argmax(ctx, b) return arg_extreme(ctx, b, true) end

function R.top(ctx, b, k, highest)
  local keys = {}
  for key, v in pairs(b) do
    if v ~= 0 then keys[#keys + 1] = key end
  end
  table.sort(keys, function(x, y)
    local vx, vy = b[x], b[y]
    if vx ~= vy then
      if highest then return vx > vy end
      return vx < vy
    end
    return before(x, y)
  end)
  local out = {}
  for i = 1, math.min(floor(k), #keys) do out[keys[i]] = b[keys[i]] end
  ctx.ops = ctx.ops + #keys * 2
  return out
end

function R.any(ctx, b)
  local n = 0
  for _, v in pairs(b) do
    n = n + 1
    if v ~= 0 then
      ctx.ops = ctx.ops + n
      return true
    end
  end
  ctx.ops = ctx.ops + n
  return false
end

function R.all(ctx, b)
  local n = 0
  for _, v in pairs(b) do
    n = n + 1
    if v == 0 then
      ctx.ops = ctx.ops + n
      return false
    end
  end
  ctx.ops = ctx.ops + n
  return true
end

---------------------------------------------------------------------------
-- show formatting (display only)
---------------------------------------------------------------------------
local function fmtnum(v)
  if v == floor(v) and abs(v) < 1e15 then return string.format("%d", v) end
  return string.format("%.2f", v)
end

function R.show(v, kind)
  if kind == "Duration" then return fmtnum(v / 60) .. " s" end
  if kind == "Rate" then return fmtnum(v * 60) .. "/s" end
  if kind == "Signal" then
    if v == "" then return "none" end
    local _, name, q = parse(v)
    if q == "normal" then return name end
    return name .. "@" .. q
  end
  if kind == "Bool" then return v and "yes" or "no" end
  if kind == "Quality" then return v end
  if kind == "Bundle" then
    local n = 0
    for _ in pairs(v) do n = n + 1 end
    return n .. " signals"
  end
  return fmtnum(v)
end

return R
