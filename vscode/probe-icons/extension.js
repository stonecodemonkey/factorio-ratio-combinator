// V0 probe: can an inline decoration draw a game icon at text height without moving the
// text? Two ways side by side:
//   A, before #signals: a CSS background (data URI) sized to 1em, so it follows the font
//   B, before [item=...] tags: contentIconPath with a PNG pre-scaled to 16 px
const vscode = require("vscode");
const fs = require("fs");
const path = require("path");

const ICONS = path.join(__dirname, "icons");
const ICONS16 = path.join(__dirname, "icons16");
const types = new Map();

function typeFor(way, file) {
  const id = way + file;
  if (!types.has(id)) {
    let before;
    if (way === "A") {
      const data = fs.readFileSync(path.join(ICONS, file)).toString("base64");
      before = {
        contentText: " ",
        width: "1.2em",
        textDecoration: `none; display: inline-block; vertical-align: middle; height: 1.2em; ` +
          `background: url("data:image/png;base64,${data}") no-repeat center / contain`,
        margin: "0 0.15em 0 0",
      };
    } else {
      before = { contentIconPath: vscode.Uri.file(path.join(ICONS16, file)), margin: "0 0.15em 0 0" };
    }
    types.set(id, vscode.window.createTextEditorDecorationType({ before }));
  }
  return types.get(id);
}

const PATTERNS = [
  ["A", /#(?:[a-z]+:)?([\w-]+)(?:@(\w+))?/g],
  ["B", /\[(?:item|fluid|virtual-signal)=([\w-]+)(?:,quality=(\w+))?\]/g],
];

function update(editor) {
  if (!editor || !editor.document.fileName.endsWith(".ratio")) return;
  const text = editor.document.getText();
  const ranges = new Map();
  for (const [way, re] of PATTERNS) {
    re.lastIndex = 0;
    let m;
    while ((m = re.exec(text))) {
      const name = m[1].length === 1 ? "signal-" + m[1] : m[1];
      const q = m[2] && m[2] !== "normal" ? "@" + m[2] : "";
      const file = name + q + ".png";
      if (!fs.existsSync(path.join(ICONS, file))) continue;
      const pos = editor.document.positionAt(m.index);
      const id = way + file;
      if (!ranges.has(id)) ranges.set(id, { way, file, rs: [] });
      ranges.get(id).rs.push(new vscode.Range(pos, pos));
    }
  }
  for (const [id, t] of types) if (!ranges.has(id)) editor.setDecorations(t, []);
  for (const { way, file, rs } of ranges.values()) editor.setDecorations(typeFor(way, file), rs);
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
