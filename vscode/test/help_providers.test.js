// Runs src/help.js's providers against a stand-in for the vscode module, so a mistake in
// them shows here instead of in the user's editor. Run npm run build first.
const assert = require("assert");
const path = require("path");
const Module = require("module");

class Range { constructor(a, b, c, d) { Object.assign(this, { a, b, c, d, start: { line: a, character: b } }); } }
class Position { constructor(line, character) { Object.assign(this, { line, character }); } }
class MarkdownString {
  constructor() { this.value = ""; }
  appendMarkdown(s) { this.value += s; return this; }
  appendCodeblock(s) { this.value += "```\n" + s + "\n```\n"; return this; }
}
class CompletionItem { constructor(label, kind) { Object.assign(this, { label, kind }); } }
const providers = {};
const fake = {
  Range, Position, MarkdownString, CompletionItem,
  Hover: class { constructor(contents, range) { Object.assign(this, { contents, range }); } },
  Location: class { constructor(uri, pos) { Object.assign(this, { uri, pos }); } },
  SnippetString: class { constructor(v) { this.value = v; } },
  CompletionItemKind: new Proxy({}, { get: (_, k) => k }),
  languages: {
    registerHoverProvider: (_, p) => { providers.hover = p; return {}; },
    registerDefinitionProvider: (_, p) => { providers.def = p; return {}; },
    registerCompletionItemProvider: (_, p) => { providers.complete = p; return {}; },
  },
  commands: { registerCommand: () => ({}) },
  workspace: { getConfiguration: () => ({ get: () => "" }), workspaceFolders: [] },
  QuickPickItemKind: { Separator: -1 },
  window: {},
};
const load = Module._load;
Module._load = (req, ...rest) => (req === "vscode" ? fake : load(req, ...rest));

const VS = path.resolve(__dirname, "..");
const { createCompiler } = require("../src/compile");
const { registerHelp, ownScripts } = require("../src/help");
registerHelp({ extensionPath: VS, subscriptions: [] }, createCompiler(VS));

function doc(text) {
  const lines = text.split("\n");
  return {
    uri: "u", lineCount: lines.length,
    lineAt: (i) => ({ text: lines[i] }),
    getText: (r) => (r ? lines[r.a].slice(r.b, r.d) : text),
    getWordRangeAtPosition: (pos, re) => {
      const l = lines[pos.line];
      const g = new RegExp(re.source, "g");
      let m;
      while ((m = g.exec(l))) if (pos.character >= m.index && pos.character <= m.index + m[0].length) return new Range(pos.line, m.index, pos.line, m.index + m[0].length);
    },
  };
}
const src = [
  "input c = red_in",
  "let low = latch(on: c[#iron-plate@legendary] < 10, off: c[#A] > 50)",
  "show \"[item=yumako,quality=rare] Yumako\" c[#recipe:iron-gear-wheel]",
  "show \"x\" logistics.contents[#coal] + c[#iron-plat]",
  "show \"y\" low",
].join("\n");
const d = doc(src);
const hover = (line, ch) => { const h = providers.hover.provideHover(d, new Position(line, ch)); return h && h.contents.value; };
const complete = (line, ch, text) => {
  const dd = doc(src.split("\n").map((l, i) => (i === line ? text : l)).join("\n"));
  return providers.complete.provideCompletionItems(dd, new Position(line, ch === undefined ? text.length : ch)) || [];
};
const labels = (items) => items.map((i) => (typeof i.label === "string" ? i.label : i.label.label));

let n = 0;
const has = (s, part, what) => { assert.ok(s && s.includes(part), `${what}: ${JSON.stringify(s)} lacks ${part}`); n++; };
has(hover(1, 28), "**Iron plate** (legendary)", "signal hover");
has(hover(1, 28), "stack 100", "stack in hover");
has(hover(1, 11), "latch(on:", "built-in hover");
has(hover(1, 58), "**Signal A**", "single-letter signal");
has(hover(2, 10), "**Yumako** (rare)", "rich-text tag hover");
has(hover(2, 10), "spoils in", "spoil time in hover");
has(hover(2, 50), "**Iron gear wheel**", "recipe signal");
has(hover(3, 42), "**Unknown:** unknown signal '#iron-plat'", "unknown signal");
has(hover(3, 12), "logistics.exists", "global hover");
has(hover(4, 10), "declared on line 2", "name hover");
const def = providers.def.provideDefinition(d, new Position(4, 10));
assert.deepStrictEqual([def.pos.line, def.pos.character], [1, 4]); n++;

