// The extension's compiler host, outside VS Code: the cases V2 promises (vscode-spec 9).
// Run tools/copy_lua.js and tools/build_data.py first.
const assert = require("assert");
const path = require("path");
const { createCompiler, tokenEnd } = require("../src/compile");

const t0 = Date.now();
const { check } = createCompiler(path.resolve(__dirname, ".."));
const loadMs = Date.now() - t0;

const cases = [
  ["clean program", "input c = red_in\nout #iron-plate = c[#iron-plate]\n", false, []],
  ["signal typo", "input c = red_in\nshow \"x\" c[#iron-plat]\n", false,
    [["error", 1, 11, "unknown signal '#iron-plat'"]]],
  ["bad indent", "let a = 1\n   let b = 2\n", false,
    [["error", 1, 0, "unexpected indentation: only lines inside a 'when ...:' or 'every ...:' block are indented"]]],
  ["out on a board", "input c = red_in\nshow \"x\" c[#A]\nout #A = 1\n", true,
    [["error", 2, 0, "A billboard has no output wires. Remove the out line, or use a Ratio combinator to send signals."]]],
  ["out on a combinator", "out #A = 1\n", false, []],
  ["quality signal", "input c = red_in\nshow \"q\" c[#quality-module-2@legendary]\n", true, []],
  ["warning", "input c = red_in\nevery 1s:\n    show \"r\" rose(c[#A] > 0)\n", false,
    [["warning", 2, 13, "'rose' inside an every block only looks once per sample, so changes between samples are missed"]]],
  ["non-ASCII before the error", "show \"Größe…\" c[#A]\n", false, [["error", 0, 14, "unknown name 'c'"]]],
  // More than one error (spec 4.2): the user's sample with three mistakes.
  ["three errors", "input c = red_in\nshow \"a\" c[#iron-plat@legendary]\n    show \"b\" sum(c)\nout #A = 1\n", true, [
    ["error", 1, 11, "unknown signal '#iron-plat'"],
    ["error", 2, 0, "unexpected indentation: only lines inside a 'when ...:' or 'every ...:' block are indented"],
    ["error", 3, 0, "A billboard has no output wires. Remove the out line, or use a Ratio combinator to send signals."],
  ]],
  ["no knock-on unknown name", "input c = red_in\nlet x = c[#nope]\nshow \"x\" x\nshow \"y\" c[#also-nope]\n", false, [
    ["error", 1, 10, "unknown signal '#nope'"],
    ["error", 3, 11, "unknown signal '#also-nope'"],
  ]],
  ["a broken fn takes its calls' errors with it", "fn full(c, c) = c\nshow \"a\" full(red_in, #A)\nshow \"b\" red_in[#bad]\n", false, [
    ["error", 0, 11, "'c' is already a parameter of full"],
    ["error", 2, 16, "unknown signal '#bad'"],
  ]],
  ["an error in a function body names both places", "fn full(c, i) = c[i]\nshow \"a\" full(3, #A)\n", false, [
    ["error", 1, 9, "line 1 in full, called on line 2: only a Bundle can be indexed with [ ], not a Number"],
  ]],
  ["an unused function", "fn twice(x) = x * 2\nshow \"a\" 1\n", false, [
    ["warning", 0, 0, "fn twice is never used"],
  ]],
  ["a bad block header takes its body", "input c = red_in\nevery 1q:\n    show \"a\" c[#A]\nshow \"b\" c[#bad]\n", false, [
    ["error", 1, 7, "unknown number suffix 'q' (use k, M or G for size, or t, s, min or h for time)"],
    ["error", 3, 11, "unknown signal '#bad'"],
  ]],
];

let failed = 0;
for (const [name, src, board, want] of cases) {
  const got = check(src, board).map((p) => [p.severity, p.line, p.col, p.msg]);
  try {
    assert.deepStrictEqual(got, want);
  } catch {
    failed++;
    console.log(`FAIL ${name}\n  got  ${JSON.stringify(got)}\n  want ${JSON.stringify(want)}`);
  }
}
assert.strictEqual(tokenEnd("x c[#iron-plat@rare] y", 4), 19);
assert.strictEqual(tokenEnd("  let b", 2), 5);

const t1 = Date.now();
for (let i = 0; i < 50; i++) check(require("fs").readFileSync(path.join(__dirname, "..", "samples", "storage.billboard.ratio"), "utf8"), true);
console.log(`${cases.length} cases, ${failed} failed; load ${loadMs} ms, a compile ${((Date.now() - t1) / 50).toFixed(1)} ms`);
process.exit(failed ? 1 : 0);
