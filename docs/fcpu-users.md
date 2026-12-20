# Ratio for fCPU users

You know [fCPU](https://mods.factorio.com/mod/fcpu) and want to try Ratio. This page maps what you already do in fCPU onto Ratio, idiom by idiom, with small examples side by side. For the language itself, see the [tutorial](tutorial.md) and the [manual](manual.md).

## The one big difference

fCPU is a processor. It runs one instruction per tick, and you think in steps: read this, compare that, jump there, sleep, output.

Ratio is closer to a spreadsheet. **The whole program runs every tick**, and each line describes what a value *is*, not what to do next. There is no instruction pointer, no jump and no sleep. Every line sees the same snapshot of the wires from the end of the last tick, so line order doesn't matter.

A plate alarm in fCPU:

```text
:loop
fir r1 [item=iron-plate]
blt r1 400 :low
mov out1 0
jmp :loop
:low
mov out1 1[virtual-signal=signal-L]
jmp :loop
```

The same in Ratio:

```ratio
input chest = red_in
out #L = 1 when chest[#iron-plate] < 400
```

The `jmp :loop` is gone because the program already runs every tick. The `mov out1 0` is gone because Ratio sends nothing unless a line sends it: when the condition is false, `L` simply isn't on the wire. And the answer updates every tick, however many lines the program has.

Most conversions come down to that question: **what should the outputs be, given the inputs and what I remember?** Answer that, and the steps disappear.

## Quick reference

| fCPU | Ratio |
| --- | --- |
| `fir r1 [item=coal]`, `fig` | `input c = red_in` once, then `c[#coal]` anywhere |
| A register holding a computed value | `let name = formula` |
| A register that must survive to the next pass | `mem name = 0`, updated with `name := ...` or `name += ...` |
| `mov out1 5[virtual-signal=signal-A]` | `out #A = 5` |
| Outputs on `out1`..`out256` | Any number of `out` lines; lines for the same signal add up |
| `clr out`, `mov out1 0` | Nothing to clear: a line sends only while its `when` holds |
| `teq`/`tgt`/... and `beq`/`bgt`/... | `when` on a line or block, or `if ... then ... else` as a value |
| `jmp :loop` around the whole program | Nothing: the program runs every tick |
| `slp 60` in a loop | `every 1s:` block, or `pulse(1s)` |
| `btr [virtual-signal=signal-T]` (wait for a signal) | `when c[#T] > 0`, or `rose(c[#T] > 0)` for the moment it appears |
| `btrc r1` (wait for a change) | `changed(c[#T])` |
| `inc r2` each time something happens | `mem n = 0` and `n += 1 when rose(...)` |
| `red1`, `red@r3` (read by position) | No positions; name the signal, or use `argmax`, `top`, `where`, `sum` |
| `xadd`, `xmul`, ... on a channel | Bundle maths: `chest * 2`, `chest + 10` |
| `xflt`, `xceq`, `xcgt`, ... | `where`: `chest where it > 100` |
| `xmax`, `xmin`, `xmaxi`, `xmini` | `argmax(b)`, `argmin(b)`, `max(b)`, `min(b)` |
| `xuni` | `a + b` |
| `xavg` | `avg(b)` |
| `call` / `ret` for a repeated calculation | `fn name(a, b) = formula` |
| `push` / `pop`, the stack | No stack; `let` for values, `mem` for state |
| `rnd` | `random(n)` |
| `floor`, `round`, `ceil` | `floor(x)`, `round(x)`, `ceil(x)` |
| `ugpf`, `uiss` (prototype data) | `#item.stack`, `recipe(#iron-gear-wheel)`, `machine(#assembling-machine-2)` |
| `hlt`, `signal-fcpu-run` | No halt; put the program under `when enabled:` with your own signal |

## Common patterns

### Timers and sleeps

In fCPU, time is something you spend: `slp 60` waits a second. In Ratio, time is something you ask about. The time functions count ticks for you: `since(c)` is how long ago `c` was last true, `held(c, 30s)` is true once `c` has been true for 30 seconds, `pulse(5s)` is true for one tick every 5 seconds.

A clock showing the time since the last incident, in fCPU:

```text
clr
mov r2 0[virtual-signal=signal-S]
:loop
slp 60
fir r1 [virtual-signal=signal-I]
bne r1 0 :reset
inc r2
mov out1 r2
jmp :loop
:reset
ssv r2 0
mov out1 r2
jmp :loop
```

In Ratio, `since` is the whole clock:

```ratio
input c = red_in
let quiet = since(c[#I] > 0)     -- 0 while I is on, then counts up

out #S = (quiet in s) % 60
out #M = (quiet in min) % 60
out #H = quiet in h
```

Values are rounded toward zero when sent, so `M` shows whole minutes. And unlike the fCPU loop, which reads `I` once a second, `since` sees an incident that lasts a single tick.

When you really want something to happen once per period, use `every`:

```ratio
input c = red_in
mem samples = 0

every 1s:
    samples += 1                 -- runs once per second

out #N = samples
```

### Waiting for a signal

`btr` blocks until a signal appears. In Ratio nothing blocks: you describe what holds while the signal is there, or what happens at the moment it arrives.

```ratio
input stop = red_in
let train_here = stop[#T] > 0

mem trains = 0
trains += 1 when rose(train_here)      -- counts arrivals, once each

out #G = 1 when train_here and stop[#iron-plate] >= 4000
show "Trains so far" trains
```

`rose`, `fell` and `changed` are the edges: true for exactly one tick when a condition turns on, turns off, or a value changes.

### A timed pulse

A common fCPU idiom switches an output on, sleeps, switches it off, then sleeps a long time before the next round:

```text
mov out1 1[item=nuclear-reactor]
slp 20
mov out1 0
slp 12000
```

In Ratio, remember when the pulse started, and let the output follow from that:

```ratio
input c = red_in
let low = c[#fluid:steam] < 150k

mem started = -20000                   -- the tick the last pulse began
let ready = tick - started >= 12000    -- 200 s since the last one
started := tick when low and ready

out #R = 1 when tick - started < 20    -- on for 20 ticks after each start
```

For this exact job, fuelling a reactor only when steam runs low, see the [Nuclear fuel saver](scenarios/nuclear-fuel-saver.md) guide: it reads the reactor's fuel instead of timing it, which is simpler and never wastes a cell.

### Steps in order

Many fCPU programs walk through steps: wait for a train, wait until it's loaded, send it off. Before writing steps in Ratio, check whether they collapse into one condition. "Send the train when it's here and loaded" is one line:

```ratio
input stop = red_in
out #G = 1 when stop[#T] > 0 and stop[#iron-plate] >= 4000
```

When the order really matters, as in a request and answer between two buildings, keep the step in a `mem` cell and write the whole rule in one `:=`:

```ratio
input c = red_in
mem step = 0                                     -- 0 idle, 1 asked, 2 working

step := if step == 0 and c[#R] > 0 then 1        -- a request arrived
        else if step == 1 and c[#A] > 0 then 2   -- the answer came
        else if step == 2 and c[#D] > 0 then 0   -- done
        else step

out #Q = 1 when step == 1
out #W = 1 when step == 2
show "Step" step
```

The `show` line puts the step in the editor's live values, which helps while you test.

### Sending several values

fCPU has one value per output slot per tick, so programs that talk to each other often send values one after another on the same slot, a tick apart, and the receiver reads them back in order. Ratio sends any number of signals at once, so send them all in one tick, each on its own signal:

```ratio
input station = green_in
out red {#L: station[#L], #W: station[#W], #Z: station[#Z]}
```

The receiver reads each one by name. No ordering, no timing between the two buildings.

### Reading by position

`red1` and `red@r3` read the wire by position. The order of signals on a wire isn't something the game promises, so Ratio reads by name only. To work on "whatever is on the wire", use the bundle functions:

| You want | Ratio |
| --- | --- |
| The biggest signal | `argmax(c)` for the signal, `max(c)` for its value |
| The three biggest | `top(c, 3)` |
| Everything above 100 | `c where it > 100` |
| How many signals there are (`cnr`) | `count(c)` |
| The total of all of them | `sum(c)` |

### Whole channels at once

fCPU's SIMD instructions work on a whole channel. In Ratio, a whole wire is a bundle, and bundle maths is the normal way to write things:

```ratio
input chest = red_in
const target = {#iron-plate: 400, #copper-plate: 400, #steel-plate: 100}

let short = target - chest where it > 0   -- what is missing, per item
out green short                           -- send the whole list
out red {argmax(short / target): 1}       -- and the most urgent item
```

### Subroutines

`call` and `ret` usually exist to reuse a calculation. In Ratio that's a function:

```ratio
fn percent(part, whole) = 100 * part / whole

input c = red_in
out #P = percent(c[#iron-plate], 4000)
out #Q = percent(c[#copper-plate], 4000)
```

Functions are pure: they take values and return one. There is no stack, and no recursion.

## Things that behave differently

- **Inputs are last tick's.** Ratio reads the wires as they were at the end of the last tick, the same delay as a vanilla combinator.
- **Faster replies.** A Ratio program answers in one tick. If another circuit relied on an fCPU taking its time (a `slp 3` to give the other side time), it may now get the answer sooner than it expects.
- **Dividing by zero** gives 0 and the status shows a warning, so the program keeps running.
- **Decimals** are kept inside the program and rounded toward zero when sent on a wire.
- **No text values.** Labels in `show`, `alert` and `warn` are text; values are numbers, signals and bundles.
- **Limits:** 200 lines, 32 `mem` cells and 64 time-function uses per program. Because there are no loops to write out, Ratio programs are usually much shorter than the fCPU programs they replace.

## What Ratio adds

- **Live values in the editor:** `show "label" value` lines, the first four also floating above the building.
- **Alarms:** `alert` and `warn` lines, which can also go to every player's alert bar with the editor's **Game alerts** option.
- **Billboards:** Ratio buildings that draw your `show` lines as a sign on the map ([billboards](billboards.md)).
- **Game data without wiring:** logistic networks, trains, a wagon's contents, daylight, recipes and machines (see the manual).
- **Errors before you run:** the editor checks the program when you apply it, with the line and column of each mistake.

## Converting a program

1. **Write down what it's for,** in a sentence, not what each line does. "Turn on the pump when water is below 5k and keep it on until 20k."
2. **List the inputs and outputs:** which wire each signal comes from, and which signals go out.
3. **Find what it remembers.** Counters, flags and timestamps become `mem` cells. Everything else becomes `let`.
4. **Replace the timing** with time functions: `since`, `held`, `pulse`, `every`, `latch`, `rose`.
5. **Add `show` lines** for the values you want to watch, and test it beside the old build.

The pump in step 1 is one `latch`:

```ratio
input tank = red_in
let water = tank[#fluid:water]
out #P = 1 when latch(on: water < 5k, off: water > 20k)
```

The [scenario guides](scenarios/README.md) are full builds written this way, and a good place to see the patterns in use.
