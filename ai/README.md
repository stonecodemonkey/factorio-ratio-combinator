# Writing Ratio with an AI assistant

An AI has never seen Ratio, so without help it either refuses or guesses, and its guesses don't compile. This folder gives Claude and GitHub Copilot what they need: the language, the library scripts as models, the rules for writing a script, and the game's own compiler to check their work. With it, Claude wrote 15 test scripts that all compiled and behaved as asked; without it, 1 of 15 ([the test](eval/README.md)).

| File | What |
| --- | --- |
| `kit/` | What you copy into your scripts folder: the `ratio-scripts` skill (for Claude Code and Copilot), `CLAUDE.md`, and Copilot's instruction files |
| `ratio-reference.md` | The language, written for AIs |
| `ratio-examples.md` | The 13 library scripts, as worked examples |
| `claude-ai/project-instructions.md` | The same rules, for a claude.ai Project |
| `language.md`, `rules.md` | The sources the files above are generated from |
| `eval/` | The test: 15 requests with behaviour tests |

## Claude Code or GitHub Copilot, in VS Code

You need the Ratio VS Code extension, built from this repository ([the tutorial](../docs/vscode-tutorial.md)).

1. **Put the checker on your PATH.** In a terminal in the repository's `vscode` folder, after `npm run build`, run `npm link`. Check it from any folder: `ratio-check --signal "green circuit"` should print `#electronic-circuit`. This is how the AI checks its scripts against the game's compiler.
2. **Add the instructions to your scripts folder.** In VS Code, press Ctrl+Shift+P and run **Ratio: Add AI instructions to this folder**. Pick your scripts folder. It writes the skill and the instruction files; a `CLAUDE.md` or `copilot-instructions.md` you wrote yourself is left alone.
3. **Ask.** Open the folder in VS Code and ask the way you'd ask a friend, saying what's on the wires:

   > The red wire comes from an accumulator reading charge. Turn on my backup steam (a power switch) below 20% and off at 90%. Save it as backup-steam.ratio.

   Or type `/ratio-scripts` and the job. The AI looks up the signal names, writes the file, runs `ratio-check` until it's clean, and tells you how to wire it.

**Claude Code** uses `.claude/skills/ratio-scripts/` and `CLAUDE.md`. **Copilot** (in agent mode) uses `.github/skills/ratio-scripts/` and the files in `.github/`; it can also read the errors in the Problems panel.

**Without the extension:** copy everything in `kit/` (including the hidden `.claude` and `.github` folders) into your scripts folder. The AI still needs `ratio-check` to check its work, so step 1 needs the repository either way.

**After a Ratio update,** pull the repository, rebuild the extension, and run the command again: it replaces the kit's files with the new ones.

## claude.ai

A claude.ai chat has no terminal, so Claude can't check its scripts. A Project gives it the language and the signal names:

1. Create a Project (for example "Ratio scripts").
2. Add these files to its knowledge: `ratio-reference.md`, `ratio-examples.md`, and from `docs/`, `appendix-a-signal-names.md` and `appendix-c-virtual-signals.md`.
3. Paste `claude-ai/project-instructions.md` into the Project's instructions.

Ask in a chat inside the Project. Claude says when a script is unchecked; paste it into VS Code with the Ratio extension, or into the game, and tell it any error.

## Whatever you use

- **Say what's on the wires:** which building, which setting, which colour. "My tanks are on the red wire" beats "my oil".
- **Test it in the game.** A script that compiles can still do the wrong thing; the live values in the combinator's editor show what each line is worth.
- **Keep the good ones** in your scripts folder: **Ratio: Insert library script** offers them first.
