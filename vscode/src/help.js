// @ts-check
// Help while typing (vscode-spec 5): hovers, completion, go to definition and the library
// scripts. Everything comes from the game's own files: the built-in catalogue and the
// library through host.lua, signal names from the game's export, English names from the
// game's locale.
const vscode = require("vscode");
const fs = require("fs");
const path = require("path");

const KEYWORDS = {
  declaration: "input const let mem fn",
  statement: "out request show alert warn when every if then else return",
  operator: "where each by in and or not",
  constant: "true false none",
  wire: "red green red_in green_in both_in it sig",
};
const QUALITIES = ["normal", "uncommon", "rare", "epic", "legendary"];
const KIND_WORDS = ["item", "fluid", "virtual", "recipe", "entity", "location", "asteroid", "quality"];
// The rich-text tag for each kind word, as the game's rich text names them.
const TAG_OF_KIND = { item: "item", fluid: "fluid", virtual: "virtual-signal", recipe: "recipe", entity: "entity", location: "space-location", quality: "quality" }; // no tag for asteroid chunks
const KIND_OF_TAG = Object.fromEntries(Object.entries(TAG_OF_KIND).map(([k, t]) => [t, k]));
const SIGNAL_AT = /#(?:(item|fluid|virtual|recipe|entity|location|asteroid|quality):)?([\w][\w-]*)(?:@([\w][\w-]*))?/g;
const DECL = /^\s*(input|const|let|mem)\s+([A-Za-z_]\w*)/;
// Spec 19.2: a function, at the start of a line: fn name(params)
const FN = /^fn\s+([A-Za-z_]\w*)\s*\(([^)]*)\)/;

/**
 * @param {vscode.ExtensionContext} context
 * @param {ReturnType<typeof import("./compile").createCompiler>} compiler
 */
