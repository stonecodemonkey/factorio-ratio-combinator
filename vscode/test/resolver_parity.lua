-- Runs the game's resolver.lua against src/prototypes_shim.lua and compares every answer
-- with the ones the game itself gave (out/answers.lua, from /ratio-probe export).
-- Returns the number of differences and a report.
local rule_only = ...
local data = require("prototypes")       -- data/prototypes.lua
local answers = require("answers")       -- out/answers.lua
prototypes = require("prototypes_shim")(data, { rule_only = rule_only })
package.loaded["ratio/resolver"] = nil
local resolver = require("ratio/resolver")

local diffs, report, checked = 0, {}, 0
local function same(a, b)
  if type(a) == "number" and type(b) == "number" then
    return math.abs(a - b) <= 1e-9 * math.max(1, math.abs(a), math.abs(b))
  end
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k, v in pairs(b) do if a[k] == nil and v ~= nil then return false end end
  return true
end
local function show(v)
  if type(v) ~= "table" then return tostring(v) end
  local parts = {}
  for k, x in pairs(v) do parts[#parts + 1] = tostring(k) .. "=" .. show(x) end
  table.sort(parts)
  return "{" .. table.concat(parts, ",") .. "}"
end
local function check(what, got, want)
  checked = checked + 1
  if not same(got, want) then
    diffs = diffs + 1
    if #report < 20 then report[#report + 1] = what .. ": got " .. show(got) .. ", game " .. show(want) end
  end
end

for name, want in pairs(answers.signal) do
  local key, err = resolver.signal(nil, name, "normal")
  check("signal " .. name, key or ("ERR " .. tostring(err)), want)
end
for key, want in pairs(answers.order) do check("order " .. key, resolver.order_string(key), want) end
for key, want in pairs(answers.item) do
  local got = { resolver.stack(key), resolver.per_rocket(key), resolver.spoil(key), resolver.machine_of(key) or false }
  if want[5] then got[5] = resolver.recycling(key) end
  check("item " .. key, got, want)
end
for mkey, want in pairs(answers.machine) do check("machine " .. mkey, resolver.machine(mkey) or false, want) end
for name, want in pairs(answers.recipe) do check("recipe " .. name, resolver.recipe(name) or false, want) end
for k, want in pairs(answers.odds) do
  local q, c = k:match("^(.+)@(.+)$")
  check("odds " .. k, resolver.quality_odds(q, tonumber(c)), want)
end
return diffs, checked .. " answers checked, " .. diffs .. " differ\n" .. table.concat(report, "\n")
