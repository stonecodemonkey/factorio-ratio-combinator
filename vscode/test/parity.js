// Runs test/parity.lua under fengari and compares with lupa's out/parity_lupa.txt.
// Run test/parity_sources.py first.
const fs = require("fs");
const path = require("path");
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require("fengari");

const VS = path.resolve(__dirname, "..");
const ROOT = path.resolve(VS, "..");
const fwd = (p) => p.split(path.sep).join("/");
const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);
const dirs = [path.join(ROOT, "ratio-combinator"), path.join(ROOT, "tests"), path.join(VS, "test"), path.join(VS, "out")];
const code = `
  package.path = "${dirs.map((d) => fwd(d) + "/?.lua").join(";")};" .. package.path
  return require("parity")
`;
const t0 = Date.now();
if (lauxlib.luaL_dostring(L, to_luastring(code)) !== lua.LUA_OK) {
  console.log("LUA ERROR: " + lua.lua_tojsstring(L, -1));
  process.exit(2);
}
const ms = Date.now() - t0;
const mine = to_jsstring(lua.lua_tostring(L, -1)).split("\n");
const theirs = fs.readFileSync(path.join(VS, "out", "parity_lupa.txt"), "utf8").split("\n");
let diffs = 0;
for (let i = 0; i < Math.max(mine.length, theirs.length); i++) {
  if (mine[i] !== theirs[i]) {
    diffs++;
    if (diffs <= 25) console.log(`lupa:    ${theirs[i]}\nfengari: ${mine[i]}\n`);
  }
}
console.log(`${mine.length} compiles, ${diffs} differ, ${ms} ms`);
process.exit(diffs ? 1 : 0);
