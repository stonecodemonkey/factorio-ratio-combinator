# Biter farm delivery

Load a supply train with exact amounts for a biter farm, then send it on its way once the whole load is aboard.

The train has two cargo wagons:

- **Wagon 1** is loaded from a chest by a single inserter: 500 processing units, 500 steel plates and 500 flying robot frames.
- **Wagon 2** is loaded with Bioflux from a biochamber, by a separate set of inserters.

One Ratio combinator watches the train stop. It feeds the chest inserter one item at a time, never more than the train still needs, and releases the train to **Biter-Production** once wagon 1 is complete and the train holds 500 Bioflux.

![The loading station: the Ratio combinator above the train, the chest and its inserter at the first wagon, Bioflux inserters along the second wagon](images/biter-farm-delivery.png)

## The script

```ratio
-- Supply train: load exact amounts from a chest, then send the train on.
-- Red input:    the train stop, Read train contents and Read stopped train (T).
-- Red output:   #D = 1 when loaded, wired back to the train stop.
--               Schedule at this stop: wait until "D > 0", then Biter-Production.
-- Green output: the inserter from the chest to the wagon.
--               Inserter: Set filters, Set stack size (S), enable when S > 0.
input train = red_in

const target  = {#processing-unit: 500, #steel-plate: 500, #flying-robot-frame: 500}
const bioflux = 500                           -- loaded elsewhere; the train waits for it

const settle = 30t                             -- wait after arrival so the contents are read first
let docked  = held(train[#T] > 0, settle)     -- load only once a train has been stopped this long
let missing = target - train where it > 0     -- what the train still needs
let surplus = train - target where target[sig] > 0 and it > 0   -- over target: should stay empty
let item    = if docked then argmax(missing) else none   -- one item at a time, most short first
let loaded  = docked and count(missing) == 0 and train[#bioflux] >= bioflux

out green {item: 1} when item != none         -- the filter
out green #S = missing[item] when item != none  -- hand size: never more than needed
out red   #D = 1 when loaded                    -- loaded: depart

show "Loading" item
show "Still needed" missing[item]
show "Kinds short" count(missing)
show "Bioflux" train[#bioflux]
show "Surplus" sum(surplus)
```

## Building it

1. **Train stop:** turn on **Read train contents** and **Read stopped train** (signal `T`).
2. **Red wire:** connect the train stop to both the Ratio combinator's input and its output. The output sends `D` to the stop; the script ignores `D` when it reads the wire back.
3. **Green wire:** connect the combinator's output to the inserter that moves items from the chest into wagon 1. Keep the green wire off the train stop, or the train's contents become inserter filters.
4. **Chest inserter:** turn on **Set filters** (whitelist), **Set stack size** with signal `S`, and **Enable/disable** with the condition `S > 0`.
5. **Chest:** keep it stocked with all three items. A requester chest asking for 500 of each works well.
6. **Train schedule:** at this station, wait for the **circuit condition `D > 0`**, then go to **Biter-Production**.

## How it works

- **`missing`** is the target minus what the whole train already holds. Items at or over target drop out, and so does anything that isn't one of the three, such as Bioflux.
- **`docked`** waits until a train has been stopped for `settle` (half a second). Before that, and while no train is there, the inserter gets no filter and no `S`, so it stays disabled.
- **`item`** is whichever item is furthest short. The inserter is filtered to that one item.
- **`S`** caps the inserter's hand at what is still missing. With 7 steel to go, it picks up at most 7, whatever its hand size bonus. A larger `S` is simply capped at the inserter's normal hand size.
- **`loaded`** is true when nothing is missing and the train holds at least 500 Bioflux. Then `D` goes to the train stop and the schedule moves on.

The combinator shows which item it is loading, how many are still needed, how many kinds are short, the train's Bioflux, and the **Surplus**: items aboard beyond the target. Surplus should stay at 0.

## Changing it

