# Ratio combinator

A Factorio mod: a programmable combinator that runs Ratio, a small signal-flow language. The spec is [docs/ratio-spec.md](docs/ratio-spec.md) and it is the source of truth. Section 13.5 lists the milestones, 13.6 has every in-game measurement and API answer, and 13.7 is the roadmap.

## Layout

- `ratio-combinator/` is the mod, exactly as Factorio loads it, and it is the root of a release zip.
  - `control.lua` holds the events and commands.
  - `ratio/` holds the compiler, which is pure Lua: lexer, parser, check, codegen, runtime and compiler.
  - `ratio/` also holds the game side: program, wires, entity, gui, display, resolver and space.
  - The in-game test tools are there too: selftest, probe, probe_space, buildtest, buildtest_space, loadtest and showcase. `ratio/devtools.lua` registers their commands and tick hooks, and it is the only file that requires them, so a release can leave them all out.
  - `ratio/library.lua` holds the scripts in the editor's dropdown: practical programs for jobs that are fiddly with vanilla combinators. `ratio/examples.lua` holds the spec's examples, which the tests, the build tests and `/ratio-load` use.
- `tests/` runs the compiler and runtime outside the game, using a mock resolver.
- `docs/` holds the spec and its images, the original .docx, and load-test notes. The five appendices, `docs/appendix-*.md` (signal names, buildings' default wire signals, virtual signals, recipe names, locations and qualities), are generated: after a game update, regenerate the dump, then run `python tools/signal_names.py` (it reads the English names from the Steam install, or from the data folder you pass it).
- The Ratio billboard (spec section 14, branch `billboard`, in design): `tools/billboard_art.py` draws its sprites into `ratio-combinator/graphics/billboard/` and writes `ratio/billboard_geometry.lua`, which the prototypes and the screen code share. Rerun it after changing a size. Its art is the release art (the user's decision, Dec 9, 2026).
- Ratio for VS Code ([docs/vscode-spec.md](docs/vscode-spec.md)): a VS Code extension in a top-level `vscode/` folder, outside the mod, that runs the compiler's own Lua files (under fengari) for its error checks. Never on the Marketplace; installed from a local `.vsix`.
  - `cd vscode`, then `npm run build` (grammar from the lexer and catalogue; game data from `script-output/ratio-vscode-data.json`, which `/ratio-probe export` writes), `npm test`, `npm run package`, then `code --install-extension ratio-vscode.vsix --force` and reload the window.
  - `vscode/data/` is generated from the user's export, which includes unpublished mods: never commit it.
  - After changing the lexer's keywords or `builtins.lua`, rebuild the grammar: `npm test` fails until you do.
- `ai/` holds the instructions for AI assistants that write Ratio for players. `ai/language.md` (the language) and `ai/rules.md` (the one source of the instructions) are hand-written; `python tools/build_ai_reference.py` turns them, `builtins.lua` and `library.lua` into `ai/ratio-reference.md`, `ai/ratio-examples.md` and `ai/kit/` (the `ratio-scripts` skill for Claude Code and Copilot, `CLAUDE.md` and the Copilot instruction files, which a player copies into their scripts folder, by hand or with the extension's **Ratio: Add AI instructions to this folder**, which `npm run build` packs from `ai/kit/` into `vscode/kit/`) and `ai/claude-ai/project-instructions.md`. `ai/eval/` tests whether an AI writes working scripts; its reference answers run in `tests/run_tests.py`, and `run_agents.py` costs real usage: ask before running it. Rerun it after changing any of those: `tests/run_tests.py` fails until you do, and compiles every example. The instructions call `ratio-check`, which `npm link` in `vscode/` puts on the PATH.
- The Book of Ratio: `python tools/build_book.py [--pdf]` joins the player docs (tutorial, billboards, scenarios in the scenarios README's order, manual, VS Code tutorial, appendices A-E) into `dist/book-of-ratio.html`, one self-contained file; `--pdf` prints it with Edge. The parts are listed in `PARTS` at the top of the script. Links between docs become jumps inside the book, links to anything left out go to GitHub; it reports any link to a missing anchor or image.
- `../_shared/data-raw-dump.json` is the game's prototype dump. Look recipe and entity data up there instead of guessing.

## Target

Factorio 2.1 with Space Age only (`info.json` depends on base >= 2.1 and space-age). Don't add 2.0 fallbacks or branches for a game without Space Age. Check API facts at https://lua-api.factorio.com/latest/; when a member's behaviour is undocumented, fetch the class page rather than guessing.

Keep documents as local Markdown in `docs/`, not online docs.

## Development

- `%APPDATA%\Factorio\mods\ratio-combinator` is a junction to `ratio-combinator/` here, so edits are live.
- Changes to `info.json`, `data.lua`, `settings.lua` or `locale/` need a full Factorio restart. Changes to control-side Lua only need a save and reload.
- Factorio forbids `require` inside event handlers and commands, so keep every `require` at the top of the file.
- Map-setting defaults don't reach an existing install. `%APPDATA%\Factorio\mods\mod-settings.dat` keeps the old values, and new games start from it. To change them, use the main menu (Settings > Mod settings > Map); changing them inside a game affects only that save.
- Bash heredocs on this machine turn backslash escapes into real characters. For scripts that contain backslashes or non-ASCII text, write a .py file and run it.

## Tests

```
python -m pip install -r tests/requirements.txt   # lupa: Lua 5.2, as Factorio uses
python tests/run_tests.py
```

These cover the compiler and runtime, including every spec example and every library script tick by tick. They also compile every ```` ```ratio ```` block in `README.md` and `docs/manual.md`, so player docs can't drift; tag Ratio examples there as `ratio` and keep illustrative non-code as `text`. `run_tests.py` does not syntax-check the game-side files, so also compile every `ratio-combinator/**/*.lua` with lupa's `load()`.

## In-game tests

The user tests in fresh saves with no factory. Any in-game check that needs a setup gets a mod command that builds it: it prepares the ground, then places, powers, wires and stocks everything. Its results go to `%APPDATA%\Factorio\script-output\`, which Claude reads directly, along with `%APPDATA%\Factorio\factorio-current.log`. Ask the user only to type the command and report what they see.

| Command | What it does | Output |
| --- | --- | --- |
| `/ratio-selftest` | Builds a rig and measures latency, overflow and similar | `ratio-selftest.txt` |
| `/ratio-probe` | Reads the game data Ratio uses | `ratio-probe.txt` |
| `/ratio-probe space` | Creates a platform and a silo; reports hub requests, silo reads and travel direction | `ratio-probe-space.txt` |
| `/ratio-probe trains [clear]` | Builds five test tracks (signal, no path, destination full, station, no schedule) and a Ratio combinator reading the `trains` built-in; records train states, events and the combinator's values for 30 s | `ratio-probe-trains.txt` |
| `/ratio-probe scenarios [clear]` | Answers the open questions of the planned scenario guides on its own lab surface and on Aquilo: belt pulses, boiler and reactor fuelling, drill read modes, assembler recipe switching, stop priority, disabled stops, heating towers. Runs 75 s | `ratio-probe-scenarios.txt` |
| `/ratio-probe logistics` | Read-only, safe in a real save: for each logistic network on this surface, compares the named read (`get_item_count`) with the full read (`get_contents`) and times both; lists the Ratio combinators that read `logistics.contents`, with a map link for each full read | `ratio-probe-logistics.txt` |
| `/ratio-probe gleba` | Read-only, safe in a real save: Gleba's item statistics (made, used and net per minute over 10 min, 1 h, 10 h and 50 h; spoilage share), 300-sample series for the main Gleba items with how flat they are, pentapod kills and losses on Gleba, machine counts, and the Ratio combinators there by script and built-ins read | `ratio-probe-gleba.txt`, `ratio-probe-gleba.csv` |
| `/ratio-probe gleba watch [minutes]` / `gleba stop` | Read-only, safe in a real save (default 60 min): once a second, every new premature wriggler on Gleba with a map link, the eggs held by buildings within 8 tiles and any strafer or stomper within 40 (hatch or attack); once a minute, eggs made and used, pentapods killed, what the enemy destroyed, the minute's real duration (UPS) and Ratio's script time per tick. Appends as it goes | `ratio-probe-gleba-watch.txt` |
| `/ratio-probe cost [seconds]` | Read-only, safe in a real save: times every Ratio combinator and billboard for the given seconds (default 10); one line each with script time per tick, ops per tick, map link, built-ins read and the script's first comment line | `ratio-probe-cost.txt` |
| `/ratio-probe gamealerts [next \| clear]` | Spec 16.5: raises custom alerts on Nauvis and moves the player to a platform and Fulgora, one step per `next`; logs the player's alerts whenever they change. TEST SAVES | `ratio-probe-gamealerts.txt` |
| `/ratio-probe splitter [clear]` | Twelve splitters with script-fed belts, one circuit setting each (output side, input side, filter, a flipping condition); counts where items go for 30 s. TEST SAVES | `ratio-probe-splitter.txt` |
| `/ratio-probe wagon [clear]` | Spec 18: a station and a train of four wagons; logs carriage positions, what a search finds at each point along and beside the track, each wagon's reads (contents with quality, empty slots, fluid) and their cost; then places reader plates (spec 18.2) and Ratio combinators reading them through the `wagon` built-in, one wired to two plates. TEST SAVES | `ratio-probe-wagon.txt` |
| `/ratio-probe daylight [clear]` | Spec 19.7: a solar panel, pole and accumulator on concrete on each planet (surfaces made if missing) and on a new platform; sweeps daytime 0 to 1 with time frozen, logging darkness and panel output per surface, then always_day and the platform part way to Vulcanus; puts daytime back. TEST SAVES | `ratio-probe-daylight.txt` |
| `/ratio-probe wagonbp [clear]` | Blueprints a straight track with a wagon reader red-wired to a Ratio combinator, pastes it as a player (empty ground, existing track, both rotated), then revives ghosts reader-first and rails-first; logs which readers survive, register and keep their wire. TEST SAVES | `ratio-probe-wagonbp.txt` |
| `/ratio-probe wirereads [clear]` | Appendix B: a wall beside a gate set to Read sensor and a powered, stocked lab set to read, each red-wired to a constant combinator; logs G, L, the gate and the research for 40 s while it opens the gate by script and starts a plain and a levelled technology. Walk through the gate during it. TEST SAVES | `ratio-probe-wirereads.txt` |
| `/ratio-probe overgrowth [clear]` | For the overgrowth soil guide: universe-mode radars on channel X on Gleba, Nauvis and a new platform over Gleba (plus one on channel Y and one in surface mode on Gleba), a landing pad with `set_requests` from a constant combinator, and a platform schedule with a "Fetch eggs" interrupt on F through the hub's `send_to_platform`. Turns F on after 5 s; logs when each radar sees it, the pad's sections, and the schedule each second for 30 s. TEST SAVES | `ratio-probe-overgrowth.txt` |
| `/ratio-probe platforms [minutes]` / `platforms stop` | For the parked `platforms` built-in (spec 20 on branch `platforms-builtin`); the findings are in `../_research/space-platform-health.md`. Read-only, safe in a real save (default 30 min): every platform of your force; the fleet at the start (shared names flagged), state changes from the event and from a once-a-second poll (changes without an event flagged), renames, each trip's ETA predictions every 10 s against the real arrival, and the cost of reading the fleet | `ratio-probe-platforms.txt` |
| `/ratio-probe scripts` | Read-only, safe in a real save: the source of every Ratio combinator and billboard, grouped by identical source, with counts per surface and map links | `ratio-probe-scripts.txt` |
| `/ratio-probe library` | Compiles every library script against the game's prototypes | `ratio-probe-library.txt` |
| `/ratio-buildtest [clear]` | Builds a test factory for examples 6, 7 and 10 | read in game |
| `/ratio-buildtest space`, then `travel`, `deliver`, `fill`, `report`, `goto fulgora` / `goto nauvis` | Builds a platform and a Fulgora station for examples 5 and 8 | `ratio-buildtest-space.txt` (appended) |
| `/ratio-showcase [clear]` | Builds six scenes for README screenshots on concrete with brick borders, and gives the kit | `ratio-showcase.txt` |
| `/ratio-scene <name> [clear]` | Builds the setup from a scenario guide for its screenshot: `alarms`, `trains`, `billboard` (then `shots`), `crusher` (its own platform: the crusher quality feed as 11 vanilla combinators beside one Ratio combinator, reading one belt; then `report` and `shots`), `power` (four power islands: powered, no pole, low, cut after 2 s; Ratio and vanilla counters and a billboard on each; then `report`, twice), `gamealerts` (spec 16: five combinators raising game alerts, one switched by a constant combinator, and an empty one for the paste test), `eggs` (egg burner, on Gleba), `split` (steered belt split guide, turbo 1 -> 3), `merge` (steered belt merge guide, turbo 3 -> 1), `balance` (steered splitter chains vs vanilla trees on all four belt tiers; counts 2 min, then `ratio-scene-balance.txt`), `drain` (the same for merging three sources onto one belt; `ratio-scene-drain.txt`), `unload` (even train unloading, spec 18: six stations of a locomotive and four wagons, vanilla and two Ratio rules with wagon readers, equal and uneven loads; logs until the trains are empty, `ratio-scene-unload.txt`), `cargo` (two-way cargo guide: a two-way train with one wagon between Landing pad and Outpost, each station unloading what isn't on its send list and loading the list; logs 5 departures, `ratio-scene-cargo.txt`), `overgrowth` (overgrowth soil guide: on Gleba a Ratio combinator in a logistic network orders 50 biter eggs by universe radar when a batch is in stock, an assembler makes the soil; on Nauvis the egg burner keeps only eggs fresh for 20 min and sends their count N; a shuttle platform at home on Nauvis loads when Gleba asks, answers with what it carries, and its schedule (Nauvis until G > 0, Gleba until no eggs on board) delivers once Gleba confirms; Gleba has its own egg burner on the requester chest; trips, spawners and the rocket are scripted; expects 2 orders, 10 soil, every egg sent with 20 min or more left, `ratio-scene-overgrowth.txt`) | `ratio-scene.txt`, `ratio-scene/*.png` |
| `/ratio-railnet build [size]`, `report`, `visit`, `clear`, `probe` | Builds size x size roundabouts (the user's Round-About3 blueprint) with station sidings and trains on a separate lab surface, `ratio-rail-test`; `report` measures the trains built-in for 60 s | `ratio-railnet.txt`, `ratio-railnet-report.txt` |
| `/ratio-loadtest run` | Performance suite with 100 to 2,000 combinators | `ratio-loadtest.txt` |
| `/ratio-kit`, `/ratio-load <example>`, `/ratio-info`, `/ratio-set-source` | Test helpers | — |

Every `/ratio-probe` and `/ratio-scene` option that builds something first calls `ensure_kit` in `ratio/devtools.lua`: the test kit once per player per save (legendary mech armor and equipment, robots, Ratio buildings, vanilla combinators, planners, belts, inserters, chests, power, rails and trains), then daylight, peace with the enemy and the map charted around the player. Read-only and `clear`/`report` options skip it. A new test command must call it too.

The test commands change the player's force: they unlock recipes, space platforms and Fulgora. Use them only in test saves. They can also trigger Space Age trigger technologies.

## Releasing

0. Add every item under "Next bug-fix release" in [docs/todo.md](docs/todo.md) to the changelog and check it in game, then clear that section. Minor fixes are made right away and wait there instead of getting their own release. Keep the rest of the to-do list there too: features, guides waiting for screenshots, unpushed work.
1. Bump `version` in `ratio-combinator/info.json` and add a matching entry at the top of `ratio-combinator/changelog.txt`, in Factorio's changelog format.
2. Run `python tests/run_tests.py`, then `python tools/package.py`. It writes `dist/ratio-combinator_<version>.zip` and stops on a changelog/version mismatch, a missing thumbnail, a syntax error, or a shipped file that requires a left-out module.
3. The zip leaves out every test module and replaces `ratio/devtools.lua` with a stub returning `{}`, so a release has no test commands. The stub must not return nil: `require` turns nil into `true`.
4. Test the zip itself, not the junction: remove the junction, copy the zip into `%APPDATA%\Factorio\mods`, check in a fresh save, then restore the junction.
5. The user uploads the zip to mods.factorio.com; tag the commit `v<version>` and push.

## API facts learned the hard way

- `get_signals` reports the network as of the end of the previous tick, and script-written outputs have the same latency as vanilla.
- Hub: `set_requests` turns the item signals on its input into a `circuit_controlled` section. The hub reads and writes the same wire, so use `output_networks` / `input_networks` to keep its contents off its request wire.
- Silo: `read_launched` sends a 1-tick pulse of `#signal-R`. `launch_rocket()` with no arguments works; with a platform destination it returned false.
- Platform: `space_connection`, `distance` and `space_location` are writable, so scripts can simulate a trip. A trip needs asteroids destroyed every tick, because the test platform has no turrets. `speed` is per tick; the hub's speed signal is 60 times it.
- In remote view, `player.teleport` moves only the camera; call `exit_remote_view()` first. A planet the force hasn't discovered renders black until `unlock_space_location` and `chart` are called.
- A fresh game has no recycling recipes researched, so inserters won't feed a recycler until they are enabled.
- `LuaProfiler`: `restart()` only resumes the clock, `reset()` starts a new sample, and `divide()` does nothing while the profiler is running.
- Measured costs: an op is about 0.2 µs, a slot write about 4 to 5 µs inside the game, a full 30-signal read about 8 µs. See spec 2.7 and 13.6.
- `goto` is a reserved word in Lua 5.2.
