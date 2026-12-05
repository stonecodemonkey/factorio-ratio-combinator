# Scenarios

Worked builds, each run by one Ratio combinator. Every guide has a screenshot, the complete script, wiring steps, an explanation and the limits to know about. Paste the script into the combinator's editor and adjust the constants at the top.

For the language itself, see the [manual](../manual.md). For general-purpose scripts, open **Load script…** in the combinator's editor.

## Trains

| Scenario | What it does |
| --- | --- |
| [Biter farm delivery](biter-farm-delivery.md) | Loads exact amounts of three items from a chest, one item at a time, and sends the train on once the load and 500 Bioflux are aboard. |
| [Stuck train alarm](stuck-train-alarm.md) | Sounds an alarm when a train has been stuck at a signal or without a path for too long, and lists the stuck trains in the editor with a button to go to each. |

## Production

| Scenario | What it does |
| --- | --- |
| [Productivity module 3](productivity-module-3.md) | Keeps an electromagnetic plant's requester chest stocked, and requests a biter egg only when the plant needs one and the module chest has room, so no eggs hatch. |

## Logistics

| Scenario | What it does |
| --- | --- |
| [Logistics stock alarms](logistics-stock-alarms.md) | Watches chosen items in the logistic network and sounds a game alert through programmable speakers when one runs low or high, with hysteresis so a hovering level doesn't keep re-alarming. |

## Space platforms

| Scenario | What it does |
| --- | --- |
| [Thruster speed control](thruster-speed-control.md) | Holds a platform at a cruise speed with one fuel pump, learning the fuel level that holds it, with a smooth ramp up and down or a fast run straight to the cruise speed. |

## Adding a scenario

1. Copy an existing guide and keep its sections: the intro, a screenshot, **The script**, **Building it**, **How it works**, **Changing it** and **Things to know**.
2. Name the file in lowercase with hyphens, for example `backup-steam.md`. Save its screenshot as `images/<same name>.png`.
3. Tag the script's code block `ratio`. `python tests/run_tests.py` compiles every `ratio` block here, so a guide can't fall behind the language. If it reports an unknown signal, add the item to `tests/mock_resolver.lua`.
4. Add a row to a table above, under the right heading, or start a new heading.
