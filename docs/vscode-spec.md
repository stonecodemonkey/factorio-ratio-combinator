# Ratio for VS Code: specification

Design started Dec 9, 2026, at the user's request. A VS Code extension for writing Ratio outside the game: syntax highlighting, the game's own error checks, help on hover, completion and, as a stretch goal, the game's item icons in the text. Items marked **(probe)** are answered by milestone V0 before anything is built on them.

## 1. What it is

Ratio programs are written in the in-game editor. Longer programs, the library scripts, the scenario guides and the manual's examples are also written in VS Code, where Ratio is plain text today. The extension makes Ratio a language VS Code knows.

Decided with the user, Dec 9, 2026:

1. **It lives in the Ratio repo**, in a new top-level `vscode/` folder, outside the mod folder, so a release zip never includes it.
2. **It runs the game's compiler, not a copy.** The lexer, parser, checker and code generator are plain Lua with no game calls. The extension runs those same files in a Lua interpreter written in JavaScript, so an error in VS Code is the in-game editor's error, with the same text on the same line. A second compiler written in TypeScript would drift.
3. **Icons come from the player's own Factorio install.** The game's art is Wube's, so the extension ships no icons. It reads them from the install when it runs.
4. **No live values.** Values need the running game; they stay the in-game editor's job.
5. **Never on the Marketplace** (the user's decision, Dec 9, 2026). It's installed from a local `.vsix`.

## 2. Files and modes

| What | How the extension knows |
| --- | --- |
| A combinator program | A file ending in `.ratio` |
| A billboard program | A file ending in `.billboard.ratio` (the user's choice, Dec 9, 2026; a first-line `-- board` marker was considered and dropped: it would only add the `out` check, which the file name already gives). Sample: `vscode/samples/storage.billboard.ratio`. It's checked as a billboard (`{ board = true }`), so `out` is an error, as on a board (ratio-spec 14.3) |
| An example in Markdown | A fenced block tagged `ratio` in any `.md` file. Highlighted (section 3) and checked (section 4) |

A Markdown block is checked as a combinator program. The tests already know which docs hold billboard examples (`run_tests.py`); the extension uses the same rule, so blocks in `docs/billboards.md` are checked as boards. The list lives in one place, `tests/board_docs.json`, which both read.

## 3. Highlighting

A TextMate grammar, `vscode/syntaxes/ratio.tmLanguage.json`, and a language configuration.

| Token | Scope | Examples |
| --- | --- | --- |
| Comment | `comment.line.double-dash` | `-- a note` |
| String, with `\"` | `string.quoted.double` | `"Iron plates"` |
| Rich-text tag inside a string | `constant.other.rich-text` | `[item=iron-plate,quality=legendary]` |
| Declaration keyword | `storage.type` | `input const let mem` |
| Statement keyword | `keyword.control` | `out request show alert warn when every if then else` |
| Bundle keyword | `keyword.operator.word` | `where each by in and or not` |
| Constant | `constant.language` | `true false none` |
| Wire | `variable.language` | `red green red_in green_in both_in it sig` |
| Quality | `support.constant.quality` | `normal uncommon rare epic legendary` |
| Signal | `entity.name.type.signal` (themes colour `entity.name.type`; V1 found `entity.name.signal` left plain), quality part separately | `#iron-plate`, `#fluid:water`, `#iron-plate@legendary`, `#A` |
| Number with suffix | `constant.numeric` | `2k`, `10s`, `1.5min`, `15/s`, `1_000` |
| Built-in function or global | `support.function`, `support.variable` | `latch`, `pulse`, `logistics`, `trains` |
| Operator | `keyword.operator` | `== != <= >= := += -= + - * / % ^` |

- The keyword list is the lexer's `KEYWORDS`. The built-in names are `builtins.lua`'s catalogue. A build step writes both into the grammar, and a test fails if the grammar and the Lua sources disagree.
- **Language configuration:** `--` comments (so Ctrl+/ works), bracket pairs `() [] {}`, auto-closing quotes, and indentation-based folding, since `every` and `if` blocks are indented (the off-side rule, ratio-spec 6.1). Tabs are an error in Ratio, so the configuration sets `editor.insertSpaces` for `.ratio` files.
- **Markdown:** an injection grammar highlights ` ```ratio ` blocks in the Markdown editor. Highlighting in the Markdown *preview* needs a preview plugin and is not in this version.

## 4. Error checks

### 4.1 Running the compiler

- **Interpreter:** fengari (pure JavaScript, MIT, Lua 5.3). The game runs Lua 5.2. The differences that could reach the compiler are:
  - `tostring` of a whole-valued float: 5.3 writes `10.0` where 5.2 writes `10`. V0 found no error message that prints a number through `tostring` (they quote the source text), so no shim is needed; the parity test (section 8) guards it.
  - `string.format("%d", x)` raises an error in 5.3 when `x` has a fraction. `fmtnum` already checks for that first.
  - Integer and float division and the bitwise built-ins (`bit_and`, ...) need checking too.

  **(probe)** V0 runs the whole compiler test suite (`tests/test_compiler.lua`, the spec examples, the library scripts, the doc examples) under fengari, and every result must match the lupa run.
- **Files:** a build step copies `lexer`, `parser`, `check`, `codegen`, `runtime`, `compiler`, `builtins` and `resolver` from `ratio-combinator/ratio/` into `vscode/lua/` (generated, not committed). The extension never edits them.
- **When:** on open, and 300 ms after the last keystroke. A program is at most 200 lines (ratio-spec 13.4), so a compile takes milliseconds. **(probe)** V0 times the largest library script.

### 4.2 What it reports

- **The errors:** `compile` stops at the first error and returns `{ line, col, msg }`, as in the game. To show more (the user's request after V2, Dec 9, 2026), `src/host.lua` blanks the line with the error and compiles again, up to 20 times, so each later error is the one the game would give once the earlier ones are fixed. The first is always exactly the game's. Knock-on errors from blanking are left out: a line that opens a block takes its indented body with it, and "unknown name 'x'" is dropped when `x` was declared on a blanked line. Each is a red underline from its column to the end of the token, with the message in the Problems panel.
- **The warnings:** today `compile` returns them already formatted as text. An additive change to `compiler.lua` also returns them as `{ line, col, msg }` (`warning_list`), so they can be underlined in yellow. Nothing the game shows changes.
- **Internal errors** (line 0) go on line 1 with the message, so a compiler bug is visible, not silent.
- **Where nothing can be pointed at** (a bad indent, the end of a line), the underline covers the line's text.

### 4.3 Game data: the resolver

The checker asks a resolver about names: does `#iron-plat` exist, which recipe makes gears, what is a stack of plates. In the game that is `resolver.lua`, which reads the `prototypes` global. The extension runs **the same `resolver.lua`** against a `prototypes` table built from the game's prototype dump, so name resolution follows the game's rules: the kind search order, single letters as virtual signals, quality names.

- **The data comes from the running game** (changed in V0, Dec 9, 2026). The prototype dump is data-stage: it lacks values the game works out at runtime (item `weight` when not set, crafting speed and spoil time by quality, quality rolls), and its types are the data stage's (`module`, `tool`, `capsule` ...), not the API's merged `prototypes.item`. Copying the game's rules for those would drift. Instead the dev command `/ratio-probe export` (`ratio/probe_export.lua`, left out of release zips) writes `script-output/ratio-vscode-data.json`: for every item, fluid, virtual signal, recipe, entity, space location, asteroid chunk and quality, exactly the fields and method results `resolver.lua` reads, from the live API, with every mod that's on, Ratio's own items included.
- **Parity with the game:** the export also holds the game's own resolver answers: stack, rocket capacity, spoil time and machine for every item at every quality, every crafting machine, every recipe, every quality roll at several chances, the signal order and the kind search for names without a kind. The extension's test runs `resolver.lua` against its `prototypes` table and must give the same answers.
- **Shipping it:** `vscode/tools/build_data.py` turns the export into `vscode/data/prototypes.json`, which the `.vsix` includes. The extension is only installed locally (section 1), so there's no question of shipping data to others. After a game update or a mod change, run the export again and rebuild.
- **The icon paths** aren't in the runtime API, so they come from the prototype dump (section 6).

## 5. Help while typing

From the same catalogue the in-game reference is drawn from (`builtins.lua`), so the two can't drift:

- **Hover on a built-in:** its signature, description and example, as in the editor's reference panel. Built-ins from a later milestone are marked, as in the panel.
- **Hover on a signal:** its icon (section 6, when available), English name, kind and internal name. English names come from the install's `locale/en/*.cfg`, as `tools/signal_names.py` reads them.
- **Hover on a name:** what it is (`input`, `const`, `let`, `mem`) and the line it's declared on. Go to definition jumps there.
- **Completion:**
  - after `#`: signal names, with their icons
  - after `@`: the qualities
  - after `#item:` and the other kind prefixes: names of that kind
  - elsewhere: the keywords, the built-ins with their signatures, and the program's own names
  - inside a string after `[`: rich-text tags, `item=`, `fluid=`, `virtual-signal=`, with `,quality=`
- **The library:** the command **Ratio: Insert library script** lists the user's own scripts first (every `.ratio` file in the folder the setting `ratio.scriptsFolder` names, or else in a `_scripts` folder at the top of a workspace folder; the title is the first comment line; added Dec 9, 2026 at the user's request), then the scripts from `library.lua`, as the editor's **Load script** does, and puts the chosen one in the file (the whole file when it's empty). A command fits better than snippets: a library script is a whole program, not a fragment.

