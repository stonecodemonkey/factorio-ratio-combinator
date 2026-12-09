// Runs test/resolver_parity.lua under fengari, with the quality rolls from the export and
// then from the rule alone. Run tools/build_data.py first.
const path = require("path");
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require("fengari");

const VS = path.resolve(__dirname, "..");
const ROOT = path.resolve(VS, "..");
const fwd = (p) => p.split(path.sep).join("/");
const dirs = [path.join(ROOT, "ratio-combinator"), path.join(VS, "src"), path.join(VS, "data"), path.join(VS, "out"), path.join(VS, "test")];

let failed = 0;
for (const ruleOnly of [false, true]) {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  const code = `
    package.path = "${dirs.map((d) => fwd(d) + "/?.lua").join(";")};" .. package.path
    local f = assert(loadfile(package.searchpath("resolver_parity", package.path)))
    return f(${ruleOnly})
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(code)) !== lua.LUA_OK) {
    console.log("LUA ERROR: " + lua.lua_tojsstring(L, -1));
    process.exit(2);
  }
  const diffs = lua.lua_tonumber(L, -2);
  console.log((ruleOnly ? "rolls from the rule: " : "rolls from the export: ") + to_jsstring(lua.lua_tostring(L, -1)));
  failed += diffs;
}
process.exit(failed ? 1 : 0);
