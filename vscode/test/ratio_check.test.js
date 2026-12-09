// ratio-check, the command-line checker (ai-instructions plan, A1). Run npm run build first.
const assert = require("assert");
const fs = require("fs");
const os = require("os");
const path = require("path");
const { spawnSync } = require("child_process");
const { NICKNAMES, distance } = require("../bin/ratio-check.js");
const { createCompiler } = require("../src/compile");

const VS = path.resolve(__dirname, "..");
const CLI = path.join(VS, "bin", "ratio-check.js");
const run = (...args) => {
  const r = spawnSync(process.execPath, [CLI, ...args], { encoding: "utf8" });
  return { code: r.status, out: r.stdout.trim().split("\n") };
};
let n = 0;
const eq = (a, b, what) => { assert.deepStrictEqual(a, b, what); n++; };

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "ratio-check-"));
const file = (name, text) => { const f = path.join(tmp, name); fs.writeFileSync(f, text); return f; };

// A clean file, a file with errors, a billboard, a Markdown file.
const good = file("good.ratio", "input c = red_in\r\nout #A = 1 when c[#iron-plate] < 10\r\n");
eq(run(good).code, 0, "clean exits 0");
eq(run(good).out, ["ok: 1 file, no problems"]);

const bad = file("bad.billboard.ratio", "input c = red_in\nshow \"a\" c[#iron-plat]\n    show \"b\" 1\nout #A = 1\n");
let r = run(bad);
eq(r.code, 1, "errors exit 1");
eq(r.out, [
  `${bad}:2:12: error: unknown signal '#iron-plat'`,
  `${bad}:3:1: error: unexpected indentation: only lines inside a 'when ...:' or 'every ...:' block are indented`,
  `${bad}:4:1: error: A billboard has no output wires. Remove the out line, or use a Ratio combinator to send signals.`,
  "3 errors, 0 warnings",
]);
const asCombinator = file("out.ratio", "out #A = 1\n");
eq(run(asCombinator).code, 0, "out is fine on a combinator");
eq(run("--billboard", asCombinator).code, 1, "--billboard refuses out");

const md = file("notes.md", "# Notes\n\nText.\n\n```ratio\ninput c = red_in\nshow \"x\" c[#nope]\n```\n");
r = run(md);
eq(r.out[0], `${md}:7:12: error: unknown signal '#nope'`, "Markdown line numbers are the file's");

// Lookups.
r = run("--signal", "green", "circuit");
eq(r.out[0].split(/\s+/).slice(0, 2), ["#electronic-circuit", "item"], "nickname first");
eq(run("--signal", "zzzz-nothing").code, 1, "no match exits 1");
r = run("--builtin", "lach");
eq(r.out[0], 'No built-in "lach". Did you mean: latch?');
eq(run("--builtin", "latch").out[0], "latch(on: a, off: b)");
eq(run().code, 2, "no arguments is a usage error");
eq(run(path.join(tmp, "missing.ratio")).code, 2, "a missing file is a usage error");
eq(distance("lach", "latch"), 1);

// Every nickname points at a signal the game has.
const c = createCompiler(VS);
for (const [nick, target] of Object.entries(NICKNAMES)) {
  const r2 = c.resolve(null, target, null);
  assert.ok(r2.key, `nickname "${nick}" -> ${target}: ${r2.error}`);
  n++;
}
fs.rmSync(tmp, { recursive: true, force: true });
console.log(`ratio-check: ${n} checks passed`);
