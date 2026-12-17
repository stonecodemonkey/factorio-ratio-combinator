**One combinator. A few lines of code. No more combinator spaghetti.**

The Ratio combinator is a programmable combinator for Factorio 2.1 and Space Age. You write a few lines of **Ratio**, a small language made for circuit work, and one combinator replaces the latches, timers, counters and filters you'd otherwise build by hand.

It has the same footprint, the same connectors and exactly the same one-tick delay as a vanilla combinator, so it drops into any build.

![Six small builds, each run by one Ratio combinator](https://raw.githubusercontent.com/stonecodemonkey/factorio-ratio-combinator/main/docs/images/overview.png)

# What it looks like

This combinator keeps a chest stocked with Ratio combinators. It starts the assembler below 10 and stops it at 50:

```ratio
input chest = red_in

let n     = chest[#ratio-combinator]
let build = latch(on: n < 10, off: n >= 50)

out #ratio-combinator = 1 when build
show "In chest" n
show "Building" build
```

![The chest, assembler and Ratio combinator, showing "In chest: 9" and "Building: yes"](https://raw.githubusercontent.com/stonecodemonkey/factorio-ratio-combinator/main/docs/images/builder.png)

# Features

* **13 ready-made scripts.** Pick one from the editor's **Load script** list, wire it as the comment at the top says, and press Apply.
* **Whole wires at once.** `target - chest where it > 0` is the shortfall of every item, in one line.
* **Time without clock circuits.** `pulse(10s)`, `held(x, 5s)`, `rose(x)`, `latch(on: ..., off: ...)`, `smooth(x, 30s)` and `rate(x, 1min)`, with no off-by-one ticks.
* **The game's own data.** Recipes, stack sizes, machine speeds, quality odds, spoil times, rocket capacity, production statistics, and your space platform's location and travel.
* **One wagon at a time.** A **wagon reader** on the track tells the combinator what the wagon above it holds, so a station can load or unload each wagon to exact amounts. A train stop only reads the whole train.
* **Freshness.** `spoiling(2min)` counts the items in a wired chest that spoil within 2 minutes, so you can burn pentapod eggs before they hatch and leave the fresh ones.
* **Alarms that reach you anywhere.** Tick **Game alerts** and a combinator's or billboard's `alert` and `warn` lines go to your alert bar on every planet and platform, naming the item, with an alarm sound for alerts. No speakers to set up.
* **Your train network.** How many trains are moving, waiting at signals or without a path, and the longest any has been stuck. The editor lists stuck trains with a button that takes you to each one.
* **A live editor.** See the value of every line while the program runs, with a built-in reference of every function. In alt-mode, readouts appear above the combinator.
* **Works with blueprints.** Programs travel with blueprints, copy and paste, and ghosts.
* **Safe for big factories and multiplayer.** Programs are deterministic, can't loop forever, and have an op budget, so one combinator can never stall the game. 500 combinators running a mix of programs hold 60 UPS.

# The script library

* **Latch:** on below a low mark, off at a high mark, for any number of signals (backup steam, buffers).
* **Clock:** a pulse every period, and an on/off signal for part of it.
* **Delay:** on only after the input has been on for a while; stops flicker.
* **Counter:** counts trains arriving, rockets launched or any other event, with a reset.
* **Memory:** holds the last value of every signal.
* **Average:** smooths noisy signals and shows whether each is rising or falling.
* **Top-up:** sends what a chest is missing, and nothing else.
* **Pick:** one assembler makes whichever item is furthest below its target.
* **Balance:** fills a row of chests evenly.
* **Train limit:** lets in as many trains as the station can fill or empty.
* **Cracking:** cracks heavy and light oil only when it's needed, with hysteresis.
* **Asteroids:** collects only the chunks you're short of, and crushes what the platform needs most.
* **Gleba:** harvests fruit only when the buffer chests need it, so there are fewer spores and the fruit is fresher.

![Agricultural towers harvesting only when their buffer chests run low](https://raw.githubusercontent.com/stonecodemonkey/factorio-ratio-combinator/main/docs/images/gleba.png)

# Billboards

Ratio billboards are signs in three sizes that show all of a program's readouts on a screen in the world, readable without alt-mode: alerts in red, warnings in yellow, headings in orange, item icons and live values. They run the same language as the combinator, without outputs, and read wires or the logistic network directly. Since 1.3, a label can hold values: `show "{}  {}" best, chest[best]` draws an item's icon and count on one row, so a billboard can list the top 10 items in a chest. The screen updates while it's on someone's screen, so a base full of them costs almost nothing.

![Three billboards listing the legendary items in the logistic network](https://raw.githubusercontent.com/stonecodemonkey/factorio-ratio-combinator/main/docs/images/billboards.png)

The **[billboard tutorial](https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/billboards.md)** walks through building one.

# Getting started

1. Research **Ratio combinator**. It follows Advanced combinators.
2. Craft one from an arithmetic combinator, a decider combinator and 5 advanced circuits.
3. Place it and wire it like any combinator.
4. Open it, pick a script from **Load script**, and press **Apply**. Or write your own.

![The editor, with a script on the left and its live values on the right](https://raw.githubusercontent.com/stonecodemonkey/factorio-ratio-combinator/main/docs/images/editor.png)

# Learn the language

The **[language manual](https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/manual.md)** teaches every part of Ratio with an example you can paste into the editor. It assumes you know vanilla combinators, not programming.

# Good to know

* Requires **Space Age**.
* Two map settings control the cost: an op budget per combinator, and a warning when all of them together use a lot. The defaults suit almost every factory.
* `/ratio-info` shows the program, status and values of the combinator under your cursor.
* Source code, the manual and bug reports are on **[GitHub](https://github.com/stonecodemonkey/factorio-ratio-combinator)**.
