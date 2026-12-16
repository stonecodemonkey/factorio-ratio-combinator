# Ratio 1.4.0: alert and warn lines as game alerts

Ratio 1.4.0 can put a program's `alert` and `warn` lines in the game's alert bar, so you hear about trouble on a planet you're not on. Until now, an alarm that reached you elsewhere took a programmable speaker for every message, each set up by hand.

## The Game alerts checkbox

The editor of every Ratio combinator and billboard has a new checkbox, **Game alerts**, at the end of its toolbar. While it's ticked, the program's active `alert` and `warn` lines also go to every player's alert bar, on any planet or platform, with a marker on the map. Clicking the alert opens the map at the building.

![The Ratio combinator's editor with the Game alerts checkbox ticked](https://raw.githubusercontent.com/stonecodemonkey/factorio-ratio-combinator/main/docs/scenarios/images/remote-alarms-tick.png)

Nothing in the language changed. The checkbox is a setting of the building, like a vanilla combinator's settings, and it takes effect at once, without Apply.

- **Alerts beep, warnings don't.** An `alert` line plays the programmable speaker's alarm sound once when it turns on. A `warn` line only shows. Use `alert` for what you must act on and `warn` for what can wait.
- **One alert per building.** The game keeps one alert for each building, so a building's active lines share one alert, joined with a dot: "Nauvis: iron ore low · Nauvis: coal low". `alert` lines come first.
- **Item icons in the message.** A tag such as `[item=coal]` in the label is drawn as the item's icon.
- **It clears by itself.** The alert stays while its lines are active and goes within 10 seconds after they clear.
- **No beeping on and off.** A line that turns off and back on within 10 seconds doesn't beep again. For a level that hovers around its mark, still use `latch` or the hysteresis in the stock alarm guides.
- **It travels.** The setting goes with blueprints, ghosts, copy and paste, and undo.

## Example: an egg alarm

One combinator, wired red to a biochamber with Read contents on, and Game alerts ticked:

```
let eggs = red_in[#pentapod-egg]
alert "Biochamber has zero [item=pentapod-egg] eggs" when held(eggs == 0, 5s)
```

`held` waits until the chamber has been empty for 5 seconds, so a moment between one egg being used and the next arriving doesn't count.

![The Alert overview on Gleba, listing "Biochamber has zero eggs" with the egg's icon](https://raw.githubusercontent.com/stonecodemonkey/factorio-ratio-combinator/main/docs/scenarios/images/remote-alarms.png)

The new guide, Remote alarms, has this alarm and a Nauvis billboard that lists nine raw materials and names any that run low: https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/scenarios/remote-alarms.md

Scripts you already have can use it too. The Aquilo heating, ore depletion forecast and stuck train alarm guides already have `alert` lines, which now reach you anywhere once you tick the box.

## Your scripts

Existing scripts and combinators work exactly as before: the checkbox is off by default, and `alert` and `warn` lines still show in the editor, in alt-mode and on billboards as they always did.

Questions, bugs and ideas are welcome in this thread.
