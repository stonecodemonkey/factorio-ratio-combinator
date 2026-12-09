// V0 probe: run the Ratio compiler test suite (tests/test_compiler.lua) under fengari.
const path = require("path");
const { lua, lauxlib, lualib, to_luastring } = require("fengari");

const ROOT = path.resolve(__dirname, "..", "..").split(path.sep).join("/");
const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);
const code = `
  package.path = "${ROOT}/ratio-combinator/?.lua;${ROOT}/tests/?.lua;" .. package.path
  return require("test_compiler")
`;
const t0 = Date.now();
if (lauxlib.luaL_dostring(L, to_luastring(code)) !== lua.LUA_OK) {
  console.log("LUA ERROR: " + lua.lua_tojsstring(L, -1));
  process.exit(2);
}
console.log("failed:", lua.lua_tonumber(L, -1), "time ms:", Date.now() - t0);
