# Writing Ratio in VS Code

This tutorial sets up **Ratio for VS Code**, an extension that makes [Visual Studio Code](https://code.visualstudio.com/) understand Ratio, the language of the Ratio combinator. Then it walks through everything the extension does while you write a script.

It's for players who'd rather write longer programs in a real editor than in the game's text box. You don't need to know how to program, but you'll type a few commands into a terminal. Setup takes about half an hour the first time.

**What you get:**

- **Colours** for keywords, signals, numbers with units, strings and comments.
- **The game's own error messages**, underlined as you type, for every mistake in the file. The extension runs the same compiler as the combinator, so if VS Code is happy, the game will be too.
- **Help on hover:** what a built-in does, with an example; which item a signal is, with its icon, stack size and spoil time.
- **Completion** for every signal in your game, mods included, searchable by English name, and for qualities, built-ins and your own names.
- **The game's icons** in the text, before every signal and every `[item=...]` tag, with quality badges.
- **The script library**, plus a folder of your own scripts, one command away.

The extension isn't on the VS Code Marketplace. You build it on your own computer from this repository, because it's made from your own copy of Factorio: its icons, its game data and your mods. That's what the setup below does.

## Contents

1. [What you need](#1-what-you-need)
2. [Get the code](#2-get-the-code)
3. [Install the build tools](#3-install-the-build-tools)
4. [Get the data out of Factorio](#4-get-the-data-out-of-factorio)
5. [Build and install the extension](#5-build-and-install-the-extension)
6. [Your first script](#6-your-first-script)
7. [Finding and fixing errors](#7-finding-and-fixing-errors)
8. [Help while you type](#8-help-while-you-type)
9. [Icons](#9-icons)
10. [Billboard programs](#10-billboard-programs)
11. [Your own script library](#11-your-own-script-library)
12. [Moving scripts between VS Code and the game](#12-moving-scripts-between-vs-code-and-the-game)
13. [Ratio in Markdown notes](#13-ratio-in-markdown-notes)
14. [Writing scripts with an AI](#14-writing-scripts-with-an-ai)
15. [Settings](#15-settings)
16. [Keeping it up to date](#16-keeping-it-up-to-date)
17. [When something goes wrong](#17-when-something-goes-wrong)

## 1. What you need

| What | Why | Get it |
| --- | --- | --- |
| Factorio 2.1 with Space Age | The extension is built from your game | You have it |
| VS Code | The editor | [code.visualstudio.com](https://code.visualstudio.com/) |
| Git | To download this repository and update it later | [git-scm.com](https://git-scm.com/) |
| Node.js 22 or newer | Builds and packages the extension | [nodejs.org](https://nodejs.org/), the LTS version |
| Python 3.10 or newer | Draws the icons and reads the game data | [python.org](https://www.python.org/). In the installer, tick **Add python.exe to PATH** |

The steps are written for **Windows**, where the extension has been tested. On Linux or macOS the same steps work in principle, with the two paths in [section 4](#4-get-the-data-out-of-factorio) set by hand.

All the commands below go in a terminal. In VS Code, open one with **Terminal > New Terminal** (Ctrl+\`). To check the tools are installed, type:

```text
git --version
node --version
python --version
code --version
```

Each should print a version number. If `code` isn't found, open VS Code, press Ctrl+Shift+P, and run **Shell Command: Install 'code' command in PATH**. If `python` isn't found but `py --version` works, use `py` wherever this tutorial says `python`.

## 2. Get the code

Pick a folder for it, for example `C:\Factorio-dev`, and clone the repository there:

```text
cd C:\Factorio-dev
git clone https://github.com/stonecodemonkey/factorio-ratio-combinator.git
cd factorio-ratio-combinator\vscode
```

Everything from here on happens in that `vscode` folder unless a step says otherwise.

## 3. Install the build tools

```text
npm install
python -m pip install -r requirements.txt
```

The first installs the JavaScript pieces: a Lua interpreter that runs Ratio's compiler, and the tools that test and package the extension. The second installs two Python libraries: `lupa` (Lua, for the tests) and `Pillow` (pictures, for the icons).

## 4. Get the data out of Factorio

The extension checks your scripts against your game: which items exist, which recipes, which qualities. It also shows the game's icons. Both come from your Factorio, in two files.

### 4.1 The game data, from the Ratio mod

The command that writes the game data is a developer command. It's in this repository's copy of the mod, but not in the version on the mod portal. So for one session, you'll run the repository's copy:

1. **Close Factorio.**
2. **Put the portal version aside.** Open `%APPDATA%\Factorio\mods` (paste that into the Explorer address bar) and move the `ratio-combinator_*.zip` file to your desktop. Factorio can't load two copies of the same mod.
3. **Link the repository's copy.** In a terminal (Command Prompt, not PowerShell), with your own clone's path:
   ```text
   mklink /J "%APPDATA%\Factorio\mods\ratio-combinator" "C:\Factorio-dev\factorio-ratio-combinator\ratio-combinator"
   ```
4. **Start Factorio** and load any save. The command only reads game data and changes nothing in the save.
5. **Open the console** with the `~` key and type:
   ```text
   /ratio-probe export
   ```
   It answers "Exported ... prototypes to script-output/ratio-vscode-data.json."
6. **Close Factorio** and **switch back:** remove the link with `rmdir "%APPDATA%\Factorio\mods\ratio-combinator"` (it removes only the link, never your clone), then move the zip back from your desktop.

You can also leave the repository's copy linked instead. It's the same mod, with the developer commands added.

The export includes every mod you had on, so your mods' items, fluids and recipes are known to the extension too.

### 4.2 The icon list, from Factorio itself

The icons' file names come from Factorio's prototype dump. With your usual mods on, run (with your own path to Factorio):

```text
"C:\Program Files (x86)\Steam\steamapps\common\Factorio\bin\x64\factorio.exe" --dump-data
```

Factorio starts without a window, writes `script-output\data-raw-dump.json`, and quits.

### 4.3 If the build can't find Factorio

The build looks for the game in Steam's usual folder, in every Steam library folder, and in the standalone installer's folder. If yours is elsewhere, tell it with an environment variable before building:

```text
set FACTORIO_DATA=D:\Games\Factorio\data
```

`FACTORIO_DATA` is the folder that holds `base`, `core` and `space-age`. If your user data (the folder with `mods` and `script-output`) isn't in `%APPDATA%\Factorio`, set `FACTORIO_USER` too.

## 5. Build and install the extension

Back in the `vscode` folder:

```text
npm run build
npm test
npm run package
code --install-extension ratio-vscode.vsix --force
```

| Step | What it does |
| --- | --- |
| `npm run build` | Copies Ratio's compiler from the mod, writes the colour rules, reads your exported game data and English names, and draws about 2,000 icons from your Factorio folder |
| `npm test` | Checks that everything agrees with the game. It compiles about 9,500 programs both ways and compares the results, so it takes a minute. Every line should end in "0 failed" or "0 differ" |
| `npm run package` | Packs it all into `ratio-vscode.vsix`, about 15 MB |
| `code --install-extension` | Installs that file into VS Code |

Then, in VS Code, press Ctrl+Shift+P and run **Developer: Reload Window**. The extension is ready. It appears in the Extensions view as **Ratio**.

The `.vsix` holds Factorio's icons and your game data, so keep it to yourself: anyone else who wants the extension builds their own.

## 6. Your first script

Make a folder for your scripts, say `C:\Factorio-dev\scripts`, and open it in VS Code with **File > Open Folder**. Create a file named `smelting.ratio`. The `.ratio` ending tells VS Code it's Ratio.

Type this in:

```ratio
-- Smelting column: how much iron there is, and an alarm when it runs low.
input chest = red_in

let iron = chest[#iron-plate]
let low  = latch(on: iron < 200, off: iron >= 1k)

out #iron-ore = 1 when low
show "Iron plates" iron
warn "Iron running low" when low
```

Things to notice as you type:

- **Colours.** Keywords like `input`, `let` and `show` have one colour, signals like `#iron-plate` another, numbers like `1k` a third, comments and strings their own. The colours come from your VS Code theme.
- **Icons.** An iron plate appears before `#iron-plate`, and iron ore before `#iron-ore`.
- **Comments.** Ctrl+/ comments out the line you're on, or every selected line, with `--`.
- **Indentation.** After a line ending in `:`, such as `every 10s:`, Enter indents the next line. Tab puts in spaces, because Ratio doesn't allow tabs.
- **Folding.** The arrow in the margin next to an `every` or `when` block folds it away.

## 7. Finding and fixing errors

The extension checks the file a third of a second after you stop typing, with the same compiler the combinator uses. Make three mistakes on purpose. Change the script to:

```text
input chest = red_in

let iron = chest[#iron-plat]
let low  = latch(on: iron < 200, off: iron >= 1k)

  out #iron-ore = 1 when low
show "Iron plates" iron
warn "Iron running low" when lo
```

Three red underlines appear, and the **Problems** panel (Ctrl+Shift+M) lists them:

| Line | Message |
| --- | --- |
| 3 | unknown signal '#iron-plat' |
| 6 | unexpected indentation: only lines inside a 'when ...:' or 'every ...:' block are indented |
| 8 | unknown name 'lo' |

Hover over an underline to read its message. Click a message in the Problems panel to jump to its line. Fix one, and its underline disappears as soon as you stop typing.

These are the in-game editor's messages, word for word. The game's editor stops at the first error; VS Code shows them all. Each later message is the one the game would give once you've fixed the earlier ones.

**Warnings** are underlined in yellow. A program with warnings still runs, but something in it probably doesn't do what you meant. For example, `rose(...)` inside an `every` block only looks once per sample, so it can miss changes in between.

## 8. Help while you type

### Hovers

Rest the mouse on:

- **A built-in**, such as `latch`: its form, what it does, and an example. It's the same text as the in-game reference panel.
- **A signal**, such as `#iron-plate@legendary`: its icon, its English name and quality, its kind and internal name, its stack size, and for things that spoil, how long they last.
- **One of your own names**, such as `low`: the line that declares it.
- **A misspelt signal**: the game's "unknown signal" message.

### Go to definition

Put the cursor on one of your names and press **F12** to jump to its `input`, `const`, `let` or `mem` line.

### Completion

Suggestions pop up as you type. Choose one with the arrow keys and Enter, or keep typing to narrow the list.

| Type | You're offered |
| --- | --- |
| `#` | Every signal in your game. Type part of the English name ("gear", "green circ") or of the internal name |
| `#` then pick `fluid:`, `recipe:` ... | Only signals of that kind |
| `@` after a signal | The qualities: `normal` to `legendary` |
| `.` after a signal | Its properties: `.stack`, `.spoil_time`, `.quality` ... |
| `logistics.`, `trains.`, `platform.` ... | Their fields, such as `logistics.contents` |
| `[` inside a string | Rich-text tags: `item=`, `fluid=`, `virtual-signal=` ... then the names, then `quality=legendary` |
| Anything else | Keywords, built-ins and your own names. Picking a built-in function adds its brackets |

Signals are offered in the shortest form the game reads back as the same signal. `#A` is the virtual signal A. `#iron-plate` is the item. `#recipe:iron-gear-wheel` needs its kind, because `#iron-gear-wheel` on its own means the item.

**The details panel.** With a suggestion highlighted, press **Ctrl+Space** again, or click the **>** at the right of the row. A panel opens beside the list with the signal's icon and English name, or a built-in's description and example. It stays open for later suggestions until you press Ctrl+Space again.

## 9. Icons

Every signal gets its icon just before the `#`, and every rich-text tag in a string gets one before the `[`. Quality signals carry the quality badge in the icon's corner:

```ratio
input c = red_in
show "[item=iron-plate,quality=legendary] Iron plates" c[#iron-plate@legendary]
```

- The icon in the string previews what a billboard's screen will draw for that tag.
- Icons follow the editor's zoom (Ctrl+= and Ctrl+-).
- A misspelt signal gets no icon, which is a quick way to spot one.
- Signals in comments get no icon.
- Mod items get their icons when the dump in [section 4.2](#42-the-icon-list-from-factorio-itself) was made with those mods on.

To turn icons off, or keep them only in hovers and completions, see [Settings](#15-settings).

## 10. Billboard programs

A Ratio billboard runs the same language as the combinator, with one rule: it has no outputs, so `out` is an error. Name a billboard program's file with `.billboard.ratio` at the end, for example `storage.billboard.ratio`, and the extension checks it as a billboard:

```ratio
-- Storage totals for a row of chests wired together.
input c = red_in

warn "Steel low" when c[#steel-plate] < 200

show "Storage totals"
show "[item=iron-plate] Iron plates" c[#iron-plate]
show "[item=steel-plate] Steel" c[#steel-plate]
show "All items" sum(c)
```

Add `out #A = 1` to it and the line is underlined with the game's message: "A billboard has no output wires. Remove the out line, or use a Ratio combinator to send signals."

The extension doesn't count rows. A medium board has 5 rows, a large one 7 and an extra-large one 12, with alerts and warnings at the top. The [billboard tutorial](billboards.md) has the rest.

## 11. Your own script library

Press Ctrl+Shift+P and run **Ratio: Insert library script**. You get a list:

- **Your scripts**, from your scripts folder.
- **The game's library:** the same 13 scripts as the combinator's **Load script** list.

In an empty file, the script you pick fills the file. Anywhere else, it goes in at the cursor.

**Your scripts folder** is a folder named `_scripts` at the top of the folder you opened in VS Code, or any folder you name in the setting `ratio.scriptsFolder`. Every `.ratio` file in it, and in folders inside it, is listed. The first comment line is the script's title:

```ratio
-- Backup steam: run the steam engines from 20% to 90% charge.
input acc = red_in
out #A = 1 when latch(on: acc[#A] < 20, off: acc[#A] >= 90)
```

The list is read each time you run the command, so new scripts show up straight away.

## 12. Moving scripts between VS Code and the game

There's no link between VS Code and a running game: you copy and paste.

**VS Code to the game:**
1. In VS Code, Ctrl+A then Ctrl+C.
2. In the game, open the combinator or billboard, click in its program box, Ctrl+A, then Ctrl+V.
3. Press **Apply**.

**The game to VS Code:** open the combinator, click in the program box, Ctrl+A, Ctrl+C, and paste into a `.ratio` file.

If VS Code shows no errors, the game accepts the program. Live values (what each line is worth right now) are only in the game's editor, because they need the running factory.

## 13. Ratio in Markdown notes

In Markdown files (`.md`), blocks fenced with ` ```ratio ` are coloured and checked too:

````text
```ratio
input c = red_in
show "Coal" c[#coal]
```
````

Errors in those blocks are underlined on the right line of the Markdown file. This is handy for notes about your base, or for guides you write for others. Hovers, completion and icons work in `.ratio` files only.

## 14. Writing scripts with an AI

Claude Code and GitHub Copilot can write Ratio scripts for you, checked against the game's compiler, once they have the instructions in this repository's [`ai`](../ai/README.md) folder. Without them, an AI guesses at a language it has never seen.

**Once:** put the checker on your PATH. In a terminal in the `vscode` folder, run:

```text
npm link
```

From any folder, `ratio-check --signal "green circuit"` should now print `#electronic-circuit`. `ratio-check my-script.ratio` checks a file and lists every error, the same as the Problems panel.

**For each scripts folder:** press Ctrl+Shift+P and run **Ratio: Add AI instructions to this folder**, then pick the folder. It adds:

| Added | For |
| --- | --- |
| `.claude/skills/ratio-scripts/` and `CLAUDE.md` | Claude Code |
| `.github/skills/ratio-scripts/`, `.github/copilot-instructions.md` and `.github/instructions/ratio.instructions.md` | GitHub Copilot |

The skill holds the language reference, the 13 library scripts as models, and the rules: look up every signal, write the file, run `ratio-check` until it's clean, then explain the wiring. A `CLAUDE.md` or `copilot-instructions.md` you wrote yourself is left alone.

**Then ask**, saying what's on the wires:

> The red wire reads my oil tanks. Send H = 1 to the heavy oil cracking pump above 20k heavy oil, off below 5k. Save it as cracking.ratio.

Or type `/ratio-scripts` followed by the job. The AI answers with the file name, the wiring, the numbers to tune, and what each `show` line tells you. Test it in the game all the same: a script that compiles can still do the wrong thing.

For claude.ai, which has no terminal, [`ai/README.md`](../ai/README.md) explains how to set up a Project instead.

## 15. Settings

Open **File > Preferences > Settings** and search for "ratio".

| Setting | Default | What it does |
| --- | --- | --- |
| `ratio.icons` | `inline` | `inline`: icons in the text, hovers and completions. `hover`: hovers and completions only. `off`: no icons |
| `ratio.scriptsFolder` | empty | The folder of your own scripts. Empty: a `_scripts` folder at the top of each folder you have open |

## 16. Keeping it up to date

| When | Do this |
| --- | --- |
| A new version of this repository | In your clone: `git pull`, then in `vscode`: `npm install`, `npm run build`, `npm run package`, `code --install-extension ratio-vscode.vsix --force`, and reload the window |
| A Factorio update, or you turn mods on or off | [Section 4](#4-get-the-data-out-of-factorio) again (the export and the dump), then the four commands from [section 5](#5-build-and-install-the-extension) |

After a Ratio update, the extension's error checks follow the new compiler once you've pulled and rebuilt. If you use an AI, run **Ratio: Add AI instructions to this folder** again too: it updates the kit's files.

## 17. When something goes wrong

| You see | Why | What to do |
| --- | --- | --- |
| "Can't find Factorio" during the build | It's not in a folder the build knows | Set `FACTORIO_DATA` ([section 4.3](#43-if-the-build-cant-find-factorio)) |
| "No ...ratio-vscode-data.json" during the build | The export hasn't been made | [Section 4.1](#41-the-game-data-from-the-ratio-mod) |
| "No prototype dump" during the build | The dump hasn't been made | [Section 4.2](#42-the-icon-list-from-factorio-itself) |
| `/ratio-probe` is an unknown command in the game | The portal version is loaded, not the repository's | Check the zip is out of the mods folder and the link is in, then restart Factorio |
| "Ratio: could not load the compiler" in VS Code | The extension was packaged without a build | `npm run build`, `npm run package`, install again |
| The AI says `ratio-check` isn't found | It isn't on your PATH | `npm link` in the `vscode` folder ([section 14](#14-writing-scripts-with-an-ai)), then restart VS Code so its terminals see it |
| No colours in a file | It doesn't end in `.ratio` | Rename it, or pick **Ratio** in the language box at the bottom right |
| Signals from a mod are underlined as unknown | The export was made with that mod off | Turn the mod on and redo [section 4.1](#41-the-game-data-from-the-ratio-mod), then rebuild |
| A mod's items have no icons | The dump was made with that mod off | Redo [section 4.2](#42-the-icon-list-from-factorio-itself) with it on, then rebuild |
| Nothing changed after installing | VS Code still runs the old version | Ctrl+Shift+P, **Developer: Reload Window** |
| `npm test` reports differences | Something doesn't match the game | Please [open an issue](https://github.com/stonecodemonkey/factorio-ratio-combinator/issues) with the output |

To remove the extension, find **Ratio** in the Extensions view (Ctrl+Shift+X) and choose **Uninstall**.
