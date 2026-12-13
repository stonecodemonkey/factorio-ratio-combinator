# Fulgora scrap overflow

Keep a scrap recycling line running when one product's storage fills up. Scrap recycles into twelve products at once; when the chest for any one of them is full, its sorting inserter stops, the recycler's output backs up, and the whole line stalls. Send the surplus of a full product to a separate recycler loop that destroys it, and everything else keeps flowing.

One Ratio combinator reads every storage chest and tells the overflow inserters what to take out.

![Storage chests of solid fuel, ice and holmium ore, each with an overflow inserter onto a belt to a recycler; only solid fuel is on the belt. The Ratio combinator shows "Products over the cap: 1" and "Fullest: solid-fuel"](images/fulgora-scrap-overflow.png)

## The script

```ratio
-- Fulgora scrap overflow: when a product's storage passes its cap, take the
-- surplus out to a void recycler loop, until it's back below the cap by a margin.
-- Red input:  the storage chests, wired together (Read contents).
-- Red output: every overflow inserter (storage chest -> void loop),
--   with "Set filters" (whitelist).

input store = red_in

const cap      = 4k                     -- most to keep of each product
const margin   = 0.1                    -- dump down to 10% below the cap
const keep_all = {#holmium-ore: 1}      -- never dump these

mem dumping = {}
let dump = max(dumping where store[sig] > cap * (1 - margin),     -- keep on until below the margin
               store where it > cap and keep_all[sig] == 0 each 1) -- start above the cap
dumping := dump

out dump

show "Products over the cap" count(dump)
show "Fullest" argmax(store where keep_all[sig] == 0)
warn "Holmium storage full" when store[#holmium-ore] > cap
```

## Building it

1. **The void loop:** one recycler whose output drops into a chest, and an inserter that puts everything in that chest back into the same recycler. Each pass destroys three quarters of what goes in.
2. **Overflow inserters:** beside each storage chest, an inserter from that chest towards the void loop, onto a belt that leads to the void recycler.
3. **Wire the storage chests:** connect them to each other with red wire, and one of them to the Ratio combinator's **input**.
4. **Wire the overflow inserters:** a red wire from the combinator's **output** to every overflow inserter. Turn on **Set filters** (whitelist) on each.
5. Paste the script and set `cap`.

## How it works

- **One wire, many inserters.** The combinator sends the products to dump as filters to every overflow inserter at once. Each inserter only finds its own chest's product, so only the inserter at a full chest moves.
- **A margin stops chatter.** A product starts dumping above `cap` and stops only once it is 10% below. Without the margin, the overflow inserter would start and stop with every item the sorter adds.
- **Why a separate loop.** From the game data: five scrap products recycle into themselves (solid fuel, ice, steel plate, stone and holmium ore), and the others break down into plates, plastic, circuits, stone bricks and iron ore. Sending the surplus back into the main sorting would feed those straight back into the chests you are emptying. The void loop recycles until nothing is left.
- **Holmium is kept.** `keep_all` lists products never to dump. Holmium ore is the reason to be on Fulgora.

## Changing it

- **Different caps:** use a bundle, `const cap = {#solid-fuel: 2k, #ice: 1k, #stone: 1k}`, and compare `it > cap[sig]` and `store[sig] > cap[sig] * (1 - margin)`.
- **Keep more products:** add them to `keep_all`, for example processing units if you ship them off-world.

## Things to know

- **The void loop is slow for its size.** A recycler works through items at its own speed; if one product floods it, add a second recycler to the loop.
- **Quality items** count separately: a chest of rare steel has its own signal, and the cap applies to each quality on its own.
- **Unwired storage** is invisible to the script. Every storage chest has to be on the red wire.
