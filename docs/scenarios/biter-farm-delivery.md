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
-- Red input:    the train stop, Read train contents.
-- Red output:   #D = 1 when loaded, wired back to the train stop.
--               Schedule at this stop: wait until "D > 0", then Biter-Production.
-- Green output: the inserter from the chest to the wagon.
--               Inserter: Set filters, Set stack size (S), enable when S > 0.
input train = red_in

const target  = {#processing-unit: 500, #steel-plate: 500, #flying-robot-frame: 500}
const bioflux = 500                           -- loaded elsewhere; the train waits for it

let missing = target - train where it > 0     -- what the train still needs
let item    = argmax(missing)                 -- one item at a time, most short first
let loaded  = count(missing) == 0 and train[#bioflux] >= bioflux

out green {item: 1} when item != none         -- the filter
out green #S = missing[item] when item != none  -- hand size: never more than needed
out red   #D = 1 when loaded                    -- loaded: depart

show "Loading" item
show "Still needed" missing[item]
show "Kinds short" count(missing)
show "Bioflux" train[#bioflux]
```

## Building it

1. **Train stop:** turn on **Read train contents**.
2. **Red wire:** connect the train stop to both the Ratio combinator's input and its output. The output sends `D` to the stop; the script ignores `D` when it reads the wire back.
3. **Green wire:** connect the combinator's output to the inserter that moves items from the chest into wagon 1. Keep the green wire off the train stop, or the train's contents become inserter filters.
4. **Chest inserter:** turn on **Set filters** (whitelist), **Set stack size** with signal `S`, and **Enable/disable** with the condition `S > 0`.
5. **Chest:** keep it stocked with all three items. A requester chest asking for 500 of each works well.
6. **Train schedule:** at this station, wait for the **circuit condition `D > 0`**, then go to **Biter-Production**.

## How it works

- **`missing`** is the target minus what the whole train already holds. Items at or over target drop out, and so does anything that isn't one of the three, such as Bioflux.
- **`item`** is whichever item is furthest short. The inserter is filtered to that one item.
- **`S`** caps the inserter's hand at what is still missing. With 7 steel to go, it picks up at most 7, whatever its hand size bonus. A larger `S` is simply capped at the inserter's normal hand size.
- **`loaded`** is true when nothing is missing and the train holds at least 500 Bioflux. Then `D` goes to the train stop and the schedule moves on.

The combinator shows which item it is loading, how many are still needed, how many kinds are short and the train's Bioflux.

## Changing it

- **Other amounts or items:** edit `target`. Add or remove entries freely; the rest of the script follows.
- **More or less Bioflux:** edit `bioflux`. Set it to 0 to ignore Bioflux.
- **Another destination:** that lives in the train schedule, not the script.

## Things to know

- **Read train contents counts both wagons.** If wagon 2 ever carries any of the three items, they count toward the 500 and wagon 1 ends up short by that much.
- **An empty chest pauses loading.** If the chest runs out of the item being loaded, the inserter waits for it rather than moving to the next item.
- **Bioflux is "at least 500".** This script doesn't load it. Whatever fills wagon 2 decides whether it goes over.
- **Bioflux spoils.** If it spoils while the train waits, the count falls below 500 and the train waits until it is topped up.
