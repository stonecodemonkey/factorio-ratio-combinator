# Ratio 1.5.0: wagon reader, spoiling, and cheaper logistics reads

Ratio 1.5.0 adds a building that reads one wagon at a time, a built-in that sees how fresh the items in a chest are, and cheaper reads of large logistic networks. Five new guides on GitHub show them at work.

## The wagon reader

A train stop reads the whole train, so a station can't tell what is in each wagon. The **wagon reader** is a small cap that lies on a straight track, under where a wagon stops. Wire it straight to a Ratio combinator, and the new `wagon` built-in reads the cargo or fluid wagon standing still over it:

| Field | Gives |
| --- | --- |
| `wagon.exists` | true while a wagon stands still over the reader |
| `wagon.contents` | its items, by quality, or its fluid |
| `wagon.free`, `wagon.size` | its empty slots and all its slots (up to the red bar), or a fluid wagon's free and total capacity |
| `wagon.place`, `wagon.cars` | its place in the train, counted from the front, and the number of carriages |
| `wagon.at_station` | true while its train waits at a station, not at a signal |

It's made from 5 steel plates and 2 advanced circuits and unlocked with the Ratio combinator. Saves that have already researched it get the recipe when they load.

A train that should carry only ore can warn when a stray item gets aboard:

```
const allowed = {#iron-ore: 1, #copper-ore: 1}

let wrong = wagon.contents where allowed[sig] == 0
warn "Wrong item in the wagon" when count(wrong) > 0
```

The new **Two-way cargo** guide sends one wagon out with supplies and brings it back with products, exact amounts both ways. At each station, the combinator unloads whatever isn't on that station's list, then loads the list: https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/scenarios/two-way-cargo.md

![A two-way train at the landing pad, with an unloading and a loading inserter and the Ratio combinator's readouts](https://raw.githubusercontent.com/stonecodemonkey/factorio-ratio-combinator/main/docs/scenarios/images/two-way-cargo.png)

The Biter farm delivery guide has a new section that loads one wagon exactly, without counting what's in the other.

## Spoiling

A wire carries only counts, never freshness. `spoiling(d)` looks inside the chests wired straight to the combinator and gives how many of each item are in stacks that spoil within `d`. The new **Egg burner** guide uses it to burn pentapod eggs in a heating tower just before they hatch, and to leave the fresh ones for your biochambers:

```
const margin = 2min

let soon = spoiling(margin)[#pentapod-egg]
out red #E = 1 when soon > 0          -- enables an inserter set to Spoiled first
```

`#pentapod-egg` is the normal-quality egg. For eggs of every quality, use `(spoiling(margin) by sig.base)[#pentapod-egg]`. Biter eggs work the same way.

The guide includes a complete egg cell: one biochamber, a chest, a heating tower and one combinator, with a blueprint. https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/scenarios/egg-burner.md

![The egg cell: heating tower, burner inserter, Ratio combinator, egg chest and biochamber](https://raw.githubusercontent.com/stonecodemonkey/factorio-ratio-combinator/main/docs/scenarios/images/egg-cell.png)

## Steered belts

Two new guides replace balancers with a plain staircase of splitters, each steered by a Ratio combinator that counts what passes and switches the splitter's priority to whichever side is behind:

- **Steered belt split:** one belt split evenly three ways, or in any shares such as 40/30/20/10, which no arrangement of splitters makes on its own. https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/scenarios/steered-belt-split.md
- **Steered belt merge:** several full belts merged onto one, taking the same amount from each instead of 25/25/50, so mining fields drain evenly. https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/scenarios/steered-belt-merge.md

Both work the same on every belt, from yellow to turbo.

## Cheaper logistics reads

- `let c = logistics.contents` now reads only the items you name, when every use of `c` names one, as in `c[#iron-plate]`. Before, it read the whole network. One billboard on a large Gleba base went from 222 to 10 microseconds a tick, without being edited.
- Combinators in the same logistic network that name the same item now share one read of it each tick.

## A case study: Gleba

How about a hundred Ratio combinators keep my own Gleba base in step: 657 biochambers, flat production for hours, 648 eggs a minute without a single hatch, and what it all costs in UPS. https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/gleba-case-study.md

## Your scripts

Existing scripts work exactly as before. If a script already has its own name `wagon` or `spoiling`, its name wins, and the built-in isn't available in that script.

Questions, bugs and ideas are welcome in this thread.
