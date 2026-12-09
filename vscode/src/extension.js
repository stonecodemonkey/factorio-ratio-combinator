// @ts-check
// Ratio for VS Code (vscode-spec): error checks with the game's own compiler.
const vscode = require("vscode");
const fs = require("fs");
const path = require("path");
const { createCompiler, tokenEnd } = require("./compile");
const { registerHelp, scriptRoots } = require("./help");
const { registerAiKit } = require("./aikit");
const { createIcons, registerIcons } = require("./icons");

const DELAY = 300; // ms after the last keystroke (spec 4.1)
const FENCE = /^```ratio[ \t]*\r?\n([\s\S]*?)^```/gm;

/** @type {ReturnType<typeof createCompiler> | undefined} */
let compiler;
/** @type {vscode.DiagnosticCollection} */
let diagnostics;
/** @type {{ board_docs: string[], combinator_marker: string }} */
let boards;
const timers = new Map();

/** @param {vscode.ExtensionContext} context */
function activate(context) {
  const root = context.extensionPath;
  registerAiKit(vscode, context, scriptRoots); // needs no game data, so it comes first
  boards = JSON.parse(fs.readFileSync(path.join(root, "lua", "board_docs.json"), "utf8"));
  try {
    compiler = createCompiler(root);
  } catch (e) {
    vscode.window.showErrorMessage(String(e && e.message ? e.message : e) +
      " Rebuild the extension with npm run build in the vscode folder.");
    return;
  }
  try {
    const icons = createIcons(root);
    registerHelp(context, compiler, icons);
    registerIcons(context, compiler, icons);
  } catch (e) {
    vscode.window.showErrorMessage(String(e && e.message ? e.message : e));
  }
  diagnostics = vscode.languages.createDiagnosticCollection("ratio");
  context.subscriptions.push(
    diagnostics,
    vscode.workspace.onDidOpenTextDocument((d) => schedule(d, 0)),
    vscode.workspace.onDidChangeTextDocument((e) => schedule(e.document, DELAY)),
    vscode.workspace.onDidCloseTextDocument((d) => diagnostics.delete(d.uri)),
  );
  for (const d of vscode.workspace.textDocuments) schedule(d, 0);
}

/** @param {vscode.TextDocument} doc */
function wanted(doc) {
  return doc.languageId === "ratio" || doc.languageId === "markdown";
}

/** @param {vscode.TextDocument} doc @param {number} delay */
function schedule(doc, delay) {
  if (!wanted(doc)) return;
  const key = doc.uri.toString();
  clearTimeout(timers.get(key));
  timers.set(key, setTimeout(() => {
    timers.delete(key);
    run(doc);
  }, delay));
}

/** @param {vscode.TextDocument} doc */
function run(doc) {
  if (!compiler || doc.isClosed) return;
  const text = doc.getText();
  /** @type {vscode.Diagnostic[]} */
  const found = [];
  if (doc.languageId === "ratio") {
    const board = doc.fileName.toLowerCase().endsWith(".billboard.ratio");
    found.push(...problems(text, board, 0, doc));
  } else {
    const boardDoc = isBoardDoc(doc.fileName);
    FENCE.lastIndex = 0;
    let m;
    while ((m = FENCE.exec(text))) {
      const src = m[1].replace(/\r\n/g, "\n");
      const firstLine = doc.positionAt(m.index).line + 1;
      const board = boardDoc && !src.startsWith(boards.combinator_marker);
      found.push(...problems(src, board, firstLine, doc));
    }
  }
  diagnostics.set(doc.uri, found);
}

/** A Markdown file whose ratio blocks are billboard programs (tests/board_docs.json). */
function isBoardDoc(fileName) {
  const f = fileName.split(path.sep).join("/").toLowerCase();
  return boards.board_docs.some((d) => f.endsWith("/" + d.toLowerCase()));
}

/**
 * @param {string} src @param {boolean} board @param {number} lineOffset
 * @param {vscode.TextDocument} doc
 */
function problems(src, board, lineOffset, doc) {
  return compiler.check(src.replace(/\r\n/g, "\n"), board).map((p) => {
    const line = Math.min(p.line + lineOffset, doc.lineCount - 1);
    const text = doc.lineAt(line).text;
    let start = p.col, end = tokenEnd(text, p.col);
    if (end <= start) {
      // Nothing to point at (an indent, the end of the line): underline the line's text.
      start = text.length - text.trimStart().length;
      end = Math.max(text.length, start + 1);
    }
    const d = new vscode.Diagnostic(new vscode.Range(line, start, line, end), p.msg,
      p.severity === "error" ? vscode.DiagnosticSeverity.Error : vscode.DiagnosticSeverity.Warning);
    d.source = board ? "Ratio billboard" : "Ratio";
    return d;
  });
}

function deactivate() {
  for (const t of timers.values()) clearTimeout(t);
}

module.exports = { activate, deactivate };
