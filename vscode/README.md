# Ratio for VS Code

Writing Ratio, the language of the Ratio combinator, in VS Code. It runs the game's own compiler, so its errors are the in-game editor's, word for word. It's installed locally from a `.vsix` and never published. **Setting it up for the first time: [the VS Code tutorial](../docs/vscode-tutorial.md).** The design is in [docs/vscode-spec.md](../docs/vscode-spec.md).

## What it does

| | |
| --- | --- |
| **Files** | `.ratio` is a combinator program. `.billboard.ratio` is a billboard program: an `out` line is an error. ` ```ratio ` blocks in Markdown are checked too; blocks in the docs listed in `tests/board_docs.json` are billboard programs |
| **Highlighting** | Keywords, signals, qualities, numbers with units, built-ins, strings and rich-text tags. `--` comments with Ctrl+/; `every` and `when` blocks fold |
| **Errors** | Red and yellow underlines and the Problems panel, a third of a second after you stop typing. Every error, not just the first: each later one is what the game would say once the earlier ones are fixed |
| **Hovers** | Built-ins (the in-game reference text), signals and `[item=...]` tags (icon, English name, quality, stack size, spoil time), your own names |
| **Go to definition** | F12 on a name jumps to its `input`, `const`, `let` or `mem` line |
| **Completion** | After `#`, `@`, `#item:` and the other kinds, `.`, inside `[...]` tags in strings, and everywhere else. Ctrl+Space on a suggestion opens its details: icon and English name, or a built-in's description |
| **Icons** | The game's icons before each signal and tag, with quality badges, sized to the font |
| **Scripts** | **Ratio: Insert library script** (Ctrl+Shift+P) lists your own scripts, then the game's 13. In an empty file it fills the file |
| **AI** | **Ratio: Add AI instructions to this folder** copies the kit from `../ai/kit` (the `ratio-scripts` skill for Claude Code and Copilot, and their instruction files) into a folder, leaving files you wrote alone. See [`../ai/README.md`](../ai/README.md) |

## From a terminal: ratio-check

The same checks without VS Code, for scripts, Markdown notes and AI assistants. After the build:

```text
node bin/ratio-check.js my-script.ratio            every problem as file:line:col: error|warning: message
node bin/ratio-check.js --billboard notes.ratio    check as a billboard program (or name it .billboard.ratio)
node bin/ratio-check.js --signal green circuit     find a signal by English name, internal name or nickname
node bin/ratio-check.js --builtin latch            a built-in's form, description and example
```

It exits 0 with no errors and 1 with errors, so a script or an AI can tell whether to fix and run it again.

To run it as plain `ratio-check` from any folder, which the AI instructions in `../ai/` expect, run `npm link` in this folder once. `npm unlink -g ratio-vscode` removes it again.

## Settings

| Setting | Default | |
| --- | --- | --- |
| `ratio.icons` | `inline` | `inline`, `hover` (hovers and completions only) or `off` |
| `ratio.scriptsFolder` | empty | Your scripts. Empty: a `_scripts` folder at the top of each workspace folder |

## Building and installing

Needs Node 22+, Python with `lupa` and `Pillow` (`python -m pip install -r requirements.txt`), and Factorio. The build finds Factorio in Steam's folders or the standalone install (`tools/paths.py`); set `FACTORIO_DATA` (the game's `data` folder) or `FACTORIO_USER` (the folder with `mods` and `script-output`) if it's elsewhere. The icon build needs a prototype dump: `factorio.exe --dump-data` writes one to `script-output`.

1. **In Factorio**, in any save: `/ratio-probe export`. It writes everything the compiler asks the game about to `script-output/ratio-vscode-data.json`, with every mod that's on. It changes nothing in the save.
2. **Here, in `vscode/`:**
   ```
   npm install
   npm run build
   npm test
   npm run package
   code --install-extension ratio-vscode.vsix --force
   ```
3. **In VS Code:** Ctrl+Shift+P, **Developer: Reload Window**.

`npm run build` copies the compiler's Lua files from the mod, writes the grammar from the lexer and the built-in catalogue, turns the export into `data/`, and draws the icons into `data/icons/`. `data/` holds your mods' prototypes and Wube's art, so it's never committed.

## When to rebuild

| After | Do |
| --- | --- |
| A Factorio update, or turning mods on or off | Steps 1 to 3 |
| A change to the compiler, the built-ins or the library | Steps 2 and 3. `npm test` fails until the grammar is rebuilt after a new keyword or built-in |
| Wanting icons for mod items | `factorio.exe --dump-data` with the mods on (it writes `script-output/data-raw-dump.json`, which the icon build prefers over `_shared/`), then steps 2 and 3 |

## Tests

`npm test` runs:
- the grammar checks: every token kind, and no uncoloured text in the 147 library scripts and doc examples
- the whole Ratio compiler suite under fengari
- 9,457 compiles compared with lupa (Lua 5.2, as in the game): same results, messages, lines and columns
- the resolver against the game's own 5,206 answers from the export
- the error, hover, completion and icon code against a stand-in for VS Code
