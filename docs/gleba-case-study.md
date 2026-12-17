# Gleba, tamed: a case study

Gleba punishes a factory that runs ahead of demand. Fruit rots, nutrients turn to spoilage, and a chest of pentapod eggs left too long hatches into wrigglers inside your base. This is a look at one long-running Gleba base where about a hundred Ratio combinators keep everything in step. The figures come from the game's own production and kill statistics, read with Ratio's development probes in December 2026.

## The base

| | |
| --- | --- |
| Biochambers | 657 |
| Agricultural towers | 42 |
| Heating towers | 177 |
| Ratio combinators on Gleba | about 100 |
| Ratio combinators on every planet and platform | 242 |

Most of the Ratio combinators on Gleba hold stock levels in the logistic network: each one switches its harvest or processing step on when the stock falls below a level, and off once it is back up. Nothing is made before it is needed, so little sits around spoiling. Twenty more burn pentapod eggs before they hatch (the [Egg burner](scenarios/egg-burner.md) guide).

## Steady production

Production on Gleba over the last hour, in items a minute:

| Item | Made | Used |
| --- | --- | --- |
| Nutrients | 44,800 | 28,500 |
| Jelly | 23,900 | 21,900 |
| Yumako mash | 22,600 | 19,400 |
| Sulfur | 10,650 | 10,600 |
| Bioflux | 7,700 | 7,300 |
| Yumako | 6,300 | 6,000 |

Over 10 hours, read every 2 minutes, yumako mash varied by about 7% around its average and sulfur by about 6% (one standard deviation). Read every 12 seconds over one hour, sulfur varied by about 1%.

## Eggs without hatches

The base makes its pentapod eggs in identical cells: one biochamber with four speed module 3s, a chest, a heating tower and one Ratio combinator. The [Egg burner](scenarios/egg-burner.md#a-complete-egg-cell) guide has the blueprint. Each cell makes 36 eggs a minute after feeding one egg back into every craft, and the cells are stamped out side by side.

- **17 cells made a flat 612 eggs a minute.** Read every 12 seconds for an hour, every sample was between 590 and 645, and none was zero.
- **An 18th cell took it to 648**, as soon as it was running.
- **No egg cell hatched a single wriggler in an hour of watching.** A probe looked at every new wriggler on Gleba once a second and checked whether eggs were beside it.
- **A bulk inserter moving one egg at a time kept a buffer chest of 800 eggs from hatching**, with the guide's 2-minute margin.

The watch did find hatches elsewhere: about 100 in the hour, all at one spot outside the cells, where an assembling machine and a requester chest held eggs that sat there long enough to hatch. The burner can only protect eggs in a chest it reads; eggs waiting inside a machine are on their own. It's worth knowing if you feed eggs to anything that doesn't run all the time.

## What it costs

| | |
| --- | --- |
| Ratio's script time, all 242 combinators | about 3 ms a tick |
| The game's speed | 60 UPS |

The game's own time usage view (F4, show-time-usage) shows the same 3 ms for Ratio. The most expensive combinators are the thruster controllers on space platforms, at 40 to 90 µs each; a typical Gleba stock-level script costs about 11 µs a tick.

## What changed in Ratio because of it

Measuring this base found two things worth fixing, and both are in this release:

- **`let c = logistics.contents` no longer reads the whole network.** When every use of `c` names an item, as in `c[#quality-module-2@legendary]`, Ratio reads just those items. One billboard in the base went from 222 µs a tick to 10, without being edited.
- **Combinators in the same logistic network share their reads.** The Gleba network was asked for yumako mash 38 times a tick, once by each combinator watching it; it's now asked once, and every combinator gets the same count.

The manual's [Logistics](manual.md#logistics) section has the rule of thumb: name the items you read, and put a board's lines inside `every 1s:` when it doesn't need new numbers every tick.
