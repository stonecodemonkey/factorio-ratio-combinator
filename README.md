# Ratio combinator

A programmable combinator for **Factorio 2.1 with Space Age**. Instead of chaining deciders and arithmetic combinators, you write a few lines of **Ratio**, a small signal-flow language, and one combinator does the job.

![Six small builds, each run by one Ratio combinator, with their readouts shown in alt-mode](docs/images/overview.png)

Here a Ratio combinator keeps a chest stocked with Ratio combinators. It starts the assembler below 10 and stops it at 50:

![A supply chest, an assembler and an output chest, wired to a Ratio combinator that shows "In chest: 9" and "Building: yes"](docs/images/builder.png)

```ratio
input chest = red_in

let n     = chest[#ratio-combinator]
let build = latch(on: n < 10, off: n >= 50)

out #ratio-combinator = 1 when build
show "In chest" n
show "Building" build
```

A Ratio combinator has the same footprint, the same connectors and exactly the same one-tick latency as a vanilla combinator. The rest of your build can't tell it's a mod.

## What it gives you

- **One combinator instead of a cluster.** Latches, timers, counters, memory cells and filters each take one line or a few.
- **Whole wires at once.** A wire's contents are a *bundle*, so `target - chest where it > 0` is the shortfall of every item in one expression.
- **Time without clock circuits.** `pulse(10s)`, `held(x, 5s)`, `since(x)`, `rose(x)`, `latch(on: ..., off: ...)`, `smooth(x, 30s)` and `rate(x, 1min)`, with no off-by-one ticks.
- **The game's own data.** Recipes, stack sizes, machine speeds, quality odds, spoil times, rocket capacity, production statistics, and the platform's location and travel.
- **Alarms you notice anywhere.** Tick **Game alerts** and a combinator's `alert` and `warn` lines go to the alert bar on every planet and platform, with a beep for alerts. No speakers to set up.
- **Your train network.** How many trains are moving, waiting at signals or without a path, and the longest any has been stuck. The editor lists stuck trains with a button that takes you to each one.
- **Safe by design.** Every line reads the same snapshot of the inputs, and everything updates at once, so line order never matters. Programs are deterministic in multiplayer, and each one has an op budget, so one heavy program can't stall the game.

## Getting started

1. Research **Ratio combinator**. It follows Advanced combinators.
2. Craft one from an arithmetic combinator, a decider combinator and 5 advanced circuits.
3. Place it and wire it like any combinator: inputs on one end, outputs on the other.
4. Open it. The editor replaces the usual combinator window.
5. Pick a script from **Load script…**, check the wiring notes at the top, and press **Apply**. Or write your own: new to scripting? Start with the [tutorial](docs/tutorial.md). Otherwise, see the [language manual](docs/manual.md). Coming from fCPU? [Ratio for fCPU users](docs/fcpu-users.md) maps what you know onto Ratio.

The side panel shows the live value of every `let`, `mem` and `show` line while the program runs. **Reference** switches it to a list of every built-in function, with examples. In alt-mode, the first four `show` lines appear above the combinator.

![The editor running the Gleba script, with live values for each let, mem and show line](docs/images/editor.png)

Blueprints, copy and paste (Shift + right click, Shift + left click) and cloning all carry the program along.

## The script library

Each script does a job players already build from vanilla combinators but find fiddly. The comment at the top says what to wire where, and the numbers you'd change are the `const` lines at the top.

| Script | What it does |
| --- | --- |
| **Latch** | On below a low mark and held on until a high mark, for any number of signals. The default is backup steam. |
| **Clock** | A 1-tick pulse every period, an on/off signal for part of each period, and the ticks since the last pulse. |
| **Delay** | On only after the input has been on for a while, and off only after it has been off for a while. Stops flicker. |
| **Counter** | Counts each time a signal turns on, such as trains arriving or rockets launched, with a reset and a per-hour rate. |
| **Memory** | Holds the last non-zero value of every signal after the input goes back to zero, with a reset. |
| **Average** | Smooths noisy signals, and shows how fast each one is rising or falling. |
| **Top-up** | Sends what a chest is missing to reach its targets, and nothing else. |
| **Pick** | One assembler makes whichever item is furthest below its target, and sticks with it until that item is full. |
| **Balance** | Fills a row of chests evenly, such as at a train loading station. |
| **Train limit** | Lets in as many trains as the station can fill or empty, and never more than it has room for. |
| **Cracking** | Cracks heavy and light oil only when there's too much and room for the product, with hysteresis. |
| **Asteroids** | Collects only the chunk types you're short of, and crushes the one whose product the platform needs most. |
| **Gleba** | Harvests fruit only when the buffer chests need it, which means fewer spores and fresher fruit. |

