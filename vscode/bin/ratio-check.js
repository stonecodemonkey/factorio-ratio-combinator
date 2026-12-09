#!/usr/bin/env node
// ratio-check: the VS Code extension's checker from a terminal, for people and AI assistants
// (ai-instructions plan, A1). Uses the game's own compiler and the data `npm run build` made.
//
//   ratio-check <file>...            check .ratio, .billboard.ratio and Markdown files
//   ratio-check --billboard <file>   check a file as a billboard program
//   ratio-check --signal <words>     find signals by English or internal name
//   ratio-check --builtin <name>     a built-in's form, description and example
//
// Problems print as file:line:col: error|warning: message (1-based). The exit code is 0
// when there are no errors, 1 when there are, and 2 for a usage problem.
const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const USAGE = `Usage:
  ratio-check <file>...            check .ratio, .billboard.ratio and Markdown files
  ratio-check --billboard <file>   check a file as a billboard program
  ratio-check --signal <words>     find signals by English or internal name
  ratio-check --builtin <name>     show a built-in's form, description and example`;

function fail(msg) {
  console.error(msg);
  process.exit(2);
}

function load() {
  if (!fs.existsSync(path.join(ROOT, "data", "prototypes.lua")) || !fs.existsSync(path.join(ROOT, "lua", "ratio", "compiler.lua"))) {
    fail(`ratio-check needs the extension's build: run "npm run build" in ${ROOT}`);
  }
  const { createCompiler } = require(path.join(ROOT, "src", "compile.js"));
  return createCompiler(ROOT);
}

function names() {
  const f = path.join(ROOT, "data", "names.json");
  return fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, "utf8")) : {};
}

const BOARDS = (() => {
  const f = path.join(ROOT, "lua", "board_docs.json");
  return fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, "utf8")) : { board_docs: [], combinator_marker: "-- on the combinator" };
})();

/** The programs in a file: [{ source, firstLine, board }]. */
function programs(file, forceBoard) {
  const text = fs.readFileSync(file, "utf8").replace(/\r\n/g, "\n");
  if (/\.md$/i.test(file)) {
    const fwd = path.resolve(file).split(path.sep).join("/").toLowerCase();
    const boardDoc = BOARDS.board_docs.some((d) => fwd.endsWith("/" + d.toLowerCase()));
    const out = [];
    const re = /^```ratio[ \t]*\n([\s\S]*?)^```/gm;
    let m;
    while ((m = re.exec(text))) {
      const firstLine = text.slice(0, m.index).split("\n").length; // the fence's line; code starts after it
      out.push({ source: m[1], firstLine, board: forceBoard || (boardDoc && !m[1].startsWith(BOARDS.combinator_marker)) });
    }
    return out;
  }
  return [{ source: text, firstLine: 0, board: forceBoard || /\.billboard\.ratio$/i.test(file) }];
}

function check(files, forceBoard) {
  const c = load();
  let errors = 0, warnings = 0;
  for (const file of files) {
    if (!fs.existsSync(file)) fail(`No such file: ${file}`);
    for (const p of programs(file, forceBoard)) {
      for (const prob of c.check(p.source, p.board)) {
        if (prob.severity === "error") errors++; else warnings++;
        console.log(`${file}:${p.firstLine + prob.line + 1}:${prob.col + 1}: ${prob.severity}: ${prob.msg}`);
      }
    }
  }
  const n = files.length;
  console.log(errors || warnings
    ? `${errors} error${errors === 1 ? "" : "s"}, ${warnings} warning${warnings === 1 ? "" : "s"}`
    : `ok: ${n} file${n === 1 ? "" : "s"}, no problems`);
  process.exit(errors ? 1 : 0);
}