const all = labels(complete(4, undefined, "show \"z\" c[#"));
assert.ok(all.includes("iron-plate") && all.includes("A") && all.includes("item:"), "signal completion"); n++;
assert.deepStrictEqual(labels(complete(4, undefined, "show \"z\" c[#iron-plate@")), ["normal", "uncommon", "rare", "epic", "legendary"]); n++;
assert.ok(labels(complete(4, undefined, "show \"z\" c[#fluid:")).includes("water"), "kind completion"); n++;
assert.ok(labels(complete(4, undefined, "show \"[item=iron")).includes("iron-plate"), "tag name completion"); n++;
assert.ok(labels(complete(4, undefined, "show \"[item=iron-plate,")).includes("quality=legendary"), "tag quality completion"); n++;
assert.ok(labels(complete(4, undefined, "show \"[")).includes("virtual-signal="), "tag kind completion"); n++;
assert.deepStrictEqual(labels(complete(4, undefined, "show \"z\" logistics.")), ["exists", "contents", "robots", "idle_robots"]); n++;
assert.deepStrictEqual(labels(complete(4, undefined, "show \"z\" wagon.")), ["exists", "contents", "free", "size", "fluid", "place", "cars", "at_station"]); n++;
assert.ok(labels(complete(4, undefined, "show \"z\" spoi")).includes("spoiling"), "spoiling completion"); n++;
assert.ok(labels(complete(4, undefined, "show \"z\" c[#A].")).includes("stack"), "property completion"); n++;
const plain = labels(complete(4, undefined, "show \"z\" la"));
assert.ok(plain.includes("latch") && plain.includes("low") && plain.includes("every"), "plain completion"); n++;
// Spec 19.2.9: the script's own functions.
{
  const fsrc = ["fn full(chest, item) = chest[item] / 48", "fn owed(a, b):", "    return a - b", "show \"x\" full(red_in, #A)"].join("\n");
  const fd = doc(fsrc);
  const h = providers.hover.provideHover(fd, new Position(3, 10)).contents.value;
  has(h, "fn full(chest, item)", "fn hover");
  has(h, "Your function, defined on line 1", "fn hover line");
  const fdef = providers.def.provideDefinition(fd, new Position(3, 11));
  assert.deepStrictEqual([fdef.pos.line, fdef.pos.character], [0, 3]); n++;
  const fl = providers.complete.provideCompletionItems(doc(fsrc + "\nshow \"y\" ow"), new Position(4, 12));
  const ow = fl.find((i) => i.label === "owed");
  assert.ok(ow && ow.kind === "Function" && ow.insertText.value === "owed($0)" && ow.detail === "fn owed(a, b), line 2", "fn completion"); n++;
  assert.ok(labels(fl).includes("fn") && labels(fl).includes("return"), "fn and return keywords"); n++;
}
// The user's own scripts: the workspace's _scripts folder.
const fs = require("fs");
const os = require("os");
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "ratio-scripts-"));
fs.mkdirSync(path.join(tmp, "_scripts", "boards"), { recursive: true });
fs.writeFileSync(path.join(tmp, "_scripts", "boards", "a.billboard.ratio"), "-- Storage totals\r\ninput c = red_in\r\n");
fs.writeFileSync(path.join(tmp, "_scripts", "notes.txt"), "not a script");
fake.workspace.workspaceFolders = [{ uri: { fsPath: tmp } }];
assert.deepStrictEqual(ownScripts(), [{ title: "Storage totals", file: "boards/a.billboard.ratio", source: "-- Storage totals\ninput c = red_in\n" }]); n++;
fs.rmSync(tmp, { recursive: true, force: true });
console.log(`help providers: ${n} checks passed`);
