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
  /**
   * Calls one of host.lua's global helpers with string arguments; returns its string.
   * @param {string} fn @param {string[]} args
   */
  function call(fn, ...args) {
    lua.lua_getglobal(L, to_luastring(fn));
    for (const a of args) lua.lua_pushstring(L, to_luastring(a));
    if (lua.lua_pcall(L, args.length, 1, 0) !== lua.LUA_OK) {
      const msg = lua.lua_tojsstring(L, -1);
      lua.lua_pop(L, 1);
      throw new Error(`Ratio: ${fn} failed: ${msg}`);
    }
    const text = to_jsstring(lua.lua_tostring(L, -1));
    lua.lua_pop(L, 1);
    return text;
  }
  const rows = (text) => (text ? text.split("\n").map((r) => r.split("\t")) : []);

  /** The built-in catalogue (builtins.lua). */
  function catalogue() {
    let current = 0;
    const list = [];
    for (const r of rows(call("ratio_catalogue"))) {
      if (r[0] === "CURRENT") current = Number(r[1]);
      else list.push({ kind: r[0], name: r[1], sig: r[2], m: Number(r[3]), group: r[4], desc: r[5], example: r[6] });
    }
    return { current, list };
  }
  /** The library scripts (library.lua). */
  function library() {
    return rows(call("ratio_library")).map((r) => ({ name: r[0], title: r[1], source: r[2].split("\x01").join("\n") }));
  }
  /** Every signal: kind word, name, and its shortest written form. */
  function signals() {
    return rows(call("ratio_signals")).map((r) => ({ kind: r[0], name: r[1], form: r[2] }));
  }
  /** "type/name/quality" for a written signal, or an error message. */
  function resolve(kind, name, quality) {
    const r = call("ratio_resolve", kind || "", name, quality || "");
    return r.startsWith("ERR ") ? { error: r.slice(4) } : { key: r };
  }
  /** Stack size and spoil ticks for a signal key. */
  function facts(key) {
    const [stack, spoil] = call("ratio_facts", key).split("\t").map(Number);
    return { stack, spoil };
  }
  return { check, catalogue, library, signals, resolve, facts };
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
