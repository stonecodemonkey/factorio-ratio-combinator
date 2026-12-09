-- Compiles every base program and many broken versions of each, and returns one line per
-- compile: "ok" with the warnings, or the error as format_error gives it. Run under lupa
-- (Lua 5.2, as the game) and fengari (the extension); the two outputs must be equal.
-- Needs a module "parity_sources" returning a list of { name, source, board }.
local compiler = require("ratio/compiler")
local mock = require("mock_resolver")
local sources = require("parity_sources")

local out = {}
local function run(label, src, board)
  local prog, err = compiler.compile(src, mock, board and { board = true } or nil)
  local r
  if prog then
    r = "ok " .. table.concat(prog.warnings, " | ")
  else
    r = "ERR " .. compiler.format_error(err)
  end
  out[#out + 1] = label .. " => " .. r
end

local function lines_of(s)
  local t = {}
  for l in (s .. "\n"):gmatch("([^\n]*)\n") do t[#t + 1] = l end
  return t
end

for _, e in ipairs(sources) do
  local name, src, board = e[1], e[2], e[3]
  run(name, src, board)
  local ls = lines_of(src)
  for i = 1, #ls do
    local l = ls[i]
    if l:match("%S") and not l:match("^%s*%-%-") then
      local function variant(tag, new)
        local copy = {}
        for j = 1, #ls do copy[j] = ls[j] end
        copy[i] = new
        run(name .. ":" .. i .. ":" .. tag, table.concat(copy, "\n"), board)
      end
      variant("del", "")
      variant("paren", l .. " )")
      variant("junk", l .. " 2.5k")
      variant("frac", (l:gsub("(%d+)", "%1.5", 1)))
      variant("time", (l:gsub("(%d+)", "%1.25s", 1)))
      variant("sig", (l:gsub("#([%w_%-]+)", "#%1x", 1)))
      variant("qual", (l:gsub("#([%w_%-]+)", "#%1@shiny", 1)))
      variant("indent", "   " .. l)
      variant("out", l .. "\nout #A = 1.5")
      variant("big", (l:gsub("(%d+)", "%1e400", 1)))
    end
  end
end
return table.concat(out, "\n")
