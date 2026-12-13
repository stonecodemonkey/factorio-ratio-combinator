# One-assembler mall

Build a whole mall from one assembler. Pick the items you want kept in stock, and the assembler makes whichever is furthest below its target, requests the ingredients for it, and moves on to the next once it's topped up. Early in a game it replaces a dozen assemblers; later it keeps the odd items in stock that aren't worth a line of their own.

One Ratio combinator reads the logistic network, sets the assembler's recipe and the requester chest's requests.

![A roboport, storage chests of ingredients and mall items, and an assembler making inserters between its requester chest and an output chest; the Ratio combinator shows "Making" with the inserter icon, "Items short: 2" and "Most short" inserter "53 of 200"](images/one-assembler-mall.png)

## The script

```ratio
-- One-assembler mall: make whichever item is furthest below its target,
-- and request its ingredients.
-- No input wire: reads the logistic network the combinator stands in.
-- Red output:   the assembler, with "Set recipe" on. Nothing else on this wire.
-- Green output: the requester chest that feeds the assembler, with "Set requests"
--               and "Trash unrequested" on.

const target = {#transport-belt: 400, #underground-belt: 100, #splitter: 50,
                #inserter: 200, #fast-inserter: 100, #electric-mining-drill: 50}
const batch  = 10          -- crafts' worth of ingredients to request

let stock = logistics.contents
let short = target - stock where it > 0
let worst = argmax(short / target)

-- Stay on an item until it's at target, so the assembler isn't switched
-- in the middle of a batch.
mem pick = none
pick := worst when pick == none or short[pick] == 0

out red {pick: 1} when pick != none
out green recipe(pick).ingredients * batch when pick != none

show "Making {}" pick when pick != none
show "Items short" count(short)
show "Most short {}  {} of {}" worst, stock[worst], target[worst] when worst != none
warn "No logistic network here" when not logistics.exists
```

## Building it

1. **Place the assembler** inside your logistic network, with a **requester chest** and an inserter feeding it, and an inserter from the assembler into a **passive provider chest**.
2. **Place the Ratio combinator** inside the same logistic network. It needs no input wire.
3. **Wire the assembler:** a red wire from the combinator's **output** to the assembler. Turn on **Set recipe**.
4. **Wire the requester chest:** a green wire from the combinator's **output** to the requester chest. Turn on **Set requests**, and **Trash unrequested** so ingredients of the last item go back to storage.
5. Set `target` and paste the script.

## How it works

- **The most short item, as a share.** `short / target` is how far below target each item is, from 0 to 1, so 50 missing belts out of 400 count for less than 20 missing drills out of 50. `argmax` picks the worst.
- **No switching mid-batch.** `pick` changes only when the current item reaches its target, so the assembler finishes what it started.
- **Ingredients follow the recipe.** `recipe(pick).ingredients` is one craft's ingredients; times `batch`, it's the request for the requester chest. When the pick changes, the requests change with it, and **Trash unrequested** sends the leftover ingredients back.
- **A recipe change waits for the craft in progress.** Measured in game: the assembler finishes the current craft, then moves the finished item and every leftover ingredient into a separate output slot, and the new recipe waits until that slot is empty. The output inserter takes them out with the products, and the passive provider chest returns the ingredients to the network.

## Changing it

- **What to stock:** edit `target`. Anything with a recipe the assembler can make works; the request follows each recipe on its own.
- **Faster turnover:** raise `batch` so the requester chest holds more at once.
- **Assembling machine 3** for recipes with fluids? This script requests items only; keep fluid recipes on their own assemblers.

## Things to know

- **Intermediates** like gears and circuits come from the logistic network. Keep them stocked, or add them to `target` too, and the mall makes its own.
- **One item at a time.** A big shortage of one item holds the others back until it's done. Smaller targets keep it switching more often.
- **Only researched items.** The assembler ignores the signal of a recipe you haven't unlocked, so an item in `target` that you can't make yet gets picked and then waits forever, holding up the rest. Add items to `target` as you research them.
- **Set recipe** reads every signal on its wires. Keep the requester's signals on the other colour, or the assembler would pick an ingredient as its recipe.
