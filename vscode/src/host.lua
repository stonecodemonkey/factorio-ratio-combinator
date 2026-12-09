-- The extension's side of the compiler (vscode-spec 4): the game's compiler and resolver,
-- with `prototypes` built from the game's export. Returns check(source, board), which gives
-- one line per problem: "E\tline\tcol\tmsg" for the error, "W\tline\tcol\tmsg" for each
-- warning. Lines and columns are the compiler's: 1-based, columns in bytes.
prototypes = require("prototypes_shim")(require("prototypes"))
local compiler = require("ratio/compiler")
local resolver = require("ratio/resolver")

local function clean(s) return (tostring(s):gsub("[\t\n]", " ")) end

return function(source, board)
  local prog, err = compiler.compile(source, resolver, board and { board = true } or nil)
  if not prog then
    return "E\t" .. (err.line or 0) .. "\t" .. (err.col or 0) .. "\t" .. clean(err.msg)
  end
  local out = {}
  for _, w in ipairs(prog.warning_list or {}) do
    out[#out + 1] = "W\t" .. (w.line or 0) .. "\t" .. (w.col or 0) .. "\t" .. clean(w.msg)
  end
  return table.concat(out, "\n")
end
