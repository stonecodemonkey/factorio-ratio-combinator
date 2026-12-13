# Quality sorter

Keep the qualities you want and send the rest back to the recyclers, with a cap on each quality so the store doesn't fill with uncommon items. An upcycling loop makes far more low-quality items than high ones; a plain filter inserter keeps them all, or none.

One Ratio combinator reads the kept chest and the buffer chest after the assembler, and sets two inserters: one into the kept chest, one into the recycler.

![A recycler, the buffer chest of quality module 2s between two filter inserters, and the kept chest; the Ratio combinator shows "Kept: 54", "Legendary kept: 1" and "Going to recycling: 2"](images/quality-sorter.png)

## The script

```ratio
-- Quality sorter: keep each quality from keep_from up until the kept chest
-- holds `cap` of it; everything else goes back to recycling.
-- Red input:    the kept chest (Read contents).
-- Green input:  the buffer chest the assembler fills (Read contents).
-- Red output:   the inserter buffer -> kept chest, with "Set filters" (whitelist).
-- Green output: the inserter buffer -> recycler, with "Set filters" (whitelist).

input kept   = red_in
input buffer = green_in

const keep_from = rare     -- the lowest quality worth keeping
const cap       = 50       -- keep at most this many of each item and quality

let wanted  = buffer where sig.quality >= keep_from and (sig.quality == legendary or kept[sig] < cap)
let rest    = buffer where not (sig.quality >= keep_from and (sig.quality == legendary or kept[sig] < cap))

out red wanted each 1
out green rest each 1

show "Kept" sum(kept)
show "Legendary kept" sum(kept where sig.quality == legendary)
show "Going to recycling" count(rest)
```

## Building it

1. **The loop:** an assembler with quality modules puts its products into a **buffer chest** through an inserter. Two more inserters take from the buffer: one into a **kept chest**, one into a **recycler**, whose output goes back to the assembler's ingredients as usual.
2. **Wire the chests:** a red wire from the kept chest and a green wire from the buffer chest to the Ratio combinator's **input**.
3. **Wire the inserters:** a red wire from the combinator's **output** to the kept-chest inserter, and a green wire to the recycler inserter. On both, turn on **Set filters** (whitelist). Each inserter must touch only its own output wire.
4. Paste the script and set `keep_from` and `cap`.

## How it works

- **Wire signals carry quality.** A chest reports each item and quality as its own signal, and an inserter set to Set filters takes a filter for exactly that item and quality. So the script can name precisely what each inserter may move.
- **Kept or recycled, never both.** `wanted` is every buffer item at `keep_from` or better that is still under its cap; legendary items are always kept. `rest` is everything else. An item moves from one list to the other the moment its cap is reached.
- **The buffer never clogs.** Whatever the assembler makes always has somewhere to go.

## Changing it

- **Keep fewer tiers:** raise `keep_from` to `epic` to recycle rare items too.
- **Bigger store:** raise `cap`, or give each quality its own cap with an `if`: `kept[sig] < (if sig.quality == epic then 200 else 50)`.
- **Recycle legendary items too:** remove `sig.quality == legendary or` from both lines, so legendary items stop at the cap like the rest.

## Things to know

- **One product per sorter.** An inserter takes up to five filters, enough for every quality of one item. A buffer holding several products needs a sorter each, or the filter lists run out.
- **Keep the wires apart.** If the kept-chest inserter also sees the buffer's wire, every item in the buffer becomes one of its filters.
- **A recycler returns ingredients, not the item.** Recycling a quality module gives back its ingredients at the module's quality, which the assembler uses again.
