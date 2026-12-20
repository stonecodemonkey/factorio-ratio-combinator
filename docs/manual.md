# Ratio language manual

This manual teaches the Ratio language by example, one construct at a time. It is for players who have used vanilla combinators and want to write their own programs. The [README](../README.md) covers installing the mod and using the editor. The [specification](ratio-spec.md) holds the full grammar and the design reasoning. If you know fCPU, [Ratio for fCPU users](fcpu-users.md) maps its idioms onto Ratio.

Every example here compiles. You can paste any of them into a Ratio combinator's editor and press **Apply**.

## Contents

1. [How a program runs](#1-how-a-program-runs)
2. [Writing a program](#2-writing-a-program)
3. [Values](#3-values)
4. [Inputs](#4-inputs)
5. [Names: const, let and mem](#5-names-const-let-and-mem)
6. [Operators](#6-operators)
7. [Bundles](#7-bundles)
8. [Outputs](#8-outputs)
9. [Conditions: when and if](#9-conditions-when-and-if)
10. [Messages: show, alert and warn](#10-messages-show-alert-and-warn)
11. [State](#11-state)
12. [Time](#12-time)
13. [Sampled blocks: every](#13-sampled-blocks-every)
14. [Functions](#14-functions)
15. [Signals and quality](#15-signals-and-quality)
16. [Game data](#16-game-data)
17. [Space Age](#17-space-age)
18. [Cost, errors and limits](#18-cost-errors-and-limits)
19. [Quick reference](#19-quick-reference)

---

## 1. How a program runs

A Ratio combinator runs its whole program once every tick, 60 times a second. Each run has three steps:

1. **Read.** It takes a snapshot of both input wires as they were at the end of the last tick, along with its own saved state.
2. **Work out.** It evaluates every line against that snapshot.
3. **Write.** It sends its outputs and saves its new state, all at once.

Two rules follow from this, and they're the most important things to know about Ratio.

**Line order doesn't matter.** Every line sees the same snapshot, and no line can see another line's result from the same tick. Here, `a` and `b` swap on every tick, because both updates read the old values:

```ratio
mem a = 1
mem b = 2
a := b
b := a
out #A = a
out #B = b
```

In an ordinary programming language, both would end up as 2. In Ratio, as in a circuit, they swap.

**The delay is exactly one tick, as in vanilla.** A change on the input wire shows on the output one tick later, the same as for an arithmetic or decider combinator. You can mix Ratio and vanilla combinators freely, and the timing still lines up.

**It needs no power.** A Ratio combinator runs whether or not it's on a pole, so a brownout never stops your logic. A billboard needs power for its screen: without it the screen goes dark, but its program keeps running and the screen comes back with the power.

---

## 2. Writing a program

A program is a list of lines. Each line declares a name or does something.

```ratio
-- Two dashes start a comment, which runs to the end of the line.
input chest = red_in      -- comments can follow code too

let plates = chest[#iron-plate]
out #A = plates
```

**Long lines** can be split in two ways. Inside brackets `( )`, `[ ]` or `{ }`, new lines are ignored. A line that starts with `where`, `each`, `by`, `and`, `or`, `then` or `else` continues the line above it:

```ratio
input chest = red_in

const target = {#iron-plate: 400,
                #copper-plate: 400,
                #iron-gear-wheel: 200}

let short = target - chest
    where it > 0
```

**Indentation** matters only inside `when` and `every` blocks ([section 9](#9-conditions-when-and-if) and [section 13](#13-sampled-blocks-every)). Use spaces, not tabs.

**Names** are made of letters, digits and `_`, and start with a letter or `_`. They can't contain `-`, so `a-b` always means a minus b. A name can't be a reserved word (such as `out` or `when`), and it can't be the name of a built-in function (such as `count` or `level`). The editor tells you when you've picked one that's taken.

---

## 3. Values

You never write a type. Ratio works out each value's type, and an impossible combination is an error when you press **Apply**, not a surprise in your factory.

### Numbers

```ratio
let a = 42
let b = 0.75           -- fractions are fine: 0.75 machines, 25% of a target
let c = 4k             -- 4,000
let d = 1.5M           -- 1,500,000 (G is a billion)
let e = 25_000         -- underscores are only for readability
out #A = a + b + c + d + e
```

Ratio calculates with decimals. A value is rounded to a whole number only when it's sent on a wire ([section 8](#8-outputs)).

### Durations

A duration is a length of time. Write the number and the unit with no space: `t` (ticks), `s`, `min` or `h`.

```ratio
let wait  = 5s
let cycle = 2min
let short = 30t        -- 30 ticks, half a second
out #T = wait + cycle + short in s
```

Durations and plain numbers are separate types, so `held(x, 5)` is an error: 5 what? Write `held(x, 5s)`.

### Rates

A rate is an amount per unit of time: `30/s`, `4k/min`, `0.5/t`, `100/h`.

```ratio
let belt   = 15/s                 -- a yellow belt
let needed = 1200/min
let spare  = belt - needed        -- rates subtract from rates
out #R = spare in /min            -- 900 - 1,200 = -300 per minute
```

Rates and durations combine the way you'd expect:

| Expression | Gives | Example |
| --- | --- | --- |
| rate × duration | number | `15/s * 1min` is 900 |
| number / duration | rate | `900 / 1min` is 15/s |
| number / rate | duration | `900 / 15/s` is 1min |
| rate × number | rate | `15/s * 2` is 30/s |
| number + rate | **error** | adding a count to a speed is a mistake |

**Converting with `in`.** Wires carry plain whole numbers, so a rate or duration must be turned into a number before you send or show it. `in` does that conversion, in whichever unit you name:

```ratio
let belt = 15/s
let wait = 90s
out #R = belt in /min      -- 900
out #W = wait in min       -- 1.5, sent as 1
show "Wait, seconds" wait in s
```

### Booleans

`true` and `false`, usually made by a comparison such as `x > 5`. When you send one or do arithmetic with it, `true` counts as 1 and `false` as 0, like a decider's "output 1".

```ratio
input c = red_in
let full = c[#iron-plate] >= 1k
out #F = full                       -- 1 or nothing
out #N = (c[#coal] > 0) + full      -- 0, 1 or 2
```

### Signals

A signal is written with `#` and its game name, the name you see in the signal picker:

```ratio
input c = red_in
let a = c[#iron-plate]            -- an item
let b = c[#fluid:water]           -- a fluid, with its kind written out
let d = c[#A]                     -- one letter or digit: the virtual signal A
let e = c[#iron-plate@rare]       -- an item at a quality
out #S = a + b + d + e
```

If a name could mean more than one kind, Ratio looks for an item first, then a fluid, a virtual signal, a recipe, an entity, a space location and an asteroid chunk. Add a kind to pick a later one: `#recipe:iron-gear-wheel`, `#entity:assembling-machine-2`, `#location:fulgora`. The kinds are `item`, `fluid`, `virtual`, `recipe`, `entity`, `location`, `asteroid` and `quality`.

**The editor's signal picker** (the button next to **Load script…**) adds the signal you pick to the end of your program, ready to cut and paste where you need it.

A signal is also a value you can store and compare. `none` means no signal:

```ratio
input c = red_in
let most = argmax(c)              -- the signal with the highest count
out {most: 1} when most != none
```

### Qualities

The five tiers are written as plain words: `normal`, `uncommon`, `rare`, `epic` and `legendary`. They compare in tier order:

```ratio
input c = red_in
let good = c where sig.quality >= epic     -- only epic and legendary entries
out good
```

### Bundles

A bundle is a set of signals with values: exactly what a wire carries. It's Ratio's only collection, and [section 7](#7-bundles) covers it in full.

```ratio
const target = {#iron-plate: 400, #copper-plate: 200}
out target
```

### Recipes and machines

`recipe(...)` and `machine(...)` give you read-only records of game data. [Section 16](#16-game-data) covers them.

---

## 4. Inputs

A Ratio combinator has one input end with a red and a green wire, like an arithmetic combinator. There are three ways to read it:

| Name | Reads |
| --- | --- |
| `red_in` | the red wire only |
| `green_in` | the green wire only |
| `both_in` | red and green added together, like a vanilla combinator |

You can use these names directly, but giving them your own names with `input` makes a program easier to read, and the names appear in the editor's live values:

```ratio
input chest  = red_in      -- the warehouse, read contents
input demand = green_in    -- what the stations are asking for

out demand - chest where it > 0
```

Reading a signal that isn't on the wire gives 0, never an error.

---

## 5. Names: const, let and mem

There are three ways to give a value a name.

| Keyword | What it is | When it's worked out |
| --- | --- | --- |
| `const` | a fixed value | once, when you press **Apply** |
| `let` | a formula | every tick |
| `mem` | a saved value that you update | kept from tick to tick, and saved with the game |

```ratio
input chest = red_in

const target = 400                    -- fixed: change it in the editor
let plates   = chest[#iron-plate]     -- recomputed every tick
mem peak     = 0                      -- remembered between ticks

peak := max(peak, plates)

out #S = target - plates when plates < target
show "Highest seen" peak
```

- **`const`** values must be known when you press **Apply**. They can contain numbers, signals, other consts and game data such as `recipe(...)`, but not input wires.
- **`let`** formulas can use each other in any order. Ratio sorts them out, as long as no formula depends on itself.
- **`mem`** cells start at the value you give, and change only through `:=`, `+=` and `-=` ([section 11](#11-state)).

Every name is declared once, and a name can be used on a line above its declaration.

---

## 6. Operators

### Arithmetic

```ratio
input c = red_in
let x = c[#A]
out #B = x + 2 * 3          -- * and / before + and -: x + 6
out #C = (x + 2) * 3
out #D = 2 ^ 10             -- power: 1024
out #E = x % 60             -- remainder
out #F = -x                 -- negation
out #G = 7 / 2              -- 3.5, sent as 3
```

**Dividing by zero gives 0**, the same as vanilla, and sets the combinator's status to **Warning** so you can find out. Ratio never crashes on bad values.

### Comparisons

`==`, `!=`, `<`, `<=`, `>` and `>=`. Comparisons can be chained, so `0 < x < 10` means x is between 0 and 10:

```ratio
input c = red_in
let x = c[#A]
out #M = 1 when 100 <= x < 500
out #E = 1 when x == 0
```

### And, or, not

```ratio
input c = red_in
let empty = c[#coal] == 0
let low   = c[#iron-plate] < 100
out #A = 1 when empty or low
out #B = 1 when not empty and low
```

Ratio always works out both sides of `and` and `or`. Time functions such as `rose` ([section 12](#12-time)) therefore keep their history even on the side that doesn't decide the answer.

### Choosing a value: if

`if ... then ... else` chooses between two values. Both branches must give the same type:

```ratio
input c = red_in
let stock = c[#iron-plate]
let priority = if stock < 1k then 80
               else if stock < 5k then 50
               else 20
out #P = priority
```

### Precedence

From loosest to tightest. When in doubt, add brackets.

| Binds | Operators |
| --- | --- |
| loosest | `where`, `each`, `by` |
| | `if … then … else` |
| | `or` |
| | `and` |
| | `not` |
| | `==` `!=` `<` `<=` `>` `>=` |
| | `in` (unit conversion) |
| | `+` `-` |
| | `*` `/` `%` |
| | unary `-` |
| | `^` |
| tightest | `b[#signal]`, `x.field` |

So `target - chest where it > 0` means `(target - chest) where (it > 0)`, and `-x ^ 2` means `-(x ^ 2)`.

---

## 7. Bundles

A bundle is a wire's worth of signals. Most of Ratio's power comes from working on whole bundles at once.

### Writing a bundle

```ratio
const empty  = {}
const target = {#iron-plate: 400, #copper-plate: 200}

input c = red_in
let best = argmax(c)
out {best: 1} when best != none      -- a key can be a signal chosen while the program runs
out target
```

A signal with the value 0 isn't in a bundle at all, exactly as on a wire.

### Reading one signal

`b[#signal]` reads one value, and gives 0 if the signal isn't there:

```ratio
input chest = red_in
out #A = chest[#iron-plate]
```

### Maths on whole bundles

Arithmetic between two bundles works signal by signal, over every signal in either one. Arithmetic with a single number applies it to every signal:

```ratio
input a = red_in
input b = green_in

out red   a + b       -- {#coal: 3} + {#coal: 1, #stone: 2} is {#coal: 4, #stone: 2}
out green a * 2       -- every signal doubled
```

The one exception is **division between bundles** (`a / b` and `a % b`). It only covers signals that are in both, so dividing contents by targets ignores the items that have no target, instead of dividing by zero:

```ratio
input chest = red_in
const target = {#iron-plate: 400, #copper-plate: 400}
let fill = chest / target       -- 0 to 1 for the two plates; other items dropped
show "Iron fill" fill[#iron-plate]
```

**Comparisons on bundles** give a bundle of 1s and 0s, one entry for each signal: `chest < 100` marks the low items.

### Filter: where

`b where condition` keeps the entries for which the condition is true. Inside the condition, `it` is the entry's value and `sig` is its signal:

```ratio
input chest = red_in
const target = {#iron-plate: 400, #iron-gear-wheel: 200}

let short   = target - chest where it > 0      -- only what is missing
let plates  = chest where sig == #iron-plate or sig == #copper-plate
let fluids  = chest where sig.kind == fluid
out short
```

### Map: each

`b each expression` replaces every value. `it` and `sig` work as in `where`:

```ratio
input chest = red_in
let flags = chest each 1                       -- every signal present becomes 1
let slots = chest each ceil(it / sig.stack)    -- items to stacks
out red flags
out green slots
```

### Group: by

`b by key` re-labels every entry with a new signal and adds up entries that land on the same one. The usual keys are `sig.base`, which drops quality, and `sig.quality`, which totals each tier:

```ratio
input chest = red_in
let per_item = chest by sig.base        -- all qualities of each item added together
let per_tier = chest by sig.quality     -- {#quality:normal: 900, #quality:rare: 40, ...}
show "Rare items" per_tier[#quality:rare]
out per_item
```

You can chain `where`, `each` and `by` in one expression:

```ratio
input chest = red_in
out chest where sig.quality >= rare by sig.base each 1
```

### Totals and picks

| Function | Gives |
| --- | --- |
| `sum(b)` | the total of all values |
| `count(b)` | how many signals are present |
| `avg(b)` | the average of the values present |
| `min(b)`, `max(b)` | the smallest or largest value |
| `argmin(b)`, `argmax(b)` | the signal with the smallest or largest value, or `none` |
| `top(b, k)`, `bottom(b, k)` | the k entries with the largest or smallest values, as a bundle |
| `any(b)` | true if any value is non-zero |
| `all(b)` | true if every value is non-zero, which includes an empty bundle |

```ratio
input chest = red_in
const target = {#inserter: 200, #fast-inserter: 100, #transport-belt: 400}

let need = (target - chest where it > 0) / target   -- 0 to 1: how short each item is

show "Kinds short" count(need)
show "Items in chest" sum(chest)
out red {argmax(need): 1} when count(need) > 0       -- the most urgent one
out green top(need, 2) each 1                        -- the two most urgent
warn "Something is missing" when any(chest < 10)
```

When two signals tie, `argmax`, `argmin`, `top` and `bottom` pick the one that comes first in the game's signal order, so the result is always the same.

---

## 8. Outputs

`out` sends values to the output end. With no colour it sends on both wires. `out red` or `out green` picks one:

```ratio
input c = red_in
out #A = 1                       -- one signal, on both wires
out red c                        -- a whole bundle, on red only
out green #B = c[#coal] * 2      -- one signal, on green only
```

- **Several `out` lines add up**, exactly as several combinators on one wire do. Two lines that both send `#A = 1` give `#A = 2`.
- **Nothing is sent unless a line sends it.** When no `out` line is active, the output is empty, like a decider whose condition is false.
- **Wire values are whole numbers.** Ratio rounds toward zero when it sends, so 2.7 becomes 2 and -2.7 becomes -2. Values beyond the wire's range wrap the same way vanilla's do.
- **Rates and durations must be converted** with `in` first, so you always choose the unit (section 3).

---

## 9. Conditions: when and if

### On one line

Add `when` to the end of an `out`, `show`, `alert`, `warn` or update line, and that line only acts while the condition is true:

```ratio
input c = red_in
out #L = 1 when c[#fluid:water] < 5k
show "Coal low" c[#coal] when c[#coal] < 100
```

### On a block

`when condition:` followed by indented lines applies the condition to all of them. Blocks can be nested:

```ratio
input c = red_in
let docked = c[#T] > 0

when docked:
    out #G = 1
    show "Cargo" sum(c)
    when c[#iron-ore] > 0:
        out #I = 1
```

### Choosing a value

`when` decides whether a line acts. `if … then … else` ([section 6](#6-operators)) chooses between two values. The output of `if` is always sent, with whichever value it chose:

```ratio
input c = red_in
out #P = if c[#iron-ore] < 10k then 80 else 50      -- always sent: 80 or 50
out #Q = 80 when c[#iron-ore] < 10k                 -- sent only while low
```

---

## 10. Messages: show, alert and warn

`show` adds a labelled line to the editor's live values. In alt-mode, the first four `show` lines also appear above the combinator in the world:

```ratio
input c = red_in
show "Iron plates" c[#iron-plate]
show "Belt speed, per min" 15/s in /min
show "Checking the coal"                       -- a label on its own
```

`alert` and `warn` add a message to the editor and set the combinator's status to **Warning**, with a yellow icon above it in alt-mode. The editor shows `alert` lines in red and `warn` lines in yellow; otherwise they behave the same. Both take a condition:

```ratio
input c = red_in
warn "Water low" when c[#fluid:water] < 1k
alert "No coal" when c[#coal] == 0
```

The text in quotes is only a label. Ratio has no text values.

### Values inside the label

Put `{}` in a label for each value, and list the values after it, separated by commas. The line then shows the label with the values filled in, and a signal shows as its icon:

```ratio
input c = red_in
let most = argmax(c)
show "{} is the most: {}" most, c[most]
show "Empty slots: {}" c[#E]
show "{1} {2}, {1} again" most, c[most]
```

- `{1}`, `{2}` pick a value by its position and can use it twice. Use `{}` or numbers in one label, not both.
- Every `{}` needs a value and every value needs a `{}`; the editor says which one is missing.
- To show a real brace in such a label, write `{{` or `}}`.
- A label without `{}` works as before: the label, then its one value.

### On a billboard

A Ratio billboard runs a program like a combinator's and shows all of its messages on its screen: alerts in red and warnings in yellow first, then every `show` line in order. A `show` with only a label is drawn as an orange heading. Rich-text tags in a label are drawn as icons:

```ratio
input c = red_in
show "Iron smelting"
show "[item=iron-plate] Iron plates" c[#iron-plate]
show "[fluid=water] Water" c[#fluid:water]
alert "No water" when c[#fluid:water] == 0
```

With values inside the label, a billboard can list items that change, one row each:

```ratio
input pad = red_in
let items = pad where sig.kind == item
let a1 = argmax(items)
let a2 = argmax(items where sig != a1)
show "Empty slots {}" pad[#E]
show "1. {}  {}" a1, items[a1]
show "2. {}  {}" a2, items[a2]
```

A billboard has no output wires, so a program with `out` gets an error: "A billboard has no output wires. Remove the out line, or use a Ratio combinator to send signals." Everything else, including `mem`, `every` and the game data, works as it does on a combinator. The inputs `red_in`, `green_in` and `both_in` read the wires on the billboard's frame.

The [billboard tutorial](billboards.md) walks through building and programming one. The screen fits 5, 7 or 12 rows, depending on the size. A label that doesn't fit is cut with "…" and its value stays whole. When there are more lines than rows, the last row says "+N more"; warnings and alerts come first, so they are the last to be cut.

### As game alerts

Tick **Game alerts** at the end of the editor's toolbar, and the program's active `alert` and `warn` lines also go to every player's alert bar, on any planet or platform, with a marker on the map. Clicking the alert opens the map at the combinator. It's an alarm you notice wherever you are, with no speakers to set up:

```ratio
input c = red_in
alert "[item=coal] Nauvis: out of coal" when c[#coal] == 0
warn "[item=coal] Nauvis: coal low" when c[#coal] < 1k
```

- **One alert per building.** The game keeps one alert for each building, so the active lines are joined into one message, `alert` lines first: "Nauvis: out of coal · Nauvis: coal low". Its icon is the red alert sign while any `alert` line is active, and the info sign for `warn` lines alone. Item tags such as `[item=coal]` are drawn as icons.
- **Alerts beep, warnings don't.** An `alert` line plays an alarm sound once when it turns on. A line that turns off and back on within 10 seconds doesn't beep again, but a level hovering around its mark is still best handled with hysteresis: see `latch`, or the [logistics stock alarms](scenarios/logistics-stock-alarms.md) guide.
- **It clears by itself.** The alert stays while its lines are active and goes within 10 seconds after they clear.
- **It's a setting of the building, not part of the script.** It takes effect at once, without Apply, and it travels with blueprints, copy and paste, and undo. A billboard's editor has the same checkbox. Off by default, so existing combinators don't change.

---

## 11. State

A `mem` cell keeps its value from tick to tick and is saved with the game. Reading it always gives last tick's value, and every update is applied at the end of the tick.

### Updating: :=, += and -=

```ratio
input c = red_in

mem last_seen = 0
last_seen := c[#A] when c[#A] > 0        -- replace the value

mem total = 0
total += c[#coal]                        -- add to it
total -= c[#stone] when c[#stone] > 0    -- subtract from it

out #L = last_seen
out #T = total
```

The rules keep updates from fighting each other:

- **One `:=` per cell.** A cell has at most one `:=` line in the whole program.
- **Any number of `+=` and `-=`.** Everything that fires in a tick is added up, so their order doesn't matter.
- **No mixing.** A cell uses either `:=` or `+=`/`-=`, never both.
- **A false condition leaves the cell unchanged.**

To reset a counter, which mixes the two, write the whole rule in one `:=` with `if`:

```ratio
input c     = red_in
input reset = green_in

mem n = 0
n := if reset[#R] > 0 then 0
     else n + (if rose(c[#T] > 0) then 1 else 0)
out #C = n
```

### Sending a new value without the extra tick

`out n` sends last tick's value, because that's what reading a `mem` gives. That adds one tick on top of the normal delay. To send the new value straight away, work it out in a `let`, store that, and send the `let`:

```ratio
input c = red_in

mem was = 0
let n = was + (if rose(c[#T] > 0) then 1 else 0)
was := n
out #C = n          -- the count including this tick's arrival
```

The library scripts all do this, so they react exactly as fast as vanilla combinators.

### Kinds of state

A `mem` cell can hold a number, a Boolean, a signal, a quality, a duration, a rate or a bundle. Its starting value sets the type, and `{}` starts an empty bundle:

```ratio
input c = red_in
mem armed = false
mem job   = none
mem seen  = {}

armed := not armed when rose(c[#A] > 0)     -- a toggle
job   := argmax(c) when job == none
seen  := seen + c

out {job: 1} when armed and job != none
```

**Editing keeps state.** When you change a program and press **Apply**, each `mem` cell keeps its value if its name and type are unchanged. Cells you added or changed start again.

---

## 12. Time

Ratio's time functions replace the clocks, edge detectors and memory cells you'd build from vanilla combinators. They measure time in game ticks, so they stay exact even when the game is under load.

### The clock: now and tick

`now` is the time since the game started, as a duration. `tick` is the same value as a plain number of ticks:

```ratio
show "Game time, min" now in min
out #T = tick % 60          -- counts 0 to 59 every second
```

### Last tick: prev and delta

`prev(x)` is x as it was on the last run, and `delta(x)` is how much it changed. On the first run after **Apply**, `prev(x)` is x itself, so nothing looks like a change:

```ratio
input c = red_in
let coal = c[#coal]
out #P = prev(coal)
out #D = delta(coal)        -- positive while the chest fills
```

### Edges: rose, fell and changed

| Function | True on the run where |
| --- | --- |
| `rose(c)` | `c` becomes true |
| `fell(c)` | `c` becomes false |
| `changed(x)` | `x` differs from last run (for a bundle, any entry) |

```ratio
input stop = red_in
let docked = stop[#T] > 0          -- train stop: Read stopped train

mem arrivals = 0
arrivals += 1 when rose(docked)

out #A = 1 when rose(docked)       -- a 1-tick pulse when a train arrives
out #L = 1 when fell(docked)       -- and when it leaves
show "Trains so far" arrivals
show "Cargo changed" changed(stop)
```

### Timers: since, held and pulse

| Function | Gives |
| --- | --- |
| `since(c)` | how long ago `c` was last true; 0 while it's true |
| `held(c, d)` | true once `c` has been true without a break for `d` |
| `pulse(d)` | true for one tick every `d` |

```ratio
input tank = red_in
let low = tank[#fluid:water] < 5k

warn "Water low for 30 s" when held(low, 30s)
show "Since the last refill, s" since(not low) in s
out #P = 1 when pulse(10min)              -- a 1-tick pulse every 10 minutes
```

If `c` has never been true, `since(c)` counts from when the program started. `pulse(d)` fires first at `d` after the program starts.

### Latch

`latch(on: a, off: b)` turns on when `a` is true and off when `b` is true, and otherwise stays as it was. If both are true at once, off wins. It reacts on the same tick: there's no extra delay.

```ratio
input tanks = red_in
let oil = tanks[#fluid:crude-oil]
let pump = latch(on: oil < 50k, off: oil > 200k)
out #P = 1 when pump
```

`latch(a, b)` without the words means the same.

### Trends: rate and smooth

`rate(x, w)` is how fast `x` is changing, averaged over the window `w`. It gives a rate, so convert it with `in` to send it. `smooth(x, w)` is a smoothed copy of `x`: after `w` of a steady change, it has moved about two-thirds of the way. Both work on numbers and on whole bundles:

```ratio
input buffer = red_in
let circuits = buffer[#electronic-circuit]
let trend    = rate(circuits, 1min)
let eta      = circuits / -trend              -- a duration until empty

out #R = trend in /min
out #S = smooth(circuits, 30s)
warn "Circuits run out in under 5 min" when trend < 0/s and eta < 5min
```

### Running totals: integral

`integral(x)` adds up `x` over time. On every run it adds `x` times the seconds since its last run, so the total is the same however often it runs, inside `every` or not:

- **A Rate** gives the amount that passed: `integral(10/s)` reaches 600 after a minute.
- **A Number** gives the number times seconds: an error of 2 held for 10 seconds adds 20.
- **A Bool** counts the seconds it was true: `integral(on)` is how long a machine has run.
- **A Bundle** totals every entry on its own.

`integral(x, lo, hi)` keeps the total between `lo` and `hi`. A controller that's pinned at its limit then doesn't pile up a total it takes minutes to work off. This is the I of a PID controller; with a [function](#your-own-functions-fn) the whole controller is one line:

```ratio
fn pid(err, total, change, kp, ki, kd) = kp * err + ki * total + kd * change

let e = 80 - red_in[#T]                       -- how far below 80 degrees
out #F = clamp(pid(e, integral(e, -500, 500), delta(e), 0.5, 0.01, 0.1), 0, 100)
```

The total starts at 0 when you press Apply, and there's no reset. To start again, apply the script again, or keep your own total in a `mem` cell, which `:=` can set.

### Peaks and lows: max_over, min_over and avg_over

`max_over(x, w)`, `min_over(x, w)` and `avg_over(x, w)` give the largest, smallest and average value of `x` over the last `w`. They catch what `smooth` evens out: the highest power demand of the last hour, or the lowest a buffer fell.

```ratio
input acc = red_in
let charge = acc[#A]                          -- accumulator charge, percent

show "Lowest charge, last hour" min_over(charge, 1h)
show "Average, last 10 min" round(avg_over(charge, 10min))
warn "Charge dipped below 20%" when min_over(charge, 10min) < 20
```

- **One value at a time:** a Number, Duration or Rate, and the answer has the same type. For a Bundle, take one value first, such as `sum(chest)` or `chest[#coal]`.
- **The window** is a constant Duration from `1s` to `1h`.
- **Exact to a sixtieth of the window.** The window moves in steps of `w/60`, so a one-hour window moves a minute at a time, and a value may be remembered up to one step longer than `w`.
- **From the start:** until a whole window has passed since you pressed Apply, they answer from what they have seen so far.
- **Inside `every`** they take one value per sample.

### Where time functions can go

Each time function keeps its own history, separately for every place it's written. Two `rose(x > 5)` calls on different lines keep two identical histories. For that reason they can't go inside the body of a `where`, `each` or `by` clause.

A time function updates its history on every run, even when the condition on its line is false. `out #R = 1 when on and rose(x)` therefore still notices a rise that happened while `on` was false.

---

## 13. Sampled blocks: every

`every d:` runs the indented lines only once every `d`, and holds their results in between. Use it for slow-changing or expensive work:

```ratio
input chest = red_in
const target = {#iron-plate: 400, #copper-plate: 400, #steel-plate: 100}

every 1s:
    let worst = argmin(chest - target)    -- recomputed once a second
    out {worst: 1}                         -- held between samples
    show "Most behind" chest[worst] - target[worst]

out #W = chest[worst]                      -- worst can be read outside the block
```

- **Results are held.** The block's `out`, `show` and `alert` lines are held between samples, and a `let` inside the block keeps its last value for the rest of the program.
- **`mem` updates run only on samples**, so `n += 1` inside `every 1s` counts seconds.
- **The period** is a fixed duration from `2t` to `1h`. Blocks can't be nested, and `let` is the only declaration allowed inside one.
- **Combinators spread their work out.** Each combinator runs its block at its own point within the period. A thousand combinators with `every 1s` don't all run on the same tick.
- **Time functions inside a block see one sample per period**, so `prev` inside `every 1s` means one second ago. `rose`, `fell` and `changed` inside a block can miss short pulses, so the editor warns about them there.

---

## 14. Functions

### Maths

| Function | Gives | Example |
| --- | --- | --- |
| `abs(x)` | the value without its sign | `abs(net)` |
| `sign(x)` | -1, 0 or 1 | `sign(delta(stock))` |
| `min(a, b, ...)`, `max(a, b, ...)` | the smallest or largest | `max(space - incoming, 0)` |
| `clamp(x, lo, hi)` | x kept between lo and hi | `clamp(trains, 0, 3)` |
| `floor(x)`, `ceil(x)` | round down or up | `floor(stock / 4k)` |
| `round(x)` | nearest whole number; halves round away from zero | `round(avg(chest))` |
| `sqrt(x)` | square root; 0 for a negative number | `sqrt(x)` |
| `random(n)` | a whole number from 1 to n | `random(6)` |
| `bit_and`, `bit_or`, `bit_xor` | bitwise AND, OR and XOR on 32-bit integers, like vanilla | `bit_and(flags, 4)` |
| `shift(x, n)` | shift left by n bits, or right for a negative n | `shift(x, -4)` |

```ratio
input c = red_in
let net = c[#A] - c[#B]

out #M = max(net, 0)                     -- never negative
out #T = clamp(floor(c[#iron-ore] / 4k), 0, 3)
out #F = bit_and(c[#F], 4) > 0           -- is bit 3 set?

mem roll = 1
roll := random(6) when pulse(1s)         -- a new die roll each second
out #D = roll
```

**Functions work on bundles too.** Given a bundle, these functions apply to every entry. With a bundle and a number, `min` and `max` apply the number to every entry:

```ratio
input c = red_in
out red   max(c, 0)        -- every negative value becomes 0
out green min(c, 100)      -- every value capped at 100
```

With a single bundle, `min(b)` and `max(b)` give its smallest and largest values ([section 7](#7-bundles)).

### Your own functions: fn

When a script writes the same formula several times, write it once with `fn` and call it like a built-in:

```ratio
fn full(chest, item) = 100 * chest[item] / (item.stack * 48)

show "Iron %"   full(red_in, #iron-plate)
show "Copper %" full(red_in, #copper-plate)
warn "Iron nearly full" when full(red_in, #iron-plate) > 90
```

A longer function is a block: indented `let` lines, then `return` and the value on the last line:

```ratio
fn owed(before, inflow, outflow, share, slack):
    let want = before + inflow * share - outflow
    return clamp(want, -slack, slack)

mem left = 0
left := owed(left, red_in[#A], red_in[#B], 0.5, 100)
out #L = left
```

**A function is a formula.** It works only with what you give it: its parameters, its own `let` lines, `const`s, other functions, and game data such as `item.stack` or `recipe(...)`. It can't read the wires, the program's own `let` and `mem` names, `tick` or `now`, records such as `logistics`, `wagon` or `daylight`, or the `it` and `sig` of a `where` around the call. Pass those in as arguments. That's what makes a function give the same answer for the same arguments, wherever it's called.

**Time functions stay outside.** `held`, `delta`, `rate` and the other time functions keep a history for the place they're written, so they can't go inside a function. Work them out where you call it and pass the result in:

```ratio
fn steer(err, change, kp, kd) = kp * err + kd * change

let e = 80 - red_in[#T]
out #F = clamp(steer(e, delta(e), 0.5, 0.1), 0, 100)
```

- **Arguments by position.** A call passes exactly as many arguments as the function has parameters, in the same order. There are no default values.
- **Names are new.** A function, its parameters and its `let` lines can't reuse a built-in name or one of the program's names, so `fn max(...)` or a parameter called `prev` is refused. Two functions may use the same parameter names.
- **Any order.** A function may call one defined further down, but never itself, directly or through others.
- **Anywhere a value goes:** `let`, `out`, `show`, `when`, `if`, inside `where`, `each` and `by`, a `const`, and an `every` period.
- **Any type that fits.** `fn twice(x) = x * 2` doubles a Number, a Rate or a whole Bundle.
- **No cost of its own.** When you press Apply, each call is replaced by the function's formula, so a call costs exactly what its formula costs, and four calls cost four times as much. Each argument is worked out once per call.
- **Errors name both places**, as in "line 1 in full, called on line 9: ...". A function nothing calls gets a warning.
- **Old scripts keep working.** `fn` and `return` mean something only at the start of those lines; a script that already uses them as names is unchanged.

Billboards take functions too. The editor's **Reference** panel lists the script's own functions at the top, under **This script**.

### From a real save: when a function helps

A function doesn't let a script do anything new. It pays off when one script writes the same rule several times: the rule then lives in one place, so a change is one edit instead of several, and there's no copy left behind with a typo or an old number. In one large Space Age save, these were the two scripts it helped most.

**Quality buckets.** This Vulcanus combinator sends the logistic network's copper plates above a bucket, one quality per line. The rule is written twice on every line, once as the value and once as the condition:

```ratio
let s = logistics.contents
let bucket = 500
out #copper-plate@normal   = s[#copper-plate@normal]   - bucket when s[#copper-plate@normal]   > bucket
out #copper-plate@uncommon = s[#copper-plate@uncommon] - bucket when s[#copper-plate@uncommon] > bucket
out #copper-plate@rare     = s[#copper-plate@rare]     - bucket when s[#copper-plate@rare]     > bucket
```

With a function, the rule is written once:

```ratio
fn spare(stock, item, keep) = max(stock[item] - keep, 0)

let s = logistics.contents
let bucket = 500
out #copper-plate@normal   = spare(s, #copper-plate@normal, bucket)
out #copper-plate@uncommon = spare(s, #copper-plate@uncommon, bucket)
out #copper-plate@rare     = spare(s, #copper-plate@rare, bucket)
```

Both send the same signals on every tick and cost the same. Each call is written out in place, so the program still names each item and still reads only those three from the network, as the first version did.

**Thruster speed control.** The [thruster guide](scenarios/thruster-speed-control.md)'s controller reads optional settings from a wire, each with a default, and works out the distance to two points of the trip the same way:

```ratio
fn setting(given, fallback) = if given > 0 then given else fallback
fn km_until(mark, done, speed, per_s) = if per_s > 0 then (mark - done) * speed / per_s else 1000000

input cfg = green_in
let cruise  = setting(cfg[#T], 75)
let arrive  = setting(cfg[#A], 30)
let down_km = setting(cfg[#D], 6000)

let v = platform.speed in /s
let p = platform.progress
let p_rate = rate(p, 5s) in /s
let left_km   = km_until(1, p, v, p_rate)
let to_mid_km = km_until(0.5, p, v, p_rate)
```

Before, each of those five lines spelled out its own `if ... then ... else`. The parameters have new names (`given`, `done`, `speed`), because a function can't reuse a name the script already has, such as `v` or `p`.

**When a function doesn't help.** A top-ten list that takes the largest, then the largest of the rest, needs each step's answer for the next one; that's a loop, and Ratio has none. And a function belongs to its script: the same rule in two scripts is still written in both.

---

## 15. Signals and quality

### Signal properties

Read a signal's properties with a dot. Inside `where`, `each` and `by`, `sig` is the current entry's signal:

| Property | Gives |
| --- | --- |
| `.quality` | the signal's quality |
| `.base` | the same signal at normal quality |
| `.stack` | an item's stack size; 0 for a signal that isn't an item |
| `.per_rocket` | how many fit in one rocket |
| `.spoil_time` | a fresh item's spoil time, as a duration; 0 if it doesn't spoil |
| `.kind` | the kind, compared with `item`, `fluid`, `virtual`, `recipe`, `entity`, `location`, `asteroid` or `quality` |

```ratio
input chest = red_in
const ore = #iron-ore

show "Ore stack" ore.stack
show "Slots used" sum(chest each ceil(it / sig.stack))
show "Fluids" count(chest where sig.kind == fluid)
show "Yumako spoils in, min" #yumako.spoil_time in min
```

### Quality functions

| Function | Gives |
| --- | --- |
| `with_quality(s, q)` | the same signal at quality q |
| `rank(q)` | the tier's position: normal 0, uncommon 1, rare 2, epic 3, legendary 4 |
| `level(q)` | the quality's level as the game defines it (legendary is 5) |
| `next(q)` | the tier above q, up to the best one you've unlocked |
| `quality(#name)` | a quality by name, for tiers added by other mods |

```ratio
input chest = red_in
const module = #speed-module-3

let tier   = if chest[with_quality(module, epic)] >= 5 then epic else rare
out {with_quality(module, tier): 1}
show "Tier rank" rank(tier)
show "Next tier rank" rank(next(tier))
```

### Stacks

`stacks(b)` is shorthand for `b each ceil(it / sig.stack)`: how many slots each item fills.

```ratio
input chest = red_in
warn "Chest over 90% full" when sum(stacks(chest)) > 0.9 * 48
```

### Signals by number: signal_of

`signal_of("signal-", n)` is the signal whose name is the text in quotes followed by the whole number `n`: `#signal-3` for 3. It lets one script, copied to several combinators, give each copy its own signal from a number it reads. Here each wagon's combinator reports its load on the signal of its place in the train:

```ratio
let load = sum(wagon.contents)
out green {signal_of("signal-", wagon.place): load} when wagon.exists
```

- **Letters after 9.** The game's number signals stop at `#signal-9`, so with `"signal-"`, 10 to 35 give `#signal-A` to `#signal-Z`: 36 signals in all.
- **Any prefix.** `signal_of("speed-module-", 2)` is `#speed-module-2`. Start the prefix with a kind to pick one, as in `#fluid:water`: `signal_of("virtual:signal-", n)`.
- **Out of range gives none.** A number with no such signal (`signal_of("signal-", 40)`), a negative number or a fraction gives `none`, which sends nothing. Check with `!= none` when it matters.
- The prefix is text in quotes, written in the call. The result is normal quality; use `with_quality` for another.

---

## 16. Game data

Ratio reads recipes, machines and other game data directly, so you never copy numbers out of the game by hand.

### Recipes

`recipe(#item)` gives that item's recipe:

| Field | Gives |
| --- | --- |
| `.ingredients` | a bundle of what one craft uses |
| `.products` | a bundle of what one craft makes, on average |
| `.time` | the craft time at crafting speed 1, as a duration |

```ratio
const gear = recipe(#iron-gear-wheel)
show "Plates per gear" gear.ingredients[#iron-plate]
show "Seconds per craft" gear.time in s
out gear.ingredients * 100           -- what 100 crafts need
```

The signal can come from a wire too. A signal with no recipe, or `none`, gives an empty recipe:

```ratio
input c = red_in
let job = argmax(c)
out recipe(job).ingredients * 10 when job != none
```

### Machines

`machine(#item)` gives the crafting machine that the item places:

| Field | Gives |
| --- | --- |
| `.speed` | crafting speed, at the signal's quality |
| `.slots` | module slots |
| `.base_prod` | built-in productivity, such as 0.5 for a foundry |

### Production planning

| Function | Gives |
| --- | --- |
| `machines(r, rate, m)` | how many machines make `rate` of the recipe's main product |
| `inputs_for(r, rate)` | the ingredient rates needed for `rate` of the main product |
| `output_of(r, n, m)` | what `n` machines make, as rates |

`machines` and `output_of` also take `speed:` and `prod:`, your module and beacon bonuses as fractions (0.3 is +30%):

```ratio
const gear = recipe(#iron-gear-wheel)
const am2  = machine(#assembling-machine-2)

show "Assemblers for 20 gears/s" machines(gear, 20/s, am2)
show "With +30% speed" machines(gear, 20/s, am2, speed: 0.3)
show "Plates per min" inputs_for(gear, 20/s)[#iron-plate] in /min
show "Gears per min from 4" output_of(gear, 4, am2)[#iron-gear-wheel] in /min
```

### Production statistics: made and used

`made(b)` and `used(b)` read this surface's production and consumption over the last minute, for each signal in `b`. The values in `b` don't matter, only which signals it holds:

```ratio
input buffers = red_in
const watch = {#iron-plate: 1, #electronic-circuit: 1}

let deficit = used(watch) - made(watch) where it > 0/s
show "Circuits made, per min" made(watch)[#electronic-circuit] in /min
warn "Using more circuits than we make" when deficit[#electronic-circuit] > 0/s
```

Each signal costs a separate lookup, so list only the ones you need.

### Quality odds

`quality_odds(chance)` gives the expected share of the output at each tier, for a quality chance such as 0.248 for 24.8%. `from:` sets the starting tier:

```ratio
let odds = quality_odds(0.248)
show "Legendary per 1000" odds[#quality:legendary] * 1000
show "From epic" quality_odds(0.248, from: epic)[#quality:legendary] * 1000
show "Best unlocked tier" rank(best_quality)
```

`best_quality` is the highest tier your force has unlocked.

### Logistics

`logistics` describes the logistic network the combinator stands in:

| Field | Gives |
| --- | --- |
| `.exists` | true if the combinator is in a network |
| `.contents` | the items in the network's storage and provider chests |
| `.robots` | all logistic robots |
| `.idle_robots` | robots free for a job |

```ratio
let free = logistics.idle_robots / max(1, logistics.robots)
warn "Under 10% of robots idle" when logistics.exists and free < 0.1
show "Plates in network" logistics.contents[#iron-plate]
```

A roboport can put the same numbers on a wire, which costs less. `logistics` is for places where no roboport is nearby.

**Keep big networks cheap.** A script that names its items, `logistics.contents[#iron-plate]`, asks the network for those items alone. So does `let c = logistics.contents` when every use of `c` is `c[#an-item]`. Anything else, such as `count(c)`, `argmax(c)` or `c where ...`, reads every item in the network, which can take hundreds of microseconds a tick in a large base. A board or alarm that doesn't need tick-by-tick numbers can also put its lines inside `every 1s:`, and then reads the network once a second.

### Trains

`trains` counts the trains on the combinator's surface, by what they are doing, and tells you how long the worst one has been stuck. A train is **stuck** while it waits at a signal or has no path. A train waiting for a full station is counted under `.full`, not as stuck, because that's normal at stations with train limits.

| Field | Gives |
| --- | --- |
| `.count` | all trains |
| `.moving` | trains that are moving |
| `.at_signal` | trains waiting at a signal |
| `.no_path` | trains that can't reach their destination |
| `.full` | trains waiting because every stop they could go to is full |
| `.no_schedule` | automatic trains with nowhere to go |
| `.manual` | trains in manual mode |
| `.stuck` | trains at a signal or with no path |
| `.longest_stuck` | the longest any train has been stuck, as a Duration |
| `.arrivals` | arrivals at stations over the last minute, as a Rate |

```ratio
warn "A train has been stuck for 2 minutes" when trains.longest_stuck > 2min
show "Stuck" trains.stuck
show "Arrivals, per min" trains.arrivals in /min
```

Short waits at signals are part of normal traffic, so compare `.longest_stuck` with a time rather than alarming on `.stuck > 0`.

**One train group.** `trains("Ore")` gives the same fields for the trains in the group named Ore. The name goes in quotes:

```ratio
show "Ore trains stuck" trains("Ore").stuck
warn "An ore train is stuck" when trains("Ore").longest_stuck > 1min
```

**Finding a stuck train.** When a program reads `trains`, the editor lists up to 10 stuck trains under the live values, longest first, with how long each has waited, why, and where it's heading. **Show** takes you to that train in remote view. The list covers the trains the program reads: all of them for `trains`, or only the named groups for `trains("Ore")`.

The values update once a second. Stuck times are measured from when a train last changed what it was doing, and are kept in the save. A train that was already stuck when you added the mod counts from then.

If your program already has its own name `trains`, it keeps working: your name wins, and the built-in isn't available in that program.

### Wagons

A **wagon reader** is a small cap that lies on a straight track, under where a wagon stops. Wire it directly to the combinator's input, in either colour and not through a pole, and `wagon` reads the cargo or fluid wagon standing still over it. The train stop can only report the whole train; the wagon reader gives you one wagon. It's made from 5 steel plates and 2 advanced circuits and unlocked with the Ratio combinator. Opening it shows the wagon it sees.

| Field | Gives |
| --- | --- |
| `.exists` | true while a cargo or fluid wagon stands still over the reader |
| `.contents` | its items, by quality, or its fluid, as a Bundle |
| `.free` | its empty slots, or a fluid wagon's unused capacity |
| `.size` | its slots (up to its red bar), or a fluid wagon's capacity |
| `.fluid` | true for a fluid wagon |
| `.place` | its place in the train, counted from the front, locomotives included |
| `.cars` | the carriages in its train |
| `.at_station` | true while its train waits at a station, not at a signal |

With no wagon standing there, every field is 0, false or empty. A moving train is never read.

**Wrong-item alarm.** A train that should carry only ore warns when its wagon holds anything else, such as a stray hand an inserter put in:

```ratio
const allowed = {#iron-ore: 1, #copper-ore: 1}   -- what this train may carry

let wrong = wagon.contents where allowed[sig] == 0
warn "Wrong item in the wagon" when count(wrong) > 0
show "Wrong item" argmax(wrong)
show "How many" sum(wrong)
```

A combinator reads one wagon reader. Wired to two, it reads neither and warns "More than one wagon reader is wired". For several wagons, give each wagon its own reader and combinator. The [two-way cargo](scenarios/two-way-cargo.md) guide loads and unloads one wagon to exact amounts this way.

The [wagon reader guide](wagon-reader.md) covers placing and wiring it, a forwarder that sends what it reads through poles or to vanilla circuits, and what to check when it shows nothing.

If your program already has its own name `wagon`, it keeps working: your name wins, and the built-in isn't available in that program.

### Rocket silo

Wire a rocket silo directly to the combinator's input, in either colour, and `silo` reads it:

```ratio
mem launches = 0
launches += 1 when fell(silo.ready)       -- rocket-ready went away: it launched
out #L = launches
warn "No silo wired to the input" when not silo.exists
```

### Rockets

`sig.per_rocket` is how many of an item fit in one rocket, and `rockets_for(b)` is how many launches a bundle needs:

```ratio
input wanted = red_in
show "Plates per rocket" #iron-plate.per_rocket
show "Rockets needed" rockets_for(wanted)
```

### Day and night: daylight

`daylight` reads day and night on the combinator's surface, which no wire carries:

| Field | Gives |
| --- | --- |
| `.darkness` | how dark it is, as the game draws it: 0 in the day, up to 0.85 at night |
| `.night` | true while every lamp is on (darkness 0.5 or more). Lamps start coming on at 0.3 |
| `.solar` | what a solar panel gives now, as a share of a Nauvis panel at noon: 1 at noon on Nauvis, 4 on Vulcanus, 0.5 on Gleba, 0.2 on Fulgora, 0.01 on Aquilo, 0 at night |
| `.until_dusk` | a Duration: the time until it starts getting dark; 0 while it's getting dark or night |
| `.until_dawn` | a Duration: the time until it starts getting light; 0 in the day and while it's getting light |
| `.day_length` | a Duration: one whole day and night (7 min on Nauvis, 1.5 min on Vulcanus) |

Solar panels don't follow darkness. Their output falls evenly from full at dusk to nothing at evening, while the screen is still only half dark, and comes back the same way in the morning. Use `.solar` for power and `.darkness` or `.night` for lights.

```ratio
-- Start the steam engines before the solar fields fade
out #B = 1 when daylight.solar < 0.5 or daylight.until_dusk < 30s
show "Dusk in" daylight.until_dusk in min
show "Solar, % of noon" round(daylight.solar * 100)
```

A space platform is always day: `.darkness` is 0, `.night` false, `.until_dusk`, `.until_dawn` and `.day_length` 0. Its `.solar` follows where it is: 3 over Nauvis, 6 over Vulcanus, and in transit a blend of the two ends that changes as it travels. When the game's time is frozen or always day, `.until_dusk` and `.until_dawn` are 0.

---

## 17. Space Age

### Where am I: here and platform

`here` is the location of this surface, such as `#location:fulgora`. On a platform in transit it's `none`.

`platform` describes the space platform the combinator is on:

| Field | Gives |
| --- | --- |
| `.exists` | true on a space platform |
| `.at` | where it's stopped, or `none` |
| `.destination` | where it's going, or `none` |
| `.moving` | true while travelling |
| `.progress` | how much of the trip is done, from 0 to 1 |
| `.speed` | its speed, a rate in km. `platform.speed in /s` matches the hub's speed signal |

```ratio
input hub = red_in
let at_nauvis = platform.at == #location:nauvis

out #D = 1 when at_nauvis and hub[#iron-plate] >= 10k    -- the schedule waits for D
out #F = 1 when platform.moving and platform.progress > 0.9
show "Speed, km/s" platform.speed in /s
warn "Not on a platform" when not platform.exists
```

**Hub requests go through wires.** Turn on the hub's **Set requests**, and the item signals it reads become its requests. The hub reads and writes the same wire, so set it to send its contents on one colour and read requests from the other. Otherwise it requests what it already holds:

```ratio
input hub = red_in                        -- hub contents, sent on red
const reserve = {#piercing-rounds-magazine: 2k, #explosive-rocket: 200}
out green reserve when not platform.moving   -- the hub reads requests on green
```

### Recycling

`recycle(#item)` is what one item gives back in a recycler, on average. `self_recycles(#item)` is true if that includes the item itself, which is a loop risk on Fulgora:

```ratio
input sorted = red_in
let over = sorted - 4k where it > 0
out red  over where self_recycles(sig) each 1     -- items that void in one pass
show "Gears give plates" recycle(#iron-gear-wheel)[#iron-plate]
```

### Spoiling

`sig.spoil_time` is how long a fresh item lasts ([section 15](#15-signals-and-quality)). Use it to keep buffers smaller than what you'll use before they spoil:

```ratio
input buffer = red_in
let use_rate = used({#yumako: 1})[#yumako]
let lasts    = #yumako.spoil_time
warn "Buffer will spoil before it is used" when buffer[#yumako] > use_rate * lasts
```

`spoiling(d)` looks inside the chests wired straight to the combinator's input and gives, per item and quality, how many are in stacks that spoil within `d`. A wire carries only counts, so this is the one way to see freshness. It reads wooden, iron and steel chests and logistic chests, once a second at most; a chest reached through a pole isn't found. Every item in a stack shares one timer, so a stack counts whole or not at all. The [egg burner](scenarios/egg-burner.md) guide uses it to burn pentapod eggs before they hatch:

```ratio
let soon = spoiling(2min)[#pentapod-egg]
out red #E = 1 when soon > 0          -- enables an inserter set to Spoiled first
```

`#pentapod-egg` is the normal-quality egg only. For eggs of every quality, add the qualities together: `(spoiling(2min) by sig.base)[#pentapod-egg]`.

---

## 18. Cost, errors and limits

### Cost and the op budget

Ratio counts the work each program does in *ops*, about one per operation on each signal touched. The editor shows the cost of the last run.

- **The per-combinator budget** defaults to 2,500 ops a tick, about half a millisecond, and you can change it in map settings. A program that passes it doesn't save that tick: its outputs and state hold, and its status shows **Over budget**. This depends only on that program and its inputs, so a build behaves the same on every map.
- **The total warning** fires when all Ratio combinators together pass 25,000 ops in one tick. It never stops a program.

To keep costs down:
- Put heavy work in an `every` block.
- Filter bundles early.
- Pass only the signals you need to `made` and `used`.

A program that uses no time functions, `mem`, `every` or live game data doesn't run at all while its inputs aren't changing.

### Errors

Errors are reported when you press **Apply**. The editor shows the line and column, selects the line, and suggests a fix where it can. Until you fix it, the combinator's status shows **Error** and its outputs hold their last values:

```text
Line 4, col 12: cannot emit a Rate. Did you mean `x in /min`?
```

Here `const period = 2` is missing its unit, so line 9, which uses it as a duration, is selected and the error appears under the text:

![The editor with line 9 selected and the error "'pulse' needs a Duration here, not a Number" under the program](images/error.png)

Common causes:
- **A unit left out:** `held(x, 5)` instead of `held(x, 5s)`.
- **A rate sent without `in`.**
- **Mixed units:** a number added to a rate.
- **A name used twice.**
- **Two `:=` lines for one `mem` cell.**
- **A time function inside a `where`, `each` or `by` clause.**
- **A `let` that depends on itself.**

**At run time, nothing crashes.** Dividing by zero gives 0, a missing signal reads as 0, and an empty bundle gives 0 or `none`. A division by zero sets the status to **Warning**, so you can find it.

### Status

| Status | Means |
| --- | --- |
| Running | everything is fine |
| Warning | an `alert` or `warn` line is active, or something divided by zero this tick |
| Error | the program doesn't compile |
| Over budget | the last run passed the op budget, so outputs and state are held |

`/ratio-info`, typed while pointing at a combinator, prints its program, status and values in the chat.

### Limits

| Limit | Value |
| --- | --- |
| Program size | 200 lines, 8 KiB |
| `mem` cells | 32 |
| Time-function call sites | 64 |
| `every` period | 2t to 1h |
| Inputs | red and green, one connector |
| Output signals | no fixed limit |
| Functions | at most 5,000 syntax nodes once every call is written out |

### Not in the language, on purpose

There are no loops, functions that call themselves, text values, or reads of entities other than through wires. Every program therefore finishes within its tick, uses a fixed amount of memory, and gives the same result on every computer in multiplayer. Bundles replace loops over signals, and `mem` with `every` replaces loops over time.

---

## 19. Quick reference

```text
-- Declarations
input  name = red_in | green_in | both_in
const  name = expression          -- fixed, worked out on Apply
let    name = expression          -- recomputed every tick
mem    name = starting value      -- saved between ticks
fn     name(a, b) = expression    -- your own function
fn     name(a, b):                -- or a block:
    let x = expression
    return expression

-- Actions (each can end with: when condition)
name := expression                -- one per mem cell
name += expression                -- any number
name -= expression
out [red | green] #signal = value
out [red | green] bundle
show "label" [value]
alert "message"
warn  "message"

-- Blocks (indented with spaces)
when condition:
    actions
every 5s:
    let ... and actions

-- Values
42  0.75  4k  1.5M  25_000        numbers
30t  5s  2min  1h                 durations
30/s  4k/min  0.5/t               rates
true  false                       Booleans
#iron-plate  #fluid:water  #A  #iron-plate@rare  none    signals
normal  uncommon  rare  epic  legendary                  qualities
{#iron-plate: 400, #coal: 50}     bundles

-- Bundles
b[#signal]          one value (0 if absent)
b where condition   filter       (it = value, sig = signal)
b each expression   map
b by key            group and add up
x in /min           convert a rate or duration to a number
```

**Reserved words:** `input const let mem out request show alert warn when every if then else and or not where each by in true false none it sig red green red_in green_in both_in normal uncommon rare epic legendary`

**Built-in functions:**

| Group | Functions |
| --- | --- |
| Maths | `abs` `sign` `min` `max` `clamp` `floor` `ceil` `round` `sqrt` `random` `bit_and` `bit_or` `bit_xor` `shift` |
| Bundles | `sum` `count` `avg` `argmin` `argmax` `top` `bottom` `any` `all` |
| Signals and quality | `with_quality` `level` `rank` `next` `quality` `stacks` `signal_of` |
| Time | `prev` `delta` `rose` `fell` `changed` `since` `held` `pulse` `latch` `rate` `smooth` `integral` `max_over` `min_over` `avg_over` |
| Game data | `recipe` `machine` `machines` `inputs_for` `output_of` `recycle` `self_recycles` `rockets_for` `quality_odds` `made` `used` `spoiling` |
| Globals | `now` `tick` `here` `best_quality` `platform` `logistics` `silo` `trains` `wagon` `daylight` |

The editor's **Reference** button lists all of them, with a description and an example for each:

![The editor with the Reference panel open, listing the maths functions with their descriptions](images/reference.png)
