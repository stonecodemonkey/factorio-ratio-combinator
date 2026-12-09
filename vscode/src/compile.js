// @ts-check
// Runs the game's Ratio compiler under fengari (vscode-spec 4.1) and turns its result into
// problems with 0-based lines and UTF-16 columns, as VS Code counts them.
const path = require("path");
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require("fengari");

/**
 * @typedef {{ severity: "error" | "warning", line: number, col: number, msg: string }} Problem
 */

/**
 * @param {string} root the extension's folder, holding lua/, data/ and src/
 */
function createCompiler(root) {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  const dirs = ["lua", "data", "src"].map((d) => path.join(root, d).split(path.sep).join("/") + "/?.lua");
  const boot = `
    package.path = ${JSON.stringify(dirs.join(";"))} .. ";" .. package.path
    ratio_check = require("host")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(boot)) !== lua.LUA_OK) {
    throw new Error("Ratio: could not load the compiler: " + lua.lua_tojsstring(L, -1));
  }

  /**
   * @param {string} source
   * @param {boolean} board
   * @returns {Problem[]}
   */
  function check(source, board) {
    lua.lua_getglobal(L, to_luastring("ratio_check"));
    lua.lua_pushstring(L, to_luastring(source));
    lua.lua_pushboolean(L, board);
    if (lua.lua_pcall(L, 2, 1, 0) !== lua.LUA_OK) {
      const msg = lua.lua_tojsstring(L, -1);
      lua.lua_pop(L, 1);
      return [{ severity: "error", line: 0, col: 0, msg: "internal compiler error: " + msg }];
    }
    const text = to_jsstring(lua.lua_tostring(L, -1));
    lua.lua_pop(L, 1);
    if (!text) return [];
    const lines = source.split("\n");
    return text.split("\n").map((row) => {
      const [kind, ln, col, msg] = row.split("\t");
      let line = Math.max(Number(ln) - 1, 0);
      if (line >= lines.length) line = lines.length - 1;
      return { severity: kind === "E" ? "error" : "warning", line, col: utf16Col(lines[line] || "", Number(col)), msg };
    });
  }
  return { check };
}

/** The compiler counts columns in bytes from 1; VS Code in UTF-16 units from 0. */
function utf16Col(line, byteCol) {
  if (byteCol <= 1) return 0;
  const bytes = Buffer.from(line, "utf8");
  return bytes.subarray(0, byteCol - 1).toString("utf8").length;
}

/** The end of the token starting at col, for the underline. */
function tokenEnd(line, col) {
  const rest = line.slice(col);
  const m = rest.match(/^(#[\w:-]+(@[\w-]+)?|"(\\"|[^"])*"?|\d[\w.]*(\/\w+)?|[A-Za-z_][\w-]*|:=|[+\-<>=!]=|\S)/);
  return col + (m ? m[0].length : 0);
}

module.exports = { createCompiler, tokenEnd };