## 6. Icons (stretch goal)

### 6.1 Where they come from

- **The install:** found at build time by `tools/paths.py`: `FACTORIO_DATA` if set, else Steam's default folder and every Steam library in `libraryfolders.vdf`, else the standalone installer's folder; the user data folder is `FACTORIO_USER` or `%APPDATA%\Factorio` (changed Dec 9, 2026, so others can build it from a clone; see `docs/vscode-tutorial.md`).
- **A prototype's icon:** its `icon` path from the data, with `__base__`, `__space-age__`, `__quality__` and `__elevated-rails__` mapped to the install's `data/` folders. A recipe without its own icon uses its main product's.
- **The file:** an icon PNG is a mipmap strip, for example 120 x 64 for iron plate. The 64 x 64 square at the left is the icon.
- **Layered icons** (`icons`: barrels, recycling and some others, 346 in the dump): drawn by stacking the layers on a 32-unit square with their tint, scale (default `32 / icon_size`) and shift.
- **The dump:** the newer of `script-output/data-raw-dump.json` and `_shared/data-raw-dump.json`. The shared one was made with mods off, so mod items (the Ratio combinator's own) get no icon until the user runs `factorio.exe --dump-data` with mods on; that writes to `script-output` and leaves `_shared` alone.
- **Built once, at build time** (changed in V4, Dec 9, 2026): `tools/build_icons.py` crops and composes every icon with PIL into `data/icons/<kind>/<name>.png` (64 x 64) and the quality badges into `data/icons/badge/`. The extension is only installed locally, so composing at build time is simpler than `pngjs` in the extension and costs nothing on startup. `npm run build` reruns it. The `.vsix` grows to about 15 MB; `data/` is never committed.

### 6.2 Where they appear

- **Before each signal:** `#iron-plate` gets its icon just before the `#`, as an inline decoration at text height: a CSS background sized to the font (V0, section 10), so it follows the editor's zoom. `#iron-plate@legendary` also gets the legendary badge in the icon's lower left corner, as the game draws it.
- **Before each rich-text tag** in a string: `[item=iron-plate,quality=legendary]` gets the same icon. This previews what a billboard's screen will draw.
- **In hovers and completions** (section 5).
- **The setting `ratio.icons`:** `inline` (default), `hover` (hovers and completions only) or `off`.

V0 found that `contentIconPath` draws the PNG at its own size whatever `width` and `height` say, so the icon is a CSS background instead (section 10).

## 7. Layout

```
vscode/
  package.json            extension manifest: languages, grammars, settings
  language-configuration.json
  syntaxes/               ratio.tmLanguage.json, markdown injection
  src/                    JavaScript with // @ts-check (no build step): activation, compile, diagnostics, hover, completion, icons; host.lua and prototypes_shim.lua
  lua/                    generated: copies of the compiler's Lua files
  data/vanilla.json       generated: prototype data for the resolver
  tools/build_data.py     writes data/ and the grammar's word lists
  test/                   grammar snapshots, compile parity, provider tests
```

The build is `npm run build`: it copies the Lua files (`tools/copy_lua.js`), writes the grammar (`tools/build_grammar.py`) and the game data (`tools/build_data.py`). `npm run package` writes `ratio-vscode-<version>.vsix` (`vsce`, a dev dependency, packages it; nothing is published). Node is already on this machine.

## 8. Tests

- **Compile parity:** every program the Lua test suite compiles (spec examples, library scripts, every ` ```ratio ` block in the docs) compiles under fengari with the same result: success or the same error, same line and column.
- **Grammar:** snapshot tests (`vscode-tmgrammar-test`) over the library scripts and a file covering every token in section 3.
- **Word lists:** the grammar's keywords and built-ins equal the lexer's and the catalogue's.
- **Providers:** hover and completion results for a fixed set of positions.
- `python tests/run_tests.py` stays the Ratio suite. The extension's tests run with `npm test` inside `vscode/`.

## 9. Milestones

| Milestone | Delivers | Done when |
| --- | --- | --- |
| V0. Probe | fengari running the compiler; the resolver against a `prototypes` table from the game's export; the timing; one inline icon decoration | Every probe item answered in section 10, none against the design |
| V1. Highlighting | The grammar, the language configuration, the Markdown injection, the word-list build; a local `.vsix` | The user installs it and the library scripts and the manual read correctly highlighted |
| V2. Errors | Diagnostics for `.ratio`, `.billboard.ratio` and Markdown blocks; `warning_list` in `compiler.lua` | The compile-parity test passes; a typo, a bad indent and an `out` on a board are underlined with the game's messages |
| V3. Help | Hover, completion, go to definition, snippets | The user writes a script from scratch in VS Code and pastes it into the game with no errors |
| V4. Icons | The icon cache, inline icons with quality badges, icons in hovers and completions | Every icon in the library scripts and `docs/billboards.md` shows, with its badge |
| V5. Use | The user's own use for a while; a README for the extension, with how to install the `.vsix` | The user is happy with it |

## 10. Verification status

**V0, Dec 9, 2026:**

| Item | Finding |
| --- | --- |
| fengari runs the compiler | Yes, unchanged. The full Lua suite (`tests/test_compiler.lua`, which runs the compiler and the runtime tick by tick) gives 93 passed, 0 failed, as under lupa. `vscode/test/run_lua_suite.js` |
| Same errors as the game | Yes. `vscode/test/parity.lua` compiles all 147 programs (library, spec examples, every doc block) and 10 broken versions of each line: 9,457 compiles, 4,370 of them errors of 30+ kinds. lupa and fengari agree on every result, message, line and column. `test/parity_sources.py`, then `test/parity.js` |
| The `tostring` shim | Not needed: error messages quote the source text, not `tostring` of a number |
| Speed | About 3 ms a compile under fengari (9,457 compiles in 29 s), so compiling 300 ms after typing stops is instant |
| The resolver against the game's data | Yes. The user's export (2.1.25, 2,277 prototypes, every enabled mod) built into `data/prototypes.lua` by `tools/build_data.py`; the game's own `resolver.lua` running on `src/prototypes_shim.lua` gives the game's answer to all 5,206 questions in the export (`test/resolver_parity.js`). Changing one value (rocket lift weight) makes 2,010 differ, so the test bites |
| Quality rolls | The export samples 7 chances. The shim's rule for any other chance (1 - chance stays; each tier above keeps 1 - its `next_probability` of what reaches it, read off the roll at chance 1) also matches all 42 samples |
| Data types | The export includes a sixth quality, `quality-unknown`, and the user's unpublished dev mods. So `data/` is generated locally and never committed |
| Inline icons, first try | **Against the design.** A decoration's `contentIconPath` draws the PNG at its own size (64 px), ignoring `width` and `height`: icons overlapped 3 to 4 lines. Second try: a CSS background sized to the font (before `#signals`) beside a PNG pre-scaled to 16 px (before rich-text tags). The user: both "look great, perfect size" |
| Icon method chosen | The CSS background: an inline `before` decoration with a non-breaking space, `width: 1.2em`, and the icon as a data URI `background` sized `contain` (through `textDecoration`). It follows the editor's zoom and needs no pre-scaled files. Section 6.2 uses it |

**V0 done, Dec 9, 2026.** Every probe item answered; one against the design (`contentIconPath`), replaced by the CSS background.

**V1, Dec 9, 2026:** the grammar is generated by `tools/build_grammar.py` from the lexer's keywords and the catalogue, and fails if a keyword isn't placed; `--check` fails if the committed grammar is stale. `test/grammar/tokens.test.ratio` checks every token kind in section 3; `test/grammar_corpus.js` runs the grammar over all 147 programs (1,411 lines) and finds no uncoloured text besides names and punctuation. `npm test` runs everything; `npm run package` makes `ratio-vscode.vsix` (4 KB), installed in the user's VS Code. Waiting on the user's look |

**V2, Dec 9, 2026:** `compile` also returns `warning_list` (additive; the game shows nothing new). `src/host.lua` runs the game's compiler and resolver in fengari; `src/compile.js` converts byte columns to VS Code's; `src/extension.js` checks `.ratio`, `.billboard.ratio` and Markdown blocks 300 ms after typing stops. `test/diagnostics.test.js`: a typo, a bad indent, `out` on a board, a warning and a column after non-ASCII text, all as the game reports them; loading the compiler and data takes about 160 ms, a compile about 4 ms. The `.vsix` is 476 KB (fengari is most of it). Waiting on the user's look in VS Code.

**V3, Dec 9, 2026:** `src/help.js`. Hovers on built-ins (from the catalogue through `host.lua`), signals and rich-text tags (English name, quality, kind, internal name, stack size and spoil time), properties, and the program's own names; go to definition for names; completion after `#`, `@`, `#kind:`, `.` (record fields from the catalogue's signatures, signal properties), inside a rich-text tag in a string (kinds, names, `quality=`), and elsewhere (keywords, qualities, built-ins, the program's names). Signal completion offers each signal's shortest form that the resolver reads back as the same signal (`A`, `iron-plate`, `recipe:iron-gear-wheel`); the test checks all 2,277. English names come from the game's and every unzipped mod's `locale/en` (`tools/build_data.py`, `data/names.json`); 1,219 signals have one, the rest (mostly explosions, corpses and other internal entities) are listed after them. `test/help.test.js` checks the data, `test/help_providers.test.js` runs the providers against a stand-in `vscode` module. Waiting on the user's look.

**V4, Dec 9, 2026:** `tools/build_icons.py` drew 1,986 icons from the user's install (291 signals have none: mod prototypes missing from the dump, and internal entities without icons); a contact sheet checked tinted barrels, recycling layers, planets, virtual signals and badges. `src/icons.js` puts an icon before each `#signal` (resolved by the game's resolver, so `#A`, `#water` and `#recipe:iron-gear-wheel` get the right picture; unknown signals, comments and text inside strings get none) and each rich-text tag, with the badge as a second CSS background over the lower left quarter; one decoration type per icon and quality. Hovers show the icon at 32 px with the badge beside it; signal completions show it in their details. Setting `ratio.icons`: `inline`, `hover` or `off`. `test/icons.test.js` checks placement against a stand-in editor. Confirmed by the user, Dec 9, 2026: icons and badges look right and sit in the right places; hovers and the completion details panel show them.

**V5, Dec 9, 2026:** `vscode/README.md` (what it does, settings, building and installing, when to rebuild, tests), also shown on the extension's page in VS Code. Waiting on the user's own use.

## 11. Open questions

None.
