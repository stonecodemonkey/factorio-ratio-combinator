// Copies the game's compiler files into lua/ (vscode-spec 4.1). The extension never edits
// them; this copy is only so the packaged .vsix holds them. Also copies the list of
// billboard docs the Ratio tests use.
const fs = require("fs");
const path = require("path");

const VS = path.resolve(__dirname, "..");
const ROOT = path.resolve(VS, "..");
const FILES = ["lexer", "parser", "check", "codegen", "runtime", "compiler", "builtins", "resolver", "library"];

const out = path.join(VS, "lua", "ratio");
fs.rmSync(path.join(VS, "lua"), { recursive: true, force: true });
fs.mkdirSync(out, { recursive: true });
for (const f of FILES) {
  fs.copyFileSync(path.join(ROOT, "ratio-combinator", "ratio", f + ".lua"), path.join(out, f + ".lua"));
}
fs.copyFileSync(path.join(ROOT, "tests", "board_docs.json"), path.join(VS, "lua", "board_docs.json"));
console.log(`copied ${FILES.length} compiler files to lua/ratio/`);
