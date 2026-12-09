// @ts-check
// Ratio: Add AI instructions to this folder (the AI plan's A4). Copies the kit the build
// takes from ../ai/kit (the ratio-scripts skill for Claude Code and Copilot, CLAUDE.md and
// the Copilot instruction files) into a folder of the player's.
//
// copyKit never overwrites a file the player wrote: a file that already exists is replaced
// only when it carries the kit's marker, the generator's name, which every kit file has.
const fs = require("fs");
const path = require("path");

const MARKER = "build_ai_reference.py";

/** Every file under dir, as paths relative to it with forward slashes. @param {string} dir */
function listFiles(dir) {
  /** @type {string[]} */
  const out = [];
  const walk = (/** @type {string} */ d, /** @type {string} */ rel) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true })) {
      if (e.isDirectory()) walk(path.join(d, e.name), rel + e.name + "/");
      else out.push(rel + e.name);
    }
  };
  walk(dir, "");
  return out.sort();
}

/**
 * What copying the kit into target would do, without doing it.
 * @param {string} kit @param {string} target
 * @returns {{ write: string[], same: string[], keep: string[] }}
 *   write: new or the kit's own older files; same: already current; keep: the player's own files
 */
function planKit(kit, target) {
  const plan = { write: /** @type {string[]} */ ([]), same: /** @type {string[]} */ ([]), keep: /** @type {string[]} */ ([]) };
  for (const rel of listFiles(kit)) {
    const dest = path.join(target, ...rel.split("/"));
    if (!fs.existsSync(dest)) { plan.write.push(rel); continue; }
    const now = fs.readFileSync(dest, "utf8");
    const next = fs.readFileSync(path.join(kit, ...rel.split("/")), "utf8");
    if (now.replace(/\r\n/g, "\n") === next.replace(/\r\n/g, "\n")) plan.same.push(rel);
    else if (now.includes(MARKER)) plan.write.push(rel);
    else plan.keep.push(rel);
  }
  return plan;
}

/** Copy the files plan.write names. @param {string} kit @param {string} target @param {string[]} files */
function copyFiles(kit, target, files) {
  for (const rel of files) {
    const dest = path.join(target, ...rel.split("/"));
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    fs.copyFileSync(path.join(kit, ...rel.split("/")), dest);
  }
}

/** True if a command named name is on the PATH. @param {string} name */
function onPath(name) {
  const exts = process.platform === "win32" ? (process.env.PATHEXT || ".CMD;.EXE").split(";") : [""];
  for (const dir of (process.env.PATH || "").split(path.delimiter)) {
    if (!dir) continue;
    for (const ext of exts) {
      if (fs.existsSync(path.join(dir, name + ext.toLowerCase())) || fs.existsSync(path.join(dir, name + ext))) return true;
    }
  }
  return false;
}

/**
 * Registers the command. vscode is passed in, so the rest of this file loads without it.
 * @param {any} vscode @param {any} context @param {() => string[]} scriptFolders
 */
function registerAiKit(vscode, context, scriptFolders) {
  const kit = path.join(context.extensionPath, "kit");
  context.subscriptions.push(vscode.commands.registerCommand("ratio.addAiInstructions", async () => {
    if (!fs.existsSync(kit)) {
      vscode.window.showErrorMessage("This build of the Ratio extension has no AI kit. Rebuild it with npm run build in the vscode folder.");
      return;
    }
    const seen = new Set();
    const picks = [];
    for (const dir of scriptFolders()) {
      if (fs.existsSync(dir) && !seen.has(dir)) { seen.add(dir); picks.push({ label: path.basename(dir), description: dir, detail: "Your scripts folder", dir }); }
    }
    for (const f of vscode.workspace.workspaceFolders || []) {
      const dir = f.uri.fsPath;
      if (!seen.has(dir)) { seen.add(dir); picks.push({ label: f.name, description: dir, detail: "Workspace folder", dir }); }
    }
    picks.push({ label: "Choose a folder…", dir: "" });
    const pick = await vscode.window.showQuickPick(picks, { placeHolder: "Add the Ratio AI instructions (for Claude Code and GitHub Copilot) to which folder?" });
    if (!pick) return;
    let target = pick.dir;
    if (!target) {
      const chosen = await vscode.window.showOpenDialog({ canSelectFolders: true, canSelectFiles: false, openLabel: "Add AI instructions here" });
      if (!chosen || !chosen.length) return;
      target = chosen[0].fsPath;
    }
    const plan = planKit(kit, target);
    if (!plan.write.length) {
      vscode.window.showInformationMessage(`The Ratio AI instructions in ${target} are already up to date.` + keptNote(plan.keep));
      return;
    }
    const go = await vscode.window.showInformationMessage(
      `Write ${plan.write.length} files into ${target}?` + keptNote(plan.keep),
      { modal: true, detail: plan.write.join("\n") }, "Write");
    if (go !== "Write") return;
    copyFiles(kit, target, plan.write);
    const check = onPath("ratio-check") ? ""
      : " The AI checks scripts with ratio-check, which isn't on your PATH: run npm link once in the Ratio repository's vscode folder.";
    vscode.window.showInformationMessage(`Added the Ratio AI instructions to ${target}. Ask Claude Code or Copilot for a Ratio script there, or type /ratio-scripts.` + check);
  }));
}

/** @param {string[]} keep */
function keptNote(keep) {
  if (!keep.length) return "";
  return ` Left alone, because you wrote them: ${keep.join(", ")}. Add a line there saying to use the ratio-scripts skill for Ratio scripts.`;
}

module.exports = { planKit, copyFiles, listFiles, onPath, registerAiKit, MARKER };
