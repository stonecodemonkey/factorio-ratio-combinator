# Ratio: A Signal-Flow Language for a Factorio Programmable Combinator Mod

Mod design specification · draft 2 · Nov 27, 2026 · @Brian

## Summary

Ratio is a small, declarative signal-flow language. It ships as a Factorio mod that adds one entity, the **Ratio combinator**, which can replace a cluster of decider, arithmetic, selector and constant combinators. A Ratio program reads like a short spreadsheet of named formulas over wire signals. The mod re-evaluates it every tick, and its result appears on the output wires on the next tick, like a vanilla combinator's.

The mod targets **Factorio 2.1 with Space Age only**. It requires the `space-age` mod, and with it Quality, and does not support 2.0 or games without Space Age. The API facts here were checked against the Lua API docs for version 2.1.25 ([lua-api.factorio.com/latest](https://lua-api.factorio.com/latest/)). Facts the docs do not state are marked **(verify)** or **(test in game)** and collected in section 13.6.

Draft 1 was written as a proposal for a built-in engine feature. This draft keeps the language but fits it to what a mod can do: the entity, numbers, inputs, budgets, editor and some built-ins changed (section 0).

The design rests on eight decisions:

1. **The wire is the data structure.** The central type is the *Bundle*, a set of signal → number pairs. It is the same thing a red or green wire carries. Arithmetic on bundles is element-wise, which replaces the `each` wildcard.
2. **Definitions, not statements.** Lines can be written in any order. Every `let` is a pure formula, and cycles are compile errors. All state changes are committed together at the end of the tick.
3. **State is explicit and small.** Memory exists only in `mem` cells and in a fixed set of built-in temporal functions (`prev`, `rose`, `held`, `latch`, `rate`). There are no loops, no recursion, no user-defined functions and no heap.
4. **Units are checked.** Numbers carry a dimension (count, time or rate). `30/s` and `5min` are literals, and mixing a rate with a count is a compile error.
5. **Game data is built in.** Recipes, machines, quality tiers, recycling yields, stack sizes, rocket capacity and platform state are read-only built-ins, read from the game's prototypes. The player never retypes values the game already knows.
6. **Cost is bounded and visible.** Every program has an estimated cost per tick that is shown in the editor, and a measured cost that is capped by a budget. `every 1s:` blocks run part of a program at a lower rate. No program can hang or behave differently on different machines.
7. **Failure is silent and safe.** Division by zero gives 0, a missing signal reads as 0, emitted values are converted to wire integers exactly as a vanilla arithmetic combinator would, and an empty `argmax` gives `none`. Nothing a program does can crash the entity, the mod or the game.
8. **The editor explains the program; it does not manage the factory.** The editor and alt-mode may show only what explains the running program's own values: a value, the list behind a value (such as the stuck trains behind `trains.longest_stuck`), or a way to go and look at it (remote view). They never change the world. Managing trains, stations or other entities, such as sending a train somewhere or editing a schedule, is out of scope; a program acts on the factory only through its output wires. Added Dec 1, 2026 with the stuck-trains list, to keep the combinator a circuit component.

Ratio programs are compiled to Lua inside the mod, but players never write or see Lua. A Ratio combinator keeps the same circuit contract as a vanilla combinator (section 2.8), so it can be dropped into any existing circuit build. The v1.0 surface is 31 reserved words plus the five quality names, 9 types and 51 built-in functions. The basics take about 10 minutes to learn: `input`, `let`, `out`, `when`, and bundle arithmetic.

## 0. Changes from draft 1

| Area | Draft 1 (engine proposal) | Draft 2 (mod) | Why |
| --- | --- | --- | --- |
| Entity | New 2×2 entity | 1×2 entity built on the arithmetic-combinator prototype, reusing its graphics | A mod can only build on existing entity types; this type has separate input and output connectors |
| Inputs | Four terminals `in1`–`in4` | Red and green input wires: `red_in`, `green_in`, and their sum `both_in` | An arithmetic combinator has one input connector pair |
| Outputs | Engine writes the output wires | Two hidden constant combinators, one wired to each output colour | Scripts cannot set a combinator's output directly; constant combinator slots can be set |
| Numbers | 64-bit fixed point, 4 decimals | Lua doubles; integers exact up to 2^53 | Factorio's Lua has one number type, the double |
| Overflow | Saturate at ±2,147,483,647 | 32-bit two's-complement wrap, like the vanilla arithmetic combinator (measured in milestone 1) | Circuit signals are int32, and Ratio must agree with the combinators it is wired to |
| Latency | Guaranteed 1 tick | Same as a vanilla combinator (measured in milestone 1) | The docs do not say when script-written slots reach the network, so it was measured |
| Op budget | 4,000 ops per entity | Per-entity budget as a map setting, default 1,000. No tick-wide throttling | All programs run in Lua on the main thread; skipping ticks would break the circuit contract |
| Bitwise maths | Not included | `bit_and`, `bit_or`, `bit_xor`, `shift` | The vanilla arithmetic combinator has `AND`, `OR`, `XOR`, `<<` and `>>`, and players pack signals with them |
| Randomness | Excluded | `random(n)`, seeded per entity | The selector combinator has a random mode, and `LuaRandomGenerator` is deterministic and saveable |
| Base quality | `common` | `normal`, the game's own name for the base tier | Signal and quality names must match the game's prototypes |
| Editor | Highlighting, inline icons, hover values | Plain multi-line text box, a signal picker button, live values in a side panel | GUI text boxes show plain text only |
| Display | Alt-mode and hover | Alt-mode text drawn with `rendering.draw_text`; full values in the editor | A mod cannot add lines to the vanilla hover box |
| Rocket silo | Assumed `#signal-R` "rocket ready" signal | `silo.ready` built-in, read from the silo's status by script | `rocket_silo_status` has a `rocket_ready` value |
| Target | A built-in engine feature | A mod for Factorio 2.1 with Space Age required | 2.1-only API members (hub `set_requests`, silo `read_launched`, `get_signals_changed`) can be used freely |
| Hub requests | Assumed circuit-set requests | Wires first: `out` into a hub with its 2.1 `set_requests` option on. A `request` statement remains as a fallback until that option's behaviour is tested | `set_requests` exists in 2.1 but the docs do not describe it |
| Production stats | Whole-surface `production.made` / `.used` Bundles | `made(b)` / `used(b)` for the signals in `b` | The API reads statistics one item at a time |
| Removed | `logistics.requested`, `platform.hub`, hover values | — | No documented source, or already available on a wire |

## 1. Design philosophy

Ratio exists so a player can write down the rule they already have in mind ("keep 400 of each mall item", "send a train to the most-starved station") without converting it into gates.

### 1.1 Player problems it solves

| Problem today | What players build now | Ratio equivalent |
| --- | --- | --- |
| Keep stock between two levels | SR latch: 2 deciders + feedback wire, hard to debug | `latch(on: ore < 1k, off: ore > 5k)` |
| Pick the most-needed item | Selector combinator + arithmetic to normalise ratios | `argmax(short / target)` |
| Count events (rockets, trains) | Decider memory cell with a pulse edge detector (3–4 combinators) | `mem n = 0` and `n += 1 when rose(ready)` |
| Keep two inputs apart | Diode arithmetic combinators (`each + 0`) to isolate colours | Red and green are read separately: `input chest = red_in` |
| Rate measurement | Delay lines and tick counters, often wrong by one tick | `rate(stock, 30s)` returning items/s |
| Machine sizing and ratios | External calculators or spreadsheets, values retyped by hand | `machines(recipe(#gear), 10/s, speed: 1.25)` |
| Quality bookkeeping | One decider per quality tier per item | `chest by sig.quality` |
| Timing chains add latency | Each stage adds one tick; results race each other | The whole program has one tick of latency |

### 1.2 Why combinators are insufficient

Combinators are a good *teaching* tool and stay in the game, but they scale badly in four ways:

- **Readability.** The logic lives in a spatial wire graph. The meaning of a design cannot be read without hovering over every entity. Blueprints of 30 combinators are effectively write-only.
- **Latency.** Every combinator adds one tick. A five-stage pipeline gives its result five ticks late, and parallel branches with different depths produce glitches that players fix with padding combinators.
- **Mixing.** Wires sum everything on them. Keeping chest A apart from chest B requires separate networks or isolation combinators.
- **Missing primitives.** Memory, edges, timers, hysteresis and division-by-ratio are each built from 2–5 entities, and each re-implementation has its own off-by-one bugs.

### 1.3 Why players do not write Lua

The mod runs on Lua, so letting players type Lua into the combinator would be the shortest path. It is the wrong one:

- **Multiplayer safety.** Player-written Lua runs with the mod's full access to `game`, `storage` and every entity. On a shared server, any player could change anything. Ratio compiles to Lua that only calls a fixed helper library, and the language has no way to name anything else.
- **Unbounded execution.** Lua has `while true do end`, and Factorio has no per-call time limit, so one bad program freezes every client. Ratio has no loops, so a program always finishes and its cost can be counted.
- **Partial updates.** A Lua program stopped partway leaves half-written state. Ratio computes everything first and commits once, so a program that runs over budget changes nothing.
- **Wrong mental model.** Lua asks players to think in tables, functions and control flow. Factorio players think in signals, rates and thresholds. Ratio's core type *is* a wire, and its core operation *is* "for every signal".
- **Save safety.** Ratio state is a fixed set of numbers and Bundles in `storage`. Lua closures cannot be saved at all ("Functions are not allowed in storage").

### 1.4 Principles

1. **A player who can read a decider combinator can read Ratio.** Every construct maps to something on a wire.
2. **Declarative first.** Programs describe what the outputs *are*, not steps to compute them.
3. **No feature without a factory use case.** Each feature is justified by at least one example in section 10.
4. **Fail to zero, never fail to crash.** Runtime faults produce safe default values and a visible warning.
5. **Fit in 40 lines.** The examples in this spec are all under 30 lines.
6. **Only what the API documents.** Every built-in names the API member it reads. Anything not confirmed is marked (verify) or (test in game).
7. **Wires first.** Where vanilla entities already publish something on a wire, programs should read the wire. Off-wire built-ins are conveniences, not the main path.

## 2. Core execution model

Every tick, a Ratio program reads a frozen snapshot of its inputs and old state, evaluates all formulas at once, and writes outputs and new state together. Nothing a program does in tick *N* can be seen by any program until tick *N + 1*.

### 2.1 The entity

The Ratio combinator is a 1×2 entity, the same footprint as an arithmetic combinator, with:

- **One input connector** with red and green points. A program reads red (`red_in`), green (`green_in`), or both summed (`both_in`).
- **One output connector** with red and green points. `out red` and `out green` write to one colour; plain `out` writes to both.
- **Alt-mode text** above the entity showing up to 4 `show` lines.
- **A status icon** above the entity and a custom status in the entity GUI: running, warning (a runtime fault such as division by zero happened this tick), error (compile error), or over budget. The status is set through `LuaEntity.custom_status`, whose `CustomEntityStatus` has a `diode` colour and a `label` (✓).

Section 3 describes how the mod builds this from existing entity types.

### 2.2 The tick cycle

For each Ratio combinator, the mod's `on_tick` handler runs four phases:

1. **Snapshot.** Read the input wires with `LuaEntity.get_signals(defines.wire_connector_id.combinator_input_red)` and `combinator_input_green`. Milestone 1 measured that `get_signals` and `LuaCircuitNetwork.signals` report the same values at the start of `on_tick`: the network as it stood at the end of the previous tick. Because every Ratio combinator reads that settled state, the order the mod processes them in cannot change results. Read `mem` cells and hidden temporal state from `storage`. Read game data such as `platform` and `logistics`.
2. **Evaluate.** Compute every `let` once, in dependency order. The compiler sorts definitions topologically, so text order does not matter. A cycle such as `let a = b + 1` with `let b = a` is a compile error.
3. **Collect.** Evaluate every `out` whose guard is true and sum the results into one output Bundle per wire colour. Several `out` lines that emit the same signal are added together, just as several combinators on one wire are.
4. **Commit.** Write every `mem` update and temporal-state update to `storage` at once. All right-hand sides were computed from the snapshot, so updates cannot see each other. Write each output Bundle into the slots of the hidden constant combinator for that colour.

![tick cycle · 4 phases, one commit](ratio-spec-images/image1.png)

*tick cycle · 4 phases, one commit*

Phases 1–3 only read; phase 4 is the only write, so no line of a program can observe another line's update within the same tick.

Because phases 2–4 read only the snapshot, the program behaves as a pure function:

```latex
(\text{outputs}_{t+1},\ \text{state}_{t+1}) = P(\text{inputs}_t,\ \text{state}_t,\ \text{game}_t)
```

**Latency (measured).** A Ratio combinator has exactly the latency of a vanilla combinator. In the milestone 1 self-test, a script changed a source constant combinator at tick 0. Both the Ratio combinator's input and the vanilla combinator's input saw the change at tick 1. Both outputs showed the result at tick 2:

| Tick | Ratio input | Ratio output | Vanilla arithmetic output |
| --- | --- | --- | --- |
| 0 (source changed) | 0 | 0 | 0 |
| 1 | 1 | 0 | 0 |
| 2 | 1 | 1 | 1 |

Slots that a script writes to a constant combinator during `on_tick` therefore reach the network in time for the next tick's reads, the same timing the engine gives its own combinators.

### 2.3 Simultaneous, not sequential

Assignments are **simultaneous**. This mirrors how a circuit works and removes a whole class of ordering bugs:

```text
mem a = 1
mem b = 2
a := b          -- a becomes 2
b := a          -- b becomes 1, not 2: both read the snapshot
```

The two values swap every tick. In a sequential language, the same text would leave both at 2.

### 2.4 Outputs

`out` sends a Bundle to the output connector. With no colour it goes to both wires, `out red` or `out green` picks one.

```text
input chest = both_in
let target = {#iron-gear-wheel: 200, #inserter: 100}
out target - chest where it > 0      -- only the shortfall, as positive numbers
out #A = 1 when sum(chest) == 0       -- scalar sugar for {#A: 1}
```

If no `out` fires, the output is empty, which is exactly a combinator whose condition is false. Output values are converted to wire integers by rounding toward zero and then wrapping to 32 bits (two's complement), which is what the vanilla arithmetic combinator does. A Rate or Duration cannot be emitted without an explicit unit conversion (section 4).

The milestone 1 self-test measured the vanilla rules, which Ratio's emission and bitwise functions follow:

| Vanilla case | Result | Rule |
| --- | --- | --- |
| 2147483647 + 1 | -2147483648 | Wraps |
| 2147483647 × 2 | -2 | Wraps |
| 2147483647 ^ 2 | 1 | Wraps |
| -2147483648 − 1 | 2147483647 | Wraps |
| x / 0, x % 0 | 0 | Division by zero gives 0 (Ratio does the same, section 6.5) |
| -2147483648 / -1 | 0 | The one overflowing division gives 0 |
| -8 >> 1 | -4 | Right shift keeps the sign (arithmetic shift) |
| 2147483647 << 1 | -2 | Wraps |
| -8 << 33 | -16 | Shift count is taken modulo 32 |

One difference is deliberate. Ratio computes a whole program in doubles and wraps only on emission, so `x * 2 / 2` emits `x`. A chain of two vanilla combinators would wrap in the middle. Programs never see a wrapped intermediate value.

Each output Bundle becomes the filters of manual `LuaLogisticSection`s on a hidden constant combinator. A section holds up to `prototypes.utility_constants.max_logistic_filter_count` slots, which is 1,000 in 2.1.25 (measured); the mod reads it at runtime. A larger Bundle spills into further sections, added with `LuaConstantCombinatorControlBehavior.add_section`. The self-test copied a 1,465-signal Bundle through two sections with no loss. A signal can appear only once per section, because `set_slot` refuses a duplicate filter and returns the index where it already is.

When few values changed, the mod updates single slots with `set_slot` and `clear_slot`. Each `set_slot` raises `on_entity_logistic_slot_changed`. When many changed, it writes the whole `filters` array at once, which the docs allow for manual sections. Which method is cheaper is measured in milestone 7. The `set_slot` docs say it "will silently fail if personal logistics are not researched yet". That does not apply to constant combinators: the self-test's `set_slot` worked in a new game with no research.

### 2.5 State

State persists only in:

- `mem` cells declared by the player (section 9).
- Hidden cells the compiler allocates for temporal built-ins such as `prev`, `rose`, `held`, `rate` and `latch`. Each call site gets its own cell.
- The sample-and-hold values of `every` blocks.

All three live in the mod's `storage` table, so they are saved with the game. Editing the program keeps the values of `mem` cells whose name and type are unchanged, and resets all others to their initial values.

### 2.6 How determinism is guaranteed

Factorio multiplayer is lockstep: every client runs every mod's event handlers and must reach identical results.

| Source of non-determinism | Ratio rule |
| --- | --- |
| Floating point | Numbers are Lua doubles. IEEE arithmetic is the same on every client, and Factorio replaces the maths library with its own implementations for determinism |
| Iteration order | Ratio never iterates a Lua table by `pairs`. Bundles are walked in a fixed signal order built at load time: kind, then group, subgroup and prototype order, then quality level. `argmax` ties go to the earliest signal |
| Evaluation order | `let` is pure; all updates read the snapshot; `+=` deltas are summed, which is order-independent |
| Conflicting writes | At most one `:=` per `mem` cell in the whole program (it may be an `if` expression); `:=` and `+=` cannot be mixed on one cell |
| Entity update order | Inputs come from the previous tick's network values, so the order the mod processes entities in has no effect on results |
| Randomness | `random(n)` uses a `LuaRandomGenerator` per entity, created with `game.create_random_generator(seed)`. The docs call it "deterministic" and say it "can be saved and loaded and will maintain its state", so it lives in `storage` |
| Clocks, I/O | Not available. `tick` is `game.tick`, which is identical on every client |
| Compilation | The compiler is deterministic, so compiling in `on_load` on a joining client gives the same program as on the server |
| Runtime faults | Total functions only: x / 0 = 0, missing signal = 0, emitted values follow the vanilla overflow rule, empty aggregates return 0 or `none` |

### 2.7 Cost and budget

With no loops, a program's cost is the sum of its operations, each weighted by the number of signals it touches. The editor shows an estimate, for example "≈ 140 ops/tick". The generated Lua also counts operations as it runs.

One budget applies, set in map settings (section 3.6):

- **Per entity** (default 2,500 ops a tick). A program that passes it stops before the commit phase. Its outputs and state are held, and its status shows "over budget". This depends only on that program and its inputs, so a build behaves the same on every map.

There is deliberately no tick-wide budget that skips combinators. Skipping would make a build's timing depend on how many other Ratio combinators exist, and a skipped combinator would miss 1-tick pulses. Instead, the mod tracks total ops per tick. When the total passes a warning threshold (default 25,000), the editor footer and a console message say so, and point to `every` blocks for heavy programs.

The budget is deterministic because costs depend only on program text and input sizes.

**What an op costs (measured in milestone 7, section 13.6).** One op is about 0.2 µs of script time. All overheads included, a mixed load runs at about 0.38 µs per op, so the 2,500-op budget is about 0.5 ms (3% of a 60 UPS tick), and the 25,000-op warning is about half a tick. A slot written to an output helper costs about 4 to 5 µs, the same as 20 to 25 ops, so programs whose outputs change every tick cost more than their ops show.

**Work the mod avoids.** None of these change what a program computes:

- An output is compared with the last one, and only changed slots are written. When the set of signals changes, the helper's sections are rewritten.
- A wire the program never reads is not read. A wire read only as `x[#literal]` is read one signal at a time.
- `logistics.contents` read only as `logistics.contents[#literal]` asks the network for those items alone (`get_item_count`), and costs one op per item named. A `let` whose value is exactly `logistics.contents` counts as the record: if every use of it is `name[#literal]`, those items are read by name (a 222 µs board in the user's save, Dec 16, 2026). Each item's count is asked for at most once a tick for each network and shared by every combinator naming it, as a full read is (the user's Gleba network: 80 named reads a tick of 8 items). Any other use reads the whole network, at most once a tick per network, shared by every combinator in it (all programs run in one loop and none changes a network). Either way a run reads it once, however often the program uses it.
- A program that reads its inputs only inside `every` blocks reads them only on the runs where a block fires.
- A **pure** program skips its run when its input wires have not changed since its last run (`LuaEntity.get_signals_changed`, which may report a change that did not happen but never misses one). Pure means no temporal calls, `every`, `mem`, `random`, `tick` or `now`, and no live game reads (`silo`, `logistics`, `made`, `used`, `best_quality`, `here`, `platform`); prototype data is fixed and allowed. Its outputs, shows and alerts are a function of its inputs, so the skip gives the same result and keeps every build deterministic. A combinator with an open editor always runs, for its live values.

### 2.8 The circuit contract

A Ratio combinator must be usable anywhere a vanilla combinator is, without the rest of the build knowing it is a mod. On every map, it keeps these guarantees:

1. **Same connectors.** One input connector and one output connector, each with red and green, wired by players like any combinator. Feedback wiring from output to input works, as it does for vanilla combinators.
2. **Reads every tick.** Inputs outside `every` blocks are read every tick, so a 1-tick pulse is never missed. The editor warns when an edge built-in such as `rose` is used inside an `every` block, because it samples.
3. **Fixed latency.** The delay from input to output is the same as a vanilla combinator's, for every program and every map (measured in milestone 1, section 2.2). It never grows with load.
4. **Vanilla values.** Output values are int32, converted with the vanilla arithmetic combinator's overflow rule. Every signal type a wire can carry can be read and emitted, including quality-tagged items, recipes, entities, space locations and quality signals.
5. **No hidden effects.** A program changes only its own output wires. The one possible exception is the fallback `request` statement, which exists only if the hub's 2.1 `set_requests` option cannot take wire signals (section 7.6). Everything else it controls, it controls through wires, so other circuit entities see a normal signal source.
6. **Holds on fault.** On a compile error or over-budget tick, outputs hold their last values, like a combinator whose inputs stopped changing. The player can instead choose "clear outputs on error" in the editor, which turns the helper constant combinators off with their `enabled` attribute (✓).

Every built-in vanilla combinator mode has a Ratio equivalent:

| Vanilla feature | Ratio equivalent |
| --- | --- |
| Decider combinator conditions, `each` / `anything` / `everything` | Comparisons on Bundles, `where`, `any`, `all` |
| Decider "output 1" / "input count" | `out b each 1` / `out b` |
| Arithmetic `+ - * / % ^` | The same operators |
| Arithmetic `<<`, `>>`, `AND`, `OR`, `XOR` | `shift(x, n)`, `bit_and`, `bit_or`, `bit_xor`, on 32-bit integers |
| Selector: select max/min by index | `top`, `bottom`, `argmax`, `argmin` |
| Selector: count | `count(b)` |
| Selector: random | `random(n)` with a `pulse` for the update interval |
| Selector: stack size, rocket capacity | `sig.stack`, `sig.per_rocket` |
| Selector: quality filter, transfer, select | `where sig.quality …`, `with_quality`, `by sig.quality` |
| Selector: time (game tick) | `tick` |
| Constant combinator | `const` Bundles and `out` |
| Red/green input network selection (`input_networks`) | `red_in`, `green_in`, `both_in` |
| Red/green output network selection (`output_networks`) | `out red`, `out green` |

## 3. Mod architecture

The mod is ordinary data-stage prototypes plus a control-stage script. It needs no engine changes.

### 3.1 Prototypes

| Prototype | Type | Purpose |
| --- | --- | --- |
| `ratio-combinator` | `arithmetic-combinator` | The visible entity. Copies the vanilla arithmetic combinator's graphics, tinted. Its own parameters stay empty, so the engine adds nothing to its output |
| `ratio-output-red`, `ratio-output-green` | `constant-combinator` | Hidden helpers, one per output colour. Placed on the host's position with an empty `collision_mask`, `hidden = true`, `selectable_in_game = false`, and the flags `not-on-map`, `placeable-off-grid`, `not-blueprintable`, `not-deconstructable`, `not-upgradable`, `hide-alt-info` and `not-in-kill-statistics` (all ✓). Selection must be set with the `selectable_in_game` property, because the docs say the `not-selectable-in-game` flag is overridden by it. Each is wired from its `circuit_red` or `circuit_green` connector to the host's `combinator_output_red` or `combinator_output_green` connector |
| `ratio-combinator` | `item` | Placeable item |
| `ratio-combinator` | `recipe` | 1 arithmetic combinator + 1 decider combinator + 5 advanced circuits |
| `ratio-combinator` | `technology` | Unlocks the recipe; prerequisite is the vanilla `advanced-combinators` technology (name confirmed in the game's `base/prototypes/technology.lua`) |

The helpers are wired with `LuaWireConnector.connect_to(target, false, defines.wire_origin.script)` (✓). The docs say script-origin wires "can be modified by scripts and the game" and are not drawn for players, so players cannot see or cut them. The docs do not say this in so many words, so the mod also re-creates a missing wire when it finds one.

### 3.2 Control-stage files

| File | Contents |
| --- | --- |
| `control.lua` | Event registration only |
| `ratio/lexer.lua`, `ratio/parser.lua` | Source text to syntax tree (section 6) |
| `ratio/check.lua` | Name resolution, signal lookup, types and units, cycle check, cost estimate |
| `ratio/codegen.lua` | Syntax tree to Lua source text |
| `ratio/runtime.lua` | Bundle operations, built-ins and the op counter: the only things generated code can call |
| `ratio/builtins.lua` | The built-in catalogue: names, milestones and reference text, shared by the checker and the reference panel |
| `ratio/resolver.lua` | Signal names, signal order and cached prototype data (recipes, machines, items, quality rolls) |
| `ratio/probe.lua` | `/ratio-probe`: writes the game data Ratio reads to `script-output/ratio-probe.txt` |
| `ratio/signals.lua` | The ordered signal table and cached prototype data, built in `on_init` and `on_configuration_changed` |
| `ratio/entity.lua` | Building, removing and wiring the host and helpers |
| `ratio/gui.lua` | The editor window |
| `ratio/blueprint.lua` | Blueprint tags and settings paste |
| `locale/en/ratio.cfg` | Names, descriptions and error messages |

### 3.3 Events

| Event | What the mod does |
| --- | --- |
| `on_built_entity`, `on_robot_built_entity`, `on_space_platform_built_entity`, `script_raised_revive` | Create the two helpers and wire them. Read source text from the event's `tags` (✓ on all four) when built from a blueprint. Compile. Register the host with `script.register_on_object_destroyed` |
| `script_raised_built` | As above, but this event has no `tags` field, so the program starts empty |
| `on_object_destroyed` | Remove the helpers and the entity's record in `storage`. The docs say this fires "at the end of the current tick or at the end of the next tick", so `on_tick` also skips any record whose `entity.valid` is false |
| `on_tick` | Run every program within its budget (section 2.7) |
| `on_nth_tick(10)` | Refresh live values in open editors and the alt-mode text |
| `on_gui_opened` | When the opened entity is a Ratio combinator, set `player.opened` to the editor frame (✓: `opened` accepts a `LuaGuiElement`) so the arithmetic combinator window does not show |
| `on_gui_click`, `on_gui_closed` | Apply, revert and close in the editor. A compile runs only on Apply |
| `on_player_setup_blueprint` | Use the event's `mapping` (blueprint entity index → source entity) to find Ratio combinators, then call `set_blueprint_entity_tag(index, "ratio_source", source)` on the event's `stack` or `record` (✓). The docs warn that `mapping` "will be incorrect" if another mod changed the blueprint, so the mod checks the entity name before tagging |
| `on_entity_settings_pasted` | Copy source text from one Ratio combinator to another |
| Ghosts | A ghost's `LuaEntity.tags` hold the source (✓). `on_robot_built_entity` carries the ghost's tags (✓, tested with construction robots) |
| `on_init`, `on_configuration_changed` | Build the signal table; recompile every program, because prototypes may have changed |
| `on_load` | Rebuild the signal table and compile every program into a local cache. No writes to `storage`, which the API forbids here |

### 3.4 Storage layout

```lua
storage.combinators[unit_number] = {
  entity     = host,          -- LuaEntity references are allowed in storage
  out_red    = helper_red,
  out_green  = helper_green,
  source     = "...",         -- program text, max 8 KiB
  status     = "ok",          -- ok | warn | error | over_budget
  rng        = generator,     -- LuaRandomGenerator, only if the program uses random()
  error      = nil,           -- { line, col, message } after a failed compile
  mem        = { ... },       -- mem cells by name
  hidden     = { ... },       -- temporal state by call-site index
  held       = { ... },       -- every-block outputs by block index
  state_source = "...",       -- the source that hidden and held belong to
  silo       = silo_entity,   -- cached silo wired to the input, re-found once a second
  last_out   = { red = {...}, green = {...} },  -- for changed-slot writes
}
storage.order = { ... }       -- unit_numbers in run order
```

The random generator is seeded from a hash of the unit number, not the unit number itself. The docs warn that "seeds that are close together will produce similar results" and that seeds 0 to 341 give the same results.

Compiled programs are Lua functions, which `storage` cannot hold, so they live in a module-level cache keyed by unit number and are rebuilt on load.

A run reads `hidden` and `held` and writes its changes to separate tables. The mod copies those changes in only when the run commits, so an over-budget run leaves temporal state untouched, like `mem`. `hidden` and `held` are reset when `source` differs from `state_source` (an edit) and on `on_configuration_changed`, because a new mod version may number call sites differently.

### 3.5 Compiler pipeline

1. Lex with the off-side rule, then parse by recursive descent (section 6).
2. Resolve names and signal literals against the current prototypes (`prototypes.item`, `prototypes.fluid`, `prototypes.virtual_signal` and so on).
3. Infer types and dimensions; sort `let` definitions and reject cycles; allocate `mem` and hidden-state slots; estimate cost.
4. Generate Lua source that calls only `runtime.lua` helpers, and load it with `load(source, "=ratio", "t", env)`. `env` holds the helper table and nothing else, so generated code cannot reach `game`, `script` or `storage`. The API confirms `load()` accepts text chunks and refuses binary ones.

Compilation runs on Apply, on load and on configuration change, never per tick. If it fails, the source is kept, the error is shown, the old outputs hold as section 2.8 describes, and `mem` values are kept for the fix.

Each program run is wrapped in `pcall`, so a bug in the mod's own runtime stops one combinator with an error status instead of ending the game. The libraries page lists the Lua functions Factorio removes (`loadfile`, `dofile`, `coroutine`, `io`, `os`); `pcall` is not among them and is available (✓, tested in game).

### 3.6 Settings

| Setting | Scope | Default | Range |
| --- | --- | --- | --- |
| Per-entity op budget | Map (runtime-global) | 2,500 | 100–10,000 |
| Total-ops warning threshold | Map (runtime-global) | 25,000 | 1,000–1,000,000 |
| Show alt-mode text | Per player | On | On / off |

### 3.7 Compatibility

- `info.json` declares `factorio_version: "2.1"` and depends on `base >= 2.1` and `space-age >= 2.1`. Space Age brings in `quality` and `elevated-rails`, so all quality tiers, planets and platforms are always present.
- The mod does not load on 2.0 or without Space Age, so the spec never needs a fallback for missing members or prototypes.
- Modded items, fluids and qualities work automatically, because signal literals are resolved against the loaded prototypes.
- If a mod removes a prototype that a program names, the program fails to compile on load and keeps its source for editing.

## 4. Type system

Ratio has nine types, all inferred: players never write a type name. Each type exists because a concrete factory task fails or becomes error-prone without it.

| Type | Example values | Why it is included |
| --- | --- | --- |
| **Number** | `42`, `0.75`, `4k`, `1.5M` | Counts, ratios and thresholds. Stored as a Lua double: whole numbers are exact up to 2^53, and fractions like 0.75 machines are allowed |
| **Duration** | `1t`, `5s`, `2min`, `1h` | Timers, windows and `every` blocks. Separate from Number so `held(x, 5)` (5 what?) cannot be written |
| **Rate** | `30/s`, `1800/min`, `0.5/t` | Production planning. Rate × Duration = Number, Number / Duration = Rate. Prevents the most common calculator error, mixing per-second and per-minute |
| **Bool** | `true`, `false`, `x > 5` | Guards and conditions. Emitted as 1 or 0 only through `out` |
| **Signal** | `#iron-plate`, `#iron-plate@rare`, `#A`, `none` | Signal identity, separate from value. Needed for `argmax`, dynamic recipe selection and train dispatch by item |
| **Quality** | `normal` … `legendary` | Ordered tiers. Comparisons like `sig.quality >= rare` and `next(q)` replace per-tier logic |
| **Bundle** | `red_in`, `{#coal: 50, #stone: 10}` | The contents of a wire. The only collection type; element-wise maths replaces the `each` wildcard |
| **Recipe** | `recipe(#electronic-circuit)` | Read-only record of ingredients, products and craft time, so players do not copy them by hand |
| **Machine** | `machine(#assembling-machine-3)` | Read-only record of crafting speed, module slots and base productivity, for sizing |

Durations and Rates are stored in ticks internally (60 ticks = 1 s), so `5s` is 300 and `30/s` is 0.5 per tick.

### 4.1 Dimensions

Number, Duration and Rate are one numeric representation with a compile-time *dimension* tag. A Bundle also carries a dimension: a Bundle of counts (the normal case) or a Bundle of rates.

| Operation | Result |
| --- | --- |
| Number ± Number | Number |
| Rate ± Rate | Rate |
| Rate × Duration | Number |
| Number / Duration | Rate |
| Number / Rate | Duration |
| Rate × Number | Rate |
| Number ± Rate | **compile error** |
| `x in /min`, `d in s` | Number (explicit conversion) |

On wires everything is an integer count, so emitting a Rate requires a conversion: `out #R = belt_rate in /min`. The compiler error message suggests the fix.

### 4.2 Bundles

- A Bundle maps Signals to values. A key that is absent reads as 0, and a key whose value is 0 is dropped, as on a wire.
- Binary operations between two Bundles combine over the union of keys: `{#a: 3} - {#a: 1, #b: 2}` is `{#a: 2, #b: -2}`.
- Between a Bundle and a scalar, the scalar applies to every key: `chest * 2`.
- Comparisons on Bundles give a Bundle of 1/0, so `chest < 100` lists the low items. `any(...)` and `all(...)` reduce it to a Bool.
- Size is bounded by the number of signals in the loaded prototypes. There is no other dynamic size in the language.

At runtime a Bundle is a Lua table from a signal's index in the ordered signal table to its value. Operations that produce ordered results (`argmax`, `top`, output writes) sort by that index.

Two exceptions to the union rule keep common formulas safe:

- **Division.** `a / b` and `a % b` between Bundles are computed only for keys present in *both*. A missing divisor drops the entry instead of producing a divide-by-zero warning, so `stock / target` simply ignores untargeted items.
- **Comparisons.** `a < b` over Bundles keeps entries that are *false*, as 0, until the result is emitted or reduced. This is what makes `all(hub >= reserve)` false when an ingredient is missing entirely. `all` of an empty Bundle is true and `any` of one is false.

### 4.3 Signals and quality

A Signal is the API's `SignalID`: a type (item, fluid, virtual, recipe, entity, space-location, asteroid-chunk, quality), a name and, for items, a quality. `#iron-plate` means normal quality. Properties are read with `.`: `sig.quality`, `sig.base` (same signal at normal quality), `sig.stack`, `sig.per_rocket`, `sig.spoil_time`, `sig.kind`.

`sig.kind` is the one value of a small Kind type. It can only be compared, with `==` or `!=`, against one of the kind words `item`, `fluid`, `virtual`, `recipe`, `entity`, `location`, `asteroid` and `quality`: `chest where sig.kind == fluid`. The words are not reserved. They mean a kind only next to a Kind value, so a program can still use `item` as a name. `.stack`, `.per_rocket` and `.spoil_time` are 0 for signals that are not items.

### 4.4 Coercions

There are only two implicit coercions:

1. **Number → Bundle** when the other operand is a Bundle (broadcast).
2. **Bool → Number** (1 or 0) when a Bool is emitted or used in arithmetic, matching the decider's "output 1" mode.

Everything else is a type error at compile time. No value is ever a string. The quoted text in `show` and `alert` is a label, not a value. A `show` label can be a template with `{}` holes for values (section 15); the text is put together only for display, so it is still not a value.

### 4.5 Types deliberately left out

- **Strings**: no text processing gameplay exists.
- **Lists and arrays**: Bundles cover every keyed case. Ordered lists would bring loops.
- **User records and classes**: the built-in records cover game data. Nothing else in a factory needs structure.
- **Entity references**: reading arbitrary entities would break the wire model and cost UPS. Entities are reached through wires, plus the built-in `logistics`, `platform` and `silo` records.

## 5. Syntax design

The chosen style is a **rule sheet**: one named formula per line, Excel-like expressions, SQL-like `where` / `each` / `by` clauses for bundles, and Python-like indentation for the two block forms. It was chosen after writing the same task in six candidate styles.

### 5.1 The test task

"Read a chest. For every item below its target, request the shortfall. Turn on lamp A when anything is short."

```text
-- Structured Text (IEC 61131-3)
FOR i := 1 TO NUM_ITEMS DO
  IF chest[i] < target[i] THEN out[i] := target[i] - chest[i]; short := TRUE; END_IF;
END_FOR;

-- Smalltalk-style message passing
(target - chest) select: [:v | v > 0] ; emit.
lampA emit: ((target - chest) anySatisfy: [:v | v > 0]).

-- Excel formulas (one cell per signal)
B2 = MAX(0, Target!B2 - Chest!B2)      -- copied down 40 rows
LampA = IF(SUM(B2:B41) > 0, 1, 0)

-- SQL
SELECT signal, t.v - c.v FROM target t LEFT JOIN chest c USING (signal) WHERE t.v > c.v;

-- Dataflow (node graph, textual form)
target -> sub.a ; chest -> sub.b ; sub -> filter(>0) -> OUT ; filter -> any -> lampA

-- Functional (Haskell-like)
out = filter (>0) (unionWith (-) target chest)

-- Ratio (chosen)
let short = target - chest where it > 0
out short
out #A = 1 when count(short) > 0
```

### 5.2 Evaluation

| Style | Strength | Why it was not chosen as the base |
| --- | --- | --- |
| Structured Text | Familiar to PLC engineers; explicit scan cycle | Loops and indices over signals; verbose `END_IF` syntax; sequential semantics hide the circuit model |
| Smalltalk | Uniform, readable messages | Blocks and closures are a hidden function concept; message syntax is unfamiliar to most players |
| Excel | Players already plan factories in spreadsheets; recalculation is simultaneous | One cell per signal does not scale to 40 items; no names, no state |
| SQL | `WHERE` and `GROUP BY` read well for collections | Joins and set syntax are heavy for scalar control logic |
| Dataflow | Matches wires exactly | That is the combinator graph we are replacing; text forms of graphs are hard to read |
| Functional | Pure, composable, deterministic | Higher-order functions and point-free style are the opposite of "learn in 10 minutes" |

### 5.3 What Ratio takes from each

- **From Excel:** named formulas recomputed simultaneously; `if … then … else`; built-ins like `sum`, `min`, `round`; order-free definitions.
- **From SQL:** `where` for filtering and `by` for grouping, written as suffix clauses so they read left to right.
- **From dataflow:** values are signals, outputs are wires, and the program has one tick of latency.
- **From functional languages:** purity, no mutation inside a tick, and total functions.
- **From Structured Text:** the scan-cycle model and named inputs.
- **From Smalltalk:** nothing structural, but its "read aloud" quality guided keyword choice (`when`, `where`, `each`, `every`).

### 5.4 Readability rules

1. **Keywords are English words** that read aloud: `out short when power > 0`.
2. **Signals look like signals.** The `#` sigil marks a signal, as the game's signal picker icon does: `#iron-plate`, `#iron-plate@rare`, `#A`. This lets item names keep their hyphens without clashing with subtraction.
3. **Units are written like the game writes them:** `30/s`, `5min`, `4k`.
4. **One statement per line.** No semicolons and no braces for blocks. Blocks (`when …:` and `every …:`) are indented, which suits a narrow editor.
5. **Comments are** `--`, because `#` is taken by signals and `--` is familiar from Lua.
6. **Two implicit names inside clauses:** `it` is the value and `sig` is the signal of the current entry. These are the only implicit names, and they replace lambda syntax.

### 5.5 Editor

The editor is a custom GUI frame that replaces the arithmetic combinator window when a Ratio combinator is opened. It uses only documented GUI elements:

- **Source:** a multi-line `text-box` with word wrap off. It shows plain text: no syntax colours and no inline icons.
- **Signal picker:** a `choose-elem-button` of type `signal`. Picking a signal appends its literal, such as `#iron-plate@rare`, to the end of the source. It cannot insert at the cursor: the API can select a range with `select(start, end)` but has no way to read the cursor position.
- **Errors:** a label under the source, and the error's line selected in the text box (`select` takes 1-based positions, ✓), such as "Line 4, col 12: cannot emit a Rate. Did you mean `x in /min`?".
- **Live values:** a side panel listing each `let` and `mem` with its current value, refreshed every 10 ticks while the window is open.
- **Footer:** estimated cost, measured cost last tick, and status.
- **Buttons:** Apply (compile and run) and Revert (reload the running source).
- **Reference panel:** a Reference button switches the side panel between live values and a list of every built-in with its arguments, a one-line description and an example (in the tooltip), grouped by topic. Built-ins from later milestones are greyed out with the milestone they arrive in. The list is drawn from `ratio/builtins.lua`, the same table the checker uses for its "arrives in milestone N" errors, and a test fails if the two disagree. Added in milestone 4.
- **Warnings:** compile warnings, such as an edge built-in inside an `every` block (section 2.8), are shown in yellow under the source and printed by `/ratio-info`.

Edits do nothing until Apply, so a half-typed program never runs. Apply sends a GUI event, which every client processes in the same tick, so multiplayer edits stay in sync.

## 6. Complete grammar

The grammar is LL(2), line-oriented and indentation-sensitive. It can be parsed by a hand-written recursive-descent parser of about 800 lines of Lua. Notation is ISO EBNF: `{ x }` repeats zero or more times, `[ x ]` is optional, and `(* *)` is a comment.

### 6.1 Lexical structure

```text
(* Characters *)
letter      = "a".."z" | "A".."Z" | "_" ;
digit       = "0".."9" ;

(* Ignored *)
space       = " " ;                       (* tabs are a lexical error *)
comment     = "--" { any char except newline } ;

(* Identifiers: no hyphens, so a-b is always subtraction *)
IDENT       = letter { letter | digit } ;  (* minus reserved words *)

(* Numbers *)
num_body    = digit { digit | "_" } [ "." digit { digit } ] ;
magnitude   = "k" | "M" | "G" ;            (* x1e3, x1e6, x1e9 *)
time_unit   = "t" | "s" | "min" | "h" ;
NUMBER      = num_body [ magnitude ] ;
DURATION    = num_body time_unit ;         (* 60t  5s  2min  1h *)
RATE        = num_body [ magnitude ] "/" time_unit ;   (* 30/s  4k/min *)
                                           (* no spaces inside any number token *)

(* Signals *)
sig_kind    = "item" | "fluid" | "virtual" | "recipe" | "entity" | "location"
            | "asteroid" | "quality" ;
sig_name    = ( letter | digit ) { letter | digit | "-" } ;   (* may not end with "-" *)
SIGNAL      = "#" [ sig_kind ":" ] sig_name [ "@" sig_name ] ;
              (* #iron-plate  #iron-plate@rare  #fluid:water  #A  #0 *)

(* Text, only for show / alert labels *)
STRING      = '"' { any char except '"' or newline | '\\"' } '"' ;

(* Inputs *)
PORT        = "red_in" | "green_in" | "both_in" ;

(* Punctuation and operators *)
OPERATORS   = "+" | "-" | "*" | "/" | "%" | "^" | "==" | "!=" | "<" | "<=" | ">" | ">="
            | "=" | ":=" | "+=" | "-=" | ":" | "," | "." | "(" | ")" | "[" | "]" | "{" | "}" ;

(* Layout tokens, produced by the off-side rule *)
NEWLINE, INDENT, DEDENT ;
```

**Reserved words (31):** `input const let mem out request show alert warn when every if then else and or not where each by in true false none it sig red green red_in green_in both_in`, plus the quality names `normal uncommon rare epic legendary`, which match the game's quality prototype names. `request` stays reserved although Ratio 1.0 has no `request` statement, so a program that uses it gets an error that points to the hub's Set requests option (section 7.6).

**Signal resolution.** A one-character name (`#A`, `#7`) is the virtual signal `signal-A` / `signal-7`. Otherwise the name is looked up in `prototypes` as item, then fluid, then virtual signal, then recipe, entity, space location, asteroid chunk, and the first match wins. Most items share their name with a recipe, so a warning for every shared name would fire on nearly every program; write an explicit `kind:` prefix, such as `#recipe:iron-gear-wheel`, to pick a later kind. A quality after `@` must be a loaded quality prototype, so modded qualities work too.

**Lexer rules.**

- `--` always starts a comment, so `a--b` must be written `a - -b`.
- Longest match decides number suffixes: `4min` is a Duration, `4M` is four million, `4m` is a lexical error.
- Inside `( )`, `[ ]` and `{ }`, newlines and indentation are ignored.
- A line whose first token is `where`, `each`, `by`, `and`, `or`, `then` or `else` continues the previous line, so long pipelines can be split.

### 6.2 Program structure

```text
program      = { NEWLINE } { top_stmt } EOF ;

top_stmt     = decl NEWLINE
             | action NEWLINE
             | when_block
             | every_block ;

decl         = input_decl | const_decl | let_decl | mem_decl ;
input_decl   = "input" IDENT "=" PORT ;
const_decl   = "const" IDENT "=" expr ;     (* compile-time constant *)
let_decl     = "let"   IDENT "=" expr ;     (* pure, recomputed every tick *)
mem_decl     = "mem"   IDENT "=" expr ;     (* initial value, must be constant *)

action       = update | out_stmt | show_stmt | alert_stmt ;
update       = IDENT ( ":=" | "+=" | "-=" ) expr [ guard ] ;
out_stmt     = "out" [ "red" | "green" ] ( SIGNAL "=" expr | expr ) [ guard ] ;
show_stmt    = "show" STRING [ expr { "," expr } ] [ guard ] ;   (* several values only with a template label, section 15 *)
alert_stmt   = ( "alert" | "warn" ) STRING [ guard ] ;
guard        = "when" expr ;

when_block   = "when" expr ":" NEWLINE INDENT { when_stmt } DEDENT ;
when_stmt    = action NEWLINE | when_block ;

every_block  = "every" expr ":" NEWLINE INDENT { every_stmt } DEDENT ;
every_stmt   = let_decl NEWLINE | action NEWLINE | when_block ;
```

In `out_stmt`, the form `SIGNAL "=" expr` is chosen when the token after the SIGNAL is `=`. Because `=` is never an expression operator (equality is `==`), one token of lookahead decides. A bare `out #A` is a type error: `out` needs a Bundle.

### 6.3 Expressions

```text
expr         = pipe_expr ;
pipe_expr    = cond_expr { clause } ;
clause       = ( "where" | "each" | "by" ) cond_expr ;

cond_expr    = "if" expr "then" expr "else" cond_expr
             | or_expr ;
or_expr      = and_expr { "or" and_expr } ;
and_expr     = not_expr { "and" not_expr } ;
not_expr     = "not" not_expr | cmp_expr ;
cmp_expr     = conv_expr { cmp_op conv_expr } ;          (* chains: 0 < x < 10 *)
cmp_op       = "==" | "!=" | "<" | "<=" | ">" | ">=" ;
conv_expr    = add_expr [ "in" unit ] ;                   (* r in /min *)
unit         = [ "/" ] ( "t" | "s" | "min" | "h" ) ;      (* contextual words *)
add_expr     = mul_expr { ( "+" | "-" ) mul_expr } ;
mul_expr     = unary_expr { ( "*" | "/" | "%" ) unary_expr } ;
unary_expr   = "-" unary_expr | pow_expr ;
pow_expr     = postfix_expr [ "^" unary_expr ] ;          (* right-associative *)
postfix_expr = primary { "[" expr "]" | "." IDENT } ;

primary      = NUMBER | DURATION | RATE | SIGNAL
             | quality_lit | "true" | "false" | "none"
             | "it" | "sig" | PORT
             | IDENT [ call_args ]
             | bundle_lit
             | "(" expr ")" ;
quality_lit  = "normal" | "uncommon" | "rare" | "epic" | "legendary" ;
call_args    = "(" [ arg { "," arg } [ "," ] ] ")" ;
arg          = [ IDENT ":" ] ( expr | STRING ) ;           (* named: latch(on: a, off: b); STRING only in trains("group") *)
bundle_lit   = "{" [ entry { "," entry } [ "," ] ] "}" ;
entry        = expr ":" expr ;                             (* key must be a Signal *)
```

### 6.4 Operator precedence

From lowest to highest binding:

| Level | Operators | Associativity | Operand types |
| --- | --- | --- | --- |
| 1 | `where` `each` `by` | left | Bundle on the left; body sees `it`, `sig` |
| 2 | `if … then … else` | right | Bool condition; branches of the same type |
| 3 | `or` | left | Bool, or Bundle of Bool (element-wise) |
| 4 | `and` | left | as `or` |
| 5 | `not` | prefix | as `or` |
| 6 | `==` `!=` `<` `<=` `>` `>=` | chain | same dimension; Bundle gives Bundle of 1/0 |
| 7 | `in` *unit* | none | Duration or Rate → Number |
| 8 | `+` `-` | left | same dimension |
| 9 | `*` `/` `%` | left | see dimension table, section 4.1 |
| 10 | unary `-` | prefix | numeric or Bundle |
| 11 | `^` | right | exponent must be a Number |
| 12 | `[ ]` `.` | left | `b[#sig]` index; `x.field` property |

Examples: `target - chest where it > 0` is `(target - chest) where (it > 0)`. `-x ^ 2` is `-(x ^ 2)`. `belt * 2 in /min` is `(belt * 2) in /min`.

### 6.5 Expression rules

- **Comparison chains.** `a < b <= c` means `a < b and b <= c`, with `b` evaluated once.
- **Short-circuit.** None. `and`, `or` and `if` evaluate all operands, which keeps the cost fixed and makes temporal built-ins update every tick regardless of branches.
- `where c` keeps entries whose `c` is true. `each e` replaces each value with `e`. `by e` re-keys each entry by `e` (a Signal or Quality) and sums entries that collide.
- `it` **and** `sig` are defined only inside a clause body. A clause inside a clause body shadows them.
- **Indexing.** `b[s]` reads signal `s` from Bundle `b`, returning 0 if absent. `s` may be any Signal expression.
- **Properties.** `.name` reads a built-in field of a Signal, Recipe, Machine, or the `platform`, `logistics` and `silo` records. Unknown fields are compile errors.
- **Total arithmetic.** `x / 0` and `x % 0` give 0 and set the warning status. Values beyond ±2^53 lose whole-number precision, which no wire value can reach (int32), so only long-running sums are affected.
- **Bitwise functions.** `bit_and`, `bit_or`, `bit_xor` and `shift` first truncate their arguments to 32-bit integers, then work as the vanilla arithmetic combinator's `AND`, `OR`, `XOR`, `<<` and `>>` do. `shift(x, n)` shifts left for positive `n` and right for negative `n`. Bundle arguments apply element-wise.
- **Random.** `random(n)` gives a whole number from 1 to `n`, using the entity's `LuaRandomGenerator`, which the docs define as "a floored number in the [1, N] range". Each call site draws once per evaluation. To change the value less often, like the selector combinator's update interval, store it: `r := random(6) when pulse(1s)`.

### 6.6 Static rules

1. Every name is declared once, across `input`, `const`, `let` and `mem`, and can be used before its declaration line.
2. `let` definitions form an acyclic graph. Reading a `mem` cell never creates a cycle, because it reads last tick's value.
3. A `const` and a `mem` initial value must be computable at compile time: literals, other consts, and prototype built-ins such as `recipe(...)`.
4. Each `mem` cell has at most one `:=` in the program. `+=` and `-=` may appear many times, and their deltas are summed. `:=` and `+=` on the same cell is an error.
5. Only `mem` cells can be updated.
6. Temporal built-ins (`prev`, `rose`, `rate`, …) may not appear inside clause bodies, because their hidden state is per call site.
7. `every` takes a constant Duration from `2t` to `1h`.
8. Source limits: 200 lines, 8 KiB, 32 `mem` cells, 64 temporal call sites.

## 7. Built-in Factorio features

Everything the game already knows (signals, stack sizes, recipes, quality rules, platform state) is available as a read-only built-in, so programs contain only the player's decisions. Each table lists the API member a built-in reads. ✓ means the member was confirmed in the API docs; **(verify)** means it was not checked yet.

Prototype data is read once into the signal table in `on_init`, `on_configuration_changed` and `on_load`, so these built-ins cost one table lookup at runtime.

### 7.1 Circuit signals

Reading, emitting and arithmetic all work on Bundles and single signals alike.

```text
input belt  = both_in        -- red + green summed, like a vanilla combinator input
input limit = red_in         -- one colour only

let plates  = belt[#iron-plate]              -- read one signal (0 if absent)
let doubled = belt * 2                       -- every signal × 2 (the old "each")
let net     = belt - limit                   -- per-signal difference
let best    = argmax(belt)                   -- a Signal, e.g. #copper-plate

out #A = plates / 10                         -- emit one signal
out red {best: 1}                            -- emit a signal chosen at runtime
out green net where it > 0                   -- emit a filtered Bundle
```

| Built-in | Reads | Status |
| --- | --- | --- |
| `red_in`, `green_in` | `LuaEntity.get_signals(defines.wire_connector_id.combinator_input_red / _green)` | ✓ |
| `both_in` | Sum of the two | — |
| `out red`, `out green` | `LuaLogisticSection.set_slot` / `clear_slot` on the helper constant combinators | ✓ |

The raw inputs can be used directly without an `input` line. Naming them is recommended because the name appears in the editor's live values.

### 7.2 Item inventories

Chests, tanks, train stops and roboports already publish their contents on wires, so inventories normally arrive as Bundles on the inputs. Ratio adds helpers and one direct read.

| Built-in | Type | Meaning | Reads | Status |
| --- | --- | --- | --- | --- |
| `sig.stack` | Number | Stack size of an item signal | `LuaItemPrototype.stack_size` | ✓ |
| `stacks(b)` | Bundle | `b each ceil(it / sig.stack)`: slots used | — | — |
| `logistics.exists` | Bool | The combinator is inside a logistic network's area | `LuaSurface.find_logistic_network_by_position(position, force)` | ✓ |
| `logistics.contents` | Bundle | Items in the network's storage and provider chests, by quality | `LuaLogisticNetwork.get_contents()`, an array of `ItemWithQualityCount` (`name`, `quality`, `count`) | ✓ |
| `logistics.robots` | Number | All logistic robots in the network | `LuaLogisticNetwork.all_logistic_robots` | ✓ |
| `logistics.idle_robots` | Number | Robots available for a job | `LuaLogisticNetwork.available_logistic_robots` | ✓ |

The network is looked up once a second and cached, because the combinator does not move. `logistics.contents` costs one op per item kind in the network. Reading a network the combinator is not in is not possible, which keeps the wire model intact.

**Wires first.** A roboport already publishes the same data on a wire: its `read_items_mode` can read the network's contents or its missing requests, and `read_robot_stats` reads robot counts (✓). The `logistics` record is a convenience for programs that have no roboport nearby, and costs Lua time that the wire does not.

```text
let free_bots = logistics.idle_robots / max(1, logistics.robots)
warn "Bots under 10% idle" when logistics.exists and free_bots < 0.1
```

**Trains (1.1).** `trains` counts the trains of the combinator's force on its surface. `trains("group")` is the same record for one train group; the group name is a quoted string, the only place outside labels where Ratio accepts one.

| Built-in | Type | Meaning | Reads | Status |
| --- | --- | --- | --- | --- |
| `trains.count` | Number | Trains | `game.train_manager.get_trains{surface, force[, group]}` | ✓ |
| `trains.moving` | Number | Trains with a speed other than 0 | `LuaTrain.speed` | ✓ |
| `trains.at_signal` | Number | Trains in `wait_signal` | `LuaTrain.state` | ✓ |
| `trains.no_path` | Number | Trains in `no_path` | `LuaTrain.state` | ✓ |
| `trains.full` | Number | Trains in `destination_full` | `LuaTrain.state` | ✓ |
| `trains.no_schedule` | Number | Trains in `no_schedule` | `LuaTrain.state` | ✓ |
| `trains.manual` | Number | Trains in `manual_control` or `manual_control_stop` | `LuaTrain.state` | ✓ |
| `trains.stuck` | Number | Trains in `wait_signal` or `no_path` | `LuaTrain.state` | ✓ |
| `trains.longest_stuck` | Duration | The longest time any stuck train has been in its state | `on_train_changed_state` ticks | ✓ |
| `trains.arrivals` | Rate | Changes into `wait_station` over the last minute | `on_train_changed_state` | ✓ |

Research and in-game findings: [trains-research.md](trains-research.md). The game gives no time-in-state, so `ratio/trains.lua` records the tick of every `on_train_changed_state` in `storage.trains.since`, by train ID. A train with no recorded tick (one that existed before the mod) counts from the first time it is seen stuck. Arrivals are kept for one minute in `storage.trains.arrivals`. Both live in `storage`, so every multiplayer client computes the same values and they survive a save.

Counts are refreshed once a second per surface, force and group, and cached in `storage.trains.cache`; each cache entry also keeps the 10 longest-stuck trains for the editor. Measured with `/ratio-railnet` on 12 x 12 roundabouts (2.1.25, Dec 1, 2026): a recount of 212 to 370 trains costs 0.21 to 0.28 ms, and the event handler under 0.0013 ms per event at about 100 events a second. 60 UPS held throughout.

**Stuck trains in the editor.** For a program that reads `trains`, the live-values panel lists up to 10 stuck trains, longest first: how long, why, where to, and the group. **Show** sets `LuaPlayer.centered_on` to the train's front stock, which opens remote view following it. The list covers all trains if the program reads `trains.field`, or the groups it names if it only reads `trains("group").field`. Nothing is written to the world.

**Compatibility.** `trains` arrived after 1.0, so a program may still declare its own `trains` (the 1.0 train-limit library script does). The program's name wins, and the built-in is unavailable in that program.

### 7.3 Recipes and machines

| Built-in | Type | Meaning | Reads | Status |
| --- | --- | --- | --- | --- |
| `recipe(s)` | Recipe | The recipe with the signal's name (an item, fluid or recipe signal). A literal with no recipe is a compile error; a runtime signal with none, or `none`, gives an empty recipe | `prototypes.recipe[name]` | ✓ |
| `r.ingredients` | Bundle | Inputs per craft | `LuaRecipePrototype.ingredients` | ✓ |
| `r.products` | Bundle | Expected outputs per craft: `amount` (or the middle of `amount_min`–`amount_max`) × `independent_probability` × the width of its `shared_probability` band (`max - min`; scrap gives gears for 0–0.2), plus `extra_count_fraction` | `LuaRecipePrototype.products` (`ItemProduct` / `FluidProduct`) | ✓ |
| `r.time` | Duration | Craft time at crafting speed 1 | `LuaRecipePrototype.energy` (seconds) | ✓ |
| `machine(s)` | Machine | The crafting machine an item places (`item.place_result`), or an entity signal's entity, at the signal's quality. A literal that is not a crafting machine is a compile error | `prototypes.entity[name]` | ✓ |
| `m.speed` | Number | Crafting speed at the machine's quality | `LuaEntityPrototype.get_crafting_speed(quality)` | ✓ |
| `m.slots` | Number | Module slots; 0 when the API returns `nil` (no module support) | `LuaEntityPrototype.module_inventory_size` | ✓ |
| `m.base_prod` | Number | Built-in productivity (foundry 0.5, for example) | `LuaEntityPrototype.effect_receiver.base_effect.productivity` | ✓ (a number: foundry, electromagnetic plant and biochamber 0.5, probed) |
| `machines(r, rate, m, speed:, prod:)` | Number | Fractional machine count to make `rate` of the main product | Computed | — |
| `inputs_for(r, rate)` | Bundle of Rate | Ingredient rates needed for `rate` of the main product | Computed | — |
| `output_of(r, n, m, speed:, prod:)` | Bundle of Rate | Product rates of `n` machines | Computed | — |

`speed:` is the total speed bonus from modules and beacons (default 0) and `prod:` the productivity bonus (default 0), both as fractions. The machine's own `base_prod` is added to `prod:`. The main product is the recipe's `main_product`, else the product named like the recipe, else the first product. Productivity is applied to every product; `ignored_by_productivity` is not modelled. The machine count uses the standard formula:

```latex
\text{machines} = \frac{\text{rate} \times \text{time}}{\text{amount} \times \text{speed}_m (1 + \text{speed bonus}) \times (1 + \text{productivity})}
```

```text
const gear = recipe(#iron-gear-wheel)
const am2  = machine(#assembling-machine-2)
let need   = machines(gear, 20/s, am2, speed: 0.3)  -- 20 × 0.5 / (0.75 × 1.3) ≈ 10.3
let plates = inputs_for(gear, 20/s)                  -- {#iron-plate: 40/s}
show "Gear assemblers" ceil(need)
show "Plates/min" plates[#iron-plate] in /min        -- 2400
```

### 7.4 Production rates

| Built-in | Type | Meaning | Reads | Status |
| --- | --- | --- | --- | --- |
| `rate(x, w)` | Rate (or Bundle of Rate) | How fast a count or stock is changing, averaged over window `w` | Hidden state | — |
| `smooth(x, w)` | same as `x` | Exponential moving average with time constant `w` | Hidden state | — |
| `made(b)` | Bundle of Rate | This surface's production over the last minute, for each signal in `b` | `LuaForce.get_item_production_statistics(surface)`, then `LuaFlowStatistics.get_flow_count{name, category = "input", precision_index = defines.flow_precision_index.one_minute}` | ✓ |
| `used(b)` | Bundle of Rate | This surface's consumption over the last minute, for each signal in `b` | As `made`, with `category = "output"`; fluids use `get_fluid_production_statistics` | ✓ ("`output` describes the item consumption numbers") |

`rate` keeps a fixed 8-sample ring buffer per call site, taken every `w / 8`, so its memory is constant whatever the window. It compares the current value with the oldest sample, which is between 7/8 `w` and `w` old once the buffer is full, and with the oldest so far before that. On its first run it returns 0. The window must be a constant Duration. `x` must be a Number or a Bundle of Numbers, and the result is a Rate or a Bundle of Rates.

`smooth` moves `1 - e^(-Δt / w)` of the way from its last value to `x` on each run, where Δt is the game ticks since its last run. After `w` of a constant input it is 63% of the way there. On its first run it returns `x`. Bundle entries that have decayed below 10⁻⁶ are dropped.

`get_flow_count` takes the item as an `ItemWithQualityID` (`{name, quality}`), so each quality is read separately. Without `sample_index` it returns the average over the precision period, "per-minute for all other types" than electric networks; Ratio divides by 3,600 to get its per-tick Rate. Signals other than items and fluids give nothing.

The statistics API is read one item at a time, so `made` and `used` cost 5 ops per signal in `b`. The values in `b` are ignored; only its keys choose which items to read. This replaces draft 1's whole-surface Bundle, which would need about 1,500 API calls a tick.

```text
input buffer = both_in
let trend = rate(buffer[#electronic-circuit], 1min)   -- e.g. -3.2/s: draining
let eta   = buffer[#electronic-circuit] / -trend      -- a Duration until empty
warn "Green circuits run out in under 5 min" when trend < 0/s and eta < 5min
```

### 7.5 Qualities

Quality appears in four places:

1. **Signal literals:** `#iron-plate@rare`. No suffix means normal. Wires carry quality-tagged signals, so these keys appear naturally in Bundles.
2. **Quality values:** `normal < uncommon < rare < epic < legendary`, ordered by following each prototype's `next` link, and comparable. Modded tiers are written `quality(#name)`.
3. **Signal properties:** `sig.quality` and `sig.base` (the same item at normal quality), plus `with_quality(s, q)`.
4. **Grouping:** `b by sig.base` adds all qualities of each item together. `b by sig.quality` totals each tier, keyed by quality signals.

| Built-in | Type | Meaning | Reads | Status |
| --- | --- | --- | --- | --- |
| `level(q)` | Number | The quality's level as the prototype defines it. The docs describe it as "the stat-increasing value", not a tier index, so tiers need not be numbered 0, 1, 2… | `LuaQualityPrototype.level` | ✓ |
| `rank(q)` | Number | Position in the quality chain: 0 for normal, 1 for the next tier, and so on | Counted along `LuaQualityPrototype.next` | ✓ |
| `next(q)` | Quality | The tier above, capped at the highest unlocked tier | `LuaQualityPrototype.next` | ✓ |
| `best_quality` | Quality | Highest tier this force has unlocked | `LuaForce.is_quality_unlocked(quality)` | ✓ |
| `quality_odds(chance, from: q)` | Bundle | Expected share of output at each tier for a given quality chance (0.248 = 24.8%); `from:` defaults to `normal`. Every tier counts as unlocked | `LuaQualityPrototype.get_roll_chances(quality_effect)`, new in 2.1: "Computes probabilities of rolling various qualities given a quality effect". The game does the roll, so Ratio does not re-implement the rule | ✓ (`quality_effect` equals the chance: 0.1 leaves 0.9 at normal, probed) |

```text
input chest = both_in
let by_tier = chest by sig.quality               -- {#quality:normal: 900, #quality:rare: 40, ...}
let good    = chest where sig.quality >= epic    -- only epic and legendary entries
let totals  = chest by sig.base                  -- quality-blind totals per item
```

### 7.6 Space Age mechanics

| Built-in | Type | Meaning | Reads | Status |
| --- | --- | --- | --- | --- |
| `here` | Signal | Location of this surface, such as `#location:fulgora`; `none` on a moving platform | `LuaSurface.planet` or `LuaSpacePlatform.space_location` | ✓ |
| `platform.exists` | Bool | The combinator is on a space platform | `LuaSurface.platform` | ✓ |
| `platform.at` | Signal | The location the platform is stopped at, or `none` | `LuaSpacePlatform.space_location` | ✓ |
| `platform.destination` | Signal | The location it is travelling to, or `none` | `LuaSpacePlatform.space_connection` and its `from` / `to` ends, compared with `last_visited_space_location` to tell the direction of travel | ✓ (direction rule tested in game, milestone 6) |
| `platform.moving` | Bool | In transit between locations | `space_connection ~= nil` | ✓ |
| `platform.progress` | Number | Fraction of the current trip done, 0 to 1 | `LuaSpacePlatform.distance`, where "0 being `from` and 1 being `to`"; flipped to `1 - distance` when travelling from `to` to `from` | ✓ |
| `platform.speed` | Rate | Current speed in km; `platform.speed in /s` matches the hub's speed signal | `LuaSpacePlatform.speed`, which is per tick: the hub's speed signal reads 60 times it | ✓ (units measured in milestone 6) |
| `silo.exists` | Bool | A rocket silo is wired directly to this combinator's input | The input connectors' `real_connections`, then each `target.owner`; looked up once a second and cached | ✓ (tested in game, milestone 4) |
| `silo.ready` | Bool | That silo has a rocket ready to launch ("The rocket launch can be started by the player") | `LuaEntity.rocket_silo_status == defines.rocket_silo_status.rocket_ready` | ✓ (tested in game, milestone 4) |
| `sig.per_rocket` | Number | Items of this type per rocket | `prototypes.utility_constants.default_rocket_lift_weight` ÷ `LuaItemPrototype.weight` | ✓ |
| `rockets_for(b)` | Number | Launches needed to send Bundle `b`, rounded up per item | Computed | — |
| `sig.spoil_time` | Duration | Spoil time of a fresh item; 0 if it does not spoil | `LuaItemPrototype.get_spoil_ticks(quality)` | ✓ |
| `recycle(s)` | Bundle | Expected recycler output for one item `s`, at the item's quality | Expected products of the `<item>-recycling` recipe (`scrap-recycling` for scrap) | ✓ (recipe names checked in the game's data) |
| `self_recycles(s)` | Bool | The item's recycling output contains itself (a loop risk) | As `recycle` | ✓ |

**Hub requests go through wires.** With the hub's `set_requests` option on, the item signals on the wires the hub reads become its requests: the hub gets a `circuit_controlled` logistic section that follows the wire every tick, and virtual signals are ignored (milestone 6 probe, section 13.6). A program sets hub requests with an ordinary `out` to a wire connected to the hub, so the Ratio combinator changes nothing but its own outputs (section 2.8), and Ratio 1.0 has no `request` statement.

**Keep the hub's contents off its request wire.** The hub reads and writes the same wire. With Read contents and Set requests both on one colour, the hub requests what it already holds. Use the hub's network selection (`output_networks` and `input_networks`, new in 2.1) so that it sends its contents on one colour and reads requests from the other. Example 5 sends contents on red and reads green.

**Hub and silo reads on wires.** The hub can also put its contents, empty slots, travel endpoints, speed and damage taken on a wire (`read_contents`, `read_empty_slots`, `read_moving_from`, `read_moving_to`, `read_speed`, `read_damage_taken`). Measured in milestone 6:

- `read_moving_from` and `read_moving_to` put the connection's location signals on the wire: `from` reads 1 and `to` reads 2, whichever way the platform is travelling, and a stopped platform reads 3 for its location. They do not tell the direction of travel; `platform.destination` does.
- `read_speed` puts 60 × `LuaSpacePlatform.speed` on `#signal-V`. The other default signals are `#signal-D` for damage taken and `#signal-E` for empty slots.
- The silo's `read_launched` sends `launched_signal` (default `#signal-R`) as 1 for one tick when a launch starts. It is an alternative to `fell(silo.ready)` for players who prefer wires.
- The silo's `orbital_requests` read mode sends the platforms' outstanding requests in orbit, which a planet-side program can read to drive its silos.

What each Space Age theme looks like in Ratio:

- **Interplanetary logistics:** read `platform.at`, set hub requests with an `out` to the hub's request wire, and size shipments with `rockets_for`.
- **Platforms:** use `platform.moving` and `platform.progress` to drive ammo and thruster control, and emit a departure signal for the schedule's circuit conditions. The hub forwards signals to the schedule when its `send_to_platform` option is on (✓).
- **Resource balancing:** compare `made(b)` and `used(b)` over the items you buffer.
- **Quality upcycling:** filter by `sig.quality`, and choose a recipe quality with `with_quality`.
- **Recycling loops:** detect self-recycling items with `self_recycles` and throttle by buffer level.

Examples 4, 5, 7 and 8 in section 10 show these in full.

## 8. Collections and aggregations

Ratio includes filter, map, group and a fixed set of aggregates, but no general `reduce`. Every collection operation is a single linear pass over a Bundle, so the cost of any expression is its signal count times a small constant.

### 8.1 Decisions

| Operation | Included as | Reason |
| --- | --- | --- |
| Filter | `b where cond` | The most common need: "items below target", "only rare and better" |
| Map | `b each expr`, and element-wise operators | Converting units (items to stacks, to rockets, to rates) |
| Group | `b by key` | Quality roll-ups and per-item totals |
| Sum / Count | `sum(b)`, `count(b)` | Totals, "how many kinds are short" |
| Min / Max | `min(b)`, `max(b)` | Worst and best value |
| Average | `avg(b)` | Mean over present (non-zero) entries, matching wire semantics |
| ArgMin / ArgMax | `argmin(b)`, `argmax(b)` | Which item: the core of dispatch and mall scheduling |
| Top-k | `top(b, k)`, `bottom(b, k)` | "Make the three most-needed items" |
| Any / All | `any(b)`, `all(b)` | Bool from a Bundle of comparisons |
| General reduce / fold | **not included** | Needs a two-argument lambda, which is a user function in disguise. No factory example required one |
| Sort | **not included** | Bundles are unordered sets; `top` covers ranked selection |
| Join | Element-wise ops over the union of keys | Two wires combine by signal, exactly as in-game |

`min`, `max` and `argmax` with one Bundle argument aggregate. With two or more scalars they compare scalars (`max(a, b, 0)`). With a Bundle and a scalar they apply element-wise (`max(net, 0)` clamps every signal at zero).

**Empty results.** `sum`, `count`, `min`, `max` and `avg` of an empty Bundle give 0. `argmin` and `argmax` give `none`, which emits nothing. Ties go to the signal earliest in the signal table's order, so results are deterministic.

### 8.2 Examples

```text
input chest = red_in
const target = {#inserter: 200, #fast-inserter: 100, #transport-belt: 400, #iron-gear-wheel: 500}

-- Filter: everything below target
let short = target - chest where it > 0

-- Map: shortfall as a fraction of target, 0..1
let need = short / target

-- ArgMax: the most urgent item by proportion, not by raw count
let next_job = argmax(need)

-- Count and sum
show "Kinds short" count(short)
show "Items short" sum(short)

-- Top-k: the three most-needed items, each set to 1 for filter inserters
out top(need, 3) each 1

-- Map with a game property: chest contents as stacks
let slots = sum(chest each ceil(it / sig.stack))
warn "Mall chest over 90%" when slots > 0.9 * 48

-- Group: per-quality totals of all modules
let modules = chest where sig.base == #quality-module-3 or sig.base == #speed-module-3
let tiers   = modules by sig.quality
show "Legendary modules" tiers[#quality:legendary]

-- Element-wise join with the other wire: what the network still asks for
input demand = green_in
let balance = chest - demand
let worst   = argmin(balance)          -- the most under-supplied item
```

### 8.3 Cost model

| Expression | Cost (ops) |
| --- | --- |
| Scalar arithmetic, comparison | 1 |
| `b[s]` index | 1 |
| `a + b`, `a - b`, `b * 2`, comparisons on Bundles | size(a) + size(b) |
| `where`, `each`, `by` | size(b) × cost of body |
| `sum`, `count`, `min`, `max`, `avg`, `argmin`, `argmax`, `any`, `all` | size(b) |
| `top(b, k)` | size(b) × log k |
| Prototype reads (`recipe`, `sig.stack`) | 1 (cached table) |
| `made(b)`, `used(b)` | 5 × size(b) (one API call per signal) |
| `logistics.contents` | number of item kinds in the network |
| Reading the inputs | size of each wire read; 1 per signal for a wire read only as `x[#literal]`; nothing for a wire the program does not read |
| Writing outputs | number of slots that changed |

A typical mall controller over 40 items costs about 300 ops a tick, under the default per-entity budget of 1,000. One op is a few Lua table operations; the time per op is measured in milestone 7.

## 9. State and memory

State comes in two forms: `mem` cells the player declares and updates, and temporal built-ins that keep their own small hidden state. Both are fixed in size at compile time and saved in `storage`.

### 9.1 Persistent variables

```text
mem total   = 0            -- Number
mem armed   = false        -- Bool
mem job     = none         -- Signal
mem seen    = {}           -- Bundle

total := total + red_in[#coal]   -- exactly one := per cell
armed := not armed when rose(green_in[#A] > 0)
```

- A `mem` cell holds one value of any type except Recipe and Machine. Its type is inferred from the initial value, and `{}` is an empty Bundle of counts.
- Reads always return last tick's committed value.
- An update with a false guard leaves the cell unchanged.
- `+=` and `-=` may appear in many places. All deltas that fire in a tick are summed, so the result does not depend on line order.
- Signals and qualities are saved by name, not by table index, so a save stays valid when mods add or remove prototypes.

### 9.2 Counters

```text
input reset = green_in
mem launches = 0
launches += 1 when fell(silo.ready)               -- rocket-ready went away: it launched
launches := 0  when rose(reset[#signal-X] > 0)    -- error: := and += on one cell
```

The last line shows the conflict rule. A resettable counter is written with one `:=`:

```text
launches := if rose(reset[#signal-X] > 0) then 0
            else launches + (if fell(silo.ready) then 1 else 0)
```

This is the one place where Ratio is wordier than a combinator. The rule is kept because it makes conflicting writes impossible.

### 9.3 Timers

| Built-in | Type | Meaning |
| --- | --- | --- |
| `now` | Duration | Time since the game started. `tick` is the same value as a Number (`game.tick`) |
| `since(c)` | Duration | Time since `c` was last true (0 while it is true; time since the program started if never true) |
| `held(c, d)` | Bool | `c` has been true continuously for at least `d`: if `c` became true at tick *T*, true from tick *T* + `d` |
| `pulse(d)` | Bool | True for one tick every `d`, starting `d` after the program starts. The pulses stay on that grid even when the call runs less often (inside an `every` block): it fires on the first run at or after each grid point |

```text
input tank = both_in
let low = tank[#fluid:water] < 5k
warn "Water low for 30 s" when held(low, 30s)
show "Last refill" since(not low) in s
out #P = 1 when pulse(10min)                 -- a 1-tick pulse every 10 minutes
```

### 9.4 Edge and event detection

| Built-in | Type | Meaning |
| --- | --- | --- |
| `prev(x)` | type of `x` | Last tick's value of `x` |
| `delta(x)` | type of `x` | `x - prev(x)` |
| `rose(c)` | Bool | `c` is true now and was false last tick |
| `fell(c)` | Bool | `c` is false now and was true last tick |
| `changed(x)` | Bool | `x != prev(x)`; for Bundles, any entry differs |
| `latch(on: a, off: b)` | Bool | SR latch: becomes true when `a`, false when `b`. If both are true, `off` wins. The result includes this tick's `a` and `b`. `latch(a, b)` is the same |
| `rate(x, w)`, `smooth(x, w)` | see 7.4 | Windowed rate and moving average |

Every call site has its own hidden cell. `rose(x > 5)` written on two lines keeps two separate histories that hold the same value.

```text
input station = both_in
let docked = station[#signal-T] > 0           -- train stop reads "stopped train"
let arrived = rose(docked)
let left    = fell(docked)

mem trains_today = 0
trains_today += 1 when arrived

let pump = latch(on: station[#crude-oil] < 50k, off: station[#crude-oil] > 200k)
out #signal-P = 1 when pump
```

On the first tick after the program is built or edited, `prev` returns the current value, so `rose`, `fell` and `changed` are false. This avoids a spurious event on load.

Temporal built-ins count elapsed time with `game.tick`, not with the number of runs, so `held(c, 30s)` still means 30 seconds after a tick in which the program was over budget.

**No skipped updates.** A temporal call updates its history every time its scope runs, even when a guard, a `when` block, an `if` branch or an `and` / `or` would not use its value (section 13.2, rule 8). The compiler moves temporal calls in actions ahead of all guards, and `and` / `or` evaluate both sides when the right side contains a temporal call. Without this, `out #R = 1 when on and rose(x)` would miss a rise that happened while `on` was false, and fire later on stale history.

### 9.5 Sampled blocks

`every d:` runs its contents only once every `d`, and holds their results in between:

```text
every 1s:
    let worst = argmin(logistics.contents - target)    -- recomputed once a second
    out {worst: 1}                                      -- held between samples
```

Each entity's phase within the period is its `unit_number` modulo the period in ticks, so a thousand combinators with `every 1s` spread their work across all 60 ticks instead of spiking on one. The phase never changes and every client computes the same one. Temporal built-ins inside an `every` block see the block's sample rate: `prev` inside `every 1s` means one second ago.

The rules in detail:

- A block also fires on the first run after the program is built or edited, so its values exist from the start. It fires again if a whole period passes without a committed sample, for example after an over-budget tick.
- A `let` inside a block is a program-wide name. Outside the samples it holds the value from the last one, so other lines can read it every tick.
- The block's `out`, `show` and `alert` lines are held between samples. Its `mem` updates run only on samples, so `n += 1` inside `every 1s` counts seconds.
- The period is a constant Duration of 2t to 1h, in whole ticks (rule 7 in section 6.6). Blocks cannot be nested, and only `let` can be declared inside one.
- `rose`, `fell` or `changed` inside a block gives a compile warning (section 2.8): they only compare one sample with the previous one.

### 9.6 Memory limits

| Item | Limit | Size in `storage` |
| --- | --- | --- |
| `mem` cells | 32 per program | One number, or a table for a Bundle |
| Temporal call sites | 64 per program | 1–2 numbers; `rate` keeps 8 samples |
| Bundles in state | Bounded by signal count | One table entry per present signal |
| Source text | 8 KiB | One string |

A program that only uses scalars adds well under 1 KiB to a save. Bundle memory is the only variable part, and it cannot grow beyond the number of signals.

## 10. Example programs

Each of the ten programs below fits on one editor screen (under 30 lines) and replaces between 4 and 40 vanilla combinators. Costs are compiler estimates in ops per tick against the default 1,000-op per-entity budget. Each program reads at most two separate inputs, red and green.

### Example 1: Stock level maintenance

```text
-- Keep each intermediate between a low and a high mark.
-- Each assembler's enable condition is "<its product> > 0".
input stock = both_in                         -- warehouse chests, read contents

const low  = {#iron-gear-wheel: 2k, #electronic-circuit: 4k,
              #advanced-circuit: 1k, #steel-plate: 2k}
const high = low * 2

mem running = {}                              -- 1 for every item being made

running := max(running where stock[sig] < high[sig],     -- keep going until high
               low - stock where it > 0 each 1)          -- start when below low

out running
show "Producing" count(running)
```

**Behaviour.** This is a per-item SR latch. An item starts when its stock falls below `low`, and keeps running until it reaches `high`, so assemblers do not flicker around a single threshold. `max` of two Bundles is element-wise, so an item that is both still running and newly low stays at 1.

**Performance.** About 20 ops a tick for 4 items, and about 200 for 40. It replaces 2 deciders and a feedback loop per item, or one large "each" latch that most players cannot build.

### Example 2: Train dispatching

```text
-- Depot dispatcher. The depot stop is set to "send to train". The train has one
-- interrupt: "signal parameter > 0 -> go to <that item> provider".
input demand = red_in     -- shared red wire: each requester adds its missing amount
input depot  = green_in   -- depot stop on green, "read stopped train" gives #signal-T

const load = {#iron-ore: 4k, #copper-ore: 4k, #coal: 4k, #stone: 4k}  -- 2 wagons

let wanted  = demand where load[sig] > 0
let loads   = wanted / load each floor(it)    -- whole train loads still needed
let pick    = argmax(loads where it >= 1)

let waiting = depot[#signal-T] > 0
let settled = since(fell(waiting)) > 3s       -- let stations update after a departure

out {pick: 1} when waiting and settled and pick != none
show "Next dispatch" loads[pick]
```

**Behaviour.** When a train waits at the depot, the program sends it the item with the most whole train loads of unmet demand. Requester stations report demand already net of incoming trains (example 3), so the dispatcher needs no memory of its own. The 3-second settle time avoids sending two trains to one gap before station counts update.

**Performance.** About 30 ops a tick. The equivalent combinator build is a selector combinator (max), a divider per resource and a timer, roughly 8–10 entities, and is usually built without the settle step.

### Example 3: Smart requester station

```text
-- Unloading station for iron ore.
input chests = red_in     -- station warehouse on red, read contents
input stop   = green_in   -- this stop on green, "read trains count" gives #signal-C

const item     = #iron-ore
const capacity = 12 * 48 * 50                 -- 12 steel chests x 48 slots x 50 ore
const load     = 4k

let space    = capacity - chests[item]
let missing  = max(0, space - stop[#signal-C] * load)   -- not covered by trains en route

out red   #signal-L = clamp(floor(space / load), 0, 3)  -- train limit
out red   #signal-P = if chests[item] < capacity / 4 then 80 else 50   -- priority
out green {item: missing} when missing >= load            -- to the dispatcher wire
```

**Behaviour.** The stop's train limit follows free space, so trains never queue on the main line. Priority rises when the station is under a quarter full, so starving stations are served first. The green output reports demand net of incoming trains for example 2.

**Performance.** About 15 ops a tick, all scalar. It replaces 5–7 combinators and keeps the red (to the stop) and green (to the network) outputs apart without a second entity. Wire the red output to the stop, and the stop to the green input.

### Example 4: Rocket launch counter

```text
-- Counts launches, with a reset button and a launches-per-hour readout.
-- The rocket silo is wired directly to this combinator's input (any colour).
input reset = green_in    -- constant combinator with a #signal-X toggle

let launched = fell(silo.ready)
let cleared  = rose(reset[#signal-X] > 0)

mem launches = 0
launches := if cleared then 0
            else launches + (if launched then 1 else 0)

mem lifetime = 0
lifetime += 1 when launched

let per_hour = rate(lifetime, 1h) in /h
out #signal-L = launches
show "Launches" launches
show "Per hour" per_hour
warn "No silo wired to the input" when not silo.exists
```

**Behaviour.** A launch is the moment the silo's status leaves "rocket ready". The mod reads that status from the silo entity, so no extra combinators are needed to detect it. The resettable counter uses a single `:=`, and `lifetime` keeps an unresettable total for the rate readout.

**Performance.** Under 15 ops a tick. `rate(…, 1h)` samples every 7.5 minutes into an 8-entry buffer, so a full hour of history is 8 numbers.

### Example 5: Space platform supply management

```text
-- Shuttle platform between Nauvis and Vulcanus. The hub has Read contents,
-- Set requests and Send to platform on. It sends on red only and reads green
-- only, so its contents do not become requests. The schedule waits for
-- "#signal-D > 0" at each stop.
input hub = red_in                              -- hub contents

const reserve = {#piercing-rounds-magazine: 2k, #explosive-rocket: 200}
const export  = {#electronic-circuit: 10k, #low-density-structure: 500}

let at_nauvis = platform.at == #location:nauvis
let wanted    = reserve + (if at_nauvis then export else {})
let requests  = wanted - hub where it > 0
let armed     = all(hub >= reserve)

out green wanted when not platform.moving       -- hub: set requests
out green #signal-D = 1 when armed and (count(requests) == 0 or held(not platform.moving, 3min))

show "Rockets still needed" rockets_for(requests)
warn "Ammo low in flight" when platform.moving and not armed
```

**Behaviour.** At Nauvis the platform requests its ammo reserve plus the export cargo. At Vulcanus it requests only ammo. The hub's requests are target amounts, so the program sends `wanted`, not the shortfall, and sends nothing in flight. The platform signals departure when fully loaded, or after 3 minutes in orbit, but never without its ammo reserve. `rockets_for` tells the player how many launches the shortfall will take.

**Performance.** About 25 ops a tick. The `platform` record is read from `LuaSpacePlatform`. The combinator equivalent needs a location decoder, two arithmetic stages, a timer and several deciders.

### Example 6: Production bottleneck detection

```text
-- One buffer chest per intermediate, all on one wire. Finds what runs out first.
input buffers = both_in

every 5s:
    let trend    = rate(buffers, 2min)               -- Bundle of Rate
    let draining = trend where it < 0/s
    let eta      = buffers / -draining               -- Bundle of Duration
    let first    = argmin(eta)
    let deficit  = used(buffers) - made(buffers) where it > 0/s

    out {first: 1}                                   -- lamp or display per item
    show "Runs out first" eta[first] in min
    show "Biggest surface deficit" deficit[argmax(deficit)] in /min
    warn "Bottleneck under 10 min" when eta[first] < 10min
```

**Behaviour.** For every buffered intermediate, the program measures how fast the buffer is changing over 2 minutes. It divides each draining stock by its drain rate to get a time until empty, and reports the shortest. Separately, it compares the surface's production and consumption statistics for the same items to show the largest deficit. Bundle division keeps only keys present in the divisor, so items that are not draining drop out with no divide-by-zero warning.

**Performance.** This is the heaviest example. `rate` over a Bundle keeps 8 sampled Bundles, about 8 × 30 entries for 30 intermediates, and `made` and `used` cost 300 ops for 30 items. The sample tick costs about 800 ops, well under the 2,500 budget, and the `every 5s` block brings the average to about 3 ops a tick. No vanilla build does this; players read the production statistics window by eye.

### Example 7: Quality upcycling controller

```text
-- Assembler with 4 legendary quality modules 3 makes speed modules 3.
-- Output below legendary goes to a recycler; recycled ingredients return to stock.
input stock = red_in        -- ingredient chest on red, read contents
input crafted = green_in    -- output chest on green, read contents

const product = #speed-module-3
const ing     = recipe(product).ingredients
const goal    = 50          -- legendary modules wanted
const batch   = 5           -- crafts of headroom required before using a tier

let ok_epic = all((stock where sig.quality == epic     by sig.base) >= ing * batch)
let ok_rare = all((stock where sig.quality == rare     by sig.base) >= ing * batch)
let ok_unc  = all((stock where sig.quality == uncommon by sig.base) >= ing * batch)
let tier    = if ok_epic then epic else if ok_rare then rare
              else if ok_unc then uncommon else normal

let done = crafted[with_quality(product, legendary)] >= goal

out red {with_quality(product, tier): 1} when not done      -- assembler: set recipe
out green crafted where sig.base == product and sig.quality < legendary each 1
                                                              -- recycler inserter filters
show "Crafting at tier" rank(tier)
show "Legendary per 1000 crafts" quality_odds(0.248, from: tier)[#quality:legendary] * 1000
```

**Behaviour.** The assembler always crafts at the highest ingredient quality it can sustain for five crafts, which raises legendary yield. Everything below legendary is filtered to a recycler, whose output returns to the ingredient chest at mixed qualities. When the legendary goal is met, the recipe signal stops and the assembler idles. The display uses the built-in quality maths: 0.248 is 4 × 6.2%, the chance of four legendary quality modules 3.

**Performance.** About 60 ops a tick. The three tier checks are written out because Ratio has no loops. With five tiers this is three near-identical lines, which is the clearest version for a player anyway.

### Example 8: Recycling loop optimisation (Fulgora scrap)

```text
-- Scrap recyclers feed sorted chests. Overfull items are voided through a
-- separate recycler loop; scrap processing pauses only when everything is full.
input sorted = both_in                   -- all sorting chests, read contents
const high = 4k                          -- per item, before voiding starts

let over     = sorted - high where it > 0
let fast     = over where self_recycles(sig)        -- voids in one pass (plates, ice...)
let slow     = over where not self_recycles(sig)    -- recycles into other items
let to_void  = top(fast, 4) + top(slow, 1)          -- prefer fast voiding
let all_full = count(sorted where it < high) == 0

out red  to_void each 1                             -- void-loop inserter filters
out green #signal-S = 1 when not all_full           -- scrap recyclers enable
show "Voiding" count(to_void)
warn "Every output full" when held(all_full, 30s)
```

**Behaviour.** Scrap keeps flowing as long as any output has room. Items over the high mark are sent to a voiding recycler, preferring items that recycle into themselves, because those disappear without producing new items that could clog another chest. Non-self-recycling items are voided one at a time so their products do not overflow other chests.

**Performance.** About 120 ops a tick for Fulgora's roughly 12 scrap products. `self_recycles` is a cached prototype lookup. The vanilla equivalent needs a decider per item and a selector to rank them.

### Example 9: Multi-resource balancing (oil cracking)

```text
-- Advanced oil processing. Pumps into the cracking plants are enabled by H and L.
input tanks = both_in                              -- three storage tanks, read contents
const cap = 25k

let heavy = tanks[#fluid:heavy-oil] / cap
let light = tanks[#fluid:light-oil] / cap
let gas   = tanks[#fluid:petroleum-gas] / cap

let crack_heavy = latch(on: heavy > 0.8 and light < 0.9, off: heavy < 0.5 or light > 0.95)
let crack_light = latch(on: light > 0.8 and gas   < 0.9, off: light < 0.5 or gas   > 0.95)
let fuel_light  = latch(on: light > 0.9 and gas > 0.9,  off: light < 0.7)

out #signal-H = 1 when crack_heavy
out #signal-L = 1 when crack_light
out #signal-F = 1 when fuel_light                  -- light oil to solid fuel
warn "Refinery backing up" when held(heavy > 0.95 and light > 0.95 and gas > 0.95, 10s)
```

**Behaviour.** Each cracking step has hysteresis, so pumps do not toggle every tick. Heavy oil is cracked only when light oil has room, and light oil only when petroleum has room. When both light oil and petroleum are full, surplus light oil goes to solid fuel. The warning catches the case where all three tanks are full and the refineries stop.

**Performance.** About 30 ops a tick, all scalar. The classic vanilla version uses 6–9 combinators and usually has no hysteresis.

### Example 10: Automatic mall management

```text
-- One assembler makes many mall items in turn. A requester chest feeds it.
input chest = both_in                          -- mall output chest, read contents

const target = {#transport-belt: 400, #underground-belt: 100, #splitter: 50,
                #inserter: 200, #fast-inserter: 100, #long-handed-inserter: 50,
                #small-electric-pole: 200, #medium-electric-pole: 100,
                #pipe: 200, #pipe-to-ground: 50, #assembling-machine-2: 20}

let need     = (target - chest where it > 0) / target    -- 0..1, fraction missing
let next_job = argmax(need where it >= 0.25)             -- only start when 25% short

mem job = none
let finished = job == none or chest[job] >= target[job]
job := next_job when finished

let r = recipe(job)
out red   {job: 1} when job != none                      -- assembler: set recipe
out green r.ingredients * 10 when job != none            -- requester chest: set requests
show "Making" chest[job]
show "Queue" count(need where it >= 0.25)
```

**Behaviour.** The assembler works on one item until it reaches its target, then switches to the item with the largest fractional shortage. Items under 25% short are ignored, so the assembler does not switch recipes for one missing belt. The requester chest always asks for ten crafts' worth of the current recipe's ingredients, read from game data.

**Performance.** About 120 ops a tick for 11 items. `recipe(job)` with a runtime Signal is a cached lookup, and `recipe(none)` returns an empty recipe. The vanilla equivalent is one of the best-known "impossible" builds: it needs a selector, a memory cell, a recipe-to-ingredient lookup that vanilla cannot do, and dozens of constant combinators.

## 11. Language limitations

Each omission below is deliberate. Together they guarantee that every program halts within its tick, uses bounded memory, and gives the same result on every machine in a multiplayer game.

| Not supported | Why | What to use instead |
| --- | --- | --- |
| Loops (`for`, `while`) and infinite loops | Unbounded cost; partial state when a limit is hit | Bundle operations iterate implicitly over signals; repeat across ticks with `mem` |
| Recursion | Unbounded cost and stack | No factory task found that needs it; recipe expansion is a built-in |
| User-defined functions | Adds scope, call semantics and a second way to repeat code; temporal state per call site becomes confusing | `let` for reuse within a program; blueprints for reuse across programs |
| Classes, objects, user records | No gameplay data needs a new structure | Bundles, plus the built-in Recipe, Machine, `platform`, `logistics` and `silo` records |
| Modules and imports | Cross-entity code dependencies would break blueprints and saves | Copy-paste, blueprints; a shared library is a later question |
| Dynamic memory, lists, strings | Unbounded allocation and save growth | Fixed `mem` cells; Bundles bounded by the signal count |
| Embedded Lua | Gives every player the mod's full access to the game; no cost bound | None |
| Reading arbitrary entities | Breaks the wire model; UPS cost of remote lookups | Wires, plus `logistics`, `platform`, `silo`, `made` and `used` |
| Writing to entities | Bypasses circuit-network rules every other entity follows | `out` to wires, including hub requests through the hub's `set_requests` option. The fallback `request` statement is the only possible exception |
| File I/O, networking, clocks | Not deterministic; not available to mods | None |
| Threads, async, callbacks | Execution is already one atomic step per tick | Simultaneous evaluation |
| Dynamic code generation, `eval` | Unverifiable cost and safety | None |
| Reflection | Programs cannot inspect or alter themselves | None; the editor shows values live |
| Exceptions | A crash in a factory is worse than a zero | Total functions with defaults, plus the warning status |
| Sub-tick timing | Every entity updates once per tick | `1t` is the smallest Duration |
| Cross-entity shared variables | Hidden coupling; order dependence | Wires: emit on one, read on another, with one tick of latency |
| More than two separate inputs | An arithmetic combinator has one input connector pair | A second Ratio combinator, or isolation combinators in front |

### 11.1 Known costs of these choices

- **Repetition.** With no functions, tier-by-tier quality logic repeats lines (example 7). This was judged clearer for players than a function they must learn.
- **One** `:=` **per cell.** Resettable counters need a combined `if` expression (example 4).
- **One tick of latency** (target). A program cannot react inside the same tick as its input, which matches every other combinator.
- **Two inputs.** A program can tell red from green, but two chests on the same colour are summed. Draft 1's four inputs would need hidden helper entities and is left for later (section 13.7).
- **Lua speed.** Programs run as Lua on the game's main thread. Large factories need `every` blocks and the budgets in section 2.7 to stay at 60 UPS.

## 12. Comparison

Ratio trades general-purpose power for guaranteed safety and a factory-shaped vocabulary. It is stronger than combinators on every axis except visual transparency and raw speed, and weaker than raw-Lua combinator mods only on tasks a combinator should not do.

|  | Combinators | Raw-Lua combinator mods | Structured Text | Excel | SQL | Functional dataflow | **Ratio mod** |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Time to basics | 5 min per entity, hours for patterns | Hours | Hours | 10 min | 30 min | Hours | **10 min** |
| Readability at 20+ rules | Poor (spatial graph) | Good for programmers | Fair (verbose) | Poor (cell refs) | Good for queries only | Fair | **Good** |
| Halts every tick | Yes | No (needs an instruction cap) | No (loops) | Yes | Yes | Yes | **Yes, by construction** |
| Deterministic by design | Yes | Only if the player avoids pitfalls | Mostly | Yes | Order not defined without `ORDER BY` | Yes | **Yes** |
| Safe on a shared server | Yes | No: full game access | — | — | — | — | **Yes: no access beyond its own wires** |
| Cost bound | Yes | No | No | Yes | No | Mostly | **Yes, estimated and enforced** |
| Latency for N stages | N ticks | 1 tick | 1 tick | n/a | n/a | N ticks or 1 | **1 tick (target)** |
| State and memory | Hand-built cells | Unrestricted | Explicit vars | None (circular refs) | Tables | Explicit, awkward | `mem` **+ temporal built-ins** |
| Collections over signals | `each` / `anything` / `everything` | Tables, manual loops | Arrays, loops | Ranges | Native | Native | **Bundles +** `where`**/**`each`**/**`by` |
| Units and rates | None | None | None | None | None | Rare | **Checked at compile time** |
| Game data (recipes, quality) | None | Full API | None | None | None | None | **Read-only built-ins** |
| Debugging | Hover each entity | Print, logs | Watch tables | Cell values | Query results | Varies | **Live values in the editor** |
| UPS cost at scale | Native code, lowest | Lua, unbounded | Medium | n/a | n/a | Low | **Lua, budgeted** |

### 12.1 Strengths and weaknesses

- **Against combinators.** Ratio wins on readability, latency, memory, units and game data. Combinators stay better for teaching, for very small logic, and for raw speed, since they run in native engine code. Both coexist: Ratio speaks the same wires.
- **Against raw-Lua combinator mods.** Lua can express anything, including things a combinator must not do: unbounded loops, writes to any entity, and on a server, griefing. Ratio is smaller and safe to allow on public servers, and fits the game's vocabulary. Lua remains the right tool for mods that define new mechanics.
- **Against Structured Text.** ST shares the scan cycle, which Ratio keeps. Its sequential statements, loops and verbose block syntax are what Ratio drops. Industrial engineers will find Ratio familiar; others will find it shorter.
- **Against Excel.** Excel's simultaneous recalculation and formula style are Ratio's direct ancestor. Excel lacks names, state and collections that are keyed by item, so it works for planning but not for control.
- **Against SQL.** SQL's `WHERE` and `GROUP BY` read well and are borrowed. Joins, schemas and multi-statement transactions do not fit a per-tick controller.
- **Against functional dataflow (Lustre, FRP, node graphs).** These are the closest in semantics: synchronous, pure, with `pre` / `prev` for state. Ratio is essentially a synchronous dataflow language with Factorio-specific types, English keywords and no higher-order functions. It gives up composability in exchange for a 10-minute learning curve.

## 13. Ratio 1.0 mod specification

**Recommendation:** build Ratio 1.0 as specified below, in the milestone order of section 13.5. Start with the entity and a measured latency, because the spec's timing promises depend on it. Defer four inputs, functions, recipe-tree expansion and shared libraries to later versions.

### 13.1 Entity

| Property | Value |
| --- | --- |
| Name | Ratio combinator |
| Prototype | `arithmetic-combinator` type, vanilla graphics tinted, plus two hidden `constant-combinator` helpers |
| Size | 1×2 |
| Inputs | One connector: red (`red_in`), green (`green_in`), summed (`both_in`) |
| Outputs | One connector: red and green, written through the helpers |
| Power | None (a void energy source, since 1.3.2). The program runs in script and the outputs go through constant combinators, so it never depended on power; before 1.3.2 it drew 1 kW for nothing and showed the game's no-power icon while running (`/ratio-scene power`, Dec 14, 2026) |
| Latency | Same as a vanilla combinator (measured) |
| Display | Up to 4 `show` lines as alt-mode text; all values in the editor |
| Status | Custom entity status (`LuaEntity.custom_status` ✓) plus an icon above the entity: running, warning, error, over budget |
| Circuit contract | Section 2.8: same connectors, inputs read every tick, fixed latency, vanilla int32 values, no hidden effects |
| Unlock | Technology after the vanilla advanced-combinators technology |
| Blueprints | Source text is stored in blueprint entity tags; `mem` and runtime state are not |
| Copy-paste | Shift-click paste copies source between Ratio combinators |

### 13.2 Normative semantics

1. A program is a set of declarations and actions. Text order has no meaning except for layout and blocks.
2. Each tick the mod evaluates the program on a snapshot of the input wires as `get_signals` reports them at the start of the mod's `on_tick` handler, `mem` and hidden state as committed at the end of the previous run, and read-only game data for the current tick.
3. Every `let` is evaluated exactly once per run (or per firing of its `every` block), in a topological order chosen by the compiler.
4. Every expression is total. Division by a scalar zero gives 0 and sets the warning status. Indexing a missing key gives 0. Empty `argmin`/`argmax` gives `none`.
5. All `out` actions whose guards are true are summed per wire colour. An entry of value 0 is not emitted.
6. Emitted values are rounded toward zero and converted to int32 with the vanilla arithmetic combinator's overflow rule. Bools emit as 1. Rates and Durations cannot be emitted without `in`.
7. All `mem` updates and hidden-state updates commit at the end of the run, computed from the snapshot. `+=` / `-=` deltas are summed. At most one `:=` per cell.
8. Temporal built-ins update on every evaluation of their enclosing scope, whatever their guards or `if` branches, and measure time in game ticks.
9. Bundle iteration, `argmin`/`argmax` tie-breaking and `top`/`bottom` ordering follow the signal table: kind, then group, subgroup and prototype order, then quality level.
10. If a program's measured cost passes the per-entity budget, the run does not commit: outputs and state are held (or cleared, if the player chose that), and the status shows "over budget".
11. Every Ratio combinator is run every tick. No program is skipped or delayed because of what other programs cost.
12. `random` draws from a per-entity `LuaRandomGenerator` saved in `storage`, so its sequence is the same on every client and survives save and load.

### 13.3 Built-in catalogue

| Group | Built-ins |
| --- | --- |
| Maths (14) | `abs` `sign` `min` `max` `clamp` `floor` `ceil` `round` `sqrt` `random` `bit_and` `bit_or` `bit_xor` `shift` |
| Aggregates (9) | `sum` `count` `avg` `argmin` `argmax` `top` `bottom` `any` `all` |
| Signals and quality (6) | `with_quality` `level` `rank` `next` `quality` `stacks` |
| Signal properties | `.quality` `.base` `.stack` `.per_rocket` `.spoil_time` `.kind` |
| Game data (12) | `recipe` `machine` `machines` `inputs_for` `output_of` `recycle` `self_recycles` `rockets_for` `quality_odds` `made` `used` `spoiling` |
| Temporal (11) | `prev` `delta` `rose` `fell` `changed` `since` `held` `pulse` `latch` `rate` `smooth` |
| Globals (9) | `now` `tick` `here` `best_quality` `platform` `logistics` `silo` `trains` `wagon` |
| Statements | `out` `show` `alert` `warn` |

That is 52 functions and 8 globals. Functions with Bundle arguments apply element-wise unless they are aggregates.

### 13.4 Limits

| Limit | v1.0 value | Reason |
| --- | --- | --- |
| Source size | 200 lines, 8 KiB | Fits the editor; keeps blueprint tags small |
| `mem` cells | 32 | Save size and readability |
| Temporal call sites | 64 | Bounded hidden state |
| Per-entity op budget | 2,500 a tick (map setting, 100–10,000) | About 0.5 ms: keeps one program from dominating the tick, and fits a pass-through of about 1,200 signals |
| Total-ops warning | 25,000 a tick (map setting) | About half a 60 UPS tick (measured in milestone 7); warns before UPS drops and never stops a program |
| `every` period | 2t to 1h | Lower bound avoids pointless blocks; upper bound keeps `prev` meaningful |
| Numeric range | Doubles; whole numbers exact to ±2^53 | Lua's number type |
| Wire values | int32, 32-bit wrap on emission | The circuit network's value type and the vanilla rule |
| Output signals per colour | 1,000 per section (`max_logistic_filter_count`), spilling into more sections | Constant combinator section size |

### 13.5 Implementation plan

| Milestone | Delivers | Done when |
| --- | --- | --- |
| 1. Entity and I/O | Prototypes, helpers and wiring; build, remove, blueprint and paste events; a fixed test program that copies input to output | The "test in game" items in section 13.6 are answered: latency, overflow, `get_signals` timing, `set_slot` in a new game, tags through ghosts, `pcall`. Helpers survive save, load, undo and robot building |
| 2. Language core | Lexer, parser, checker and code generator for `input`, `const`, `let`, `mem`, `out`, `when`, Bundles and clauses; the op counter | The examples in sections 2–8 compile and give the expected outputs in a test map |
| 3. Editor | GUI frame, Apply and Revert, errors, live values, signal picker, alt-mode text, status (done) | A program can be written and fixed without leaving the game |
| 4. Time | Temporal built-ins and `every` blocks; the reference panel (section 5.5); compile warnings; the `silo` record, brought forward from milestone 6 because example 4 needs it (done) | Examples 1, 2, 4 and 9 run correctly (done: compiler tests and in game, section 13.6) |
| 5. Game data | Recipes, machines, quality, stacks, logistics, `made` and `used`; `/ratio-probe` to read the game data back and `/ratio-buildtest` to build a test factory (done) | Examples 3, 6, 7 and 10 run correctly (done: compiler tests and in game, section 13.6) |
| 6. Space Age | Test the hub's `set_requests` and the silo's `read_launched` first; then `here`, `platform` and the recycling built-ins. `set_requests` takes wire signals, so `request` was dropped. `/ratio-probe space` answers the API questions and `/ratio-buildtest space` builds the test stations (done) | Examples 5 and 8 run correctly on a platform and on Fulgora (done: compiler tests and in game, section 13.6) |
| 7. Performance | Profiling with 100, 500 and 2,000 combinators (`/ratio-loadtest`); budget defaults; caching and skipped work (section 2.7) (done) | The default budgets keep a 500-combinator test map at 60 UPS on a mid-range PC (done: 60 UPS for the mixed load; 54 UPS in the worst case, section 13.6) |

Unit tests for the compiler can run outside the game in a plain Lua 5.2 interpreter, because the lexer, parser, checker and code generator do not call the game API.

### 13.6 Verification status

The API docs were checked on Nov 27, 2026. Each item below either has an answer in the docs or needs a test in the game, because the docs do not cover it.

**Confirmed in the docs**

| Item | Finding | Spec section |
| --- | --- | --- |
| Hidden helper prototypes | All flags exist; `hidden` and `selectable_in_game` are properties; `not-selectable-in-game` is overridden by `selectable_in_game` | 3.1 |
| Script wires | `wire_origin.script`: "can be modified by scripts and the game", not drawn for players | 3.1 |
| Blueprint tags | `on_player_setup_blueprint` has `mapping`, `stack` and `record`; `set_blueprint_entity_tag` exists on `LuaItemStack` and `LuaRecord` | 3.3 |
| Build events with `tags` | `on_built_entity`, `on_robot_built_entity`, `on_space_platform_built_entity`, `script_raised_revive`. Not `script_raised_built` | 3.3 |
| Destroy timing | `on_object_destroyed` fires at the end of the current or the next tick | 3.3 |
| Custom editor | `player.opened` accepts a `LuaGuiElement`; relative GUIs can anchor to `arithmetic_combinator_gui`, filtered by entity name | 3.3, 5.5 |
| Text cursor | Not readable: `text-box` has `select`, `select_all` and `focus` only | 5.5 |
| Random | `create_random_generator(seed?)`; deterministic; saveable in `storage` | 2.6, 6.5 |
| Arithmetic operations | `*`, `/`, `+`, `-`, `%`, `^`, `<<`, `>>`, `AND`, `OR`, `XOR` | 2.8 |
| Selector operations | select, count, random, quality-transfer, rocket-capacity, stack-size, quality-filter, time, quality-select | 2.8 |
| Combinator on/off | Arithmetic combinators have no enable condition; constant combinators have `enabled` | 2.8 |
| Silo | `rocket_silo_status.rocket_ready`; wired entities via `real_connections` → `target.owner` | 7.6 |
| Hub | `set_requests`, `read_contents`, `read_empty_slots`, `send_to_platform`, travel, speed and damage reads; `add_section` on logistic sections | 7.6 |
| Platform | `space_location`, `space_connection` (`from`, `to`), `distance` (0 = from, 1 = to), `LuaSurface.planet` and `.platform` | 7.6 |
| Statistics | `output` is consumption, so `input` is production | 7.4 |
| Prototype data | `stack_size`, `weight`, `get_spoil_ticks`, `default_rocket_lift_weight`, `get_crafting_speed`, `module_inventory_size`, `effect_receiver.base_effect`, quality `level` / `next` / `next_probability` | 7 |
| Members new in 2.1, available because the mod requires 2.1 | `get_signals_changed`, `input_networks` / `output_networks`, hub `set_requests` / `read_empty_slots`, silo `read_launched` / `launched_signal`, decider else-outputs | 0, 7.6, 13.7 |

**Answered in milestone 1 (self-test on 2.1.25, Nov 27, 2026)**

| Question | Answer | Spec section |
| --- | --- | --- |
| Latency of script-written outputs | Same as a vanilla combinator | 2.2 |
| Which tick `get_signals` reports | The network at the end of the previous tick, same as `LuaCircuitNetwork.signals` | 2.2 |
| Arithmetic overflow rule | 32-bit wrap; x/0 and x%0 give 0; arithmetic right shift; shift count modulo 32 | 2.4 |
| `max_logistic_filter_count` | 1,000; spilling into a second section works | 2.4 |
| `set_slot` before personal logistics research | Works on constant combinators | 2.4 |
| Tags through `script_raised_revive` | Arrive | 3.3 |
| Blueprint tagging | `on_player_setup_blueprint` tags through `event.stack` | 3.3 |
| `pcall`, `xpcall`, `load` | All available | 3.5 |
| Base quality name | `normal`. The tiers are normal 0, uncommon 1, rare 2, epic 3, legendary 5 (`level`), confirmed in the game's data files | 4, 7.5 |
| Technology name | `advanced-combinators`, confirmed in the game's data files | 3.1 |

**Answered in milestone 3 (tested on 2.1.25, Nov 27, 2026)**

| Question | Answer | Spec section |
| --- | --- | --- |
| Tags through `on_robot_built_entity` | Arrive: a ghost built by construction robots keeps its program | 3.3 |
| `text-box.select(start, end)` indexing | 1-based character positions, end inclusive: selecting a line's first to last character highlights exactly that line | 5.5 |

**Answered in milestone 4 (tested on 2.1.25, Nov 28, 2026)**

The compiler tests (47, including spec examples 1, 2, 4 and 9 tick by tick) pass, and these checks in the game passed:

| Question | Answer | Spec section |
| --- | --- | --- |
| Example `timers`: pulse, `held`, latch, `since` and the every-block sample | Behave as specified | 9.3–9.5 |
| Temporal state across save and load, and after Apply | Kept across save and load; reset by Apply | 3.4 |
| `silo.exists` / `silo.ready` through the input's `real_connections` | Finds a silo wired directly to the input; example 4 runs | 7.6 |
| `every` phases on separate combinators | Work as specified | 9.5 |
| Reference panel and compile warnings | Panel opens, scrolls and greys later entries; the edge warning shows in yellow | 5.5 |

**Answered in milestone 5 by `/ratio-probe` and the `/ratio-buildtest` factory (2.1.25, Nov 28, 2026)**

| Question | Answer | Spec section |
| --- | --- | --- |
| How a quality chance maps to `get_roll_chances` | `quality_effect` equals the chance: 0.1 from normal gives normal 0.9, uncommon 0.09, rare 0.009, and so on. Each tier past the first is 10% (`chain_probability` 0.1); `next_probability` is 1 | 7.5 |
| `Effect.productivity` | A number. Foundry, electromagnetic plant and biochamber 0.5; other machines have an empty `base_effect` | 7.3 |
| Crafting speed by quality | Rare is 1.6 × normal (+30% a level) | 7.3 |
| `get_flow_count` | Takes `{name, quality}` or a plain name; the one-minute value is items per minute (a 1.5/s gear assembler reads 90) | 7.4 |
| Product amounts | Split outputs use `shared_probability` bands (uranium-235 0.007, scrap gears 0.2); Ratio now applies them | 7.3 |
| Space Age recipe data | Speed module 3 also takes 1 tungsten carbide | 10 (example 7) |
| `get_contents`, robot counts, `is_quality_unlocked` | As documented | 7.2, 7.5 |

| Examples 6, 7 and 10 and the `gamedata` read-outs, in the `/ratio-buildtest` factory | All run as specified: the bottleneck names the draining circuits, the upcycler picks rare, the robot-fed mall builds belts then inserters and idles when full, and every read-out matches its expected value | 7.2–7.5, 10 |

**Answered in milestone 6 by `/ratio-probe space` (2.1.25, Nov 28, 2026)**

| Question | Answer | Spec section |
| --- | --- | --- |
| Hub `set_requests` | Item signals on the hub's input wires become a `circuit_controlled` section and the hub's requests, updated live (100 → 200 → removed); virtual signals are ignored. Ratio 1.0 drops `request` | 7.6 |
| Hub feedback | With Read contents on the same wire, the hub requests its own contents | 7.6 |
| Extra manual section on a hub | `add_section` works: a hub starts with a `request_missing_materials_controlled` and a `manual` section and accepts more | 7.6 |
| Silo `read_launched` | `launched_signal` (default `#signal-R`) is 1 for one tick when the launch starts | 7.6 |
| Silo `orbital_requests` read mode | Sends the outstanding requests of platforms in orbit | 7.6 |
| Direction rule | `last_visited_space_location` is the location the platform left: forward from Nauvis on nauvis-vulcanus gives destination vulcanus and progress = distance; back from Vulcanus gives nauvis and 1 - distance. Tested by setting `space_location`, `space_connection` and `distance` from a script | 7.6 |
| Hub travel and speed reads | `read_moving_from` / `read_moving_to` give the connection's ends (1 and 2), not the direction; a stopped platform reads 3. `#signal-V` is 60 × `speed`, so `speed` is per tick | 7.6 |

**Answered in milestone 6 by the `/ratio-buildtest space` stations (2.1.25, Nov 28, 2026)**

The compiler tests (61, including examples 5 and 8 tick by tick) pass. The trips were simulated by script, with asteroids removed, because the test platform has no thrusters or turrets.

| Question | Answer | Spec section |
| --- | --- | --- |
| Hub network selection | `output_networks = {red}` and `input_networks = {green}` keep the hub's contents off its request wire: the requests are exactly the program's `wanted` | 7.6 |
| Example 5 on a platform | Requests reserve plus export at Nauvis, nothing in flight (with the "Ammo low in flight" warning), ammo only at Vulcanus; `#signal-D` reaches the hub on green once armed and supplied | 10 |
| Example 8 on Fulgora | `self_recycles` matches the game's recipes; the void inserters' filters follow `to_void`, preferring self-recycling plates and re-ranking the slow slot as stocks fall; every chest ends at 4,000; the scrap inserter stops when all are full and the warning follows after 30 s | 10 |

**Answered in milestone 7 by `/ratio-loadtest run` (2.1.25, Nov 28, 2026)**

Each stage builds a grid of combinators reading one shared red wire (30 items) and green wire (`#signal-T`, which changes every tick, and 9 items), warms up for 120 ticks and measures 600. "Ratio" is the mod's `on_tick` loop and "tick" the whole game tick, both per tick, from `LuaProfiler`. The mixed load is, out of every 20 combinators, 6 small (two indexed signals), 5 medium (a Bundle shortfall), 4 temporal, 2 heavy (Bundle arithmetic, `top`, `argmax` over 40 signals), 2 `every` and 1 pass-through. `*` marks stages where a red signal also changes every tick, so no run can be skipped. Outputs were checked against the helpers' slots in every stage: all correct.

| Stage | Ratio before (first run) | Ratio after | Tick after (UPS) | Runs skipped |
| --- | --- | --- | --- | --- |
| 100 mixed | 3.9 ms | 2.7 ms | 16.7 ms (60) | 55% |
| 500 mixed | 18.8 ms | 9.0 ms | 16.7 ms (60) | 55% |
| 2,000 mixed | 81.7 ms | 37.9 ms | 40.1 ms (25) | 55% |
| 500 mixed* | — | 17.1 ms | 18.6 ms (54) | 0% |
| 2,000 mixed* | — | 72.7 ms | 75.8 ms (13) | 0% |
| 500 idle (empty programs) | 2.7 ms | 0.95 ms | 16.7 ms (60) | 100% |
| 500 small* | 11.0 ms | 6.6 ms | 16.7 ms (60) | 0% |
| 500 medium* | 16.7 ms | 23.5 ms (two output slots written every tick) | 25.2 ms (40) | 0% |
| 500 temporal | 15.2 ms | 5.8 ms | 16.7 ms (60) | 0% |
| 500 heavy | 45.2 ms | 49.3 ms | 51.2 ms (20) | 0% |
| 500 every | 16.4 ms | 4.2 ms | 16.7 ms (60) | 0% |
| 500 pass | 23.7 ms | 23.3 ms | 24.8 ms (40) | 0% |

The first run's medium and small inputs did not change, and its outputs were rewritten in full, so the medium* and small* rows compare different loads; in the first run the output sort and rewrite was a large share (spec 2.7). Findings:

| Question | Answer | Spec section |
| --- | --- | --- |
| Cost of an op | About 0.2 µs (heavy and medium); about 0.38 µs a counted op with every overhead in the mixed load | 2.7 |
| Cost of a slot write | About 4 to 5 µs, spent inside the game: caching the section objects saved nothing measurable | 2.7 |
| Cost of reading a full 30-signal wire | About 8 µs; one `get_signal` per indexed literal is far cheaper | 2.7, 8.3 |
| Cost of a skipped run | About 1.6 µs | 2.7 |
| Where the time goes | Ratio's loop is nearly the whole tick: the game's own cost for thousands of combinators and wires is about 2 to 3 ms | 2.7 |
| Budget defaults | 2,500 ops a combinator (about 0.5 ms) and a 25,000-op warning (about half a tick) | 3.6, 13.4 |
| `LuaProfiler` | `restart()` resumes the clock without resetting it (use `reset()` to start a new sample); `divide()` does nothing on a running profiler | — |

The milestone 7 target holds for the mixed load. In the worst case, where every input changes every tick, 500 combinators run at 54 UPS. Programs whose outputs change every tick cost most, because each changed slot is a write inside the game.

**Still to test (milestone noted)**

None. Possible later work: the per-run overhead of non-pure programs, and writing fewer slots when an output changes every tick (section 13.7).

### 13.7 Roadmap

| Version | Candidates | Gate |
| --- | --- | --- |
| 1.0 | This specification | — |
| 1.1 | Four inputs through hidden input helpers; `raw_cost(item)` recipe-tree expansion where the chain is unique; more `show` formatting | Player demand; helper cost measured in 1.0 |
| 1.1 | **Built:** the `trains` built-in (section 7) with `trains("group")` and the editor's stuck-trains list. Not built: a count of trains stuck longer than a set time; `trains.longest_stuck > d` covers the alarm | Done; measured cheap with 370 trains |
| 1.2 | Lower per-run overhead for non-pure programs; fewer slot writes for outputs that change every tick | Profiles of real factories show either one dominates |
| Ratio 2.0 | Parameterised `let` (pure, non-recursive macros); blueprint-level shared constants | Evidence from 1.0 that repetition is a real pain |
| Not planned | Loops, recursion, I/O, general entity writes, embedded Lua | Conflict with the core guarantees |
| 1.2 | **In design:** the Ratio billboard, a sign that shows all of its own program's `show`, `alert` and `warn` lines in the world (section 14) | The user's request, Dec 9, 2026; the art test passed |
| Tooling | **In design:** Ratio for VS Code, an extension with highlighting, the game's own error checks, hover help and the game's icons ([vscode-spec.md](vscode-spec.md)) | The user's request, Dec 9, 2026 |
| 1.3 | **Built:** `show` templates: values inside the label, signals drawn as icons (section 15) | The user's request, Dec 13, 2026: a billboard's top 10 with icons |
| Declined (Dec 1, 2026) | Making `alert` and `warn` raise game alerts | Would change what released scripts do. Game alerts come from programmable speakers on a wire; see the logistics stock alarms guide |
| Parked (Dec 20, 2026) | A `platforms` built-in: every platform of the force, and one by name, with an ETA learned from each platform's trips. Built, tested and checked in game on branch `platforms-builtin` (its spec is section 20 there) | The user's call: that much fleet information suits a mod with a dedicated view, not a combinator |
| In design (Dec 15, 2026) | A **Raise game alerts** checkbox, off by default, so released scripts don't change (section 16) | The user's request: a remote planet's alarms without a speaker per message |

## 14. The Ratio billboard

Design started Dec 9, 2026. Working notes, the ideas that were dropped and the art test's screenshots are in the workspace's `_research/billboard.md`. Items marked **(probe)** are answered by milestone B0 before anything is built on them.

### 14.1 What it is

A Ratio combinator shows at most four `show` lines in the world, in alt-mode (section 2.1). The **Ratio billboard** is a second building in the Ratio mod: a powered sign on legs whose screen shows every line of its own Ratio program, all the time, readable without opening anything. It is for status boards: a smelter column, a train yard, a platform's cargo.

Decided with the user, Dec 9, 2026:

1. **A building inside Ratio, not a separate mod.** One compiler, one editor, one manual. A separate mod would need the compiler shared as a library, or two copies kept in step.
2. **It runs its own program, in a subset of Ratio:** everything except `out`. A board reads wires and game data, but it never sends signals (14.3).
3. **It shows the program's current `show`, `alert` and `warn` lines.** Lines aren't marked for the board, so the language does not change.
4. **Three fixed sizes; boards do not join.**
5. **Text in the game's `default-game` font at scale 0.65, fixed.** The art test compared 0.8 and 0.65: both read at normal zoom, and 0.65 fits more rows.
6. **The look:** a steel frame in the combinators' blue-grey with a dark glass screen, red and green wire terminals on top, two legs on a footprint one tile deep, and a shadow falling east. The screen lights up at night. The placeholder art passed the user's walk-past in front of, behind and over the boards.

### 14.2 The building

| Size | Footprint | Screen (tiles) | Rows | Characters a row | Power |
| --- | --- | --- | --- | --- | --- |
| Medium | 5 x 1 | 5 x 3 | 5 | about 23 | 15 kW |
| Large | 8 x 1 | 8 x 4 | 7 | about 40 | 30 kW |
| Extra-large | 10 x 1 | 10 x 6 | 12 | about 50 | 50 kW |

Rows and characters are for 0.65 text: a row is about 0.42 tile, and a character about 0.18 tile. The medium and large counts were measured in the art test; the extra-large is worked out from them and checked in B1. A footprint one tile deep keeps belts and pipes free behind and in front; the frame and screen rise above it like a lamp post's head, and only the legs block movement.

- **Facing:** south only (not rotatable). A sign seen edge-on in Factorio's view is a thin line.
- **Prototype:** a `lamp`. It brings what the board needs without hidden helpers:
  - a circuit connector with red and green
  - an electric energy source
  - `picture_off` (the frame and the dark screen) and `picture_on`, which adds a `draw_as_light` layer the shape of the screen, shown only while powered
  - `always_on = true`, so it doesn't wait for darkness
  
  The lamp's own circuit condition is never used: the mod sets its control behavior to ignore the wire (**probe**: that a wired lamp then stays on).
- **Wire terminals:** wires attach at the red and green posts on the frame's top corners (`circuit_connector` points); reach 9 tiles, like a combinator.
- **Recipe** (all three unlocked by the existing Ratio combinator technology):

  | Size | Ingredients |
  | --- | --- |
  | Medium | 2 display panels, 5 advanced circuits, 5 steel plates |
  | Large | 4 display panels, 10 advanced circuits, 10 steel plates |
  | Extra-large | 6 display panels, 15 advanced circuits, 20 steel plates |

- **Stacks and rockets:** one full stack fills a rocket (1,000 kg), so each size has an explicit weight rather than one the game works out from the recipe.

  | Size | Stack | Weight | Per rocket |
  | --- | --- | --- | --- |
  | Medium | 50 | 20 kg | 50 |
  | Large | 20 | 50 kg | 20 |
  | Extra-large | 10 | 100 kg | 10 |

- **Map:** a map colour in the combinators' blue-grey. No text on the map in 1.2.
- **Blueprints, ghosts, copy-paste and undo:** exactly as the Ratio combinator's (sections 3.3 and 13.1). The source text travels in the same blueprint tag. Settings paste works between any two Ratio buildings, boards and combinators alike. A program pasted onto a board that contains `out` shows the compile error of 14.3, as any other error does.

### 14.3 The program

A board's program is a Ratio program with one rule added: **no `out`.** The checker refuses it with the error "A billboard has no output wires. Remove the out line, or use a Ratio combinator to send signals." Everything else is unchanged and means what it means on a combinator:

- **Inputs:** `red_in`, `green_in` and `both_in` read the board's one circuit connector instead of the combinator's input connector.
- **State and time:** `const`, `let`, `mem`, `every` and the temporal built-ins work as usual.
- **Game data:** the built-ins read from the board's own position. `here`, `platform`, `logistics` and `trains` use its surface and network. `silo` reads a silo wired to its connector.
- **Running:** each tick, under the same per-entity budget, with the pure-program skip (section 2.7). A board runs every tick like a combinator, so `rose`, `since` and `every` count the same on both. Like the combinator, its program runs whether or not it has power.
- **Faults:** the status icons and custom status are the combinator's (`display.lua`).

```ratio
input c = red_in
show "Iron smelting"
show "[item=iron-plate] Iron plates" c[#iron-plate]
show "Ore in, per min" rate(c[#iron-ore], 1min) in /min
warn "Coal low" when c[#coal] < 500
alert "No water" when c[#fluid:water] == 0
```

### 14.4 The screen

Each row is drawn with `rendering.draw_text` on the screen area, attached to the board, so it moves and is removed with it.

- **Order:** alerts and warnings first, then the `show` lines, each in program order. A run keeps its `show` lines and its alerts in two lists (`rec.shows`, `rec.alerts`), and the editor's live values already list alerts first. Alerts at the top also can't be cut off the bottom of a full board. (Confirmed by the user, Dec 9, 2026; it replaces the note's "among the show lines in program order".)
- **A row:**
  - the label on the left
  - the value right-aligned, in the same text the editor shows (`runtime.show`)
  - a `show` with only a label is a heading
- **Colours:**

  | Line | Colour |
  | --- | --- |
  | Heading | orange |
  | `show` label | off-white |
  | Value | white |
  | `warn` | yellow |
  | `alert` | red |

- **Rich text:** labels may contain rich-text tags such as `[item=iron-plate]`, drawn as icons (`use_rich_text`). The lexer already accepts brackets in strings (**probe**: the editor round-trips them).
- **Too long:** a label that doesn't fit is cut with "…" and the value stays whole. A rich-text tag at the start counts as an icon, about two characters.
- **Too many rows:** the last row shows "+N more" in grey. Alerts are never cut while a `show` line could be cut instead.
- **No power:** the screen goes dark and the rows are hidden. Low power dims nothing.
- **Visibility:** shown to every player, always, not only in alt-mode. The per-player "Show alt-mode text" setting is for the combinator's alt-mode lines and does not apply.
- **Refresh:** twice a second (every 30 ticks), staggered, and only while the board is in a player's view (14.6). A row whose text and colour are unchanged is left alone; a changed row is updated in place by setting its render object's `text` and `color`. A board whose line count changed draws its rows again.

### 14.5 Code

Boards reuse the combinator's code paths.

| File | Change |
| --- | --- |
| `data.lua` | Three `lamp` prototypes, items and recipes; the recipes added to the Ratio technology's effects |
| `graphics/billboard/` | Body, light and shadow sprites per size, and the icon. Generated by `tools/billboard_art.py` (the release art) |
| `ratio/entity.lua` | `entity.get` accepts the board names. A board's record has `kind = "board"` and no output helpers. `entity.ensure` skips the helpers for boards |
| `ratio/program.lua` | Wire reads use the record's connector ids: the combinator's input connector, or the board's circuit connector. The output write is skipped for boards |
| `ratio/check.lua`, `ratio/compiler.lua` | `compile(source, resolver, { board = true })` refuses `out` (14.3) |
| `ratio/board.lua` (new) | The screen (14.4): rows, colours, cutting, "+N more", power, refresh |
| `ratio/gui.lua` | The editor opens for boards with the title "Ratio billboard" and a line saying boards don't send signals. Everything else is shared |
| `control.lua` | The board names join the build, remove, blueprint, paste and `on_gui_opened` handlers |
| `locale/en/ratio.cfg` | Names, descriptions, the error message |

Storage: boards live in `storage.combinators` beside the combinators, so running, saving, budgets and blueprints need no second path. `rec.kind` is `nil` for a combinator (all existing saves) and `"board"` for a board.

### 14.6 Cost

A board costs what its program costs, as a combinator does, plus its screen. B0 measured a row's text change at about 9 µs (a colour change 0.4 µs), so the screen follows three rules (the refresh rate and the view rule are the user's, Dec 9, 2026, after the first B4 measurement):

- **Twice a second:** a board refreshes every 30 ticks, on the tick where `game.tick % 30` equals its `unit_number % 30`, so a thirtieth of the boards refresh each tick. Numbers changing twice a second still read as live.
- **In view only:** a board's rows are updated only while it is in a connected player's view. A player's zoom is local to their client and not part of the game state, so the view is the rectangle the player's screen (`display_resolution`) covers at zoom 0.7, the zoom below which the text can't be read (the art test: readable at 1, not at 0.5), around the player's position (the camera, in remote view), widened by 6 tiles for the board's size. On a 1920 x 1080 screen that is about 98 x 60 tiles. A board out of view keeps its last text, power state included; its rows catch up at its next refresh once a player looks. The program itself still runs every tick, so its state is the same either way.
  - Positions and resolutions are part of the synchronised game state, so this stays deterministic in multiplayer.
  - The rows are display only, so they can never reach a wire.
- **Out of view costs no API reads:** the board's surface and position are kept in its record, so the view test is plain Lua.

**B4 measures it** with 200 boards whose values change every refresh (`/ratio-probe board cost`, which times the screen refreshes only, the player in the middle of the boards). Targets, as accepted by the user (Dec 9, 2026):
- a board in view whose four values all change every refresh: about 1.7 µs a tick (measured; text changes are the game's cost, about 9 µs each). 10 to 20 such boards in view cost 0.02 to 0.03 ms a tick
- none in view: no more than 0.02 ms a tick for their screens

The first target, 0.2 ms a tick for all the boards in view, was replaced by the per-board figure: the test's 161 boards on one screen, every value changing, is not a real base, and meeting 0.2 ms there would need a slower refresh.

Measurements (Dec 9, 2026, 1920 x 1080 screen):

| Run | Rules | Boards in view | Screens, ms a tick |
| --- | --- | --- | --- |
| 1 | every 10 ticks, within 100 tiles | all 200 | 0.86 |
| 1 | the same, player 400 tiles away | none | 0.050 (two API reads a board) |
| 2 | twice a second, in view | 161 | 0.27 (1.7 µs a board) |
| 2 | the same, player 400 tiles away | none | 0.020, including one unpowered board in the save that skipped the view test; fixed |

### 14.7 Art

The art comes from a script, `tools/billboard_art.py`, adapted from the art test. It draws, in the vanilla perspective at 64 px a tile:
- the frame, screen, legs and terminals
- the shadow
- the screen-shaped light layer
- the icon

It also writes the geometry that `data.lua` and `board.lua` share, so the sprite, the boxes and the drawn screen agree.

**Final art (decided by the user, Dec 9, 2026, after the B3 screenshots):** the script's art is the release art; no 3D-rendered art is planned. Art made later would change the PNG files only.

### 14.8 Milestones

| Milestone | Delivers | Done when |
| --- | --- | --- |
| B0. Probe | `/ratio-probe board` builds lamp-type test boards and answers the **(probe)** items: a 5 x 1 collision box under a tall sprite; `picture_on` only while powered with `always_on`; a wired lamp kept on; `get_signals` on the lamp's circuit connector; `on_gui_opened` replaced by the editor; rich text round-tripping through the editor; the tags of a blueprinted board | Every probe item has an answer recorded in 14.9 |
| B1. Building and art | The three prototypes with placeholder art, items, recipes, unlock (also for saves that researched Ratio before); build, remove, blueprint, ghost, paste and undo through the combinator's paths; the lamp switch kept off. Brought forward from B2 so a built board runs cleanly: wire reads from the board's connector, no output write, the status icon on the screen and no alt-mode lines. `ratio/board_layout.lua` holds the text size and row counts, checked by a test | Each size can be built, wired, blueprinted and mined in a test save; the extra-large's row count checked |
| B2. Program | The `board` compile option; wire reads from the board's connector; the editor for boards | The example in 14.3 compiles on a board and shows its values in the editor; `out` gives the error; every existing test still passes |
| B3. Screen | `board.lua`: rows, order, colours, cutting, "+N more", no power, refresh in place | A scripted scene (`/ratio-scene billboard`) shows every case, checked by screenshots by day and night |
| B4. Cost and release | The cost probe with 200 boards (`/ratio-probe board cost`); manual section, README, changelog | The 14.6 target is met; the user has used boards in their own game |

### 14.9 Verification status

**B0, `/ratio-probe board`, run Dec 9, 2026** (in a test save, 2.1.25). Every item answered, none against the design:

| Item | Finding |
| --- | --- |
| Boxes | Collision is the 1-tile row (medium (-0.9, 18.1) to (3.9, 18.9) around x 1.5, y 18.5), selection covers the screen. A belt fits behind the board, under the screen (1.5 and 2.5 tiles up) and in front; only the footprint row blocks. An entity under the screen is hidden behind it in the picture, as behind any tall building |
| Power | Powered boards report `working` and draw 15, 30 and 50 kW; the board with no pole reports `no_power` |
| `picture_on` | Drawn only while powered: the powered screens get a faint sheen at night, the unpowered one stays black. An empty dark screen shows little light by itself; the text it lights is checked in B3 |
| Wire terminals | Red and green wires attach at the frame's top corners, as `circuit_connector` placed them; wires can be drawn by script with `connect_to` |
| Wired lamp | A wired lamp's `LuaLampControlBehavior` starts with `circuit_enable_disable = false` and stays `working`. With it true and a false condition the lamp turns off (`disabled_by_control_behavior`); setting it false again turns it on. The mod sets it false on build and after a settings paste, since players never see the lamp window |
| `get_signals` | The lamp's `circuit_red` and `circuit_green` connectors give the wired signals: red {iron-plate 5, signal-A 7}, green {signal-B 3}. `get_signals_changed` works on them |
| Editor | `player.opened = board` raises `on_gui_opened`, and setting `player.opened` to a frame there replaces the lamp window (`opened_gui_type` custom). A player's click does the same |
| Rich text | `show "[item=iron-plate] Iron plates" 5` compiles, the editor's text box holds it unchanged, and the run's `rec.shows[1]` is `{"[item=iron-plate] Iron plates", "5"}`. The combinator's alt-mode text shows the tag as raw text, because it draws with `use_rich_text = false` |
| Blueprints | A blueprinted board keeps a `ratio_source` tag on its ghost, and the ghost revives into a board |
| Text objects | 200 each, one tick: created 1.78 ms (8.9 µs each), `text` set 1.77 ms (8.8 µs each), `color` set 0.08 ms (0.4 µs), destroyed 0.07 ms (0.3 µs) |

The text cost changes 14.6: setting a row's text costs about 9 µs. Two rules are added, and neither changes anything a player sees:
- **Visible boards only:** a board refreshes its screen only while a connected player is near it (14.6).
- **Staggered refreshes:** boards spread their refreshes over the 10 ticks rather than all refreshing on one tick.

**B1, checked in game Dec 9, 2026** (`/ratio-probe board b1`, then by hand, with every build and paste logged):

| Item | Finding |
| --- | --- |
| Recipes | All three unlock with the Ratio technology |
| Settings paste | Works combinator to board, board to board and board to combinator (`additional_pastable_entities`); the cursor shows nothing, as for any paste |
| Blueprints | Robots built a blueprint of the scene with every program in place |
| Undo | Ctrl+Z after mining rebuilt the ghost with no tags, so the program was lost, for combinators too (an old Ratio bug). Fixed by `ratio/undo.lua`: the removal's undo action is tagged with the program and `on_undo_applied` puts it into the ghost. Checked: an extra-large board (twice) and a combinator came back with their programs. The deconstruction-planner path also checked: removed by robots, then Ctrl+Z, came back with its program |
| Boards at run time | Every board reports `working`, the lamp switch off, no helpers; a wired board reads its signals |

**B2, checked in game Dec 9, 2026** (`/ratio-probe board b2`, then by hand):

| Item | Finding |
| --- | --- |
| `out` on a board | The medium board's program reports "line 3, col 1: A billboard has no output wires. …" in the editor, with status `error`; the same program runs on the combinator |
| Paste | The combinator's `out` program pasted onto the large board gives the same error; a board's program pasted onto the combinator runs |
| Editor | Titled "Ratio billboard #N"; the footer says the board sends no signals instead of counting outputs |
| Stale rows | A board whose new program fails keeps the `rec.shows` of its last good run (the large board still held "No out here"). The B3 screen must show the error, not those rows |

**B3, checked in game Dec 9, 2026** (`/ratio-scene billboard`, then `/ratio-scene shots`: screenshots at zoom 1 and 2, by day and night, and each board's rows):

| Item | Finding |
| --- | --- |
| Order and colours | Alerts and warnings first, then show lines, in program order; heading orange, label off-white, value white, warn yellow, alert red, "+N more" grey |
| Rows | Medium 5, large 7, extra-large 12, as `board_layout` gives; the large board's ten lines show as six rows and "+4 more" |
| Rich text | Item and fluid tags draw as icons inline |
| Live values | The tick and seconds counters update in place |
| Error | The refused program shows "Program error" and the wrapped message in red, cut with "…" on the last row, not the rows of its last good run |
| Empty program, no power | Both screens are blank; the unpowered board has no rows drawn |
| Night | The text stays clear on the lit screen |
| Status icon | Sits above the frame, clear of the rows |
| Row width | The text is narrower than estimated: "A label as long as a row can be on this size" (44 characters) fills about two thirds of the extra-large screen, about 0.15 tile a character against the 0.18 that `board_layout.CHAR` assumes. Labels are cut earlier than needed; the estimate stays on the safe side until a worst case (capitals and digits) is measured |

The art test (Dec 9, 2026, the throwaway mod `_research/billboard-lab`) established:
- `rendering.draw_text` with `use_rich_text` draws item icons inline.
- Rendered text is darkened at night like the world. A `draw_as_light` layer under the screen keeps it bright; a `draw_light` was too faint.
- Text at scale 0.65 reads at zoom 1, not at zoom 0.5.
- A row at scale 0.65 is about 0.42 tile with 1.15 line spacing.

## Sources

API pages read for this draft (Factorio Lua API, version 2.1.25, read Nov 27, 2026).

- [LuaRandomGenerator](https://lua-api.factorio.com/latest/classes/LuaRandomGenerator.html), [LuaGameScript](https://lua-api.factorio.com/latest/classes/LuaGameScript.html)
- [ArithmeticCombinatorParameterOperation](https://lua-api.factorio.com/latest/concepts/ArithmeticCombinatorParameterOperation.html), [SelectorCombinatorParameterOperation](https://lua-api.factorio.com/latest/concepts/SelectorCombinatorParameterOperation.html), [SelectorCombinatorParameters](https://lua-api.factorio.com/latest/concepts/SelectorCombinatorParameters.html)
- [LuaCombinatorControlBehavior](https://lua-api.factorio.com/latest/classes/LuaCombinatorControlBehavior.html), [LuaRoboportControlBehavior](https://lua-api.factorio.com/latest/classes/LuaRoboportControlBehavior.html), [LuaDisplayPanelControlBehavior](https://lua-api.factorio.com/latest/classes/LuaDisplayPanelControlBehavior.html)
- [LuaLogisticSections](https://lua-api.factorio.com/latest/classes/LuaLogisticSections.html), [LogisticFilterIndex](https://lua-api.factorio.com/latest/types/LogisticFilterIndex.html), [UtilityConstants](https://lua-api.factorio.com/latest/concepts/UtilityConstants.html)
- [EntityPrototypeFlags](https://lua-api.factorio.com/latest/types/EntityPrototypeFlags.html), [EntityPrototype](https://lua-api.factorio.com/latest/prototypes/EntityPrototype.html)
- [LuaControl](https://lua-api.factorio.com/latest/classes/LuaControl.html), [LuaGui](https://lua-api.factorio.com/latest/classes/LuaGui.html), [GuiAnchor](https://lua-api.factorio.com/latest/concepts/GuiAnchor.html)
- [LuaItemStack](https://lua-api.factorio.com/latest/classes/LuaItemStack.html), [LuaRecord](https://lua-api.factorio.com/latest/classes/LuaRecord.html)
- [LuaQualityPrototype](https://lua-api.factorio.com/latest/classes/LuaQualityPrototype.html), [LuaItemPrototype](https://lua-api.factorio.com/latest/classes/LuaItemPrototype.html), [LuaEntityPrototype](https://lua-api.factorio.com/latest/classes/LuaEntityPrototype.html), [LuaPrototypes](https://lua-api.factorio.com/latest/classes/LuaPrototypes.html), [EffectReceiver](https://lua-api.factorio.com/latest/concepts/EffectReceiver.html)
- [LuaSpaceConnectionPrototype](https://lua-api.factorio.com/latest/classes/LuaSpaceConnectionPrototype.html), [WireConnection](https://lua-api.factorio.com/latest/concepts/WireConnection.html), [CustomEntityStatus](https://lua-api.factorio.com/latest/concepts/CustomEntityStatus.html)

- [API home](https://lua-api.factorio.com/latest/)
- [LuaEntity](https://lua-api.factorio.com/latest/classes/LuaEntity.html)
- [LuaCircuitNetwork](https://lua-api.factorio.com/latest/classes/LuaCircuitNetwork.html)
- [LuaWireConnector](https://lua-api.factorio.com/latest/classes/LuaWireConnector.html)
- [LuaConstantCombinatorControlBehavior](https://lua-api.factorio.com/latest/classes/LuaConstantCombinatorControlBehavior.html)
- [LuaLogisticSection](https://lua-api.factorio.com/latest/classes/LuaLogisticSection.html)
- [LuaArithmeticCombinatorControlBehavior](https://lua-api.factorio.com/latest/classes/LuaArithmeticCombinatorControlBehavior.html)
- [LuaDeciderCombinatorControlBehavior](https://lua-api.factorio.com/latest/classes/LuaDeciderCombinatorControlBehavior.html)
- [LuaBootstrap](https://lua-api.factorio.com/latest/classes/LuaBootstrap.html)
- [Events](https://lua-api.factorio.com/latest/events.html)
- [Defines](https://lua-api.factorio.com/latest/defines.html)
- [Storage](https://lua-api.factorio.com/latest/auxiliary/storage.html)
- [Libraries and functions](https://lua-api.factorio.com/latest/auxiliary/libraries.html)
- [LuaGuiElement](https://lua-api.factorio.com/latest/classes/LuaGuiElement.html)
- [LuaPlayer](https://lua-api.factorio.com/latest/classes/LuaPlayer.html)
- [LuaRendering](https://lua-api.factorio.com/latest/classes/LuaRendering.html)
- [LuaRocketSiloControlBehavior](https://lua-api.factorio.com/latest/classes/LuaRocketSiloControlBehavior.html)
- [LuaSpacePlatform](https://lua-api.factorio.com/latest/classes/LuaSpacePlatform.html)
- [LuaSpacePlatformHubControlBehavior](https://lua-api.factorio.com/latest/classes/LuaSpacePlatformHubControlBehavior.html)
- [LuaSurface](https://lua-api.factorio.com/latest/classes/LuaSurface.html)
- [LuaLogisticNetwork](https://lua-api.factorio.com/latest/classes/LuaLogisticNetwork.html)
- [LuaForce](https://lua-api.factorio.com/latest/classes/LuaForce.html)
- [LuaFlowStatistics](https://lua-api.factorio.com/latest/classes/LuaFlowStatistics.html)
- [LuaRecipePrototype](https://lua-api.factorio.com/latest/classes/LuaRecipePrototype.html)
- [Prototypes](https://lua-api.factorio.com/latest/prototypes.html)
- [ArithmeticCombinatorPrototype](https://lua-api.factorio.com/latest/prototypes/ArithmeticCombinatorPrototype.html)

## 15. Show templates

Added Dec 13, 2026, at the user's request, for the next release. A billboard showing "the top 10 items" needs the item to change with the inputs, but a `show` label was fixed text and a signal value showed as its internal name. Each rank took two rows (name, then count), so a 12-row screen held 5 or 6.

### 15.1 The rule

A `show` label that contains `{}` or `{n}` (n a whole number) is a **template**. The values follow the label, separated by commas, and each fills a hole:

```ratio
input pad = red_in
let a1 = argmax(pad where sig.kind == item)
show "Empty slots {}" pad[#E]
show "{}  {}" a1, pad[a1]
show "{2} of {1}; {2} left" a1, pad[a1]
show "Literal {{braces}} and {}" 5
```

- `{}` takes the values in order. `{1}`, `{2}`, ... pick a value by position and can repeat it. One label uses one style or the other, not both.
- In a template, `{{` and `}}` are a literal brace; any other `{` or `}` is an error that says so.
- **Every hole has a value and every value is used.** Too few or too many values, a `{n}` past the last value, or a value no hole uses are compile errors that point at the label or the value.
- **A label with no `{}` or `{n}` is not a template** and is never changed: it keeps its value column, and braces in it stay as they are. A plain label still takes at most one value; a second value is an error that suggests a `{}`.
- Each value is any expression and is type-checked as before. A guard (`when`) and `every` blocks work as for any `show`.

### 15.2 How values are written

| Value | In a template |
| --- | --- |
| Item, recipe, entity signal | Its icon: `[item=iron-plate]`, with `,quality=rare` above normal |
| Fluid, virtual signal, space location | `[fluid=water]`, `[virtual-signal=signal-A]`, `[space-location=fulgora]` |
| Asteroid chunk | `[img=asteroid-chunk/metallic-asteroid-chunk]` (no named tag exists) |
| Quality signal or Quality value | `[quality=rare]` |
| No signal (`none`) | `none` |
| Number, Rate, Duration, Bool, Bundle | As a `show` value: `runtime.show` (`15/s`, `2.50`, `yes`, `3 signals`) |

The tags are Factorio's rich-text tags (wiki "Rich text", read Dec 13, 2026): quality is accepted on item, entity, recipe, fluid and virtual-signal tags; Ratio adds it to item, recipe and entity, the kinds that have a quality.

### 15.3 Where it shows

A run's `show` entry is `{ text, nil, template }`: the filled-in text, no value, and the template source, which stays the same from run to run.

- **Billboard:** the row is a `show` row (off-white) with the whole text on the left and no value column. It is cut with "…" like any label; a tag counts as about two characters.
- **Editor live values:** the row's left column is the filled-in text; GUI labels draw rich text, so icons show. The rows are rebuilt only when the template list changes, not when a value does.
- **Alt-mode text above a combinator:** template lines are drawn with `use_rich_text = true`, so icons show; plain lines keep `false`, as before.

### 15.4 Compatibility

No released script changes. Labels without `{}` or `{n}` compile and display exactly as before. A label written before 1.3 that contains `{}` or `{n}` now gets a compile error pointing at it (never a silently different display); the library, the examples, the docs and the user's scripts had none (checked Dec 13, 2026).

### 15.5 Verification status

Tests: `tests/test_compiler.lua` "show templates" (values, icons for every signal kind, the errors and their positions, `every` and `when`, billboard rows). Checked in game Dec 13, 2026 (the user's own game, a landing-pad top-10 board): the billboard and the editor's live values draw the icons; the alt-mode text above a combinator draws them too (a spoilage combinator, same day).

## 16. Game alerts

Proposed Dec 15, 2026, at the user's request; **built Dec 16, 2026 on branch `game-alerts`** and checked in game with `/ratio-scene gamealerts` (joined lines with icons, beeps and hold-off, switch off, paste, blueprint). Not released yet. A player who rarely visits a planet wants to hear when something there runs low. Today that takes one programmable speaker per message, each set up by hand (see the logistics stock alarms guide). Three ways were compared (Dec 15, 2026): a Ratio statement that drives a wired speaker's settings (a new power: a program would configure another building), a new `announce` statement (new syntax), and a checkbox on the combinator. The checkbox was chosen: it needs no new language, keeps Ratio's "a program reads and writes signals" basis, and puts the feature in the GUI, where player features belong.

This reverses the decision in 13.7 (Dec 1, 2026) not to make `alert` and `warn` raise game alerts. That decision rested on changing what released scripts do. Here nothing changes unless a player turns the checkbox on, so released scripts and existing combinators behave exactly as before.

### 16.1 The rule

Revised Dec 16, 2026, after the probe (16.5) and the user's two decisions (sound on `alert` only; join the lines).

- The combinator's editor gets a checkbox, **Game alerts**, at the end of its toolbar, off by default. It takes effect at once, like a building setting, with no Apply.
- While it is on and any of the program's `alert` or `warn` lines is active, the combinator raises **one custom game alert** for every connected player on its force: an entry in the alert bar and a map marker, seen on every planet and platform. Clicking it opens the map at the combinator.
- One alert per combinator, because the game keeps one custom alert per entity. Its **message** joins the texts of all active lines, `alert` lines first, then `warn` lines, each group in script order, separated by ` · `. Its **icon** is `#signal-alert` if any `alert` line is active, else `#signal-info`.
- **Sound:** when an `alert` line becomes active, the force hears an alarm once: the programmable speaker's **alarm-2**, as the mod's own sound `ratio-alert` in the alert category. `warn` lines are silent. Refreshes are silent.
- The setting changes nothing else: the status, the editor, the alt-mode text and the billboard screen show `alert` and `warn` lines as before, and the script is untouched.
- The same checkbox appears in a Ratio billboard's editor, with the same meaning.

What is **not** raised: compile errors, "over budget", the editor's own warnings (such as `rose` inside `every`), and `show` lines. Only the program's own `alert` and `warn` lines.

### 16.2 Keeping it up, letting it go, and spam control

- A custom alert lasts 10 s (16.5). While the combinator has active lines, its alert is raised again every **5 s**, and at once whenever the joined message or the icon changes.
- Nothing is ever removed: `remove_alert` removes other combinators' alerts too (16.5). When the lines clear, the combinator stops raising, and the alert disappears within 10 s. Turning the checkbox off, a compile error, applying a new program and removing the combinator stop it the same way.
- **Sound hold-off:** an `alert` line (identified by its text) that clears and comes back within **10 s** does not beep again. This keeps a level hovering around a mark from beeping every few ticks; the alert bar itself smooths flicker, since an alert outlives its line by up to 10 s. Scripts should still use hysteresis (`latch`, or the pattern in the stock alarms guide).


### 16.3 Settings travel with the combinator

The setting is part of the combinator's configuration, like its program:

| Path | Carries the setting |
| --- | --- |
| Blueprint, including ghosts | Yes: a second tag, `ratio_game_alerts`, beside `ratio_source` |
| Copy and paste settings (Shift+right/left click) | Yes |
| Undo and redo of removal | Yes, with the program (`undo.lua`) |
| Cloning, mirroring, ghost editing | As the program does today |

A blueprint without the tag (every blueprint made before this) builds with the checkbox off.

### 16.4 Storage and cost

- `storage.combinators[unit].game_alerts = true` when on; absent when off, so existing saves need no migration.
- `rec.game_alert = { message, icon, raised = tick }` holds the alert currently kept up; `rec.alert_cleared = { [text] = tick }` when each `alert` line last went off, for the sound hold-off (entries older than 10 s are dropped).
- `storage.game_alert_hosts[unit] = true` lists the combinators keeping an alert up, so a refresh every 5 s (`on_nth_tick(300)`) touches only those, including combinators whose runs are skipped because nothing changed.
- Cost: nothing for a combinator with the checkbox off. With it on, building the joined message when the run's alert list changed, and one `add_custom_alert` per active combinator every 5 s.


### 16.5 Things to check in the game

The API (2.1.27, read Dec 15, 2026) gives `LuaForce.add_custom_alert(entity, icon, message, show_on_map)` ("adds a custom alert to every connected player on this force"), `LuaForce.remove_alert(filter)` with an `AlertFilter` of `entity, prototype, position, type, surface, icon, message`, `LuaPlayer.mute_alert(defines.alert_type.custom)`, and `play_sound`, which with no position plays "globally on the player's controller's surface". It does not document:

1. Whether a custom alert raised on one surface shows to a player on another planet or a platform. **This decides whether the feature is worth building**: the user's case is a Nauvis alarm heard elsewhere.
2. How long a custom alert lasts, and whether it must be raised again to stay.
3. Whether a custom alert plays a sound, and whether it does when the player is on another surface.
4. Whether rich-text tags such as `[item=iron-ore]` draw as icons in the message.
5. Whether `remove_alert` with `entity`, `icon` and `message` removes exactly one alert.
6. Whether a disconnected player who joins later gets alerts raised before (the docs say "every connected player").

**Probe results (Dec 16, 2026, `/ratio-probe gamealerts`, two runs, the user watching):**

1. **Yes.** Alerts raised on Nauvis show in the alert bar on a platform and on Fulgora; `get_alerts` lists them under Nauvis wherever the player is. Clicking one opens the map at the combinator on Nauvis.
2. **Exactly 10 s** after the last `add_custom_alert`. Raising the same alert again every 5 s keeps it up with no flicker.
3. **No sound**, not when first raised and not when raised again, on any surface.
4. Not seen yet (the alert was up only 10 s); check while building.
5. **No.** `remove_alert{entity, icon, message}` for one alert removed every custom alert, including those of other combinators. Don't use it.
6. Not tested.

Also found: **an entity holds one custom alert.** Five alerts raised from one combinator left only the newest. The design must follow from that: one alert per combinator, its message built from all active lines; refresh every 5 s while active; never remove, let it expire.

### 16.6 Plan

1. **Probe (`/ratio-probe gamealerts`, dev only). Done Dec 16, 2026; results in 16.5.** Raises custom alerts from a combinator on Nauvis with different icons (`#signal-alert`, `#signal-info` and a few candidates for `warn`) and a message with a rich-text item tag; then moves the player to a test platform, waits, removes one alert, and logs `get_alerts` for every surface over 2 minutes. The user reports what they saw and heard on Nauvis and on the platform. Answers 16.5. **Stop here if alerts don't reach another planet**, and reconsider.
2. **Runtime.** In `program.lua`, after a committed run with `rec.game_alerts` on, build the joined message and icon from `ctx.alerts` as in 16.1; raise at once when they change, beep for new `alert` lines past the hold-off, and keep the combinator in `storage.game_alert_hosts` while anything is active. The 5 s refresh in `control.lua`. Checkbox off, apply, compile error and removal drop the combinator from the list (16.2).
3. **GUI.** The checkbox in the editor's toolbar for combinators and billboards, with a tooltip saying what it raises. Locale strings.
4. **Settings travel.** Blueprint tag, ghost tag, paste settings, undo (16.3).
5. **Tests.** `tests/`: the joined message and icon, raise on change, refresh, stop on clear, the beep and its hold-off, two lines with the same text, `every`-held alerts, with a mock force recording the calls.
6. **In-game check.** A scene (`/ratio-scene gamealerts`): a combinator with the checkbox on and a script whose `alert` turns on and off on a timer, one with two lines to show the joined message and a rich-text item tag (16.5 question 4), one that flickers to show the beep hold-off; a blueprint and a paste target to check the setting travels.
7. **Docs.** Manual (a short section under messages), the billboards guide, the logistics stock alarms guide (an option instead of speakers), the AI reference's rules (a script should mention the checkbox when it uses `alert` for a remote alarm), the README's feature list, the changelog.
8. **Rollback.** Until a release, the work stays on a branch, `game-alerts`; if the user doesn't like it, the branch is dropped and only this section stays, marked declined.

### 16.7 Decisions

- `warn` uses `#signal-info` (seen in the probe). Both `alert` and `warn` lines raise alerts; only `alert` beeps (user, Dec 16, 2026).
- Several active lines join into one alert (user, Dec 16, 2026).
- Sound: the speaker's alarm-2, picked by the user by ear from ten candidates (Dec 16, 2026). The first choice, `utility/alert_destroyed`, is the game's attack and damage alert and was confusing. The hold-off is 10 s.

## 17. Freshness: items about to spoil

Proposed Dec 16, 2026, at the user's request; **designed and probed, not built**. On Gleba, pentapod eggs left in a chest hatch into enemies when they spoil. The user's build: an inserter set to take the most spoiled items first (the game's own **spoil priority**, `LuaEntity.inserter_spoil_priority = "spoiled-first"`) moves eggs from the chest into a heating tower, which burns them (5 MJ each). The inserter should run only while some eggs are close to hatching, so fresh eggs stay for the biochambers. The game can't do that alone: a chest's **Read contents** sends counts, with no freshness. Ratio needs one new read.

### 17.1 What the game does (probe, Dec 16, 2026)

`/ratio-probe spoil`, run on Gleba (Gleba's creatures die on Nauvis), with eggs set to spoil 10 s after the start:

1. **A stack spoils on one tick.** 20 eggs in one slot hatched together, 20 pentapods on the same tick.
2. **Merging averages the spoil time, weighted by count.** 10 eggs 10 s from hatching, plus 10 fresh eggs (900 s), became one stack of 20 that spoils in 455 s, exactly (10 × 10 + 10 × 900) / 20. The old eggs were carried along and did not hatch at 10 s.
3. **A full stack keeps its own timer.** 20 fresh eggs added to a chest with a full stale stack went to a second slot; only the stale stack hatched.

So each slot has one exact spoil tick (`LuaItemStack.spoil_tick`), and nothing in a stack spoils before it. Eggs arriving in a chest top up partial stacks and push their time back; full stacks age untouched, and those are the ones to burn. The API (2.1.28) has `spoil_tick` and `spoil_percent` on `LuaItemStack`, none on `LuaInventory`, and `get_contents()` carries no freshness.

### 17.2 The rule

| Built-in | Type | Meaning |
| --- | --- | --- |
| `spoiling(d)` | Bundle | For the containers wired directly to this combinator's input (either colour), the number of each item, by quality, in stacks that spoil within duration `d`. Items that don't spoil never appear. Empty when no container is wired. |

```text
-- Eggs: run the burner inserter while any stack hatches within 2 minutes.
let soon = spoiling(2min)
out red #E = 1 when soon[#pentapod-egg] > 0
show "Eggs about to hatch" soon[#pentapod-egg]
```

- **Which buildings.** Containers and logistic containers (`type` `container` or `logistic-container`) whose wire connector is joined directly to the combinator's input connectors, found as the silo is (spec 7.6: `real_connections`, then `target.owner`). Several such containers add up. A container reached only through other buildings on the network is not read, as with the silo. The list is looked up once a second and cached.
- **`d`** is a Duration (`2min`, `90s`); a plain number is a compile error, as for `held`. `spoiling(0t)` counts stacks already due, which the game spoils at once, so it is normally empty.
- **Fresh reads once a second.** The read walks every slot, so it is refreshed at most once every 60 ticks per combinator and cached in between; scripts should use a margin of seconds, not ticks. Like `logistics`, it is a live read, so a program that uses it is not pure and is never skipped.
- **Quality** is kept: `#pentapod-egg` and `#pentapod-egg@rare` are separate entries, as on wires.

### 17.3 Cost

One op per slot read (a steel chest is 48, a buffer chest 30), charged on the runs that refresh, and the mod's own time: measured at 12 µs for a 48-slot steel chest (17.4), so about 0.2 µs a tick when read once a second.

### 17.4 Things to check in the game

1. Does an inserter with spoil priority `spoiled-first` take the stalest stack in a chest, wherever its slot is? How many eggs does one swing take (hand size, stack bonus)? And with `none`, which slot does it take from?
2. Does a heating tower keep taking eggs as fuel when its heat isn't used? It stores heat up to 1000 °C; at the top it should stop burning, its fuel slot fill, and the inserter stall. Do eggs in a tower's fuel slot still spoil and hatch?
3. The cost of walking a chest's slots and reading `spoil_tick` (17.3).

**Answered by `/ratio-probe eggburn` (Dec 16, 2026, on Gleba).** Three lanes of steel chest → fast inserter → heating tower, each chest with full stacks of 20 eggs spoiling in 900 s (slot 1), 120 s (slot 2) and 400 s (slot 3):

1. **Spoiled-first takes the stalest stack, wherever it is.** Both spoiled-first inserters emptied slot 2 (120 s) first, then slot 3 (400 s), then slot 1 (fresh). With `none`, the inserter took from the last slot first: 3, 2, 1. A fast inserter without stack bonus moves one egg a swing, a stack of 20 every 8 s.
2. **A heating tower burns eggs even at its maximum temperature.** The tower set to 999 °C, with no heat drawn, reached 1000 °C and took and burned all 60 eggs at the same pace as the cold towers; the extra heat is lost. A tower burns 40 MW, 8 eggs a second, so the inserter is the bottleneck, and the fuel slot never filled. Whether eggs waiting in a full fuel slot hatch was not reached.
3. **A walk of a 48-slot steel chest reading `spoil_tick` costs 12 µs** (average of 100), much less than the estimate in 17.3. Once a second it is negligible.

### 17.5 Plan

1. **Probe (`/ratio-probe eggburn`, dev only, on Gleba).** Answers 17.4.
2. **Built-in.** `builtins.lua` (catalogue, signature, reference text), resolver/codegen hook as for `silo`, a reader in `program.lua` with the once-a-second cache, `uses_spoiling` in the purity check.
3. **Tests.** Mock reader: counts within `d`, several containers, qualities, no container, the cache.
4. **Scene (`/ratio-scene eggs`, on Gleba).** A chest of eggs with stacks of different ages, a spoiled-first inserter, a heating tower with a heat pipe load, and the combinator.
5. **Guide.** An egg-burner scenario guide, with the user's screenshots.
6. **Docs and release.** Manual (built-in and an example), the AI reference, the README, the changelog.

### 17.6 Decisions (user, Dec 16, 2026)

- The name is `spoiling(d)`.
- No `spoils_in(item)` readout in the first version; add it later if a script needs it.
- Containers only: chests and logistic chests wired directly to the input. Machines' slots belong to their recipes.
- After the probes, the build is settled: a heating tower as the sink (it burns even when hot), an inserter set to spoiled-first (it takes the stalest stack), and Ratio switching the inserter on while `spoiling(d)` sees an egg. Next: plan steps 2 to 6.

## 18. Wagon reader: one wagon's contents

Proposed Dec 16, 2026, at the user's request; **draft, nothing probed or built**. A train stop's **Read train contents** sends the whole train's contents, and a wagon can't be wired, so no circuit can tell one wagon from another. That is why the even train unloading guide was dropped (see the to-do list): balancing a station means knowing which wagon is fullest. This section adds a read of the single wagon standing beside a Ratio combinator.

### 18.1 What already exists

The mod portal was searched on Dec 16, 2026 ("wagon reader", "wagon contents", "wagon sensor", "cargo reader", "inventory sensor", all Factorio versions).

- **Improved Inventory Sensor** (`inventory-sensor-improved`, hgschmie, MIT, Factorio 2.0 to 2.1, version 3.2.0, 1.28K downloads). A sensor building that reads the entity in front of it, including one cargo wagon or fluid wagon, and checks every 30 ticks whether a moving entity has gone. It sends item and fluid counts plus status signals (slots used, total items, fluid capacity). Its page doesn't say whether quality is kept.
- **Inventory Sensor** (Optera, 36.6K downloads), the original, stops at Factorio 2.0; the improved one replaces it.

So a standalone wagon-reader building would repeat a mod that exists. What Ratio can add is the read inside a program: no extra building, quality kept, and the wagon's contents usable in maths with everything else Ratio reads. Players who want plain wires can use the sensor; this section is for the built-in only.

### 18.2 The wagon reader plate

A Ratio combinator standing beside a wagon would take a spot an inserter could use: a wagon side has six. So the read goes through a small new building in the Ratio mod, the **wagon reader**, which lies on the track itself:

- **On the track, under the wagon.** A round sensor cap about 0.8 tiles across, placed on a straight rail's centre line, between the rails, where a wagon stops. Trains run over it. An orthogonal track's centre line runs along tile edges, so the building is 2 × 2 tiles for placement (it snaps to a tile corner) while its selection box is only the cap. It has a collision layer of its own, which rails and rolling stock don't use, so it can sit on a rail and nothing else can sit on it. Placed on a curved rail, off the track or off its centre line, it is taken back up and returned to the player; a ghost there is removed. (Built: `ratio/wagon_reader.lua`; checked by `/ratio-probe wagon`, Dec 16, 2026.)
- **Wired to a Ratio combinator.** It has red and green wire connectors. A wire from the plate to a Ratio combinator's input, within wire reach, tells the combinator which wagon to read, as a silo or chest wired to the input does for `silo` and `spoiling`. The combinator stands wherever there's room, away from the inserters.
- **It sends no signals itself** in this version, so a plate on a shared network adds nothing to it. Sending its wagon's contents for vanilla circuits is a later option, and Improved Inventory Sensor already does that.
- **Look.** Vanilla train style: a rusty cast-iron cap with bolts, a worn yellow ring like the sleepers' and a dark lens, round so it looks the same on straight, vertical and diagonal track. It is the building's integration patch on the floor-mechanics layer: above the rails, under trains, so it stays visible between wagons. Sleeper yellow on the map. Art: `tools/wagon_reader_art.py`. It needs no power, like the Ratio combinator.
- **Alt mode.** While a wagon stands over it, a small green signal lamp shows beside the track, clear of the wagon's side, so the wagon neither hides it nor lets it show through. It is checked once a second.
- **Window.** Opening the cap shows a small draggable window instead of the constant combinator's (which would let signals be set on it): which wagon of the train it is ("Wagon 2 of 4"), its items and free slots, and its contents as item icons with counts and quality; a fluid wagon shows its fluid and amount. It refreshes once a second; with no wagon it says so.
- **Built and researched with Ratio.** Its recipe and unlock go with the Ratio combinator's technology. It travels in blueprints, can be mined, rotated (it doesn't matter) and copied like any building.

### 18.3 The rule

| Built-in | Type | Meaning |
| --- | --- | --- |
| `wagon.exists` | Boolean | true while a cargo wagon or fluid wagon stands still over the wagon reader wired to this combinator's input |
| `wagon.contents` | Bundle | that wagon's items, by quality, and its fluid |
| `wagon.free` | Number | its empty slots, or for a fluid wagon its unused capacity |
| `wagon.size` | Number | its slots, or for a fluid wagon its capacity |
| `wagon.fluid` | Boolean | true for a fluid wagon |
| `wagon.place` | Number | its place in the train, counted from the front |
| `wagon.cars` | Number | the carriages in its train, locomotives included |
| `wagon.at_station` | Boolean | true while its train waits at a station, false when it stands at a signal or is stopped by hand |

All fields are 0, false or empty while `wagon.exists` is false.

```text
-- Unload evenly: each wagon's combinator shares its wagon's load on the
-- green wire as its own signal, and runs its inserters only while its wagon
-- is the fullest or close to it.
let mine = sum(wagon.contents)
out green {#signal-1: mine}              -- signal-1 to signal-N, one per wagon
let fullest = max(green_in)
out red #U = 1 when wagon.exists and mine >= fullest - 200
```

- **One wagon.** A combinator reads one wagon reader: the one wired directly to its input, in either colour. With none, `wagon.exists` is false. With more than one, it reads none and warns "More than one wagon reader is wired". The reader finds the wagon whose body lies over its centre; at the gap between two wagons, or under a locomotive, there is none.
- **Standing still only.** A wagon counts only while its train's speed is 0, at a station or a signal. A passing train is never read, so a moving train costs nothing.
- **Fluids** come through under their fluid signal, as on wires (`#water`), so one Bundle serves both kinds of wagon.
- **Quality** is kept: a wagon's `#iron-plate@rare` is its own entry.
- **Not pure.** Like `logistics`, a program that uses `wagon` is a live read and is never skipped.
- **Old scripts.** `wagon` becomes a built-in global; a script that already names something `wagon` must still compile, as with `trains` and `spoiling` (the SHADOWABLE list).

### 18.4 Cost

The search for a wagon runs at most once a second while none is found, as a `find_entities_filtered` over a small area by type. Once a wagon is found, it is kept: each tick costs a validity and speed check, and the contents are read from its inventory (`get_contents()`, a cargo wagon has 40 slots) and fluid box. The probe measures both. If a read every tick is too dear for a whole station, the contents are cached and refreshed every few ticks, which still follows an unloading wagon closely.

### 18.5 Things to check in the game

1. **Where wagons stop.** At a station, are wagons at fixed offsets from the stop (7 tiles apart, centred on the same spots every time)? Where along the track does a plate lie under one wagon and no other?
2. **Finding the wagon.** Does a search by type at the plate's centre find exactly the wagon over it? What does it find at the gap between two wagons, and under a locomotive (which must not count)?
3. **Standing still.** `wagon.train.speed == 0` at a station and at a red signal; what does a train in manual mode or waiting for a path report?
4. **The read.** `get_inventory(defines.inventory.cargo_wagon).get_contents()` gives name, quality and count; a fluid wagon's `get_fluid_contents()` (or `fluidbox[1]`) gives its fluid, and `fluidbox.get_capacity(1)` its capacity. Does the red bar change `count_empty_stacks()`, and so `wagon.free` and `wagon.size`? Is `carriages[1]` the front?
5. **Cost.** Microseconds for the search, the check and the read, for a full 40-slot wagon.
6. **The plate** (with its prototype, after the probe): does a building with a collision layer of its own go on a straight rail, let trains pass over it, and refuse curved rails?

**Answered by `/ratio-probe wagon` (Dec 16, 2026),** a station with a locomotive and four wagons on straight track:

1. **Wagons stop on fixed tiles.** The locomotive's centre stopped exactly 3 tiles behind the stop and each wagon 7 tiles further back (-10, -17, -24, -31), the same as they were placed. A plate belongs at -10, -17, -24 and so on behind the stop, the same spot for every train of the same make-up.
2. **A search by area at the plate's centre finds exactly the wagon over it.** On the track's centre line, a wagon was found for 4 tiles around its centre (from 2 tiles ahead to 2 tiles behind; its body is 4.8 long). Between two wagons, nothing; under the locomotive, nothing (it isn't searched for). A plate anywhere within 2 tiles of the wagon's stopping spot reads that wagon and no other. A search by position and radius doesn't work: it matches the wagon's centre point, not its body.
3. **Standing still.** The train's state was `wait_station` with speed 0 at the station; while moving, the search still finds the wagon, so the speed check is needed. Signal stops and manual mode were not tried; they report speed 0 the same way.
4. **The reads.** `get_contents()` gives each item by name and quality (`iron-plate@rare=50`). `get_bar()` is the index of the first locked slot: 41 when no bar is set, 21 for a bar after 20 slots. `count_empty_stacks(false, false)` respects the bar (20 free of 20 usable), `count_empty_stacks()` and `(false, true)` don't (40). So `wagon.size` = `get_bar() - 1` and `wagon.free` = `count_empty_stacks(false, false)`. A fluid wagon's `get_fluid_contents()` gives `{water = 25000}`; `fluidbox[1]` and `fluidbox.get_capacity(1)` failed on the fluid wagon, so the capacity comes from the prototype (`fluid_capacity`). `carriages[1]` is the front: the locomotive, wagon A second.
5. **Costs, per call:** the area search 1.6 µs, the stand-still check 0.6 µs, `get_contents()` 0.8 µs for a wagon of one or two kinds and 12 µs for a full wagon of 40 kinds, `get_fluid_contents()` 0.3 µs, the empty-slot count 0.2 µs. A wagon of one item read every tick costs about 2 µs per combinator.

### 18.6 Plan

1. **Probe (`/ratio-probe wagon`, dev only).** A station, a locomotive and four wagons (cargo with some rare plates, cargo part full, fluid, empty cargo with its bar set). Logs where each carriage stops relative to the stop, what a search by type finds at every half tile along and beside the track, each wagon's reads and the costs. Answers 18.5 except the plate's placement.
2. **The plate.** The `ratio-wagon-reader` prototype, its collision layer, sprites, recipe, unlock and locale; a game restart, then a check that it goes on straight rails only, under trains, and in blueprints. **Done Dec 16, 2026:** placed and refused as planned, drawn under trains, wires connect, the window and alt marker checked in game. Blueprints checked Dec 17, 2026 with `/ratio-probe wagonbp`: a reader now stays over rail ghosts (a paste with its track, robots building it first), and the not-rotatable flag is gone, because a rotated blueprint dropped the reader.
3. **Built-in.** `builtins.lua` (catalogue, fields, reference text), the global in check and codegen as for `silo`, a reader in `program.lua` with the cached wagon, `uses_wagon` in the purity check, `wagon` in SHADOWABLE. **Done Dec 16, 2026**; the probe's section 6 checks it in game.
4. **Tests.** Mock reader: a wagon present and standing, moving, absent; two readers; fluids; quality. **Done Dec 16, 2026:** five tests in `tests/test_compiler.lua`.
5. **Scene and guide.** The even train unloading guide comes back: four wagons, a plate and a Ratio combinator for each, inserters onto a belt, against the same station without them; a test scene measures how evenly the wagons empty. **Measured Dec 16, 2026 (`/ratio-scene unload`), then dropped as a guide.** Four wagons, six bulk inserters each onto the far lane of one turbo belt (30/s; one wagon gives 15/s), no research:

   | Rule | Equal loads (4 x 2,000) | Uneven loads (2,000 / 1,000 / 2,000 / 500) |
   | --- | --- | --- |
   | Vanilla | 268 s, wagons empty 134 s apart | 233 s, last wagon alone 199 s |
   | Run while within 200 of the fullest | 292 s (9% slower), all within 15 s | 197 s (15% faster), all within 14 s |
   | Margin 200 per place in the train | 292 s | 201 s |
   | Also always run the two fullest (ranked, ties to the front) | 322 s | 216 s |

   The belt gives the rear wagons priority, so the front wagon only gets their gaps; switching inserters on and off to favour it loses time, and ranking rules fail because an inserter finishes its swing after it is switched off. With equal loads vanilla already keeps the belt full. Even unloading pays only for unevenly loaded trains, and vanilla's chest-average trick already balances unloading into chests. The reader's guide is mixed-cargo loading instead (step 5a).
5a. **Two-way cargo guide (done Dec 16, 2026).** The user's Fulgora case: one wagon takes supplies from a landing pad to an outpost and brings products back. One script for every station, with its own `send` list: unload `cargo - send` (anything off the list, or over it), then load `send - cargo`, one item at a time with the hand capped, and send `D` to the stop when both are empty. `/ratio-scene cargo` passed: 5 of 5 departures left with exactly their list, and 5 stray stone came off at the first stop. Guide `docs/scenarios/two-way-cargo.md`; the Biter farm guide gained a wagon reader section; the manual's Wagons section has the wrong-item alarm.
6. **Docs and release.** Manual, AI reference, README, changelog; queued with the other features for the next release.

### 18.7 Decisions (user, Dec 16, 2026)

- The fields are `wagon.exists` and `wagon.contents`, with the others in 18.3 from the start.
- One wagon per combinator.
- The read goes through a building in the Ratio mod. The user asked whether it must take an inserter spot or can be wired from a distance; the answer is the wagon reader plate on the track (18.2), wired to a combinator anywhere within reach.

## 19. Functions and new built-ins

Status: **reviewed, ready to build (Dec 17, 2026).** Nothing here is built. Every decision is settled in 19.9.

Five items (a sixth, 19.4, was dropped), built in this order, each with tests, manual, AI reference and VS Code support before the next starts:

| # | Item | Kind | Section |
| --- | --- | --- | --- |
| 1 | `fn`: functions written in the script | Language | 19.2 |
| 2 | `integral(x)` | Time function | 19.3 |
| — | A position per bundle entry | Dropped: no new function | 19.4 |
| 3 | `signal_of(prefix, n)` | Signal function | 19.5 |
| 4 | `max_over`, `min_over`, `avg_over` | Time functions | 19.6 |
| 5 | `daylight` | Game read (probe first) | 19.7 |

Considered and left out, by the user's decision: libraries and imports (`use`), a shipped library of controllers, and the game reads `power`, `status(machines)`, `research`, `station("name")`, `fuel(e)` and `evolution`. They may come back later as separate proposals.

### 19.1 Why

- **`fn`** cuts repetition inside one script. A billboard that shows how full ten items are writes the same formula ten times; a controller writes its maths once per output. With `fn` the formula is written once and named. It is the only item that changes the language rather than adding a name.
- **`integral`** is the missing piece of a PID controller and of "how much has passed through" counters. With `fn`, a player writes their own PID in one line (19.2.10).
- **`signal_of`** lets one script give each copy of itself its own signal, from a number such as `wagon.place`. The Two-way cargo and even-unloading work needed a `places` table for this.
- **Window statistics** give peaks and lows that `smooth` hides: the peak power demand of the last hour, the lowest a buffer fell.
- **`daylight`** reads what the player sees on the screen and no wire carries: how dark it is and when night comes. It matters for solar bases and for anything that should wait for day or night.

### 19.2 Functions: `fn`

#### 19.2.1 Two forms

One line, like `let`:

```text
fn full(chest, item) = 100 * chest[item] / (item.stack * 48)
```

A block, like `every` and `when`: a colon, indented `let` lines, then `return` with the value as the last line:

```text
fn owed(before, inflow, outflow, share, slack):
    let want = before + inflow * share - outflow
    return clamp(want, -slack, slack)
```

- A block holds only `let` lines and one `return` line, which must be the last. No other statement may appear in it.
- `return` must be the last line, exactly once. There is no early return and no `return` inside `when`; a value that depends on a condition uses `if` in the expression: `return if low then #signal-red else #signal-green`. The checker says so plainly: "return must be the last line of the function".
- A block's `let`s are local to the function: invisible outside it, and each call has its own.
- Indentation follows the rules of `every` and `when` blocks.

Grammar, added to section 6:

```text
fn_def    := "fn" NAME "(" params ")" ( "=" expr | ":" NEWLINE INDENT fn_body DEDENT )
params    := NAME ( "," NAME )*
fn_body   := ( let_stmt NEWLINE )* "return" expr NEWLINE
call      := NAME "(" args ")"            -- unchanged: a call resolves to a built-in or a fn
```

#### 19.2.2 Strictly pure

A function is a formula: the same arguments always give the same result, and calling it changes nothing.

| In a function body | Allowed |
| --- | --- |
| Its parameters and its own block `let`s | yes |
| `const`s, and other functions | yes |
| Literals: numbers, durations, rates, signals, qualities, bundles | yes |
| Built-in maths, bundle, signal and quality functions (`clamp`, `sum`, `top`, `stacks`, `with_quality`, `signal_of`…) | yes |
| Game data that never changes during a run: `recipe()`, `machine()`, `machines()`, `inputs_for()`, `output_of()`, `recycle()`, `.stack`, `.spoil_time`… | yes |
| Inputs and live reads: `red_in`, `green_in`, `input` names, `wagon`, `logistics`, `trains`, `platform`, `here`, `silo`, `best_quality`, `spoiling()`, `made()`, `used()`, `daylight` | no: pass them in as arguments |
| `tick`, `now`, `random()` | no: pass them in |
| Time functions: `prev`, `delta`, `rose`, `fell`, `changed`, `since`, `held`, `pulse`, `latch`, `rate`, `smooth`, `integral`, `max_over`… | no: compute outside, pass the result in |
| The program's own top-level `let` and `mem` names | no: pass them in |
| `it` and `sig` (from `where`, `each`, `by`) | no: pass them in, as in `chest where full(it, sig) > 90` |
| `out`, `show`, `alert`, `warn`, `mem`, `:=`, `+=`, `-=`, `every`, `when` blocks | no |

The checker gives one message per kind: "a function can't read red_in: pass it in as an argument", "a function can't use held: compute it outside and pass the result in".

`best_quality` and `here` count as live reads: they change when research completes or a platform moves.

#### 19.2.3 Parameters

- One or more, by position, separated by commas. A function with none is a `const` or `let`, so `fn f() = …` is refused.
- A call passes exactly as many arguments, in the same order: "pid takes 6 arguments, got 5".
- No default values and no named arguments in this version.
- No type annotations. Each call is checked with the types it passes (19.2.5).
- A parameter's name must be new: it may not be the name of a `const`, `let`, `mem`, `input`, another function, another parameter of the same function, or a built-in. A block `let` must also be new, including against the parameters.

#### 19.2.4 Where functions go

- Defined at the top level only, not inside `every` or `when`.
- In any order: a function may call one defined further down. A loop of calls, direct or through other functions, is refused: "fn a calls itself through b".
- A function's name must be new: not a built-in, `const`, `let`, `mem` or `input` name, and not defined twice. `fn max(…)` is refused.
- Called anywhere an expression may go: `let`, `out`, `show` values, `when` conditions, `if`, `every` blocks, bundle literals, the bodies of `where`, `each` and `by` (a pure function holds no history, so the rule that keeps time functions out of clause bodies doesn't apply), and `const`. A `const` that calls a function is worked out once at compile time, like any constant expression. Places that need a constant, such as `rate`'s window or `every`'s period, are checked after expansion (19.2.5), so `every twice(30t):` is accepted as `every 30t * 2:`. The checker's constant test must keep running on the expanded program.

#### 19.2.5 How a call is compiled

The compiler pastes the function's body in at each call, with the arguments in place of the parameters, before type checking:

1. **Parse.** `fn` definitions are collected into a table by name.
2. **Expand.** Each call to a user function is replaced by its body. A one-line function becomes its expression. A block becomes its local `let`s, renamed so that no two calls share a name, followed by the `return` expression. Arguments are bound once, so `full(heavy_expression, #iron-plate)` evaluates `heavy_expression` once per call even when the body uses `chest` twice.
3. **Check and generate** as today, on the expanded program.

Consequences:

- **No run-time cost of its own.** A function costs exactly what its body costs, and the op count and estimate include it. Calling `full(…)` four times costs four times; nothing is cached between calls.
- **Generic for free.** The body is checked with each call's argument types, so `fn twice(x) = x * 2` works on a Number, a Rate and a Bundle. A body that doesn't fit the arguments fails at that call.
- **No interaction with temporal state.** A pure body holds no time functions, so expansion adds no history sites and doesn't count towards the 64-site limit.
- **Program purity.** A program that only adds functions stays pure (skippable, milestone 7) exactly when its expanded form is.
- **A cap on expansion.** Calls inside calls multiply: if `a` calls `b` twice and `b` calls `c` twice, one call to `a` holds four copies of `c`. Expansion stops when the expanded program passes 5,000 nodes: "functions expand to more than 5,000 nodes; call fewer of them inside each other". The figure is checked when building against the largest library script, which must stay far below it.

#### 19.2.6 Errors

An error inside a function body names both places: "line 2 in full, called on line 9: chest[item] needs a Bundle, got a Number". An error in the definition itself (a forbidden name, a missing `return`) points at the definition. A function that is never called is still checked for the rules in 19.2.2 to 19.2.4, but its types are checked only through calls; the editor warns "fn full is never used".

#### 19.2.7 Editor and display

- **Reference panel:** a "This script" group lists each function with its parameters and the line it's defined on.
- **Live values:** unchanged. A call's result shows where it's stored in a `let`; the `let`s inside a function body don't show.
- **Billboards** take functions too; they share the editor and the compiler.
- **Show templates** (section 15) may call functions like any expression.

#### 19.2.8 Old scripts

`fn` is a keyword only at the start of a top-level line followed by a name and `(`; `return` is a keyword only as the first word of a line inside a function block. Anywhere else both stay ordinary names, so a script that already has `let fn = …` or `let return = …` keeps compiling and behaving as before. No existing statement changes meaning.

#### 19.2.9 VS Code

The extension runs the compiler's own Lua, so checks come with it. The grammar adds `fn` and `return`; hover on a call shows the function's line and parameters; completion lists the script's functions; go to definition jumps to the `fn` line.

#### 19.2.10 Examples

```text
-- How full each item's storage is, written once.
fn full(chest, item) = 100 * chest[item] / (item.stack * 48)

show "Iron %"   full(red_in, #iron-plate)
show "Copper %" full(red_in, #copper-plate)
warn "Iron nearly full" when full(red_in, #iron-plate) > 90
```

```text
-- A PID controller: the time values are worked out outside and passed in.
fn pid(err, total, change, kp, ki, kd) = kp * err + ki * total + kd * change

let e = 80 - red_in[#signal-T]
out #F = clamp(pid(e, integral(e, -500, 500), delta(e), 0.5, 0.01, 0.1), 0, 100)
```

```text
-- The steered split's account (steered-belt-split.md), as a block.
fn owed(before, inflow, outflow, share, slack):
    let want = before + inflow * share - outflow
    return clamp(want, -slack, slack)
```

### 19.3 `integral(x)`

`integral(x)` is the running total of `x` over time: on every run it adds `x` times the seconds since the last run, and gives the new total. The answer doesn't depend on how often the script runs, so moving a controller into `every 1s:` leaves its `ki` meaning the same thing (per second), as `rate` does. To count runs instead, use `mem +=`. `integral(x, lo, hi)` keeps the total between `lo` and `hi` after each addition, so a controller whose output is stuck at its limit doesn't build up a total it then takes minutes to unwind ("windup").

- **Types:** a Number gives a Number (the number times seconds: an error of 2 held for 10 s gives 20). A Rate gives the amount that has passed at that rate, as a Number, so a rate of 10/s over a minute gives 600. A Bool counts as 1 or 0, so it gives the seconds it was true. A Bundle gives a Bundle, entry by entry. (Built: Rates are stored per tick, so a Rate is multiplied by the ticks since the last run and a Number by those ticks / 60.)
- **Limits** are Numbers (or for a Bundle, Numbers applied to every entry), constant or live.
- **Inside `every`**, it adds once per sample, weighted by the sample's period, so the total matches what it would be outside `every`.
- **The first run** has no last run: it steps one tick, or its `every` block's period.
- **Runs that don't commit** (over budget) are not lost: the next run measures from the last committed one.
- **Old scripts:** `integral` joins SHADOWABLE, so a script with its own `integral` name keeps compiling.
- **State:** a time function like the others. Each place it's written keeps its own total, it counts towards the 64-site limit, it may not go in a function body or a clause body, and it starts again at 0 when the script is edited (section 9 rules).
- **Cost:** 1 op per run, plus 1 per Bundle entry.
- **No reset argument** in this version (decided, 19.9). The limits handle windup; to start again, edit the script, or keep the total in `mem` with `:=`. A `reset:` argument can be added later without changing any script.

### 19.4 A position for each bundle entry (dropped)

`top(b, k)` and `bottom(b, k)` already exist (since 1.0, manual section 7) and give the k largest or smallest entries. `rank` is taken: `rank(q)` gives a quality's position. What the original list asked for is the position of every entry. One entry's position is already one line:

```text
let place = 1 + count(load where it > mine)
```

**Decided (19.9): no new function.** The one line above, `top` and `bottom` cover it. If asked for later, it would be `order(b)`: a Bundle of positions, 1 for the largest, ties in the game's signal order as for `top`, costing n log n ops for n entries.

### 19.5 `signal_of(prefix, n)`

`signal_of("signal-", 3)` gives `#signal-3`; `signal_of("speed-module-", 2)` gives `#speed-module-2`. It joins the text and the whole number `n` and looks up the signal of that name, the same way `#name` is looked up. If there is no such signal, or `n` isn't a whole number from 0 up, it gives `none`. The range is the game's: the virtual number signals are `signal-0` to `signal-9`, so the `"signal-"` prefix continues with letters (below).

- **Why:** a script copied to several combinators can give each copy its own signal from a number it reads, such as `wagon.place`:

  ```text
  out green {signal_of("signal-", wagon.place): mine} when wagon.exists
  ```

- **Quotes:** today text in quotes may only be a label or a train group; the prefix becomes a third allowed place. It must be text in quotes written in the call, not computed. A function may take the prefix as a parameter: calls paste quoted text in (19.2.5), so the call still holds the quotes.
- **Kinds:** the lookup follows the order `#name` uses (item, fluid, virtual, then the rest). Prefixes with a kind, `"fluid:"` or `"virtual:"`, work as they do in `#fluid:water`.
- **Quality:** the result is normal; use `with_quality` for another.
- **Cost:** 1 op. Names are looked up once and kept, per prefix and number.
- **Pure:** allowed in function bodies.
- **Letters (decided, 19.9):** for the `"signal-"` prefix only, 10 to 35 give `signal-A` to `signal-Z`, so numbered copies reach 36 signals (0 to 35). From 36 up it gives `none`. Other prefixes take the number as written. The manual says plainly that a number out of range gives `none`, which sends nothing.

### 19.6 Window statistics: `max_over`, `min_over`, `avg_over`

`max_over(x, w)`, `min_over(x, w)` and `avg_over(x, w)` give the largest, smallest and average value of `x` over the last `w`.

- **x:** a Number, Duration or Rate; the result has the same type. Not a Bool (built Dec 17, 2026: refused, as written here). Not a Bundle (decided, 19.9): it would keep 60 buckets per entry. Take one number instead: `max_over(sum(chest), 1h)` or `max_over(chest[#iron-plate], 1h)`.
- **w:** a constant Duration from 1s to 1h. Worked out once when the program is applied, like an `every` period, and its range checked then (built: compiler.lua).
- **How it's kept:** the window is split into 60 buckets of `w/60` each. Each bucket keeps the largest, the smallest, the sum and the count of the values that fell in it. The answer covers the last 60 full buckets and the current one, so it is exact to within one bucket: a 1-hour window slides in 1-minute steps.
- **`avg_over` inside `every`** averages the samples. Every sample covers the same period, so this is the time average too; the manual says so.
- **Before a full window** has passed since the script started, it answers from what it has.
- **Inside `every`**, it takes one value per sample.
- **State:** a time function like the others (64-site limit, not in function or clause bodies, starts again when the script is edited). Each place it's written keeps 60 buckets of 4 numbers: about 2 KB of save data.
- **Cost:** 1 op per run; when a bucket closes, 60 more for the new answer, which is then kept.

### 19.7 `daylight`

A record for the combinator's surface:

| Field | Type | Gives |
| --- | --- | --- |
| `daylight.darkness` | Number | 0 in full day to 1 in full night, as the game draws it |
| `daylight.night` | Boolean | true while it's dark enough that lamps turn on (probe: the exact threshold) |
| `daylight.solar` | Number | what a solar panel gives now, as a fraction of its rated output on Nauvis at noon: about 1 at noon on Nauvis, more on Vulcanus, less on Fulgora and Aquilo, 0 at night (probe) |
| `daylight.until_dusk` | Duration | time until it starts getting dark; 0 while it is getting dark or night |
| `daylight.until_dawn` | Duration | time until it starts getting light; 0 in the day |
| `daylight.day_length` | Duration | a whole day and night on this surface |

- **Where from:** `LuaSurface` gives `daytime`, `darkness`, `ticks_per_day`, the `dusk`, `evening`, `morning` and `dawn` fractions, `always_day`, `freeze_daytime` and the `solar-power` surface property. All are cheap reads; the record is read once a second and kept.
- **Space platforms:** no day and night; `solar` follows the platform's solar power where it is, which changes as it travels. `darkness` is 0 and `night` false (probe).
- **`always_day` or frozen time:** the fields follow what the game does; `until_dusk` and `until_dawn` are 0 when the time never moves.
- **Not pure** (a live read), not allowed in function bodies; a program that uses it is never skipped.
- **Old scripts:** `daylight` joins SHADOWABLE.

Probe answers (`/ratio-probe daylight`, Dec 17, 2026, Factorio 2.1):

1. Every planet has dusk 0.25, evening 0.45, morning 0.55, dawn 0.75 and `min_brightness` 0.15. `darkness` is 0 before dusk, rises in a straight line (0.5 at daytime 0.35) and stops at 0.85 = 1 - min_brightness from 0.42 to 0.58, then falls the same way to 0 at dawn.
2. The small lamp's `darkness_for_all_lamps_on` is 0.5 and `_off` 0.3. `night` is darkness >= 0.5, every lamp on.
3. A panel does **not** follow darkness: its output falls in a straight line from full at dusk to 0 at evening, is 0 to morning, and rises to full at dawn. At full light it gives `solar-power` / 100 of a Nauvis panel: Vulcanus 4, Gleba 0.5, Fulgora 0.2, Aquilo 0.01. `solar_power_multiplier` is 1 everywhere. Fulgora's panel stopped from daytime 0.7 on; lightning most likely destroyed the probe's pole, and the record ignores storms.
4. `ticks_per_day`: Nauvis 25,200, Vulcanus 5,400, Fulgora 10,800, Gleba 36,000, Aquilo 72,000.
5. A platform has `always_day` on, so darkness 0. Its `solar-power` property reads 100, which is wrong for panels: a panel gives the location's `solar_power_in_space` / 100 (3 over Nauvis), and in transit a straight blend of the two ends by `distance` (3.75 at 0.25 and 4.5 at 0.5 from Nauvis to Vulcanus).
6. With `always_day` on, darkness is 0 and panels give full output at midnight.

Built Dec 17, 2026 (`ratio/daylight.lua`): the record is computed per surface once a tick, from those reads.

Things the probe (`/ratio-probe daylight`, dev only) answers before the code:

1. `daytime` against `darkness` through a whole Nauvis day: where dusk, evening, morning and dawn fall, and whether `darkness` is smooth.
2. The `darkness` at which lamps turn on, for `night`.
3. A real solar panel's output against `darkness` and the `solar-power` property on Nauvis, Vulcanus, Fulgora, Gleba and Aquilo, so that `solar` matches what panels give. Whether Fulgora's lightning storms or Aquilo's sky change it.
4. Each planet's `ticks_per_day`.
5. A platform at rest and in transit: `darkness`, `solar-power`, and a panel's output.
6. `always_day` and `freeze_daytime`.

### 19.8 Plan

1. **Spec review.** Done Dec 17, 2026; every decision is in 19.9.
2. **`fn`.** Lexer and parser (contextual `fn` and `return`), the expansion pass, purity and name checks, cycle detection, two-place errors, the Reference panel's "This script" group, the unused-function warning. Tests: every rule in 19.2, including old scripts with `fn` and `return` as names, generic calls, block locals in two calls, a `const` calling a function, and a function in a `where` body. Manual section, AI reference, VS Code grammar, hover, completion and go to definition.
3. **`integral`.** Catalogue, checker, runtime state, tests (Numbers, Rates, Bundles, limits, inside `every`), manual.
4. **`signal_of`.** Catalogue, the third place for quoted text, a cached lookup, tests (found, not found, negative and fractional n, kind prefixes), manual. (Built Dec 17, 2026. No shipped guide had a `places` table: it was in the dropped even-unloading work.)
5. **Window statistics.** Catalogue, bucket state, tests (window edges, before a full window, inside `every`, the three types), manual.
6. **`daylight`.** The probe, its answers recorded here, then the record, tests with a mock surface, manual, and a scenario guide if one earns it (solar day and night).
7. **Release.** Released as Ratio 1.6.0 on Dec 17, 2026, after 1.5.0 (spoiling, belt balancing, the wagon reader).

### 19.9 Decisions

Agreed by the user (Dec 16, 2026):

- **Functions are strictly pure** (19.2.2): no inputs, live reads or time functions inside; pass them in.
- **Two forms:** one line with `=`, and a block whose last line is `return expr` (the user chose `return` over `=`).
- **Parameters:** one or more, positional, counted; no annotations, defaults or named arguments; names must be new.
- **No libraries or imports**, and no shipped controller library. Functions are for cutting repetition within one script.
- **Left out for now:** `power`, `status(machines)`, `research`, `station("name")`, `fuel(e)`, `evolution`.

Settled in the review (Dec 17, 2026):

- **`integral` is weighted by time** (19.3): it adds `x` times the seconds since the last run, for Numbers as for Rates, so the answer is the same inside and outside `every`. Counting runs stays with `mem +=`.
- **`signal_of` continues with letters** (19.5): for the `"signal-"` prefix, 10 to 35 give `signal-A` to `signal-Z`; past that, `none`.
- **A cap on expansion** (19.2.5): 5,000 nodes, with its own message.
- **No `it` or `sig` in a function body** (19.2.2): pass them in.
- **Constants are checked after expansion** (19.2.4).
- **No `order(b)`** (19.4).
- **No `integral` reset** in this version (19.3).
- **Window statistics on Numbers only** (19.6).
- **Release order:** the current queue is released first; spec 19 starts after it, with `fn`.
