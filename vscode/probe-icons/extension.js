// V0 probe: can an inline decoration draw a game icon at text height without moving the
// text? Draws icons before #signals and [item=...] tags in .ratio files.
const vscode = require("vscode");
const fs = require("fs");
const path = require("path");

const ICONS = path.join(__dirname, "icons");
const types = new Map();

function typeFor(file) {
  if (!types.has(file)) {
    types.set(file, vscode.window.createTextEditorDecorationType({
      before: {
        contentIconPath: vscode.Uri.file(path.join(ICONS, file)),
        width: "1.1em",
        height: "1.1em",
        margin: "0 0.15em 0 0",
        textDecoration: "; vertical-align: text-bottom; background-size: contain; background-repeat: no-repeat",
      },
    }));
  }
  return types.get(file);
}

const PATTERNS = [
  /#(?:[a-z]+:)?([\w-]+)(?:@(\w+))?/g,
  /\[(?:item|fluid|virtual-signal)=([\w-]+)(?:,quality=(\w+))?\]/g,
];

function update(editor) {
  if (!editor || !editor.document.fileName.endsWith(".ratio")) return;
  const text = editor.document.getText();
  const ranges = new Map();
  for (const re of PATTERNS) {
    re.lastIndex = 0;
    let m;
    while ((m = re.exec(text))) {
      let name = m[1].length === 1 ? "signal-" + m[1] : m[1];
      const q = m[2] && m[2] !== "normal" ? "@" + m[2] : "";
      const file = name + q + ".png";
      if (!fs.existsSync(path.join(ICONS, file))) continue;
      const pos = editor.document.positionAt(m.index);
      if (!ranges.has(file)) ranges.set(file, []);
      ranges.get(file).push(new vscode.Range(pos, pos));
    }
  }
  for (const [file, t] of types) if (!ranges.has(file)) editor.setDecorations(t, []);
  for (const [file, rs] of ranges) editor.setDecorations(typeFor(file), rs);
}

function activate(context) {
  update(vscode.window.activeTextEditor);
  context.subscriptions.push(
    vscode.window.onDidChangeActiveTextEditor(update),
    vscode.workspace.onDidChangeTextDocument((e) => {
      const ed = vscode.window.activeTextEditor;
      if (ed && e.document === ed.document) update(ed);
    }),
  );
}

module.exports = { activate, deactivate() {} };