- **Other amounts or items:** edit `target`. Add or remove entries freely; the rest of the script follows.
- **More or less Bioflux:** edit `bioflux`. Set it to 0 to ignore Bioflux.
- **Another destination:** that lives in the train schedule, not the script.
- **Wait after arrival:** `settle` is 30 ticks. There's no need to shorten it; loading takes far longer.

## With a wagon reader

**Read train contents** counts both wagons, so anything that strays into wagon 2 counts toward wagon 1's load, and the combinator can't tell what wagon 1 itself holds. A **wagon reader** fixes that: a small cap that lies on the track under where wagon 1 stops and tells the combinator what that one wagon holds. It's made from 5 steel plates and 2 advanced circuits and unlocked with the Ratio combinator.

1. Place the wagon reader on the track's centre line, under the middle of wagon 1.
2. Wire it straight to the combinator's input, not through a pole. The red wire from the train stop can carry it too: the reader sends no signals. If the combinator stands too far away, see the [forwarder](../wagon-reader.md#4-reaching-further-a-forwarder).
3. Use this script. The changes are `cargo`, which reads wagon 1 alone, and the surplus, which now also counts anything in wagon 1 that isn't one of the three items:

```ratio
-- Supply train: load exact amounts into wagon 1, then send the train on.
-- Red input:    the train stop (Read train contents, Read stopped train T)
--               and the wagon reader under wagon 1.
-- Red output:   #D = 1 when loaded, wired back to the train stop.
--               Schedule at this stop: wait until "D > 0", then Biter-Production.
-- Green output: the inserter from the chest to wagon 1.
--               Inserter: Set filters, Set stack size (S), enable when S > 0.
input train = red_in

const target  = {#processing-unit: 500, #steel-plate: 500, #flying-robot-frame: 500}
const bioflux = 500                           -- loaded elsewhere; the train waits for it

const settle = 30t                             -- wait after arrival so the contents are read first
let docked  = held(train[#T] > 0 and wagon.exists, settle)
let cargo   = wagon.contents                   -- wagon 1 alone
let missing = target - cargo where it > 0      -- what wagon 1 still needs
let surplus = cargo - target where it > 0      -- over target, or not one of the three
let item    = if docked then argmax(missing) else none
let loaded  = docked and count(missing) == 0 and train[#bioflux] >= bioflux

out green {item: 1} when item != none         -- the filter
out green #S = missing[item] when item != none  -- hand size: never more than needed
out red   #D = 1 when loaded                    -- loaded: depart

show "Loading" item
show "Still needed" missing[item]
show "Kinds short" count(missing)
show "Bioflux" train[#bioflux]
show "Surplus in wagon 1" sum(surplus)
warn "Wagon 1 holds extras" when sum(surplus) > 0
```

Bioflux is still read from the whole train, since only wagon 2 carries it.

To take extras out instead of warning about them, give wagon 1 an unloading inserter as well: the [two-way cargo](two-way-cargo.md) guide unloads whatever isn't on the list, then loads the list.

## Things to know

- **Read train contents counts both wagons.** If wagon 2 ever carries any of the three items, they count toward the 500 and wagon 1 ends up short by that much. The [wagon reader](#with-a-wagon-reader) version counts wagon 1 alone.
- **Why it waits for a stopped train.** An earlier version of this script loaded whenever something was missing. With no train at the stop, everything is missing, so the inserter picked up a hand and held it until the next train arrived, then dropped it in whatever the filter said. That was one uncounted hand per trip. When the destination doesn't unload everything, those extras stay aboard and build up until the wagon can't take a full load. If you used that version, empty the inserter's hand and take the extras out of the wagon once.
- **An empty chest pauses loading.** If the chest runs out of the item being loaded, the inserter waits for it rather than moving to the next item.
- **Bioflux is "at least 500".** This script doesn't load it. Whatever fills wagon 2 decides whether it goes over.
- **Bioflux spoils.** If it spoils while the train waits, the count falls below 500 and the train waits until it is topped up.
