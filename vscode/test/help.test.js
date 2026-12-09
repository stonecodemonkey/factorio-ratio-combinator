// The data behind V3's help (vscode-spec 5), outside VS Code: the catalogue, the library,
// signal forms and names, resolving written signals. Run npm run build first.
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const { createCompiler } = require("../src/compile");

const VS = path.resolve(__dirname, "..");
const c = createCompiler(VS);
let n = 0;
const ok = (cond, what) => { assert.ok(cond, what); n++; };

const { current, list } = c.catalogue();
ok(current >= 6, "catalogue milestone");
ok(list.length >= 60, "catalogue size " + list.length);
const latch = list.find((b) => b.name === "latch");
ok(latch && latch.kind === "fn" && latch.desc && latch.example, "latch has a description and example");
ok(list.some((b) => b.kind === "global" && b.name === "logistics"), "logistics global");

const lib = c.library();
ok(lib.length >= 13, "library scripts " + lib.length);
ok(lib.every((e) => e.title && e.source.includes("\n")), "library sources keep their lines");
for (const e of lib) ok(c.check(e.source, false).length === 0, "library script compiles: " + e.name);

const sigs = c.signals();
const form = (k, name) => (sigs.find((s) => s.kind === k && s.name === name) || {}).form;
ok(sigs.length > 2000, "signals " + sigs.length);
assert.strictEqual(form("virtual", "signal-A"), "A"); n++;
assert.strictEqual(form("item", "iron-plate"), "iron-plate"); n++;
assert.strictEqual(form("fluid", "water"), "water"); n++;
// A name several kinds share resolves to the first kind in the search order; the others
// need their kind word.
assert.strictEqual(form("recipe", "iron-gear-wheel"), "recipe:iron-gear-wheel"); n++;
assert.strictEqual(form("entity", "assembling-machine-1"), "entity:assembling-machine-1"); n++;
// Every form must read back as the same signal.
for (const s of sigs) {
  const [kind, name] = s.form.includes(":") ? s.form.split(":") : [null, s.form];
  const want = c.resolve(s.kind, s.name, "normal");
  const got = c.resolve(kind, name.length === 1 ? name : name, "normal");
  assert.deepStrictEqual(got, want, "form " + s.form);
}
n += sigs.length;

assert.deepStrictEqual(c.resolve(null, "iron-plate", "legendary"), { key: "item/iron-plate/legendary" }); n++;
assert.deepStrictEqual(c.resolve(null, "iron-plat", null), { error: "unknown signal '#iron-plat'" }); n++;
assert.deepStrictEqual(c.resolve(null, "iron-plate", "shiny"), { error: "unknown quality 'shiny'" }); n++;
assert.deepStrictEqual(c.facts("item/iron-plate/normal"), { stack: 100, spoil: 0 }); n++;
ok(c.facts("item/yumako/normal").spoil === 216000, "yumako spoils in an hour");

const names = JSON.parse(fs.readFileSync(path.join(VS, "data", "names.json"), "utf8"));
assert.strictEqual(names["item/iron-plate"], "Iron plate"); n++;
assert.strictEqual(names["item/ratio-combinator"], "Ratio combinator"); n++;
console.log(`help data: ${n} checks passed`);
