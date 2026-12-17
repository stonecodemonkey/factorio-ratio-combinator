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

local signal_of_cache = {}
function R.set_resolver(r)
  res = r
  ord_cache = {}
  signal_of_cache = {}
end

-- Spec 19.5: the signal named prefix .. n, looked up as #name is, and kept. With the
-- prefix "signal-" (no kind), 10 to 35 give the letters A to Z. A number that isn't a
-- whole number from 0 up, or a name no signal has, gives none ("").
local LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
function R.signal_of(kind, prefix, n)
  if n ~= n or n < 0 or n ~= math.floor(n) then return "" end
  local ck = (kind or "") .. ":" .. prefix .. "\0" .. n
  local key = signal_of_cache[ck]
  if key then return key end
  local name = prefix .. string.format("%d", n)
  if not kind and prefix == "signal-" and n >= 10 and n <= 35 then
    name = prefix .. LETTERS:sub(n - 9, n - 9)
  end
  key = (res and res.signal(kind, name, nil)) or ""
  signal_of_cache[ck] = key
  return key
end

-- Signal keys come from a bounded set (the game's signals), so their parts
-- are cached: parsing is on the hot path of emission and signal properties.
local parse_cache = {}
local function parse(key)
  local p = parse_cache[key]
  if not p then
    local t, name, q = key:match("^([^/]+)/(.+)/([^/]+)$")
    p = { t, name, q }
    parse_cache[key] = p
  end
  return p[1], p[2], p[3]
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
  -- Fast path: already a whole number in range (most emitted values).
  if v >= -TWO31 and v < TWO31 and v == floor(v) then return v end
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

-- Output Bundle -> map of the values that reach the wire: wrapped to int32,
-- zeros dropped (spec 2.4). Cheap enough to run every tick; the sorted array
-- for the helper is built only when the map changed (emit_signals).
function R.emit_map(out)
  local map_out = {}
  for k, v in pairs(out or {}) do
    local w = i32(v)
    if w ~= 0 then map_out[k] = w end
  end
  return map_out
end

-- True when the output Bundle would put exactly `last` (an emit_map result)
-- on the wire. Allocates nothing: the usual tick changes no output.
function R.emit_same(out, last)
  if not last then return false end
  local n = 0
  for k, v in pairs(out or {}) do
    local w = i32(v)
    if w ~= 0 then
      if last[k] ~= w then return false end
      n = n + 1
    end
  end
  for _ in pairs(last) do n = n - 1 end
  return n == 0
end

-- Map from emit_map -> array of { signal = SignalID, count } in signal order.
function R.emit_signals(map_out)
  local keys = {}
  for k in pairs(map_out) do keys[#keys + 1] = k end
  table.sort(keys, before)
  local arr = {}
  for i, k in ipairs(keys) do
    local t, name, q = parse(k)
    arr[i] = { signal = { type = t, name = name, quality = q }, count = map_out[k] }
  end
  return arr, keys
end

function R.emit(out)
  local map_out = R.emit_map(out)
  return (R.emit_signals(map_out)), map_out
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
-- Eager and / or: both sides always run (spec 6.5), so temporal calls on the
-- right keep updating.
---------------------------------------------------------------------------
function R.land(a, b) return a and b end
function R.lor(a, b) return a or b end

---------------------------------------------------------------------------
-- Temporal built-ins (spec 9.3, 9.4, 7.4). Site i reads ctx.hid[i], its state
-- as of the last committed run (nil on the first run after an edit), and
-- writes ctx.nhid[i]. Time is measured in game ticks, not in runs.
---------------------------------------------------------------------------
local function same_bundle(ctx, a, b)
  local n, same = 0, true
  for k, v in pairs(a) do
    n = n + 1
    if b[k] ~= v then same = false break end
  end
  if same then
    for k in pairs(b) do
      n = n + 1
      if a[k] == nil then same = false break end
    end
  end
  ctx.ops = ctx.ops + n
  return same
end

-- Last run's value; on the first run, x itself, so edges start quiet.
function R.prev(ctx, i, x)
  local o = ctx.hid[i]
  ctx.nhid[i] = x
  ctx.ops = ctx.ops + 1
  if o == nil then return x end
  return o
end

function R.delta(ctx, i, x)
  local p = R.prev(ctx, i, x)
  if type(x) == "table" then return R.bop(ctx, "-", x, p) end
  return x - p
end

function R.rose(ctx, i, c)
  local o = R.prev(ctx, i, c)
  return c and not o
end

function R.fell(ctx, i, c)
  local o = R.prev(ctx, i, c)
  return (not c) and o
end

function R.changed(ctx, i, x)
  local o = R.prev(ctx, i, x)
  if type(x) == "table" then return not same_bundle(ctx, x, o) end
  return x ~= o
end

-- State: the tick c was last true, or the first run's tick.
function R.since(ctx, i, c)
  local t = ctx.tick
  ctx.ops = ctx.ops + 1
  if c then
    ctx.nhid[i] = t
    return 0
  end
  local last = ctx.hid[i] or t
  ctx.nhid[i] = last
  return t - last
end

-- State: the tick the current unbroken run of true began, or false.
function R.held(ctx, i, c, d)
  ctx.ops = ctx.ops + 1
  if not c then
    ctx.nhid[i] = false
    return false
  end
  local start = ctx.hid[i] or ctx.tick
  ctx.nhid[i] = start
  return ctx.tick - start >= d
end

-- State: the tick of the last pulse (the first run counts as one, without
-- firing). Pulses stay on the d grid even when runs are less frequent.
function R.pulse(ctx, i, d)
  local t = ctx.tick
  ctx.ops = ctx.ops + 1
  local last = ctx.hid[i]
  if last == nil then
    ctx.nhid[i] = t
    return false
  end
  if d < 1 then d = 1 end
  if t - last >= d then
    ctx.nhid[i] = last + d * floor((t - last) / d)
    return true
  end
  return false
end

function R.latch(ctx, i, on, off)
  ctx.ops = ctx.ops + 1
  local s = ctx.hid[i] or false
  if off then s = false elseif on then s = true end
  ctx.nhid[i] = s
  return s
end

-- 8 samples, one every w/8 (spec 7.4). The rate compares x now with the oldest
-- sample, which is between 7/8 w and w old once the buffer is full.
-- State: { t = { ticks }, v = { values } }, oldest first. A new table is made
-- only when a sample is taken.
function R.rate(ctx, i, x, w)
  local t = ctx.tick
  local st = ctx.hid[i]
  local is_b = type(x) == "table"
  ctx.ops = ctx.ops + 1
  if st == nil then
    ctx.nhid[i] = { t = { t }, v = { x } }
    if is_b then return {} end
    return 0
  end
  local ts, vs = st.t, st.v
  local n = #ts
  local dt = t - ts[1]
  local result
  if dt <= 0 then
    result = is_b and {} or 0
  elseif is_b then
    result = R.bop(ctx, "/", R.bop(ctx, "-", x, vs[1]), dt)
  else
    result = (x - vs[1]) / dt
  end
  if t - ts[n] >= w / 8 then
    local nt, nv = {}, {}
    for j = (n >= 8 and 2 or 1), n do
      nt[#nt + 1] = ts[j]
      nv[#nv + 1] = vs[j]
    end
    nt[#nt + 1] = t
    nv[#nv + 1] = x
    ctx.nhid[i] = { t = nt, v = nv }
  end
  return result
end

-- Spec 19.6: the largest, smallest or average x over the last w ticks. The window is
-- split into 60 buckets of w/60; each keeps the largest, smallest, sum and count of the
-- values that fell in it. The answer covers the last 60 closed buckets and the current
-- one. Committed state is never changed in place: each run makes a new current bucket,
-- and the list of closed buckets (with their totals in agg) is rebuilt only when a
-- bucket closes. State: { full = { bucket... }, agg = { mx, mn, sm, ct } or nil, cur = bucket }.
local function window_over(ctx, i, x, w)
  local t = ctx.tick
  local b = floor(t * 60 / w)
  local st = ctx.hid[i]
  ctx.ops = ctx.ops + 1
  local full, agg, cur
  if st == nil or b < st.cur.b then
    full, agg = {}, nil
    cur = { b = b, mx = x, mn = x, sm = x, ct = 1 }
  elseif st.cur.b == b then
    full, agg = st.full, st.agg
    local c = st.cur
    cur = { b = b, mx = x > c.mx and x or c.mx, mn = x < c.mn and x or c.mn, sm = c.sm + x, ct = c.ct + 1 }
  else
    local lo = b - 60
    full = {}
    for _, k in ipairs(st.full) do
      if k.b >= lo then full[#full + 1] = k end
    end
    if st.cur.b >= lo then full[#full + 1] = st.cur end
    if #full > 0 then
      local f1 = full[1]
      agg = { mx = f1.mx, mn = f1.mn, sm = f1.sm, ct = f1.ct }
      for j = 2, #full do
        local k = full[j]
        if k.mx > agg.mx then agg.mx = k.mx end
        if k.mn < agg.mn then agg.mn = k.mn end
        agg.sm, agg.ct = agg.sm + k.sm, agg.ct + k.ct
      end
    end
    ctx.ops = ctx.ops + #full
    cur = { b = b, mx = x, mn = x, sm = x, ct = 1 }
  end
  ctx.nhid[i] = { full = full, agg = agg, cur = cur }
  return agg, cur
end
function R.max_over(ctx, i, x, w)
  local agg, cur = window_over(ctx, i, x, w)
  if agg and agg.mx > cur.mx then return agg.mx end
  return cur.mx
end
function R.min_over(ctx, i, x, w)
  local agg, cur = window_over(ctx, i, x, w)
  if agg and agg.mn < cur.mn then return agg.mn end
  return cur.mn
end
function R.avg_over(ctx, i, x, w)
  local agg, cur = window_over(ctx, i, x, w)
  if agg then return (agg.sm + cur.sm) / (agg.ct + cur.ct) end
  return cur.sm / cur.ct
end

-- Spec 19.3: the running total of x over time. Each run adds x times the time since
-- this call last ran (committed): seconds for a Number, ticks for a Rate (stored per
-- tick), so the total is the same however often the call runs. The first run's step
-- is `first` ticks: 1, or its every block's period. lo and hi (nil: none) clamp the
-- total after each addition. State: { v = total, t = tick }.
local function clamp_total(v, lo, hi)
  if lo and v < lo then v = lo end
  if hi and v > hi then v = hi end
  return v
end
function R.integral(ctx, i, x, rate, lo, hi, first)
  local t = ctx.tick
  local st = ctx.hid[i]
  ctx.ops = ctx.ops + 1
  local dt = st and (t - st.t) or first
  if dt < 0 then dt = 0 end
  local k = rate and dt or dt / 60
  local total
  if type(x) == "table" then
    total = {}
    local n = 0
    for key, v in pairs(st and st.v or {}) do total[key] = v end
    for key, v in pairs(x) do
      total[key] = (total[key] or 0) + v * k
      n = n + 1
    end
    if lo or hi then
      for key, v in pairs(total) do total[key] = clamp_total(v, lo, hi) end
    end
    for key, v in pairs(total) do if v == 0 then total[key] = nil end end
    ctx.ops = ctx.ops + n
  else
    total = clamp_total((st and st.v or 0) + x * k, lo, hi)
  end
  ctx.nhid[i] = { v = total, t = t }
  return total
end

-- Exponential moving average with time constant w: after w of a constant
-- input, 63% of the way there. State: { s = value, t = tick }.
local exp = math.exp
function R.smooth(ctx, i, x, w)
  local t = ctx.tick
  local st = ctx.hid[i]
  ctx.ops = ctx.ops + 1
  if st == nil or w <= 0 then
    ctx.nhid[i] = { s = x, t = t }
    return x
  end
  local a = 1 - exp(-(t - st.t) / w)
  local s
  if type(x) == "table" then
    s = zip(ctx, function(old, new)
      local v = old + a * (new - old)
      if abs(v) < 1e-6 then return 0 end
      return v
    end, st.s, x, false, false)
  else
    s = st.s + a * (x - st.s)
  end
  ctx.nhid[i] = { s = s, t = t }
  return s
end

---------------------------------------------------------------------------
-- Every blocks (spec 9.5)
---------------------------------------------------------------------------
-- Fire on the first run, on this entity's phase (unit_number mod period), and
-- after a missed sample (an over-budget tick does not commit).
function R.fire(ctx, b, p)
  local h = ctx.held[b]
  if h == nil then return true end
  local t = ctx.tick
  if t == h.t then return false end
  if t - h.t >= p then return true end
  return t % p == (ctx.unit or 0) % p
end

function R.new_held(ctx)
  return { t = ctx.tick, lets = {}, red = {}, green = {}, shows = {}, alerts = {} }
end

-- Add a block's outputs, shows and alerts (fresh or held) to this run's.
function R.held_out(ctx, OR, OG, h)
  if not h then return end
  R.acc(ctx, OR, h.red)
  R.acc(ctx, OG, h.green)
  for _, s in ipairs(h.shows) do ctx.shows[#ctx.shows + 1] = s end
  for _, a in ipairs(h.alerts) do ctx.alerts[#ctx.alerts + 1] = a end
end

-- Fields a run needs for temporal state. hidden and held are the stored tables.
function R.prepare_state(ctx, hidden, held)
  ctx.hid, ctx.nhid = hidden, {}
  ctx.held, ctx.nheld = held, {}
end

-- After a committed run: keep this run's temporal writes. Sites and blocks
-- that did not run this time keep their old state.
function R.commit_state(ctx, hidden, held)
  for i, v in pairs(ctx.nhid) do hidden[i] = v end
  for b, h in pairs(ctx.nheld) do held[b] = h end
end

---------------------------------------------------------------------------
-- Records read from the game by program.lua
---------------------------------------------------------------------------
function R.silo(ctx, field)
  if not ctx.silo then return false end
  return ctx.silo(field) == true
end

-- trains.<field> and trains("group").<field>: counts for this surface and
-- force, refreshed once a second by ratio/trains.lua. 0 outside the game.
function R.trains(ctx, field, group)
  ctx.ops = ctx.ops + 1
  local v
  if ctx.trains then v = ctx.trains(field, group) end
  return v or 0
end

local LOGISTICS_DEFAULT = { exists = false, robots = 0, idle_robots = 0 }
function R.logistics(ctx, field)
  local v, n
  if ctx.logistics then v, n = ctx.logistics(field) end
  if field == "contents" then
    v = v or {}
    if not n then
      n = 0
      for _ in pairs(v) do n = n + 1 end
    end
    ctx.ops = ctx.ops + n
    return v
  end
  if v == nil then return LOGISTICS_DEFAULT[field] end
  return v
end

-- The wagon over the wagon reader wired to the input (spec 18). ctx.wagon(field)
-- returns the value, the entries a contents read walked, and true when more
-- than one reader is wired, which reads none and warns.
local WAGON_DEFAULT = { exists = false, free = 0, size = 0, fluid = false, place = 0, cars = 0, at_station = false }
R.WAGON_MANY = "More than one wagon reader is wired"
function R.wagon(ctx, field)
  ctx.ops = ctx.ops + 1
  local v, n, many
  if ctx.wagon then v, n, many = ctx.wagon(field) end
  if many and not ctx.wagon_warned then
    ctx.wagon_warned = true
    ctx.alerts[#ctx.alerts + 1] = { "warn", R.WAGON_MANY }
  end
  if field == "contents" then
    ctx.ops = ctx.ops + (n or 0)
    return v or {}
  end
  if v == nil then return WAGON_DEFAULT[field] end
  return v
end

-- The space location and platform (spec 7.6). ctx.space(field) reads them;
-- a combinator off a platform reads exists false, none, 0.
local PLATFORM_DEFAULT = { exists = false, at = "", destination = "", moving = false, progress = 0, speed = 0 }
function R.platform(ctx, field)
  local v
  if ctx.space then v = ctx.space(field) end
  if v == nil then return PLATFORM_DEFAULT[field] end
  return v
end

-- The daylight record (spec 19.7): ctx.daylight(field) reads the surface.
local DAYLIGHT_DEFAULT = { darkness = 0, night = false, solar = 0, until_dusk = 0, until_dawn = 0, day_length = 0 }
function R.daylight(ctx, field)
  local v
  if ctx.daylight then v = ctx.daylight(field) end
  if v == nil then return DAYLIGHT_DEFAULT[field] end
  return v
end

function R.here(ctx)
  return (ctx.space and ctx.space("here")) or ""
end

function R.best_quality(ctx)
  if ctx.best_quality then return ctx.best_quality() end
  return "normal"
end

---------------------------------------------------------------------------
-- Game data (spec 7.2-7.5). A Recipe is a recipe name and a Machine an
-- "entity/quality" key; "" is the empty one. The resolver caches prototype
-- data, and the Bundles it returns are shared, so nothing here changes them.
---------------------------------------------------------------------------
local EMPTY_RECIPE = { ingredients = {}, products = {}, time = 0, main_amount = 0 }
local EMPTY_MACHINE = { speed = 0, slots = 0, base_prod = 0 }
local function rdata(r) return (r ~= "" and res.recipe(r)) or EMPTY_RECIPE end
local function mdata(m) return (m ~= "" and res.machine(m)) or EMPTY_MACHINE end

function R.recipe(k)
  if k == "" then return "" end
  return res.recipe_of(k) or ""
end
function R.machine(k)
  if k == "" then return "" end
  return res.machine_of(k) or ""
end
function R.rfield(r, f) return rdata(r)[f] end
function R.mfield(m, f) return mdata(m)[f] end

-- Productivity counts the machine's own (a foundry's 50%) plus prod:.
local function per_machine(md, speed, prod)
  return md.speed * (1 + speed) * (1 + md.base_prod + prod)
end

-- Machines for `rate` of the main product (spec 7.3 formula).
function R.machines(ctx, r, rate, m, speed, prod)
  ctx.ops = ctx.ops + 1
  local d = rdata(r)
  local per = d.main_amount * per_machine(mdata(m), speed, prod)
  if per <= 0 then return 0 end
  return rate * d.time / per
end

function R.inputs_for(ctx, r, rate)
  local d = rdata(r)
  if d.main_amount <= 0 then return {} end
  local f = rate / d.main_amount
  return map(ctx, d.ingredients, function(v) return v * f end)
end

function R.output_of(ctx, r, n, m, speed, prod)
  local d = rdata(r)
  if d.time <= 0 then return {} end
  local f = n * per_machine(mdata(m), speed, prod) / d.time
  return map(ctx, d.products, function(v) return v * f end)
end

function R.rockets_for(ctx, b)
  local total, n = 0, 0
  for k, v in pairs(b) do
    local per = res.per_rocket(k)
    if v > 0 and per > 0 then total = total + ceil(v / per) end
    n = n + 1
  end
  ctx.ops = ctx.ops + n
  return total
end

function R.stacks(ctx, b)
  local out, n = {}, 0
  for k, v in pairs(b) do
    local size = res.stack(k)
    if size > 0 then
      local s = ceil(v / size)
      if s ~= 0 then out[k] = s end
    end
    n = n + 1
  end
  ctx.ops = ctx.ops + n
  return out
end

-- This surface's production ("input") or consumption ("output") per tick, for
-- the keys of b. ctx.flow reads the statistics; it costs 5 ops a signal.
function R.flow(ctx, b, category)
  local out, n = {}, 0
  for k in pairs(b) do
    local v = ctx.flow and ctx.flow(k, category) or 0
    if v ~= 0 then out[k] = v end
    n = n + 1
  end
  ctx.ops = ctx.ops + 5 * n
  return out
end

-- Items in the stacks of the chests wired to the input that spoil within d
-- ticks (spec 17). ctx.spoiling returns the counts and the ops it used: the
-- slots walked when it refreshed (once a second), plus the stacks it checked.
function R.spoiling(ctx, d)
  ctx.ops = ctx.ops + 1
  if not ctx.spoiling then return {} end
  local out, n = ctx.spoiling(d)
  ctx.ops = ctx.ops + (n or 0)
  return out
end

-- Expected recycler output for one item, at the item's quality (spec 7.6).
local EMPTY_RECYCLING = { products = {}, self = false }
local function recycling(k) return (k ~= "" and res.recycling(k)) or EMPTY_RECYCLING end
function R.recycle(ctx, k)
  local out, n = {}, 0
  for key, v in pairs(recycling(k).products) do
    out[key] = v
    n = n + 1
  end
  ctx.ops = ctx.ops + 1 + n
  return out
end
function R.self_recycles(ctx, k)
  ctx.ops = ctx.ops + 1
  return recycling(k).self
end

-- Expected share of output at each tier, keyed by quality signals.
function R.quality_odds(ctx, chance, from)
  ctx.ops = ctx.ops + 5
  local out = {}
  for q, share in pairs(res.quality_odds(from, chance)) do
    if share ~= 0 then out[R.qsig(q)] = share end
  end
  return out
end

-- Signal properties.
function R.sstack(k) if k == "" then return 0 end return res.stack(k) end
function R.sper_rocket(k) if k == "" then return 0 end return res.per_rocket(k) end
function R.sspoil(k) if k == "" then return 0 end return res.spoil(k) end
function R.skind(k)
  if k == "" then return "" end
  local t = parse(k)
  return t
end

---------------------------------------------------------------------------
-- show formatting (display only)
---------------------------------------------------------------------------
local KIND_WORD = {
  item = "item", fluid = "fluid", virtual = "virtual", recipe = "recipe", entity = "entity",
  ["space-location"] = "location", ["asteroid-chunk"] = "asteroid", quality = "quality",
}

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
  if kind == "Recipe" then return v == "" and "none" or v end
  if kind == "Machine" then return v == "" and "none" or (v:match("^(.*)/normal$") or v:gsub("/", "@")) end
  if kind == "Kind" then return KIND_WORD[v] or "none" end
  if kind == "Bundle" then
    local n = 0
    for _ in pairs(v) do n = n + 1 end
    return n .. (n == 1 and " signal" or " signals")
  end
  return fmtnum(v)
end

-- A value inside a template label (spec 15): signals and qualities as rich-text icons,
-- everything else as R.show.
local TAG = {
  item = "item", fluid = "fluid", virtual = "virtual-signal", recipe = "recipe", entity = "entity",
  ["space-location"] = "space-location",
}
local WITH_QUALITY = { item = true, recipe = true, entity = true }
function R.tshow(v, kind)
  if kind == "Signal" then
    if v == "" then return "none" end
    local t, name, q = parse(v)
    if t == "asteroid-chunk" then return "[img=asteroid-chunk/" .. name .. "]" end
    if t == "quality" then return "[quality=" .. name .. "]" end
    local tag = TAG[t]
    if not tag then return R.show(v, kind) end
    if WITH_QUALITY[t] and q and q ~= "normal" then
      return "[" .. tag .. "=" .. name .. ",quality=" .. q .. "]"
    end
    return "[" .. tag .. "=" .. name .. "]"
  end
  if kind == "Quality" then return "[quality=" .. v .. "]" end
  return R.show(v, kind)
end

return R
