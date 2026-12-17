-- The extension's side of the compiler (vscode-spec 4): the game's compiler and resolver,
-- with `prototypes` built from the game's export. Returns check(source, board), which gives
-- one line per problem: "E\tline\tcol\tmsg" for an error, "W\tline\tcol\tmsg" for a
-- warning. Lines and columns are the compiler's: 1-based, columns in bytes.
--
-- The compiler stops at its first error, as in the game. To show more than one, the line
-- with the error is blanked and the program compiled again, up to MAX_ERRORS times, so each
-- later error is the one the game would give once the earlier ones are fixed (spec 4.2).
-- Blanking makes knock-on errors, which are left out:
--   * a blanked line that opened a block (ends in ":") takes its indented body with it
--   * "unknown name 'x'" is dropped when x was declared on a blanked line, and so is
--     "unknown function 'f'" when fn f was defined on one
--   * "fn f is never used" is dropped once an error was found: a blanked call may be why
prototypes = require("prototypes_shim")(require("prototypes"))
local compiler = require("ratio/compiler")
local resolver = require("ratio/resolver")

local MAX_ERRORS = 20

local function clean(s) return (tostring(s):gsub("[\t\n]", " ")) end

local function split(source)
  local lines = {}
  for l in (source .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
  return lines
end

local function indent(l) return #l:match("^ *") end

-- Blanks line i, and the indented body after it when it opens a block. Records the names
-- the blanked lines declared.
local function blank(lines, i, dropped)
  local function drop(k)
    local name = lines[k]:match("^%s*input%s+([%w_]+)") or lines[k]:match("^%s*const%s+([%w_]+)")
      or lines[k]:match("^%s*let%s+([%w_]+)") or lines[k]:match("^%s*mem%s+([%w_]+)")
      or lines[k]:match("^fn%s+([%w_]+)%s*%(")
    if name then dropped[name] = true end
    lines[k] = ""
  end
  local opens = lines[i]:gsub("%s*%-%-.*$", ""):match(":%s*$")
  local base = indent(lines[i])
  drop(i)
  if opens then
    local k = i + 1
    while k <= #lines and (lines[k]:match("^%s*$") or indent(lines[k]) > base) do
      drop(k)
      k = k + 1
    end
  end
end

-- For help while typing (spec 5). Rows are tab-separated, one per line.

-- The built-in catalogue: kind, name, signature, milestone, group, description, example;
-- then a row "CURRENT\t<milestone>".
function ratio_catalogue()
  local builtins = require("ratio/builtins")
  local rows = {}
  for _, e in ipairs(builtins.list) do
    rows[#rows + 1] = table.concat({ e.kind, e.name, clean(e.sig), e.m, e.group, clean(e.desc), clean(e.example) }, "\t")
  end
  rows[#rows + 1] = "CURRENT\t" .. builtins.CURRENT
  return table.concat(rows, "\n")
end

-- The library scripts: name, title, then the source with newlines as \1.
function ratio_library()
  local rows = {}
  for _, e in ipairs(require("ratio/library")) do
    rows[#rows + 1] = e.name .. "\t" .. clean(e.title) .. "\t" .. e.source:gsub("\n", "\1")
  end
  return table.concat(rows, "\n")
end

-- Every signal: kind word, name, and the shortest form the resolver reads back as the
-- same signal (#A, #iron-plate, #virtual:iron-plate ...), without the #.
local KIND_OF_TYPE = {
  item = "item", fluid = "fluid", virtual = "virtual", recipe = "recipe", entity = "entity",
  ["space-location"] = "location", ["asteroid-chunk"] = "asteroid", quality = "quality",
}
local SOURCE = {
  item = "item", fluid = "fluid", virtual = "virtual_signal", recipe = "recipe", entity = "entity",
  location = "space_location", asteroid = "asteroid_chunk", quality = "quality",
}
function ratio_signals()
  local rows = {}
  for kind, source in pairs(SOURCE) do
    for name in pairs(prototypes[source]) do
      local want = resolver.signal(kind, name, "normal")
      local form = kind .. ":" .. name
      local short = name:match("^signal%-(%w)$")
      if short and resolver.signal(nil, short, "normal") == want then
        form = short
      elseif resolver.signal(nil, name, "normal") == want then
        form = name
      end
      rows[#rows + 1] = kind .. "\t" .. name .. "\t" .. form
    end
  end
  return table.concat(rows, "\n")
end

-- What a written signal resolves to: "type/name/quality", or "ERR <message>".
function ratio_resolve(kind, name, quality)
  if kind == "" then kind = nil end
  if quality == "" then quality = nil end
  local key, err = resolver.signal(kind, name, quality)
  return key or ("ERR " .. tostring(err))
end

-- A few facts for a signal's hover: stack size and spoil time in ticks (0 when none).
function ratio_facts(key)
  return resolver.stack(key) .. "\t" .. resolver.spoil(key)
end

return function(source, board)
  local opts = board and { board = true } or nil
  local lines = split(source)
  local out, dropped, blanked = {}, {}, {}
  for _ = 1, MAX_ERRORS do
    local prog, err = compiler.compile(table.concat(lines, "\n"), resolver, opts)
    if prog then
      local errors = #out > 0
      for _, w in ipairs(prog.warning_list or {}) do
        -- Blanking a line with a call can leave its function unused: a knock-on warning.
        if not (errors and w.msg:match("^fn [%w_]+ is never used$")) then
          out[#out + 1] = "W\t" .. (w.line or 0) .. "\t" .. (w.col or 0) .. "\t" .. clean(w.msg)
        end
      end
      break
    end
    local ln = err.line or 0
    local name = err.msg:match("^unknown name '([^']+)'$") or err.msg:match("^unknown function '([^']+)'$")
    if not (name and dropped[name]) then
      out[#out + 1] = "E\t" .. ln .. "\t" .. (err.col or 0) .. "\t" .. clean(err.msg)
    end
    -- Stop where blanking can't help: no line, a line already blank, or past the end.
    if ln < 1 or ln > #lines or blanked[ln] or lines[ln] == "" then break end
    blanked[ln] = true
    blank(lines, ln, dropped)
  end
  table.sort(out, function(a, b)
    local la, lb = tonumber(a:match("^%a\t(%d+)")), tonumber(b:match("^%a\t(%d+)"))
    if la ~= lb then return la < lb end
    return a < b
  end)
  return table.concat(out, "\n")
end
