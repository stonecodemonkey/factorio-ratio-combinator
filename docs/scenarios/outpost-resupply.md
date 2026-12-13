# Outpost resupply

Keep every defence outpost stocked with one train. Each outpost calls the train only when its ammo, repair packs or walls run low, takes exactly what it's missing, and sends the train back. Outposts that are fine stay closed, so the train never wastes a trip.

One Ratio combinator at each outpost does the calling and the unloading. The supply train waits at its depot until an outpost needs it.

![A supply depot and two outposts named Outpost supply on one track. The first outpost is stocked: its combinator shows "Items short: 0" and "Calling the train: no", and the train has driven past it. At the second, "Items short: 1", "Most short: piercing-rounds-magazine" and "Calling the train: yes", and the inserter unloads ammo from the wagon](images/outpost-resupply.png)

## The script

```ratio
-- Outpost resupply: open this outpost's stop when stock runs low, unload
-- exactly what is missing, then send the train back.
-- Red input:    the outpost chest (Read contents).
-- Green input:  the train stop, with "Read train contents" and
--               "Read stopped train" (#T) on.
-- Red output:   the train stop. Enable/disable: E > 0.
--               In the schedule, leave the outpost on "Circuit condition: check > 0".
-- Green output: the unloading inserter (wagon -> chest), with "Set filters",
--               "Set stack size" (S) and the enable condition I > 0.

input chest = red_in
input stop  = green_in

const target  = {#piercing-rounds-magazine: 400, #repair-pack: 100, #stone-wall: 200}
const reorder = 0.5        -- call the train when an item is below half its target
const hand    = 16         -- the inserter's largest hand size

let missing = target - chest where it > 0
let low     = target * reorder - chest where it > 0
let docked  = stop[#T] > 0
let unload  = missing where stop[sig] > 0          -- missing, and on the train
let open    = latch(on: count(low) > 0, off: count(missing) == 0)
let done    = docked and held(count(unload) == 0, 2s)

out red #E = 1 when open
out red #signal-check = 1 when done

when docked and not done:
    out green unload each 1
    out green #I = 1 when count(unload) > 0
    out green #S = clamp(min(unload), 1, hand)

show "Items short" count(missing)
show "Most short" argmax(missing / target)
show "Calling the train" open
```

## Building it

At each outpost:

1. **Wire the chest:** a red wire from the outpost's supply chest to the Ratio combinator's **input**.
2. **Wire the stop to the input:** a green wire from the train stop to the combinator's **input**. In the stop's circuit settings, turn on **Read train contents** and **Read stopped train**.
3. **Wire the stop to the output:** a red wire from the combinator's **output** to the same train stop. Turn on **Enable/disable** with the condition `E > 0`.
4. **Wire the unloading inserter:** a green wire from the combinator's **output** to the inserter that moves items from the wagon into the chest, and nothing else. Turn on **Set filters** and **Set stack size**, and set its enable condition to `I > 0`.
5. Give every outpost stop **the same name**, for example "Outpost supply", set `target` for the outpost, and paste the script.

The train:

1. **Load it at the depot** with a mix of everything the outposts use, for example with filtered wagon slots and inserters from a requester chest.
2. **Schedule:** "Supply depot", wait until **Inactivity 5 s**; then "Outpost supply", wait until **Circuit condition: check > 0**. Then back to the depot.

## How it works

- **Closed until needed.** An outpost's stop is disabled while its chest is fine. With every outpost closed, the train waits at the depot, and it leaves as soon as one opens: measured in game, a train with no open destination waits with "destination full" and sets off within a second of a stop being enabled.
- **Open until topped up.** `latch` opens the stop when any item falls below `reorder` of its target, and closes it only when nothing is missing. So one visit fills the chest completely.
- **Exact unloading.** The inserter's filters are the items that are both missing and on the train. Each filter drops as its item reaches the target, and the stack size is never larger than what is still missing, so nothing is overfilled.
- **Back to the depot.** Once nothing more can be unloaded for 2 seconds, the combinator sends `check` and the train leaves.

## Changing it

- **What to stock:** change `target`. Add flamethrower ammo, rockets or repair packs as you need them.
- **Fewer trips:** lower `reorder`, so an outpost waits until it's lower before calling.
- **More outposts:** copy the station; nothing else changes. If two outposts call at once, the train serves one, reloads, and serves the next.

## Things to know

- **Keep the inserter's wire separate.** The train stop puts the train's contents on every wire touching it. That's why the stop uses the green input and the red output, and the inserter has the green output to itself.
- **Automatic trains only.** A train in manual mode at the stop doesn't count as stopped, so the outpost sees no train.
- **One outpost per trip.** The train goes back to the depot after each outpost. With many outposts far apart, add a second train.
