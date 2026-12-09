// @ts-check
// The game's icons in the text (vscode-spec 6). Icons are drawn by tools/build_icons.py into
// data/icons/<kind>/<name>.png from the player's own install. Before each #signal and each
// rich-text tag goes an inline decoration whose CSS background is the icon, sized to the
// font, with the quality badge over its lower left corner (V0: contentIconPath ignores size).
const vscode = require("vscode");
const fs = require("fs");
const path = require("path");

const SIGNAL = /#(?:(item|fluid|virtual|recipe|entity|location|asteroid|quality):)?([\w][\w-]*)(?:@([\w][\w-]*))?/g;
const TAG = /\[(item|fluid|virtual-signal|recipe|entity|space-location|quality)=([\w-]+)(?:,quality=([\w-]+))?\]/g;
const KIND_OF_TAG = { item: "item", fluid: "fluid", "virtual-signal": "virtual", recipe: "recipe", entity: "entity", "space-location": "location", quality: "quality" };
const KIND_OF_TYPE = { "space-location": "location", "asteroid-chunk": "asteroid" };

/** Reads icons as data URIs, once each. */
function createIcons(root) {
  const dir = path.join(root, "data", "icons");
  const cache = new Map();
  function uri(rel) {
    if (!cache.has(rel)) {
      const f = path.join(dir, rel + ".png");
      cache.set(rel, fs.existsSync(f) ? "data:image/png;base64," + fs.readFileSync(f).toString("base64") : null);
    }
    return cache.get(rel);
  }
  return {
    /** @param {string} kind a Ratio kind word @param {string} name */
    icon: (kind, name) => uri(`${kind}/${name}`),
    /** @param {string} quality */
    badge: (quality) => (quality && quality !== "normal" ? uri(`badge/${quality}`) : null),
    /** Markdown for a hover or completion: the icon, with the badge beside it. */
    markdown(kind, name, quality) {
      const i = uri(`${kind}/${name}`);
      if (!i) return "";
      const b = quality && quality !== "normal" ? uri(`badge/${quality}`) : null;
      return `![](${i}|width=32,height=32)` + (b ? ` ![](${b}|width=16,height=16)` : "") + "\n\n";
    },
  };
}

/**
 * @param {vscode.ExtensionContext} context
 * @param {ReturnType<typeof import("./compile").createCompiler>} compiler
 * @param {ReturnType<typeof createIcons>} icons
 */
function registerIcons(context, compiler, icons) {
  /** @type {Map<string, vscode.TextEditorDecorationType>} */
  const types = new Map();
  const resolved = new Map();
  const timers = new Map();

  function mode() {
    return vscode.workspace.getConfiguration("ratio").get("icons", "inline");
  }

  /** The kind word, name and quality a written #signal stands for, or null. */
  function resolve(kind, name, quality) {
    const text = `${kind || ""}:${name}@${quality || ""}`;
    if (!resolved.has(text)) {
      const r = compiler.resolve(kind, name, quality);
      if (r.error) resolved.set(text, null);
      else {
        const [type, n, q] = r.key.split("/");
        resolved.set(text, { kind: KIND_OF_TYPE[type] || type, name: n, quality: q });
      }
    }
    return resolved.get(text);
  }

  function typeFor(kind, name, quality) {
    const id = `${kind}/${name}@${quality}`;
    if (types.has(id)) return types.get(id);
    const icon = icons.icon(kind, name);
    if (!icon) {
      types.set(id, null);
      return null;
    }
    const badge = icons.badge(quality);
    const bg = (badge ? `url("${badge}") no-repeat left bottom / 50% 50%, ` : "") + `url("${icon}") no-repeat center / contain`;
    const t = vscode.window.createTextEditorDecorationType({
      before: {
        contentText: " ",
        width: "1.2em",
        margin: "0 0.15em 0 0",
        textDecoration: `none; display: inline-block; vertical-align: middle; height: 1.2em; background: ${bg}`,
      },
    });
    types.set(id, t);
    return t;
  }

  /** @param {vscode.TextEditor} ed */
  function update(ed) {
    if (!ed || ed.document.languageId !== "ratio") return;
    /** @type {Map<vscode.TextEditorDecorationType, vscode.Range[]>} */
    const ranges = new Map();
    if (mode() === "inline") {
      const doc = ed.document;
      for (let i = 0; i < doc.lineCount; i++) {
        const line = doc.lineAt(i).text;
        const code = line.replace(/--.*$/, (c) => " ".repeat(c.length)); // not in comments
        const add = (at, s) => {
          if (!s) return;
          const t = typeFor(s.kind, s.name, s.quality);
          if (!t) return;
          if (!ranges.has(t)) ranges.set(t, []);
          ranges.get(t).push(new vscode.Range(i, at, i, at));
        };
        let m;
        SIGNAL.lastIndex = 0;
        while ((m = SIGNAL.exec(code))) {
          if (inString(code, m.index)) continue;
          add(m.index, resolve(m[1], m[2], m[3]));
        }
        TAG.lastIndex = 0;
        while ((m = TAG.exec(line))) {
          add(m.index, { kind: KIND_OF_TAG[m[1]], name: m[2], quality: m[3] || "normal" });
        }
      }
    }
    for (const t of types.values()) if (t && !ranges.has(t)) ed.setDecorations(t, []);
    for (const [t, rs] of ranges) ed.setDecorations(t, rs);
  }

  function later(ed, delay) {
    if (!ed) return;
    const key = ed.document.uri.toString();
    clearTimeout(timers.get(key));
    timers.set(key, setTimeout(() => { timers.delete(key); update(ed); }, delay));
  }

  context.subscriptions.push(
    vscode.window.onDidChangeVisibleTextEditors((eds) => eds.forEach((e) => later(e, 0))),
    vscode.workspace.onDidChangeTextDocument((e) => {
      for (const ed of vscode.window.visibleTextEditors) if (ed.document === e.document) later(ed, 150);
    }),
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (e.affectsConfiguration("ratio.icons")) vscode.window.visibleTextEditors.forEach((ed) => later(ed, 0));
    }),
    { dispose: () => { for (const t of types.values()) if (t) t.dispose(); } },
  );
  vscode.window.visibleTextEditors.forEach((ed) => later(ed, 0));
}

/** Whether index i of a line is inside a "string". */
function inString(line, i) {
  let quotes = 0;
  for (let k = 0; k < i; k++) {
    if (line[k] === "\\" && line[k + 1] === '"') { k++; continue; }
    if (line[k] === '"') quotes++;
  }
  return quotes % 2 === 1;
}

module.exports = { createIcons, registerIcons, inString };
