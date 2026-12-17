# Ratio for combinator builders

A tutorial for players who build with vanilla combinators but have never written a script or a program.

If you've ever wired a decider combinator to an inserter, you already know most of what Ratio does. Ratio doesn't add new powers. It lets you write down, in a few lines, the same things you'd build from deciders, arithmetic combinators, selectors and constant combinators. Each lesson below starts with something you'd build in vanilla, then shows the Ratio line that does the same job.

Every example compiles. Paste any of them into a Ratio combinator's editor and press **Apply**.

## Contents

- [Part 1: The basics](#part-1-the-basics)
  - [1. A program is a combinator's settings, written down](#1-a-program-is-a-combinators-settings-written-down)
  - [2. Reading one signal](#2-reading-one-signal)
  - [3. Naming a wire](#3-naming-a-wire)
  - [4. Naming a result](#4-naming-a-result)
  - [5. Numbers you set once](#5-numbers-you-set-once)
- [Part 2: Outputs](#part-2-outputs)
  - [6. Conditions: the decider's top half](#6-conditions-the-deciders-top-half)
  - [7. Outputs: the decider's bottom half](#7-outputs-the-deciders-bottom-half)
  - [8. Maths: the arithmetic combinator](#8-maths-the-arithmetic-combinator)
  - [9. Red and green outputs](#9-red-and-green-outputs)
  - [10. Choosing a number](#10-choosing-a-number)
- [Part 3: Whole wires at once](#part-3-whole-wires-at-once)
  - [11. Bundles: the Each signal](#11-bundles-the-each-signal)
  - [12. Filtering: Each in a decider](#12-filtering-each-in-a-decider)
  - [13. Totals: Each into one signal](#13-totals-each-into-one-signal)
  - [14. Picking: the selector combinator](#14-picking-the-selector-combinator)
  - [15. Quality](#15-quality)
- [Part 4: Advanced](#part-4-advanced)
  - [16. Memory: the looped decider](#16-memory-the-looped-decider)
  - [17. Edges: noticing a change](#17-edges-noticing-a-change)
  - [18. Timers: no more clock circuits](#18-timers-no-more-clock-circuits)
  - [19. The latch](#19-the-latch)
  - [20. Warnings](#20-warnings)
  - [21. Things vanilla can't see](#21-things-vanilla-cant-see)
- [When it goes wrong](#when-it-goes-wrong)
- [Cheat sheet: vanilla to Ratio](#cheat-sheet-vanilla-to-ratio)
- [Where next](#where-next)

---

## Part 1: The basics

### 1. A program is a combinator's settings, written down

Open a decider combinator. You pick a signal, a comparison and a number at the top, and an output at the bottom. That window is a little program. You just "write" it by clicking.

A Ratio combinator gives you a text box instead of the clicking. Each line is one setting. Like a vanilla combinator, it:

- has an input end with a red and a green wire, and an output end;
- looks at its inputs **60 times a second**, once per tick;
- puts its answer on the output **one tick later**, the same delay as a decider.

So you can mix Ratio and vanilla combinators in one build, and the timing still lines up.

One rule is different from what you might expect if you've seen other programming: **the order of the lines doesn't matter**. Ten vanilla combinators on a wire all work at the same time, and none of them goes "first". Ratio's lines are the same. Every line looks at the same picture of the wires, taken at the start of the tick.

### 2. Reading one signal

**Vanilla:** you run a red wire from a chest to the combinator's input. In a decider, you click the left slot and pick iron plate. The combinator now looks at the iron plate count on the wire.

**Ratio:** you do the same wiring, then write the wire and the signal:

```ratio
show "Iron plates" red_in[#iron-plate]
```

- `red_in` is the red input wire.
- `#iron-plate` is the signal. A `#` in front of a name means "the signal called". Use the name the game uses inside: lower case, with dashes, like `#iron-plate`, `#copper-cable` or `#electronic-circuit`. The editor's signal picker writes these for you if you're unsure, and [Appendix A: Signal names](appendix-a-signal-names.md) lists every item and fluid.
- `red_in[#iron-plate]` means "the iron plate count on the red wire". The square brackets pick one signal off the wire, like picking it in the decider's slot.
- `show` puts a line in the editor's side panel, with a label in quotes. It's how you look inside your program, like hovering over a wire. In alt-mode the first four `show` lines also float above the combinator.

**Try it.** Wire a chest to a Ratio combinator with a red wire, paste this in, press **Apply**, and drop some plates in the chest. Watch the number change.

There are three input wires you can read:

| You write | It means | Vanilla equivalent |
| --- | --- | --- |
| `red_in` | the red input wire only | a 2.0 combinator with only red ticked |
| `green_in` | the green input wire only | only green ticked |
| `both_in` | red and green added together | the default: both ticked |

Other kinds of signal:

```ratio
show "Water"            red_in[#fluid:water]          -- a fluid: #water works too
show "Signal A"         red_in[#A]                    -- letters and digits: the virtual signals
show "Legendary plates" red_in[#iron-plate@legendary] -- a quality goes after @
```

The text after `--` is a **comment**: a note to yourself that Ratio ignores. Use them freely.

A signal that isn't on the wire reads as **0**, never an error. That's how vanilla works too: a decider asking "iron plate > 100" on an empty wire just sees 0.

### 3. Naming a wire

**Vanilla:** you remember which wire comes from where by following it with your eyes.

**Ratio:** you can give each input wire a name that says what's on it. It matters most when the two wires carry different things, say a water tank on red and a train stop on green:

```ratio
input tank = red_in        -- the water tank
input stop = green_in      -- the train stop, reading the stopped train

show "Water"         tank[#fluid:water]
show "Train in stop" stop[#T]
```

Read `input tank = red_in` as "the red input wire is called `tank`." From then on, `tank[#fluid:water]` means the same as `red_in[#fluid:water]`, but it tells you, and anyone you share the program with, what the wire is.

Names also help in two other ways:

- **If you rewire**, say the tank moves to the green wire, you change one `input` line instead of every line that reads it.
- **Named inputs appear in the editor's side panel**, so you can see what's on each wire while the program runs.

The name is yours to choose: `chest`, `tank`, `station`, anything that reminds you what's on the wire. Names use letters, digits and `_` (an underscore), but not `-` or spaces: `iron_chest` works, `iron-chest` doesn't.

The rest of this tutorial names its wires, because most examples read the same wire several times.

### 4. Naming a result

**Vanilla:** when a build gets bigger, you add a combinator just to work something out once, say "plates plus gears", and run its output to the places that need it.

**Ratio:** you give the result a name with `let`:

```ratio
input chest = red_in

let plates = chest[#iron-plate]
let gears  = chest[#iron-gear-wheel]
let total  = plates + gears

show "Plates" plates
show "Gears" gears
show "Together" total
```

`let` means "let this name stand for this formula". It is worked out again every tick, so `total` always matches the chest, just as a combinator's output follows its input.

Names make programs easy to read. Compare `chest[#iron-plate] + chest[#iron-gear-wheel] > 500` with `total > 500`.

You can use a name on a line above the one that defines it. Remember: line order doesn't matter.

### 5. Numbers you set once

**Vanilla:** a constant combinator holds a number you set by hand, like "keep 400 plates".

**Ratio:** a `const` holds a number you set by hand:

```ratio
input chest = red_in

const target = 400
let plates   = chest[#iron-plate]

show "Plates" plates
show "Still to make" target - plates
```

Put your `const` lines at the top. When you want 600 plates instead of 400, you change one number and press **Apply**, the way you'd retype the value in a constant combinator.

---

## Part 2: Outputs

### 6. Conditions: the decider's top half

**Vanilla:** the top of a decider holds a condition, such as "coal < 100". The answer is yes or no.

**Ratio:** you write the same comparison:

```ratio
input chest = red_in
let low = chest[#coal] < 100
show "Coal is low" low
```

`low` is now **true** or **false**, the yes or no of the decider. The comparisons are the ones you know from the decider, typed out:

| Decider | Ratio |
| --- | --- |
| = | `==` (two equals signs) |
| ≠ | `!=` |
| < , ≤ | `<` , `<=` |
| > , ≥ | `>` , `>=` |

**Several conditions.** A 2.0 decider can stack conditions with AND and OR. Ratio uses the words `and`, `or` and `not`:

```ratio
input chest = red_in

let no_coal    = chest[#coal] == 0
let low_plates = chest[#iron-plate] < 100

show "Both"       no_coal and low_plates     -- AND in the decider
show "Either"     no_coal or low_plates      -- OR
show "Has coal"   not no_coal                -- the opposite
show "In between" 100 <= chest[#iron-plate] < 500
```

The last line checks a range in one go, which a decider needs two conditions for.

### 7. Outputs: the decider's bottom half

**Vanilla:** the bottom of a decider says what to send when the condition is true: a signal with **1**, or a signal with its **input count**.

**Ratio:** `out` sends a signal, and `when` gives the condition:

```ratio
input chest = red_in

out #A = 1 when chest[#coal] < 100                    -- output A = 1
out #coal = chest[#coal] when chest[#coal] < 100      -- output coal, input count
```

Read the first line aloud: "out signal A equals 1, when coal is below 100". It's exactly one decider.

**Your first useful build.** An inserter loads coal into a chest. Wire the chest to the Ratio combinator's input (red), and the combinator's output to the inserter. Set the inserter to **Enable/disable** with the condition **A > 0**.

```ratio
input chest = red_in

const keep = 200

out #A = 1 when chest[#coal] < keep
show "Coal" chest[#coal]
```

The inserter runs until the chest has 200 coal, then stops.

A few rules, all the same as vanilla:

- **Nothing is sent unless a line sends it.** When no `when` is true, the output is empty, like a decider whose condition is false.
- **Several `out` lines add up**, like several combinators on one wire. Two lines both sending A = 1 give A = 2.
- **Wires carry whole numbers.** Ratio drops any fraction when it sends: 2.7 goes out as 2.

**`when` on a group of lines.** If several lines share one condition, write it once, end it with a `:`, and indent the lines under it with spaces:

```ratio
input chest = red_in

when chest[#coal] < 100:
    out #A = 1
    show "Loading coal"
```

### 8. Maths: the arithmetic combinator

**Vanilla:** an arithmetic combinator does one sum, such as "plates × 2 → output B".

**Ratio:** you write the sum. One line can do what takes a chain of arithmetic combinators:

```ratio
input chest = red_in

let plates = chest[#iron-plate]

out #B = plates * 2               -- × 2
out #C = (plates + 50) / 4        -- + 50, then ÷ 4
out #D = plates % 100             -- the remainder, like the % in the combinator
```

`*` multiplies, `/` divides, `+` and `-` add and subtract. Brackets work as in school maths: the inside first.

Two differences from the arithmetic combinator, both in your favour:

- **Ratio keeps fractions while it works.** `7 / 2` is 3.5 inside the program. It only becomes a whole number (3) when it goes out on a wire. A chain of vanilla combinators drops the fraction at every step.
- **Dividing by zero gives 0**, as in vanilla, but the combinator also turns its status to **Warning** so you notice.

### 9. Red and green outputs

**Vanilla:** a combinator's output goes onto whichever wires you connect to its output end.

**Ratio:** `out` sends on both wires too. Add `red` or `green` to send on one only. This lets one combinator drive two separate things:

```ratio
input chest = red_in

out red   #A = 1 when chest[#coal] < 100        -- red wire: the coal inserter
out green #B = 1 when chest[#iron-plate] < 100  -- green wire: the plate inserter
```

Connect the red output wire to one inserter and the green to the other. In vanilla this takes two deciders.

### 10. Choosing a number

**Vanilla:** to send 80 when ore is low and 50 otherwise, you build two deciders and add their outputs.

**Ratio:** `if ... then ... else` picks one of two values:

```ratio
input c = red_in

out #P = if c[#iron-ore] < 10k then 80 else 50
```

`10k` means 10,000. You can also write `1.5M` for a million and a half.

The difference between `if` and `when` matters:

- `when` decides **whether** a line sends anything.
- `if` decides **what** it sends. The line always sends one of the two numbers.

You can chain them:

```ratio
input c = red_in

let stock = c[#iron-plate]
out #P = if stock < 1k then 80
         else if stock < 5k then 50
         else 20
```

This is how you'd set a train stop's priority from its stock, with one line instead of three deciders. The [Station priority by need](scenarios/station-priority-by-need.md) guide builds it for a row of unloading stations.

---

## Part 3: Whole wires at once

### 11. Bundles: the Each signal

**Vanilla:** the **Each** signal makes a combinator work on every signal on the wire, one by one. "Each × 2 → Each" doubles everything.

**Ratio:** a wire's name on its own means everything on it. We call that a **bundle**: a list of signals and their counts, exactly what a wire carries. Maths on a bundle works on every signal, like Each:

```ratio
input chest = red_in
out chest * 2                     -- Each × 2 → Each
```

**A constant combinator with many signals** is a bundle you write in curly brackets:

```ratio
const target = {#iron-plate: 400, #copper-plate: 400, #iron-gear-wheel: 200}
out target
```

Two bundles combine signal by signal, like two wires joined:

```ratio
input chest = red_in

const target = {#iron-plate: 400, #copper-plate: 400, #iron-gear-wheel: 200}

out target - chest                -- what each item is short of its target
```

In vanilla, you'd do this by putting the chest through an arithmetic combinator set to "Each × -1" and joining its output to the constant combinator. Here it's one minus sign.

### 12. Filtering: Each in a decider

**Vanilla:** a decider set to "Each > 0, output Each, input count" passes on only the signals above 0.

**Ratio:** `where` keeps the signals that pass a test:

```ratio
input chest = red_in

const target = {#iron-plate: 400, #copper-plate: 400, #iron-gear-wheel: 200}

let short = target - chest where it > 0
out short
```

Inside a `where`, **`it`** means "this signal's count", the way Each stands for each signal in turn. So `where it > 0` is "Each > 0".

That one line is the classic build: constant combinator, minus the chest, filtered to what's missing. Wire the output to an assembler set to **Set recipe**, or to a requester chest, and it asks only for what's short.

**`sig`** means "this signal" itself, so you can filter by name or kind:

```ratio
input chest = red_in

let plates = chest where sig == #iron-plate or sig == #copper-plate
let fluids = chest where sig.kind == fluid
out red plates
out green fluids
```

**Changing every value** uses `each`. It's "output Each = 1" in a decider:

```ratio
input chest = red_in
out chest each 1                  -- every signal present becomes 1
```

### 13. Totals: Each into one signal

**Vanilla:** an arithmetic combinator set to "Each + 0 → S" adds every signal into one total on S.

**Ratio:** `sum` does that:

```ratio
input chest = red_in

show "Items in the chest" sum(chest)
show "Kinds of item"      count(chest)
show "Biggest stack"      max(chest)

out #S = sum(chest)
```

| Ratio | Gives | Vanilla equivalent |
| --- | --- | --- |
| `sum(b)` | all the counts added together | arithmetic: Each + 0 → one signal |
| `count(b)` | how many different signals there are | selector: Count inputs |
| `max(b)`, `min(b)` | the largest or smallest count | selector: Select input, max or min |
| `avg(b)` | the average count | two combinators and a division |
| `any(b)` | true if any count isn't 0 | decider: Anything ≠ 0 |
| `all(b)` | true if every count isn't 0 | decider: Everything ≠ 0 |

Combined with `where`:

```ratio
input chest = red_in
const target = {#iron-plate: 400, #copper-plate: 400, #iron-gear-wheel: 200}

let short = target - chest where it > 0

show "Items missing" count(short)
warn "Something is missing" when any(short)
```

### 14. Picking: the selector combinator

**Vanilla:** the selector combinator in **Select input** mode picks the signal with the highest (or lowest) count.

**Ratio:** `argmax` picks the signal with the highest count, and `argmin` the lowest. You get the signal itself, not its count:

```ratio
input chest = red_in
const target = {#iron-plate: 400, #copper-plate: 400, #iron-gear-wheel: 200}

let short  = target - chest where it > 0
let urgent = argmax(short)                  -- the item furthest below target

out {urgent: 1} when urgent != none
show "Most needed" urgent
```

- `{urgent: 1}` is a small bundle: "whatever signal `urgent` is, with a count of 1". Send it to an assembler on **Set recipe**, and it makes the item that's most short.
- `none` means "no signal": it's what `argmax` gives when nothing is short.

The [One-assembler mall](scenarios/one-assembler-mall.md) guide builds this: one assembler that always makes whichever mall item is furthest below its target.

`top(b, 3)` keeps the three largest, like a selector's index, but all three at once.

### 15. Quality

**Vanilla:** each quality of an item is its own signal. A selector can filter by quality.

**Ratio:** you write a quality after `@`, and the five tiers are words: `normal`, `uncommon`, `rare`, `epic`, `legendary`. They compare in order, so `>= epic` means epic or legendary:

```ratio
input chest = red_in

let good = chest where sig.quality >= epic
show "Epic or better" sum(good)
show "Legendary cable" chest[#copper-cable@legendary]
```

`by` adds up signals that belong together. `by sig.base` adds every quality of each item into one count, and `by sig.quality` totals each tier:

```ratio
input chest = red_in

let per_item = chest by sig.base        -- all qualities of each item, added up
let per_tier = chest by sig.quality     -- how many items at each tier

show "Iron plates, any quality" per_item[#iron-plate]
show "Rare items"               per_tier[#quality:rare]
```

In vanilla, `by sig.base` alone takes a combinator per quality tier. The [Quality sorter](scenarios/quality-sorter.md) guide uses these to keep each quality of an upcycled item up to a cap.

---

## Part 4: Advanced

### 16. Memory: the looped decider

**Vanilla:** to make a combinator remember, you loop its output back into its own input. The classic memory cell is a decider wired to itself, holding a value after the input goes away. It's tricky to get right and easy to break.

**Ratio:** `mem` makes a box that keeps its value from tick to tick, and is saved with your game:

```ratio
input chest = red_in

mem highest = 0
highest := max(highest, chest[#iron-plate])

show "Most plates ever" highest
```

- `mem highest = 0` makes the box and puts 0 in it to start.
- `highest := ...` puts a new value in. Read `:=` as "becomes".
- Each tick, `highest` becomes whichever is bigger: what it already holds, or the plates now.

**Counting** uses `+=`, "add to the box":

```ratio
input stop = red_in

mem trains = 0
trains += 1 when rose(stop[#T] > 0)

show "Trains so far" trains
```

Wire a train stop with **Read stopped train** on, which puts T on the wire while a train is there. `rose` is the next lesson. The [Belt throughput meter](scenarios/belt-throughput-meter.md) guide counts this way, to measure items per minute on a belt.

One thing to know: reading a `mem` gives the value **from the last tick**, just as a looped vanilla cell sees its own output a tick late. That rarely matters. The [manual](manual.md#11-state) shows how to avoid the extra tick when it does.

### 17. Edges: noticing a change

**Vanilla:** an "edge detector" sends a one-tick pulse when a signal switches on. You build it from an arithmetic combinator that delays the signal by a tick, and a second one that subtracts.

**Ratio:** one word for each edge:

| Ratio | True for one tick when |
| --- | --- |
| `rose(x)` | `x` turns true: switched on, arrived, started |
| `fell(x)` | `x` turns false: switched off, left, stopped |
| `changed(x)` | `x` is different from the last tick |

```ratio
input stop = red_in

let docked = stop[#T] > 0

out #A = 1 when rose(docked)       -- a one-tick pulse when a train arrives
out #L = 1 when fell(docked)       -- and when it leaves
```

Two more that you'd otherwise build from a delay combinator:

- `prev(x)` is `x` as it was last tick.
- `delta(x)` is how much `x` changed since last tick, so `delta(chest[#coal]) > 0` means coal is arriving.

### 18. Timers: no more clock circuits

**Vanilla:** a clock is a decider looped on itself, counting up and resetting. A timer ("has this been true for 30 seconds?") is a clock that resets when the condition breaks. Both take careful wiring.

**Ratio:** time is built in. Write it with a unit: `30s`, `5min`, `1h`, or `20t` for ticks.

| Ratio | Gives |
| --- | --- |
| `pulse(10s)` | true for one tick every 10 seconds: a clock |
| `held(x, 30s)` | true once `x` has been true for 30 seconds without a break |
| `since(x)` | how long ago `x` was last true |

```ratio
input tank = red_in

let low = tank[#fluid:water] < 5k

out #P = 1 when pulse(10min)                     -- a pulse every 10 minutes
warn "Water low for 30 s" when held(low, 30s)    -- not a blip: a real problem
show "Since the tank was full, s" since(not low) in s
```

A time is not a plain number, so you can't send `since(...)` on a wire as it is: 30 seconds and 30 ticks are very different. Add `in` and the unit you want: `in s`, `in min`, `in t`. Ratio makes you pick, so you're never off by a factor of 60.

`held` is the cure for flicker. In vanilla, a tank hovering around 5,000 turns a pump on and off every few ticks. `held(low, 30s)` waits until the tank has stayed low. The [Logistics stock alarms](scenarios/logistics-stock-alarms.md) guide uses it so a stock that dips for a moment doesn't sound an alarm.

### 19. The latch

**Vanilla:** the SR latch is the most-asked-about circuit in Factorio. Backup steam is the classic use: start the boilers when the accumulators drop below 20%, keep them on until 80%. It's a decider looped to itself, with a condition carefully built so that it "sticks".

**Ratio:** one line:

```ratio
input acc = red_in                  -- an accumulator, reading its charge as A

let charge = acc[#A]               -- see Appendix B for other buildings' signals
let steam  = latch(on: charge < 20, off: charge > 80)

out #S = 1 when steam
show "Charge %" charge
show "Steam on" steam
```

`latch` turns on when the `on:` condition is true, turns off when the `off:` condition is true, and in between stays as it was. That's the whole SR latch. Wire the output to a pump or an inserter feeding the boilers, set to **S > 0**.

To see it built, follow the [Backup steam](scenarios/backup-steam.md) guide: the same latch, wired to the boilers' fuel, with screenshots.

### 20. Warnings

**Vanilla:** to warn yourself, you wire a programmable speaker with an alert, or a lamp.

**Ratio:** `warn` writes a message in the editor and puts a yellow warning icon on the combinator, visible in alt-mode:

```ratio
input chest = red_in

warn "Out of coal"           when chest[#coal] == 0
warn "Plates low for 1 min"  when held(chest[#iron-plate] < 100, 1min)
```

The text in quotes is just a label. Use the words you'd want to read when you walk past.

To be warned on another planet too, tick **Game alerts** in the editor: the [Remote alarms](scenarios/remote-alarms.md) guide shows how.

### 21. Things vanilla can't see

Some numbers aren't on any wire in vanilla. Ratio can read them directly, without changing anything in the game.

**The logistic network.** `logistics.contents` is everything in the storage and provider chests of the network the combinator stands in, with no wire at all:

```ratio
let cable = logistics.contents[#copper-cable@legendary]

show "Legendary cable in the network" cable
warn "Not in a logistic network" when not logistics.exists
```

A roboport wired to the combinator gives the same numbers more cheaply. This is for places where no roboport is nearby. The [Minimum stock](scenarios/minimum-stock.md) guide uses it to run a factory only while the network is short of what it makes.

**Game data.** Ratio knows recipes, stack sizes and machine speeds. `sig.stack` is a signal's stack size, so this turns a chest's items into the number of slots they fill:

```ratio
input chest = red_in
show "Slots used" sum(chest each ceil(it / sig.stack))
```

`ceil` rounds up, because 3 iron plates still fill a whole slot.

The [manual](manual.md#16-game-data) lists everything else: production statistics, trains, rocket silos and space platforms.

---

## When it goes wrong

Ratio checks your program when you press **Apply**. If something's wrong, it says which line and what it expected, and the combinator keeps running its last good program.

The usual mistakes:

| Message or symptom | What's wrong |
| --- | --- |
| A name with a dash, `iron-plates`, is read as a sum | Names can't contain `-`. Use `iron_plates`. |
| `iron-plate` isn't found | Signals need a `#` in front: `#iron-plate`. |
| `held(x, 30)` is an error | A time needs a unit: `held(x, 30s)`. |
| `out #A = since(x)` is an error | A time must be converted to send it: `since(x) in s`. |
| A name is "taken" | Some words, like `count` or `out`, belong to Ratio. Pick another name. |
| An output is always 0 | Check the wiring first: is the wire on the input end, and is it the colour your `input` line names? |
| A value is 0 that shouldn't be | A signal that isn't on the wire reads as 0. Check the spelling in the signal picker. |

The editor's side panel shows the live value of every `let`, `mem` and `show` line. When a program misbehaves, add a `show` for anything you're unsure about and watch it.

---

## Cheat sheet: vanilla to Ratio

| Vanilla | Ratio |
| --- | --- |
| Red wire into the input | `red_in` |
| Remembering what a wire is | `input chest = red_in` |
| Pick a signal in a slot | `red_in[#iron-plate]` or `chest[#iron-plate]` |
| Constant combinator, one value | `const keep = 400` |
| Constant combinator, many values | `const target = {#iron-plate: 400, #coal: 50}` |
| Decider condition | `chest[#coal] < 100` |
| Decider: AND / OR | `and` / `or` |
| Decider: output A = 1 | `out #A = 1 when ...` |
| Decider: output input count | `out #coal = chest[#coal] when ...` |
| Arithmetic combinator | `out #B = x * 2` |
| Each × 2 → Each | `out chest * 2` |
| Each > 0, output Each | `chest where it > 0` |
| Each + 0 → S | `out #S = sum(chest)` |
| Selector: Count inputs | `count(chest)` |
| Selector: Select input, max | `argmax(chest)` |
| Two deciders to choose a value | `if ... then ... else` |
| Output on red only | `out red ...` |
| Memory cell | `mem x = 0` with `x := ...` |
| Counter | `mem n = 0` with `n += 1 when ...` |
| Edge detector | `rose(x)`, `fell(x)` |
| Clock | `pulse(10s)` |
| Delay or debounce | `held(x, 5s)` |
| SR latch | `latch(on: ..., off: ...)` |
| Lamp or speaker alert | `warn "..." when ...` |
| Hovering over a wire | `show "..." x` |

---

## Where next

- **The script library.** The editor's **Load script…** button has ready-made programs for latches, clocks, counters, top-ups and more. Load one, read it, and change the `const` lines at the top.
- **The [scenario guides](scenarios/README.md)** take one real build each, such as stock alarms, stuck trains or a biter farm, from wiring to finished program.
- **The [manual](manual.md)** covers every part of the language, one topic at a time.
- **The appendices** are for looking things up:
  - [Appendix A: Signal names](appendix-a-signal-names.md): the `#` name of every item and fluid.
  - [Appendix B: What buildings send on a wire](appendix-b-wire-signals.md): the signals buildings use by default, such as an accumulator's charge on `A` or a train stop's train on `T`.
  - [Appendix C: Virtual signals](appendix-c-virtual-signals.md): colours, check marks, arrows and symbols.
  - [Appendix D: Recipe names](appendix-d-recipe-names.md): recipes whose names differ from their items, such as foundry casting.
  - [Appendix E: Space locations, asteroid chunks and qualities](appendix-e-locations-and-qualities.md).
