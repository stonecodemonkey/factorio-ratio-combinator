# Ratio 1.6.0: daylight, running totals, peaks and lows, and your own functions

Ratio 1.6.0 adds four built-ins that read or keep what a script couldn't before: day and night on the combinator's surface, a running total over time, the peaks and lows of a value, and a signal picked by number. It also lets a script define its own functions. The full manual is on GitHub: https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/manual.md

## Day and night: daylight

`daylight` reads what no wire carries: `.darkness`, `.night`, `.solar`, `.until_dusk`, `.until_dawn` and `.day_length` for the combinator's surface.

`.solar` is what a solar panel gives right now, as a share of a Nauvis panel at noon: 4 at noon on Vulcanus, 0.01 on Aquilo, and 3 on a platform over Nauvis, changing as the platform travels. Panels don't follow how dark the screen looks: their output is already gone at evening, while the screen is only half dark, so use `.solar` for power and `.night` for lights.

```
out #B = 1 when daylight.solar < 0.5 or daylight.until_dusk < 30s   -- start the steam engines
show "Dusk in" daylight.until_dusk in min
```

## Running totals: integral

`integral(x)` adds up a value over time: a Rate gives the amount that passed, a Bool the seconds it was true, and a Number the I term of a controller. `integral(x, lo, hi)` keeps the total between two limits.

```
let working = red_in[#W] > 0                  -- a machine that sends W while it works
show "Hours worked" integral(working) / 3600
```

## Peaks and lows: max_over, min_over and avg_over

The highest, lowest and average value over a window from 1 second to 1 hour. They catch what `smooth` evens out:

```
input acc = red_in
let charge = acc[#A]

show "Lowest charge, last hour" min_over(charge, 1h)
warn "Charge dipped below 20%" when min_over(charge, 10min) < 20
```

## Signals by number: signal_of

`signal_of("signal-", n)` gives the signal for a number, with 10 to 35 as the letters A to Z. Copies of one script can each send their own signal, for example one per wagon: `signal_of("signal-", wagon.place)`.

## Your own functions: fn

Functions don't let a script do anything new. They save you writing the same rule over and over, and so they save you the typo in the one copy you forgot to change. Write the rule once with `fn` and call it like a built-in.

One of my Vulcanus combinators sends the copper plates above a bucket, one quality per line. The rule is written twice on every line, once as the value and once as the condition, so changing it means six matching edits:

```
let s = logistics.contents
let bucket = 500
out #copper-plate@normal   = s[#copper-plate@normal]   - bucket when s[#copper-plate@normal]   > bucket
out #copper-plate@uncommon = s[#copper-plate@uncommon] - bucket when s[#copper-plate@uncommon] > bucket
out #copper-plate@rare     = s[#copper-plate@rare]     - bucket when s[#copper-plate@rare]     > bucket
```

With a function, the rule is in one place, and each line says only what differs:

```
fn spare(stock, item, keep) = max(stock[item] - keep, 0)

let s = logistics.contents
let bucket = 500
out #copper-plate@normal   = spare(s, #copper-plate@normal, bucket)
out #copper-plate@uncommon = spare(s, #copper-plate@uncommon, bucket)
out #copper-plate@rare     = spare(s, #copper-plate@rare, bucket)
```

Both send the same signals and cost the same: a call is written out in place when you press Apply, so it adds nothing at run time.

With `integral`, a whole PID controller fits on one line:

```
fn pid(err, total, change, kp, ki, kd) = kp * err + ki * total + kd * change

let e = 80 - red_in[#T]
out #F = clamp(pid(e, integral(e, -500, 500), delta(e), 0.5, 0.01, 0.1), 0, 100)
```

A longer function is a block of `let` lines ending in `return`. A function works only with what you pass it, so it gives the same answer wherever it's called. The editor's Reference panel lists the script's own functions under **This script**, and an error inside a function names both the line in the function and the line that called it. A function belongs to its script; the same rule in two scripts is still written in both. More in the manual: https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/manual.md#your-own-functions-fn

## Fixes

- A Bundle with one signal on a `show` line reads "1 signal", not "1 signals".
- An error at the end of a line, such as a line ending in `+`, is reported on that line instead of the next.

## Your scripts

Existing scripts work exactly as before. If a script already has its own name `integral`, `signal_of`, `max_over`, `min_over`, `avg_over` or `daylight`, or uses `fn` or `return` as names, its own names win.

## What's next

This release finishes everything I had planned for the language. Ratio has had ten releases in under three weeks; from here they'll slow down, to fixes and guides, and new features only where players' own factories show a need.

So I'd really like to hear how you use it. What do your combinators do? Which scripts are you proudest of, and which fought you? What did you expect Ratio to do that it didn't, and what in the manual or the editor was unclear? Scripts, screenshots and blueprints are all welcome, here or on GitHub.
