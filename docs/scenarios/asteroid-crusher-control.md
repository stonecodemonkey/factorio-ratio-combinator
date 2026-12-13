# Asteroid crusher control

Keep a platform's chunk belt from clogging and its crushers from stalling. Collectors pick up only the chunk types that are short, so the belt holds a steady stock and nothing has to be thrown overboard. Crushers load the chunk quality the belt holds most of and set their recipe to match, so quality chunks are crushed instead of piling up.

Two Ratio combinators do it, each reading the same belt: one sets the collectors' filters, one feeds a crusher. Use either on its own.

![The crusher feed on a test platform: a belt loop of metallic chunks in every quality above two crushers; on the left 11 vanilla combinators feed one crusher, on the right one Ratio combinator feeds the other, showing "Loading: normal", "Chunks on belt: 110", "Legendary: 5" and "Epic: 15"](images/asteroid-crusher-control.png)

## The collectors

```ratio
-- Asteroid collectors: keep at least 200 of each chunk type on the belt.
-- A collector picks up only the chunk types that are below their target.
-- Red input: the chunk belt (Read belt contents, Hold, Entire belt).
-- Green output: every asteroid collector, with "Set filters" on.

input belt = red_in

const target = {#metallic-asteroid-chunk: 200, #carbonic-asteroid-chunk: 200,
                #oxide-asteroid-chunk: 200}

let short = target - belt where it > 0

out green short each 1

show "Collecting" count(short)
show "Metallic" belt[#metallic-asteroid-chunk]
show "Carbonic" belt[#carbonic-asteroid-chunk]
show "Oxide" belt[#oxide-asteroid-chunk]
```

## The crushers

```ratio
-- Crusher feed: picks the metallic chunk quality with the most chunks on the belt,
-- sets the inserter's filter to it and the crusher's recipe to the same quality.
--
-- Wiring:
--   Belt (Read belt contents, Hold, Entire belt) -> red wire -> this combinator's input.
--   This combinator's output -> green wire -> the inserter.
--     Inserter: Set filters, whitelist.
--   This combinator's output -> red wire -> the crusher.
--     Crusher: Set recipe on; nothing else on that wire.
-- Keep the crusher off the green wire: an item signal there would set a recipe that
-- makes metallic chunks (reprocessing).

const crushing = #metallic-asteroid-crushing   -- or #advanced-metallic-asteroid-crushing

input belt = red_in

let chunks = belt where sig.base == #metallic-asteroid-chunk and it > 0
let best = argmax(chunks)

-- A recipe change interrupts the crusher, so only switch when the current
-- quality has run out or another has half as many again.
mem pick = none
pick := best when pick == none or chunks[pick] == 0 or chunks[best] > chunks[pick] * 1.5

out green {pick: 1} when pick != none
out red {with_quality(crushing, pick.quality): 1} when pick != none

show "Loading" pick.quality
show "Chunks on belt" sum(chunks)
show "Legendary" chunks[#metallic-asteroid-chunk@legendary]
show "Epic" chunks[#metallic-asteroid-chunk@epic]
show "Rare" chunks[#metallic-asteroid-chunk@rare]
show "Uncommon" chunks[#metallic-asteroid-chunk@uncommon]
show "Normal" chunks[#metallic-asteroid-chunk]
```

## Building it

1. **Read the belt:** pick a belt piece on the chunk loop. In its circuit settings, turn on **Read belt contents**, **Hold** and **Entire belt**. Run a red wire from it to the **input** of both combinators.
2. **Collectors:** a green wire from the collectors' combinator **output** to every asteroid collector. Turn on **Set filters** on each.
3. **A crusher:** a green wire from the crusher combinator's **output** to the inserter that loads the crusher from the belt (Set filters, whitelist), and a red wire to the crusher itself (Set recipe). Nothing else goes on the crusher's wire.
4. Paste each script into its combinator.

## How it works

- **Collect what's short.** `target - belt where it > 0` is every chunk type below its target. A collector with Set filters on and no filter signal stops collecting, checked in game, so when every type is stocked the collectors rest and the belt never overfills.
- **Crush what's most common.** `argmax` over the belt's metallic chunks picks the quality with the most chunks. The inserter filters on that quality and the crusher's recipe is set to the same quality, on the same tick.
- **Switch sparingly.** A recipe change waits for the craft in progress and clears the leftover chunk out of the crusher (measured on an assembler; the crusher scene checks it), so the pick changes only when its quality runs out or another quality has half as many again.

## Changing it

- **Other chunk types:** copy the crusher combinator and change `#metallic-asteroid-chunk` and `crushing` to the carbonic or oxide ones, one combinator per crusher type.
- **Advanced crushing:** set `crushing` to `#advanced-metallic-asteroid-crushing`.
- **More stock:** raise the collector targets for a longer belt.
- **Switch more or less readily:** change the `1.5`.

## Things to know

- **Read the belt, not the collectors.** A collector holding chunks in its hand doesn't count, and wiring the collectors as inputs would make their own contents into filters.
- **Keep the crusher's wire clean.** An item signal on the crusher's wire sets a reprocessing recipe, which turns chunks back into chunks.
- **Promethium chunks** (from the shattered planet run) need their own target: add `#promethium-asteroid-chunk: 200`.