### In action

| | |
| --- | --- |
| ![Two rows of buffer chests and two agricultural towers wired to a Ratio combinator showing "Harvesting: 2"](docs/images/gleba.png) | ![Heavy oil, light oil and petroleum gas tanks with pumps into cracking plants, wired to a Ratio combinator](docs/images/cracking.png) |
| **Gleba:** each tower harvests only while its fruit's buffer is low. | **Cracking:** each pump runs only when its oil is high and there is room for the product. |
| ![A parked train under six loading chests, with a Ratio combinator showing "Trains it can serve: 2"](docs/images/train-limit.png) | ![An assembler whose recipe a Ratio combinator chooses, showing "Making: 33" and "Waiting: 5"](docs/images/pick.png) |
| **Train limit:** the stop lets in as many trains as the chests can fill. | **Pick:** one assembler makes whichever item is furthest below its target. |

![A bar of ten lamps filling from green to red every two seconds, driven by the Clock script](docs/images/clock.gif)

**Clock:** the ticks since the last pulse drive a bar of lamps that fills every 2 seconds.

### Showcase: a cruise controller for space platforms

![A space platform's thrusters and their fuel line, with a Ratio combinator showing "Speed, km/s: 70.07", "Trip so far, s: 24.32", "Last trip, s: 428.02" and "Setpoint, km/s: 70"](docs/images/thruster-control.png)

One Ratio combinator holds a platform at its cruise speed with a single fuel pump, reading one pipe on the fuel line. About 80 lines of script, a job no vanilla combinator build can do:

- **It learns** the fuel fill that holds the cruise speed while it flies, and keeps a second one for the second half of the trip, where the planet's pull helps.
- **It ramps down** on a straight line to the arrival speed, working out the distance left from the platform's progress.
- **It doesn't overshoot:** a damping term trims the fuel as the speed closes on the setpoint, because fuel already in the thrusters can only be burnt.
- **It times every trip,** so you can compare cruise speeds or the smooth and fast modes.

The **[thruster speed control guide](docs/scenarios/thruster-speed-control.md)** has the script, the wiring and how each part works.

## Billboards

A Ratio billboard is a sign that shows all of its program's messages on a screen in the world, readable by anyone walking past. A combinator shows only four lines, and only in alt-mode.

![The three billboard sizes, each listing the legendary iron plates, copper plates, steel plates and copper cable in the logistic network](docs/images/billboards.png)

```ratio
input c = red_in
show "Iron smelting"
show "[item=iron-plate] Iron plates" c[#iron-plate]
show "Ore in, per min" rate(c[#iron-ore], 1min) in /min
warn "Coal low" when c[#coal] < 500
alert "No water" when c[#fluid:water] == 0
```

- **Three sizes**, unlocked with the Ratio combinator:

  | Size | Footprint | Rows | Power | Recipe |
  | --- | --- | --- | --- | --- |
  | Medium | 5 x 1 | 5 | 15 kW | 2 display panels, 5 advanced circuits, 5 steel plates |
  | Large | 8 x 1 | 7 | 30 kW | 4 display panels, 10 advanced circuits, 10 steel plates |
  | Extra-large | 10 x 1 | 12 | 50 kW | 6 display panels, 15 advanced circuits, 20 steel plates |

  Only the one-tile row of the footprint blocks: belts and pipes fit behind and in front, under the screen.
- **The same language, without `out`.** A billboard reads the red and green wires on its frame and runs any Ratio program that doesn't send signals. A program with `out` gets an error, so pasting a combinator's program shows you what to remove.
- **What the screen shows:** alerts (red) and warnings (yellow) first, then every `show` line in order. A `show` with only a label is an orange heading. Item and fluid tags such as `[item=iron-plate]` are drawn as icons. A label that doesn't fit is cut with "…" and the value stays whole; lines that don't fit end in "+N more". A program with an error shows the error.
- **Values inside the label.** Put `{}` in a label for each value: `show "{}  {}" best, chest[best]` draws the item's icon and its count on one row, so a screen can list whatever is in a chest right now, a top 10 for example. It works in the editor and in alt-mode too.
- **No power, dark screen.** The program keeps running; the screen comes back with the power. (The combinator itself needs no power at all.)
- **Cheap to leave around.** A screen updates twice a second while it's on someone's screen, and not at all otherwise.
- Billboards use the same editor, blueprints, copy and paste and undo as the combinator, and settings paste works between billboards and combinators.

The **[billboard tutorial](docs/billboards.md)** builds up from one line to a status board: wires, the logistic network, icons, warnings, rates, and pairing a billboard with a combinator.

## The language in two minutes

```ratio
input chest = red_in                 -- name a wire: red_in, green_in or both_in
const target = {#iron-plate: 400}    -- fixed values, decided when you press Apply
let short = target - chest where it > 0    -- recomputed every tick
mem total = 0                        -- state kept between ticks (and saved)
total += 1 when rose(chest[#iron-plate] > 0)

out short                            -- send a bundle on both output wires
out red #A = 1 when sum(short) > 0   -- or one signal on one wire
show "Plates short" short[#iron-plate]
warn "Out of plates" when chest[#iron-plate] == 0
```

- **Signals:** `#iron-plate`, `#fluid:water`, `#A`, `#iron-plate@rare`.
- **Numbers carry units:** `5s`, `2min`, `30/s`, `4k/min`. `rate in /min` converts a rate to a number you can send.
- **Bundles:**
  - `where` filters, `each` maps and `by` groups. For example, `chest by sig.quality` totals each quality tier.
  - Aggregates: `sum`, `count`, `min`, `max`, `avg`, `argmax`, `argmin`, `top` and `bottom`.
- **`every 1s:`** runs a block once a second, for expensive work.

The **[tutorial](docs/tutorial.md)** is for players who have never written a script: each lesson starts from a vanilla combinator build and shows the Ratio line that does the same job. The **[billboard tutorial](docs/billboards.md)** covers the signs, and the **[wagon reader guide](docs/wagon-reader.md)** the sensor that reads one wagon of a train. The **[language manual](docs/manual.md)** teaches every construct with an example you can paste into the editor. The [specification](docs/ratio-spec.md) holds the full grammar, the execution model and the measurements behind them. Five appendices are for looking things up, starting with [the `#` name of every item and fluid](docs/appendix-a-signal-names.md) and [what each building sends on a wire](docs/appendix-b-wire-signals.md). The **[scenario guides](docs/scenarios/README.md)** walk through complete builds, such as loading a supply train with exact amounts.

## Settings

| Setting | Scope | Default | What it does |
| --- | --- | --- | --- |
| Op budget per Ratio combinator | Map | 2,500 | A program that does more work than this in one tick holds its outputs for that tick and shows "Over budget". |
| Total ops warning threshold | Map | 25,000 | Warns when all Ratio combinators together pass this in one tick. It never stops a program. |
| Show Ratio alt-mode text | Player | On | Shows the first four `show` lines above each combinator in alt-mode. Billboards always show their screens. |

As a guide, 500 combinators running a mix of programs hold 60 UPS on the test machine.

## Commands

- `/ratio-info`: shows the program, status and values of the combinator under your cursor.
- `/ratio-load <name>`: loads a library script into the combinator under your cursor. `/ratio-load` on its own lists the names.

## Writing Ratio in VS Code

Ratio for VS Code is an extension that colours Ratio, underlines mistakes with the game's own error messages, explains every built-in and signal on hover, completes signal names, and shows the game's icons in your scripts. You build it yourself from this repository and your own copy of Factorio: **[the VS Code tutorial](docs/vscode-tutorial.md)** walks through it.

## Requirements

Factorio 2.1 with the Space Age expansion.

## Development

The mod's files are in [`ratio-combinator/`](ratio-combinator/), which is also the root of a release zip. The compiler (lexer, parser, checker, code generator and runtime) is pure Lua and can be tested outside the game:

```
python -m pip install -r tests/requirements.txt   # lupa: Lua 5.2, as Factorio uses
python tests/run_tests.py
```

The tests cover the compiler, the runtime, every specification example and every library script, tick by tick.

## License

[MIT](LICENSE)