function registerHelp(context, compiler, icons) {
  const iconsOn = () => vscode.workspace.getConfiguration("ratio").get("icons", "inline") !== "off";
  const root = context.extensionPath;
  const names = JSON.parse(fs.readFileSync(path.join(root, "data", "names.json"), "utf8"));
  const { current, list: builtins } = compiler.catalogue();
  const byName = new Map(builtins.filter((b) => b.kind !== "prop").map((b) => [b.name, b]));
  const props = builtins.filter((b) => b.kind === "prop");
  const library = compiler.library();
  const signals = compiler.signals().map((s) => ({ ...s, english: names[`${s.kind}/${s.name}`] }));
  const ofKind = (k) => signals.filter((s) => s.kind === k);
  // Fields of the record globals, read from their signatures: "logistics.exists, .contents".
  const fields = new Map();
  for (const b of builtins) {
    if (b.kind !== "global") continue;
    const fs_ = [...b.sig.matchAll(/(?:^|, )(?:\w+)?\.(\w+)/g)].map((m) => m[1]);
    if (fs_.length) fields.set(b.name, fs_);
  }

  const selector = { language: "ratio" };

  // ---- Hover --------------------------------------------------------------------------
  context.subscriptions.push(vscode.languages.registerHoverProvider(selector, {
    provideHover(doc, pos) {
      const line = doc.lineAt(pos.line).text;
      const sig = signalAt(line, pos.character);
      if (sig) return new vscode.Hover(signalHover(sig), sig.range(pos.line));
      const tag = tagAt(line, pos.character);
      if (tag) return new vscode.Hover(signalHover(tag), tag.range(pos.line));
      const wr = doc.getWordRangeAtPosition(pos, /[A-Za-z_]\w*/);
      if (!wr) return;
      const word = doc.getText(wr);
      const before = line.slice(0, wr.start.character);
      if (before.endsWith(".")) {
        const p = props.find((x) => x.name === word);
        if (p) return new vscode.Hover(builtinHover(p), wr);
        return;
      }
      const decl = findDecl(doc, word);
      if (decl) {
        const md = new vscode.MarkdownString();
        if (decl.kind === "fn") {
          md.appendCodeblock(`fn ${decl.name}(${decl.params.join(", ")})`, "ratio");
          md.appendMarkdown(`Your function, defined on line ${decl.line + 1}`);
          return new vscode.Hover(md, wr);
        }
        md.appendCodeblock(doc.lineAt(decl.line).text.trim(), "ratio");
        md.appendMarkdown(`\`${decl.kind}\`, declared on line ${decl.line + 1}`);
        return new vscode.Hover(md, wr);
      }
      const b = byName.get(word);
      if (b) return new vscode.Hover(builtinHover(b), wr);
    },
  }));

  function builtinHover(b) {
    const md = new vscode.MarkdownString();
    md.appendCodeblock(b.sig, "ratio");
    if (b.m > current) md.appendMarkdown(`*Arrives in milestone ${b.m}: not available yet.*\n\n`);
    md.appendMarkdown(`${b.desc}\n\n*${b.group}.* Example:`);
    md.appendCodeblock(b.example, "ratio");
    return md;
  }

  function signalHover(s) {
    const md = new vscode.MarkdownString();
    const r = compiler.resolve(s.kind, s.name, s.quality);
    if (r.error) {
      md.appendMarkdown(`**Unknown:** ${r.error}`);
      return md;
    }
    const [type, name, quality] = r.key.split("/");
    const kind = { "space-location": "location", "asteroid-chunk": "asteroid" }[type] || type;
    const english = names[`${kind}/${name}`];
    if (icons && iconsOn()) md.appendMarkdown(icons.markdown(kind, name, quality));
    md.appendMarkdown(`**${english || name}**${quality !== "normal" ? ` (${quality})` : ""}\n\n`);
    md.appendMarkdown(`${kind} \`${name}\``);
    if (kind === "item") {
      const f = compiler.facts(r.key);
      if (f.stack) md.appendMarkdown(` · stack ${f.stack}`);
      if (f.spoil) md.appendMarkdown(` · spoils in ${fmtTicks(f.spoil)}`);
    }
    return md;
  }

  // ---- Go to definition ---------------------------------------------------------------
  context.subscriptions.push(vscode.languages.registerDefinitionProvider(selector, {
    provideDefinition(doc, pos) {
      const wr = doc.getWordRangeAtPosition(pos, /[A-Za-z_]\w*/);
      if (!wr) return;
      const decl = findDecl(doc, doc.getText(wr));
      if (decl) return new vscode.Location(doc.uri, new vscode.Position(decl.line, decl.col));
    },
  }));

  // ---- Completion ---------------------------------------------------------------------
  context.subscriptions.push(vscode.languages.registerCompletionItemProvider(selector, {
    provideCompletionItems(doc, pos) {
      const before = doc.lineAt(pos.line).text.slice(0, pos.character);
      const inString = (before.match(/"/g) || []).length % 2 === 1;
      if (inString) return tagCompletions(before);
      let m;
      if ((m = before.match(/#[\w:-]*@([\w-]*)$/))) return QUALITIES.map((q) => item(q, vscode.CompletionItemKind.EnumMember, "quality"));
      if ((m = before.match(/#(item|fluid|virtual|recipe|entity|location|asteroid|quality):([\w-]*)$/))) {
        return ofKind(m[1]).map((s) => signalItem(s, s.name));
      }
      if ((m = before.match(/#([\w-]*)$/))) {
        const items = signals.map((s) => signalItem(s, s.form));
        for (const k of KIND_WORDS) {
          const c = item(k + ":", vscode.CompletionItemKind.Folder, `only ${k} signals`);
          c.command = { title: "", command: "editor.action.triggerSuggest" };
          c.sortText = "0" + k;
          items.push(c);
        }
        return items;
      }
      if ((m = before.match(/(?:(\w+)|[\])])\.(\w*)$/))) {
        if (m[1] && /^\d/.test(m[1])) return [];
        const f = fields.get(m[1]);
        if (f) return f.map((x) => item(x, vscode.CompletionItemKind.Field, m[1] + "." + x));
        return props.map((p) => { const c = item(p.name, vscode.CompletionItemKind.Property, p.sig); c.documentation = builtinHover(p); return c; });
      }
      const items = [];
      for (const [what, ws] of Object.entries(KEYWORDS)) {
        for (const w of ws.split(" ")) items.push(item(w, vscode.CompletionItemKind.Keyword, what));
      }
      for (const q of QUALITIES) items.push(item(q, vscode.CompletionItemKind.EnumMember, "quality"));
      for (const b of byName.values()) {
        const c = item(b.name, b.kind === "fn" ? vscode.CompletionItemKind.Function : vscode.CompletionItemKind.Variable, b.sig);
        if (b.kind === "fn") c.insertText = new vscode.SnippetString(`${b.name}($0)`);
        c.documentation = builtinHover(b);
        items.push(c);
      }
      for (const d of decls(doc)) {
        if (d.kind === "fn") {
          const c = item(d.name, vscode.CompletionItemKind.Function, `fn ${d.name}(${d.params.join(", ")}), line ${d.line + 1}`);
          c.insertText = new vscode.SnippetString(`${d.name}($0)`);
          items.push(c);
        } else {
          items.push(item(d.name, vscode.CompletionItemKind.Variable, `${d.kind}, line ${d.line + 1}`));
        }
      }
      return items;
    },
  }, "#", "@", ":", ".", "[", "=", ","));

  function tagCompletions(before) {
    let m;
    if ((m = before.match(/\[(item|fluid|virtual-signal|recipe|entity|space-location)=[\w-]+,([\w-]*)$/))) {
      return ["quality=normal", "quality=uncommon", "quality=rare", "quality=epic", "quality=legendary"]
        .map((t) => item(t, vscode.CompletionItemKind.EnumMember, "quality badge"));
    }
    if ((m = before.match(/\[(item|fluid|virtual-signal|recipe|entity|space-location|quality)=([\w-]*)$/))) {
      return ofKind(KIND_OF_TAG[m[1]]).map((s) => signalItem(s, s.name));
    }
    if ((m = before.match(/\[([\w-]*)$/))) {
      return Object.values(TAG_OF_KIND).map((t) => {
        const c = item(t + "=", vscode.CompletionItemKind.Folder, "rich-text icon");
        c.command = { title: "", command: "editor.action.triggerSuggest" };
        return c;
      });
    }
    return [];
  }

  function signalItem(s, text) {
    const c = new vscode.CompletionItem({ label: text, description: s.english || "" }, vscode.CompletionItemKind.Constant);
    c.detail = `${s.kind} ${s.name}`;
    c.filterText = text + " " + (s.english || "");
    c.insertText = text;
    c.sortText = (s.english ? "1" : "2") + text;
    if (icons && iconsOn()) {
      const pic = icons.markdown(s.kind, s.name, "normal");
      if (pic) c.documentation = new vscode.MarkdownString(pic + `**${s.english || s.name}**`);
    }
    return c;
  }

  // ---- The library --------------------------------------------------------------------
  context.subscriptions.push(vscode.commands.registerCommand("ratio.insertLibraryScript", async () => {
    const ed = vscode.window.activeTextEditor;
    if (!ed) return;
    const own = ownScripts();
    const picks = [
      ...(own.length ? [{ label: "Your scripts", kind: vscode.QuickPickItemKind.Separator }] : []),
      ...own.map((e) => ({ label: e.title, description: e.file, e })),
      { label: "The game's library", kind: vscode.QuickPickItemKind.Separator },
      ...library.map((e) => ({ label: e.title, description: e.name, e })),
    ];
    const pick = await vscode.window.showQuickPick(picks, { placeHolder: "Insert a script: yours, or the editor's Load script list", matchOnDescription: true });
    if (!pick || !pick.e) return;
    const text = ed.document.getText();
    await ed.edit((b) => {
      if (text.trim() === "") b.replace(new vscode.Range(0, 0, ed.document.lineCount, 0), pick.e.source);
      else b.insert(ed.selection.active, pick.e.source);
    });
  }));
}

/** The folders that hold the user's own scripts: the setting, or _scripts in each workspace folder. */
function scriptRoots() {
  const setting = vscode.workspace.getConfiguration("ratio").get("scriptsFolder");
  return setting ? [String(setting)]
    : (vscode.workspace.workspaceFolders || []).map((f) => path.join(f.uri.fsPath, "_scripts"));
}

/**
 * The user's own scripts (vscode-spec 5): every .ratio file in the folder the setting
 * ratio.scriptsFolder names, or else in a _scripts folder at the top of a workspace folder.
 * The title is the first comment line.
 */
function ownScripts() {
  const roots = scriptRoots();
  const out = [];
  const walk = (dir, rel) => {
    let entries;
    try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
    for (const e of entries) {
      const full = path.join(dir, e.name);
      if (e.isDirectory()) walk(full, rel + e.name + "/");
      else if (e.name.toLowerCase().endsWith(".ratio")) {
        const source = fs.readFileSync(full, "utf8").replace(/\r\n/g, "\n");
        const first = source.split("\n").find((l) => l.trim().startsWith("--"));
        const title = first ? first.replace(/^\s*--\s*/, "").trim() : e.name;
        out.push({ title, file: rel + e.name, source });
      }
    }
  };
  for (const r of roots) walk(r, "");
  return out.sort((a, b) => a.file.localeCompare(b.file));
}

function item(label, kind, detail) {
  const c = new vscode.CompletionItem(label, kind);
  c.detail = detail;
  return c;
}

/** Declarations in the document: input, const, let and mem lines, and fn definitions. */
function decls(doc) {
  const out = [];
  for (let i = 0; i < doc.lineCount; i++) {
    const t = doc.lineAt(i).text;
    let m = t.match(DECL);
    if (m) out.push({ kind: m[1], name: m[2], line: i, col: t.indexOf(m[2], t.indexOf(m[1]) + m[1].length) });
    else if ((m = t.match(FN))) {
      const params = m[2].split(",").map((p) => p.trim()).filter((p) => p);
      out.push({ kind: "fn", name: m[1], params, line: i, col: t.indexOf(m[1], 2) });
    }
  }
  return out;
}
function findDecl(doc, name) {
  return decls(doc).find((d) => d.name === name);
}

/** The #signal under character ch, if any. */
function signalAt(line, ch) {
  SIGNAL_AT.lastIndex = 0;
  let m;
  while ((m = SIGNAL_AT.exec(line))) {
    const start = m.index, end = m.index + m[0].length;
    if (ch >= start && ch <= end) {
      return { kind: m[1], name: m[2], quality: m[3], range: (ln) => new vscode.Range(ln, start, ln, end) };
    }
  }
}

/** The rich-text tag under character ch, if any: [item=iron-plate,quality=rare]. */
function tagAt(line, ch) {
  const re = /\[(item|fluid|virtual-signal|recipe|entity|space-location|quality)=([\w-]+)(?:,quality=([\w-]+))?\]/g;
  let m;
  while ((m = re.exec(line))) {
    const start = m.index, end = m.index + m[0].length;
    if (ch >= start && ch <= end) {
      return { kind: KIND_OF_TAG[m[1]], name: m[2], quality: m[3], range: (ln) => new vscode.Range(ln, start, ln, end) };
    }
  }
}

function fmtTicks(t) {
  const s = t / 60;
  if (s >= 3600) return (s / 3600).toFixed(1).replace(/\.0$/, "") + " h";
  if (s >= 60) return (s / 60).toFixed(1).replace(/\.0$/, "") + " min";
  return s + " s";
}

module.exports = { registerHelp, signalAt, tagAt, ownScripts, scriptRoots };
