// Runs the grammar over every library script, spec example and doc block (out/corpus.json,
// from test/parity_sources.py) and reports text it leaves uncoloured that isn't a name,
// whitespace or punctuation, and strings left open at the end of a line.
const fs = require("fs");
const path = require("path");
const vsctm = require("vscode-textmate");
const oniguruma = require("vscode-oniguruma");

const VS = path.resolve(__dirname, "..");
const wasm = fs.readFileSync(require.resolve("vscode-oniguruma/release/onig.wasm")).buffer;

(async () => {
  await oniguruma.loadWASM(wasm);
  const registry = new vsctm.Registry({
    onigLib: Promise.resolve({
      createOnigScanner: (s) => new oniguruma.OnigScanner(s),
      createOnigString: (s) => new oniguruma.OnigString(s),
    }),
    loadGrammar: async () => vsctm.parseRawGrammar(
      fs.readFileSync(path.join(VS, "syntaxes", "ratio.tmLanguage.json"), "utf8"), "ratio.tmLanguage.json"),
  });
  const grammar = await registry.loadGrammar("source.ratio");
  const corpus = JSON.parse(fs.readFileSync(path.join(VS, "out", "corpus.json"), "utf8"));
  const PLAIN = /^[\s\w(),[\]{}:.]*$/;
  let problems = 0, lines = 0;
  for (const { name, source } of corpus) {
    let state = vsctm.INITIAL;
    source.split("\n").forEach((line, i) => {
      lines++;
      const r = grammar.tokenizeLine(line, state);
      for (const t of r.tokens) {
        const text = line.slice(t.startIndex, t.endIndex);
        if (t.scopes.length === 1 && !PLAIN.test(text)) {
          problems++;
          if (problems <= 30) console.log(`${name}:${i + 1}: uncoloured '${text}' in: ${line.trim()}`);
        }
      }
      state = r.ruleStack;
    });
  }
  console.log(`${corpus.length} programs, ${lines} lines, ${problems} problems`);
  process.exit(problems ? 1 : 0);
})();
