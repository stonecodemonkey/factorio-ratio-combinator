# Scenarios

Worked builds, each run by one Ratio combinator. Every guide has the complete script, wiring steps (with a screenshot, or a table of every entity's settings), an explanation and the limits to know about. Paste the script into the combinator's editor and adjust the constants at the top.

For the language itself, see the [manual](../manual.md). For general-purpose scripts, open **Load script…** in the combinator's editor.

## Power

| Scenario | What it does |
| --- | --- |
| [Backup steam](backup-steam.md) | Starts the boilers when the accumulators run low and keeps them going until they are well charged, so solar carries the base and steam only covers the gaps. |
| [Nuclear fuel saver](nuclear-fuel-saver.md) | Loads one fuel cell at a time, only when the reactor is empty and the steam store is low, so a reactor at low load stops burning cells for nothing. |
| [Aquilo heating](aquilo-heating.md) | Feeds a heating tower between two temperatures, warns when its fuel runs low and alerts before anything freezes. |

## Trains

| Scenario | What it does |
| --- | --- |
| [Biter farm delivery](biter-farm-delivery.md) | Loads exact amounts of three items from a chest, one item at a time, and sends the train on once the load and 500 Bioflux are aboard. |
| [Two-way cargo](two-way-cargo.md) | Sends one wagon out with supplies and back with products, exact amounts both ways: at each station a wagon reader tells the combinator what the wagon holds, and it unloads whatever isn't on the station's list, then loads the list. |
| [Station priority by need](station-priority-by-need.md) | Raises each unloading station's priority as its chests empty, so delivery trains go to the neediest station rather than the nearest. |
| [Outpost resupply](outpost-resupply.md) | Opens an outpost's stop only when its ammo, repair packs or walls run low, unloads exactly what is missing and sends the supply train back to its depot. |
| [Stuck train alarm](stuck-train-alarm.md) | Sounds an alarm when a train has been stuck at a signal or without a path for too long, and lists the stuck trains in the editor with a button to go to each. |

## Monitoring

| Scenario | What it does |
| --- | --- |
| [Belt throughput meter](belt-throughput-meter.md) | Counts the items passing one belt piece and shows items per minute and how full the belt runs. |
| [Ore depletion forecast](ore-depletion-forecast.md) | Shows the ore left in a patch, the pace and the time left, and raises an alarm when the patch will run out soon. |

## Production

| Scenario | What it does |
| --- | --- |
| [Quality sorter](quality-sorter.md) | Keeps each quality of an upcycled item up to a cap and sends the rest back to the recycler, so the store doesn't fill with low tiers. |
| [Fulgora scrap overflow](fulgora-scrap-overflow.md) | Takes the surplus of any scrap product whose storage is full out to a void recycler loop, so one full chest never stalls the line. |
| [One-assembler mall](one-assembler-mall.md) | Makes whichever mall item is furthest below its target in the logistic network and requests its ingredients. |
| [Productivity module 3](productivity-module-3.md) | Keeps an electromagnetic plant's requester chest stocked, and requests a biter egg only when the plant needs one and the module chest has room, so no eggs hatch. |
| [Egg burner](egg-burner.md) | Burns pentapod eggs in a heating tower before they hatch: an inserter set to Spoiled first runs only while some stack in the chest hatches within 2 minutes, so fresh eggs stay. |
| [Minimum stock](minimum-stock.md) | Runs the machines that make an item only while the logistic network is short of it, between a low and a high mark. The example keeps nutrients on Gleba. |

## Logistics

| Scenario | What it does |
| --- | --- |
| [Steered belt merge](steered-belt-merge.md) | Merges three full belts onto one and takes a third from each, or any shares, so mining fields or smelter columns are drained evenly instead of 25/25/50. |
| [Steered belt split](steered-belt-split.md) | Splits one belt evenly three ways, or in any shares such as 40/30/20/10, with a plain staircase of splitters steered by Ratio instead of a balancer. |
| [Remote alarms](remote-alarms.md) | Uses game alerts to reach you on any planet: an alert when a biochamber runs out of eggs, and a Nauvis billboard that lists nine raw materials and names any that run low. |
| [Logistics stock alarms](logistics-stock-alarms.md) | Watches chosen items in the logistic network and sounds a game alert through programmable speakers when one runs low or high, with hysteresis so a hovering level doesn't keep re-alarming. |

## Space platforms

| Scenario | What it does |
| --- | --- |
| [Asteroid crusher control](asteroid-crusher-control.md) | Collectors pick up only the chunk types that are short; crushers load the commonest chunk quality and set their recipe to match. |
| [Thruster speed control](thruster-speed-control.md) | Holds a platform at a cruise speed with one fuel pump, learning the fuel level that holds it, with a smooth ramp up and down or a fast run straight to the cruise speed. |
| [Overgrowth soil on demand](overgrowth-soil.md) | Orders biter eggs from Nauvis over a radar channel only when a batch of overgrowth soil is ready on Gleba; the platform answers when the eggs are aboard, and egg burners at both ends send only eggs fresh enough for the flight. |

## Adding a scenario

1. Copy an existing guide and keep its sections: the intro, a screenshot, **The script**, **Building it**, **How it works**, **Changing it** and **Things to know**.
2. Name the file in lowercase with hyphens, for example `backup-steam.md`. Save its screenshot as `images/<same name>.png`.
3. Tag the script's code block `ratio`. `python tests/run_tests.py` compiles every `ratio` block here, so a guide can't fall behind the language. If it reports an unknown signal, add the item to `tests/mock_resolver.lua`.
4. Add a row to a table above, under the right heading, or start a new heading.
