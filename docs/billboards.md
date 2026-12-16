# Billboards

A Ratio billboard is a sign. It runs a Ratio program, like a Ratio combinator, and shows the program's messages on a screen in the world: every `show` line, `warn` and `alert`, readable by anyone walking past, without alt-mode.

![The three billboard sizes side by side, each showing a legendary inventory: iron plates, copper plates, steel plates and copper cable](images/billboard-sizes.png)

This tutorial builds up from one line to a status board. It assumes you've placed a Ratio combinator before. If you haven't written Ratio yet, the [tutorial for combinator builders](tutorial.md) starts from zero.

Every example here compiles on a billboard. Paste it into the billboard's editor and press **Apply**.

## Contents

1. [Building one](#1-building-one)
2. [The first line](#2-the-first-line)
3. [Numbers from a wire](#3-numbers-from-a-wire)
4. [No wires: the logistic network](#4-no-wires-the-logistic-network)
5. [Icons](#5-icons)
6. [Warnings and alerts](#6-warnings-and-alerts)
7. [Numbers that move](#7-numbers-that-move)
8. [When it doesn't fit](#8-when-it-doesnt-fit)
9. [A combinator and a billboard together](#9-a-combinator-and-a-billboard-together)
10. [When something looks wrong](#10-when-something-looks-wrong)

---

## 1. Building one

Billboards unlock with the **Ratio combinator** technology. There are three sizes:

| Size | Footprint | Rows | Power | Recipe |
| --- | --- | --- | --- | --- |
| Medium | 5 x 1 | 5 | 15 kW | 2 display panels, 5 advanced circuits, 5 steel plates |
| Large | 8 x 1 | 7 | 30 kW | 4 display panels, 10 advanced circuits, 10 steel plates |
| Extra-large | 10 x 1 | 12 | 50 kW | 6 display panels, 15 advanced circuits, 20 steel plates |

A billboard always faces south. Only its bottom row of tiles, where the legs stand, blocks anything: belts, pipes and inserters fit behind and in front of it, under the screen.

Give it power. Without power the screen stays dark. The program still runs, so nothing it counts is lost.

## 2. The first line

Click the billboard to open the editor. It's the same editor as the combinator's, titled **Ratio billboard**. Type:

```ratio
show "Smelting column A"
```

Press **Apply**. The line appears on the screen in orange: a `show` with only a label is a heading.

Add a line with a value:

```ratio
show "Smelting column A"
show "Furnaces" 48
```

A label is drawn on the left in off-white, and its value on the right in white. The lines appear in the order you write them.

## 3. Numbers from a wire

A billboard has red and green wire posts on the top corners of its frame. Wire a chest (set to read its contents) to the red post, then name the wire and read from it:

```ratio
input chest = red_in

show "Smelting column A"
show "Iron plates" chest[#iron-plate]
show "Steel plates" chest[#steel-plate]
```

`red_in`, `green_in` and `both_in` work as on a combinator. The values on the screen follow the chest.

## 4. No wires: the logistic network

A billboard standing in a logistic network can read it directly, with no wires at all. This is the board in the picture above:

```ratio
show "Legendary inventory"
show "Iron plates" logistics.contents[#iron-plate@legendary]
show "Copper plates" logistics.contents[#copper-plate@legendary]
show "Steel plates" logistics.contents[#steel-plate@legendary]
show "Copper cable" logistics.contents[#copper-cable@legendary]
```

Everything the combinator can read about the game reads the same way on a billboard: `logistics`, `trains`, `platform` and the rest, measured from where the billboard stands. See [Game data](manual.md#16-game-data) in the manual.

## 5. Icons

A label can hold rich-text tags, which the screen draws as icons:

```ratio
input chest = red_in

show "[item=iron-plate] Iron plates" chest[#iron-plate]
show "[item=copper-plate] Copper plates" chest[#copper-plate]
show "[fluid=water] Water" chest[#fluid:water]
```

The tag's name is the item's internal name, the same name you write after `#` in a signal. [Appendix A](appendix-a-signal-names.md) lists every one. The editor shows the tags as text; only the screen draws them.

To draw the quality badge on an icon, add the quality inside the tag, after a comma:

```ratio
input chest = red_in

show "[item=iron-plate,quality=legendary] Iron plates" chest[#iron-plate@legendary]
show "[item=steel-plate,quality=epic] Steel" chest[#steel-plate@epic]
```

The `@legendary` form names a signal in Ratio, but a rich-text tag doesn't understand it: `[item=iron-plate@legendary]` draws no icon.

### Icons that change

A tag in a label is fixed. To show whichever item is on top right now, put `{}` in the label for each value and list the values after it. A signal value is drawn as its icon, with its quality badge:

```ratio
input chest = red_in

let items = chest where sig.kind == item
let a1 = argmax(items)
let a2 = argmax(items where sig != a1)
let a3 = argmax(items where sig != a1 and sig != a2)

show "Most in the chest"
show "1.  {}  {}" a1, items[a1]
show "2.  {}  {}" a2, items[a2]
show "3.  {}  {}" a3, items[a3]
```

Each row is one item: its icon, then its count. `{1}` and `{2}` pick a value by its position, so `show "{2} x {1}" a1, items[a1]` puts the count first. The editor and alt-mode draw these icons too. Needs Ratio 1.3.

## 6. Warnings and alerts

`warn` and `alert` lines go at the top of the screen, above every `show` line, so they're seen first. Warnings are yellow and alerts red:

```ratio
input chest = red_in

show "Smelting column A"
show "Iron plates" chest[#iron-plate]
show "Coal" chest[#coal]
warn "Coal low" when chest[#coal] < 500
alert "Out of coal" when chest[#coal] == 0
```

A line with `when` appears only while its condition holds. While a warning or alert shows, the billboard's status is **Warning**, as a combinator's is.

To be told about them when you're elsewhere, tick **Game alerts** in the billboard's editor. Its active warnings and alerts then also go to every player's alert bar, on any planet or platform, and an alert line beeps once when it turns on. See [the manual](manual.md#as-game-alerts).

![A medium billboard with a yellow warning and a red alert above an orange heading and two values, and a large one with "+4 more" on its last row](images/billboard-screen.png)

## 7. Numbers that move

Everything in Ratio's time toolbox works on a billboard. `rate` turns a count into a speed:

```ratio
input chest = red_in

show "Output, per minute"
show "Iron plates" rate(chest[#iron-plate], 1min) in /min
show "Steel plates" rate(chest[#steel-plate], 1min) in /min
```

`mem` keeps a running total, and `since` times how long ago something happened:

```ratio
input c = red_in

mem launches = 0
launches += 1 when rose(c[#signal-R] > 0)

show "Rockets launched" launches
show "Last launch, ago" since(c[#signal-R] > 0)
```

The screen updates twice a second while the billboard is on someone's screen. A billboard nobody is looking at doesn't update its screen at all, so a base full of them costs almost nothing. Its program still runs every tick, so no count is ever missed: the screen catches up the moment someone looks.

## 8. When it doesn't fit

A medium board has 5 rows, a large one 7 and an extra-large one 12.

- **Too many lines:** the last row becomes a grey **+N more**. Warnings and alerts come first, so `show` lines are cut before they are. Put the lines that matter most near the top.
- **A long label:** it's cut with **…** to make room for its value. The value is never cut.

The editor's **Values** panel always lists every line, cut or not.

## 9. A combinator and a billboard together

A billboard never sends signals: its program can't use `out`. Pasting a combinator's program onto it gives the error "A billboard has no output wires. Remove the out line, or use a Ratio combinator to send signals."

When a job needs both, split it: a Ratio combinator does the work and sends its results on a wire, and the billboard displays them. On the combinator:

```ratio
-- on the combinator
input chest = red_in
const target = {#iron-plate: 2k, #copper-plate: 2k, #steel-plate: 500}

let short = target - chest where it > 0
out short
```

Wire the combinator's red output to the billboard's red post. On the billboard:

```ratio
input short = red_in

show "Shortfall"
show "[item=iron-plate] Iron" short[#iron-plate]
show "[item=copper-plate] Copper" short[#copper-plate]
show "[item=steel-plate] Steel" short[#steel-plate]
alert "Steel short" when short[#steel-plate] > 0
```

Settings paste (Shift + right click, Shift + left click) works between billboards and combinators, and so do blueprints, copy and paste, and undo.

## 10. When something looks wrong

| You see | Why | What to do |
| --- | --- | --- |
| A dark screen | No power | Connect it to a pole |
| A blank screen with power | The program has no `show`, `warn` or `alert` lines, or none is on right now | Open the editor and check **Values** |
| **Program error** in red | The program doesn't compile; the rest of the screen gives the error | Open the editor: the error is under the text box |
| **+N more** | More lines than rows | Use a bigger size, or fewer lines |
| A number that seems stale | You're far away, or it just changed | It updates twice a second while it's on your screen |
| A tag shown as `[item=...]` text in the editor | The editor shows the source | Only the screen draws icons |

For the full rules, see [section 14 of the specification](ratio-spec.md#14-the-ratio-billboard).