// Names players use for things whose game name is different. Searched as well as the
// English and internal names.
const NICKNAMES = {
  "green circuit": "electronic-circuit", "red circuit": "advanced-circuit", "blue circuit": "processing-unit",
  "gear": "iron-gear-wheel", "gears": "iron-gear-wheel", "lds": "low-density-structure",
  "red science": "automation-science-pack", "green science": "logistic-science-pack",
  "black science": "military-science-pack", "grey science": "military-science-pack", "gray science": "military-science-pack",
  "blue science": "chemical-science-pack", "purple science": "production-science-pack",
  "yellow science": "utility-science-pack", "white science": "space-science-pack",
  "petro": "petroleum-gas", "petrol": "petroleum-gas", "acid": "sulfuric-acid",
  "yellow belt": "transport-belt", "red belt": "fast-transport-belt", "blue belt": "express-transport-belt",
  "green belt": "turbo-transport-belt", "yellow inserter": "inserter", "blue inserter": "fast-inserter",
  "green inserter": "bulk-inserter", "stack inserter": "stack-inserter", "qm": "quality-module",
  "pm": "productivity-module", "sm": "speed-module", "em": "efficiency-module", "cable": "copper-cable",
  "green wire": "green-wire", "red wire": "red-wire", "mech armor": "mech-armor",
};

/** Edit distance, for "did you mean". */
function distance(a, b) {
  const d = Array.from({ length: a.length + 1 }, (_, i) => [i, ...Array(b.length).fill(0)]);
  for (let j = 1; j <= b.length; j++) d[0][j] = j;
  for (let i = 1; i <= a.length; i++) {
    for (let j = 1; j <= b.length; j++) {
      d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    }
  }
  return d[a.length][b.length];
}

function findSignals(words) {
  const c = load();
  const english = names();
  const terms = words.join(" ").toLowerCase().split(/[\s_-]+/).filter(Boolean);
  if (!terms.length) fail(USAGE);
  // A nickname, with a module tier after it ("qm 3") or not, points at its game name.
  const phrase = terms.join(" ");
  const tier = phrase.match(/^(.*?)\s*(\d)$/);
  const nick = NICKNAMES[phrase] || (tier && NICKNAMES[tier[1]] && NICKNAMES[tier[1]] + "-" + tier[2]);
  const hits = c.signals()
    .map((s) => ({ ...s, english: english[`${s.kind}/${s.name}`] || "" }))
    .filter((s) => {
      if (nick && (s.name === nick || s.name === nick.replace(/-1$/, ""))) return true;
      const hay = `${s.name} ${s.english}`.toLowerCase().replace(/-/g, " ");
      return terms.every((t) => hay.includes(t));
    })
    .sort((a, b) => (nick ? (b.name === nick) - (a.name === nick) : 0) || (b.kind === "item") - (a.kind === "item")
      || (!a.english - !b.english) || a.form.length - b.form.length || a.form.localeCompare(b.form));
  if (!hits.length) {
    console.log(`No signal matches "${words.join(" ")}".`);
    process.exit(1);
  }
  for (const s of hits.slice(0, 25)) console.log(`#${s.form.padEnd(36)} ${s.kind.padEnd(9)} ${s.english}`);
  if (hits.length > 25) console.log(`... and ${hits.length - 25} more: add words to narrow it`);
  process.exit(0);
}

function builtin(name) {
  const c = load();
  const { current, list } = c.catalogue();
  const exact = list.filter((b) => b.name === name);
  if (!exact.length) {
    const near = [...new Set(list.filter((b) => b.name.includes(name) || name.includes(b.name) || distance(b.name, name) <= 2).map((b) => b.name))];
    console.log(`No built-in "${name}".` + (near.length ? ` Did you mean: ${near.join(", ")}?` : ""));
    process.exit(1);
  }
  for (const b of exact) {
    console.log(b.sig);
    if (b.m > current) console.log(`(arrives in milestone ${b.m}: not available yet)`);
    console.log(`  ${b.desc}`);
    console.log(`  Example: ${b.example}`);
    console.log(`  Group: ${b.group}${b.kind === "prop" ? " (a property: write it after a signal, as sig." + b.name + ")" : ""}`);
  }
  process.exit(0);
}

module.exports = { NICKNAMES, distance };
if (require.main !== module) return;

const args = process.argv.slice(2);
if (!args.length || args[0] === "--help" || args[0] === "-h") {
  console.log(USAGE);
  process.exit(args.length ? 0 : 2);
}
if (args[0] === "--signal") findSignals(args.slice(1));
else if (args[0] === "--builtin") { if (!args[1]) fail(USAGE); builtin(args[1]); }
else if (args[0] === "--billboard") { if (!args[1]) fail(USAGE); check(args.slice(1), true); }
else if (args[0].startsWith("--")) fail(`Unknown option ${args[0]}\n${USAGE}`);
else check(args, false);
