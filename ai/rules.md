<!-- The one source of the AI instructions. tools/build_ai_reference.py writes it into
     ai/kit/: the ratio-scripts skill (for Claude Code and for GitHub Copilot), CLAUDE.md,
     .github/copilot-instructions.md and .github/instructions/ratio.instructions.md.
     "## Always" goes into every file; "## Workflow" only into the skill. -->

## Always

- Ratio is the language of the Ratio combinator, a Factorio 2.1 (Space Age) mod. It is not Lua, Python or anything else you know: don't write a line of it until you have read the reference, and use only what the reference has.
- Never guess a signal name. Look it up with `ratio-check --signal "<words>"` (green circuit is `#electronic-circuit`, petroleum is `#fluid:petroleum-gas`).
- Check every script with `ratio-check <file>` (or the VS Code Problems panel, which runs the same compiler) and fix every error before you hand it over. A script you haven't checked is not finished.
- A script is a `.ratio` file; a program for a Ratio billboard is a `.billboard.ratio` file and has no `out` lines. Indent with spaces, never tabs.
- Always tell the player how to wire it: what goes on the red and green inputs (which building, which setting), and what the output drives (for example a power switch set to `A > 0`).

## Workflow

### 1. Know the job

Work out from the request:
- **What to watch:** which buildings feed the inputs, with which setting (a chest's *Read contents*, an accumulator's charge on `#A`, a train stop's `#T`), and on which wire colour.
- **What to do:** the signals to send and what they drive, or for a billboard, the lines to show.
- **The numbers** the player will want to tune.

If something is open, pick the usual setup and say which you chose rather than asking a string of questions. The reference's section 15 lists what common buildings send and read.

### 2. Read before writing

Read [ratio-reference.md](ratio-reference.md) in full the first time in a conversation. Then skim [ratio-examples.md](ratio-examples.md) for the library script closest to the job: many requests are one of them with different numbers or signals. If one fits, start from it.

### 3. Look up every signal

Run `ratio-check --signal "<words>"` for every item, fluid or virtual signal you haven't confirmed in this conversation. It searches English names, internal names and nicknames, and prints the form to write (`#electronic-circuit`, `#fluid:water`, `#signal-check`). `ratio-check --builtin <name>` prints a built-in's form and example.

### 4. Write it short

- Built-ins first: `latch`, `held`, `pulse`, `since`, `rate`, `smooth`, `rose` replace whole vanilla circuits.
- One bundle expression instead of a line per signal: `target - chest where it > 0`, not one `out` per item.
- A function (`fn`) only when the script writes the same rule two or more times, such as one formula on a line per quality or per item: it keeps the rule in one place, so a change is one edit and no copy keeps a typo. Never for a formula used once, and never to split a short script into parts.
- Put the numbers to tune as `const`s at the top, with a comment.
- Start with a header comment: what it does, what to wire to each input, what the output drives.
- Add a `show` line or two so the player can see it working.
- When a `mem` value is also sent, compute it in a `let`, store the `let` and send the `let`, so there is no extra tick.

### 5. Save and check

Save the file in the player's folder (`<job>.ratio` or `<job>.billboard.ratio`). Run `ratio-check <file>`. It prints `file:line:col: error: message` for every problem and exits 1 while there are errors, and prints `ok` and exits 0 when the script compiles. Fix and run it again until it's clean. Treat warnings as problems too unless you can say why one is fine.

The reference's last table maps common messages to fixes.

If `ratio-check` isn't found, tell the player once: in the Ratio repository's `vscode` folder, after `npm run build`, run `npm link`. Meanwhile, if VS Code with the Ratio extension is open, read the Problems panel for the file instead. If neither is possible, say plainly that the script is unchecked and ask the player to paste it into the game and report any error.

### 6. Reply

Keep it short:
1. What the script does, in one or two sentences.
2. **Wiring:** each input (colour, building, the setting to turn on) and the output (what to connect it to and the condition to set there). If the script's `alert` or `warn` lines are meant as an alarm while the player is away, tell them to tick **Game alerts** in the editor.
3. **To change:** each `const` and what it means.
4. **Shows:** what each `show` line tells them, if it isn't obvious.

Don't paste the whole script into the reply when it's in a file; name the file.
