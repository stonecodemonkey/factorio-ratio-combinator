// Ratio: Add AI instructions (aikit.js): what it writes, what it leaves alone, and the
// command itself driven through a fake vscode module. Needs the build (kit/).
const assert = require("assert");
const fs = require("fs");
const os = require("os");
const path = require("path");
const { planKit, copyFiles, listFiles, registerAiKit, MARKER } = require("../src/aikit");

const VS = path.resolve(__dirname, "..");
const KIT = path.join(VS, "kit");
let checks = 0;
const ok = (cond, what) => { assert.ok(cond, what); checks++; };

ok(fs.existsSync(KIT), "kit/ exists: run npm run build");
const files = listFiles(KIT);
for (const f of [".claude/skills/ratio-scripts/SKILL.md", ".claude/skills/ratio-scripts/ratio-reference.md",
  ".claude/skills/ratio-scripts/ratio-examples.md", ".github/skills/ratio-scripts/SKILL.md",
  ".github/copilot-instructions.md", ".github/instructions/ratio.instructions.md", "CLAUDE.md"]) {
  ok(files.includes(f), "the kit has " + f);
}
for (const f of files) ok(fs.readFileSync(path.join(KIT, f), "utf8").includes(MARKER), f + " carries the marker");
// The kit is the generator's current output.
const src = path.resolve(VS, "..", "ai", "kit");
for (const f of files) ok(fs.readFileSync(path.join(KIT, f), "utf8") === fs.readFileSync(path.join(src, f), "utf8"), f + " matches ai/kit");

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "ratio-aikit-"));
try {
  // An empty folder gets everything.
  let plan = planKit(KIT, tmp);
  ok(plan.write.length === files.length && !plan.same.length && !plan.keep.length, "empty folder: write all");
  copyFiles(KIT, tmp, plan.write);
  plan = planKit(KIT, tmp);
  ok(plan.same.length === files.length && !plan.write.length, "after copying: all current");

  // An older kit file is replaced; the player's own CLAUDE.md is not.
  fs.writeFileSync(path.join(tmp, ".github", "copilot-instructions.md"), "old kit text\n<!-- " + MARKER + " -->\n");
  fs.writeFileSync(path.join(tmp, "CLAUDE.md"), "# My own notes\n");
  plan = planKit(KIT, tmp);
  ok(JSON.stringify(plan.write) === JSON.stringify([".github/copilot-instructions.md"]), "older kit file: write");
  ok(JSON.stringify(plan.keep) === JSON.stringify(["CLAUDE.md"]), "player's CLAUDE.md: keep");
  ok(planKit(KIT, tmp).same.length === files.length - 2, "the rest current");

  // CRLF copies of kit files count as current.
  const skill = path.join(tmp, ".claude", "skills", "ratio-scripts", "SKILL.md");
  fs.writeFileSync(skill, fs.readFileSync(skill, "utf8").replace(/\n/g, "\r\n"));
  ok(planKit(KIT, tmp).same.includes(".claude/skills/ratio-scripts/SKILL.md"), "CRLF copy is current");
} finally {
  fs.rmSync(tmp, { recursive: true, force: true });
}

// The command, through a fake vscode.
(async () => {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "ratio-aikit-cmd-"));
  try {
    fs.writeFileSync(path.join(folder, "CLAUDE.md"), "# Mine\n");
    const messages = [];
    let command;
    let picks;
    const vscode = {
      commands: { registerCommand: (name, fn) => { if (name === "ratio.addAiInstructions") command = fn; return {}; } },
      workspace: { workspaceFolders: [{ name: "ws", uri: { fsPath: folder } }] },
      window: {
        showQuickPick: async (items) => { picks = items; return items[0]; },
        showInformationMessage: async (msg, opts, button) => { messages.push(msg); return button; },
        showErrorMessage: async (msg) => { messages.push("ERROR " + msg); },
        showOpenDialog: async () => undefined,
      },
    };
    registerAiKit(vscode, { extensionPath: VS, subscriptions: [] }, () => [path.join(folder, "_scripts")]);
    ok(typeof command === "function", "the command is registered");
    await command();
    ok(picks.length === 2 && picks[0].dir === folder && picks[1].dir === "", "picks: the workspace folder, then Choose (no _scripts folder yet)");
    ok(fs.existsSync(path.join(folder, ".claude", "skills", "ratio-scripts", "SKILL.md")), "the skill was written");
    ok(fs.readFileSync(path.join(folder, "CLAUDE.md"), "utf8") === "# Mine\n", "the player's CLAUDE.md is untouched");
    ok(messages[0].includes("Left alone") && messages[0].includes("CLAUDE.md"), "the confirmation names the kept file");
    ok(messages[1].startsWith("Added the Ratio AI instructions"), "done message");
    await command();
    ok(messages[2].includes("already up to date"), "a second run has nothing to do");
    console.log(`aikit: ${checks} checks passed`);
  } finally {
    fs.rmSync(folder, { recursive: true, force: true });
  }
})().catch((e) => { console.error(e); process.exit(1); });
