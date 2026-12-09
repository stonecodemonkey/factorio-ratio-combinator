// V4 (vscode-spec 6): the inline icons and hover pictures, against a stand-in for the vscode
// module. Run npm run build first (it draws data/icons/).
const assert = require("assert");
const path = require("path");
const Module = require("module");

const created = [];
const set = new Map();
let iconsSetting = "inline";
const fake = {
  Range: class { constructor(a, b, c, d) { Object.assign(this, { line: a, ch: b }); } },
  window: {
    createTextEditorDecorationType: (o) => { const t = { o, dispose() {} }; created.push(t); return t; },
    visibleTextEditors: [],
    onDidChangeVisibleTextEditors: () => ({}),
  },
  workspace: {
    onDidChangeTextDocument: () => ({}),
    onDidChangeConfiguration: () => ({}),
    getConfiguration: () => ({ get: (k, d) => (k === "icons" ? iconsSetting : d) }),
  },
};
const load = Module._load;
Module._load = (req, ...rest) => (req === "vscode" ? fake : load(req, ...rest));

const VS = path.resolve(__dirname, "..");
const { createCompiler } = require("../src/compile");
const { createIcons, registerIcons, inString } = require("../src/icons");
const compiler = createCompiler(VS);
const icons = createIcons(VS);

const lines = [
  "input c = red_in -- #coal in a comment gets none",
  "show \"[item=iron-plate,quality=legendary] Iron #A\" c[#iron-plate@legendary] + c[#A]",
  "show \"x\" c[#fluid:water] + c[#recipe:iron-gear-wheel] + c[#iron-plat]",
];
const editor = {
  document: { languageId: "ratio", uri: "u", lineCount: lines.length, lineAt: (i) => ({ text: lines[i] }) },
  setDecorations: (t, ranges) => set.set(t, ranges),
};
fake.window.visibleTextEditors = [editor];
registerIcons({ subscriptions: [] }, compiler, icons);

setTimeout(() => {
  let n = 0;
  const placed = [];
  for (const [t, rs] of set) for (const r of rs) placed.push([r.line, r.ch, t.o.before.textDecoration]);
  placed.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  // Line 1: the tag (col 6) and two signals; "#A" inside the string is text, not a signal.
  // Line 2: water, the gear recipe; the typo gets none. Line 0: nothing (the comment).
  assert.deepStrictEqual(placed.map((p) => [p[0], p[1]]), [[1, 6], [1, 53], [1, 80], [2, 11], [2, 29]]); n++;
  const bg = (line, ch) => placed.find((p) => p[0] === line && p[1] === ch)[2];
  assert.ok(bg(1, 6).includes("url(\"data:image/png;base64,") && bg(1, 6).split("url(").length === 3, "tag: badge and icon"); n++;
  assert.strictEqual(bg(1, 6), bg(1, 53), "the tag and the signal share a decoration"); n++;
  assert.strictEqual(bg(1, 80).split("url(").length, 2, "#A: icon only"); n++;
  assert.ok(bg(1, 6).includes("1.2em"), "sized to the font"); n++;
  assert.ok(icons.markdown("item", "iron-plate", "legendary").includes("|width=32,height=32) ![](data:"), "hover picture"); n++;
  assert.strictEqual(icons.markdown("item", "no-such-item", "normal"), ""); n++;
  assert.strictEqual(inString('show "a \\" #A" #B', 12), true); n++;
  assert.strictEqual(inString('show "a \\" #A" #B', 16), false); n++;
  console.log(`icons: ${n} checks passed, ${created.length} decoration types`);
}, 50);
