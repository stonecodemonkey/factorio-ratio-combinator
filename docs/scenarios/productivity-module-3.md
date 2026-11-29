# Productivity module 3

Make productivity module 3 in one electromagnetic plant, fed by robots, without letting biter eggs pile up and hatch.

The recipe needs 4 productivity module 2, 5 advanced circuits, 5 processing units and 1 biter egg. The first three keep forever, so the plant's requester chest always asks for 100 of each. A biter egg spoils after 30 minutes and **hatches into a big biter** when it does, so the chest asks for an egg only when:

- there is no egg already in the plant or in the inserter's hand, and
- the passive provider chest that collects the modules has room for what that egg will make.

![An electromagnetic plant making productivity module 3, its requester chest and passive provider chest below it, and a Ratio combinator showing "Egg requested: no", "Modules stored: 798", "Room left: 1602" and "Biter Eggs: 4"](images/productivity-module-3.png)

## The script

```ratio
-- Productivity module 3: keep the plant's requester chest stocked, but ask for
-- a biter egg only when the plant needs one and there is room for the module.
-- Red input:   the electromagnetic plant (Read contents) and the inserter
--              from the requester chest to the plant (Read hand contents, Hold).
-- Green input: the passive provider chest (Read contents).
-- Red output:  the requester chest only (Set requests, no manual requests).
input feed   = red_in
input stored = green_in

const stock    = {#processing-unit: 100, #advanced-circuit: 100, #productivity-module-2: 100}
const capacity = 48 * #productivity-module-3.stack   -- passive provider: 48 slots
const headroom = 20                                  -- room for every egg on hand, with +50% productivity

let egg_coming = feed[#biter-egg] > 0                -- in the plant or the inserter's hand
let room       = stored[#productivity-module-3] <= capacity - headroom
let want_egg   = not egg_coming and room

out red stock
out red #biter-egg = 1 when want_egg

show "Egg requested" want_egg
show "Modules stored" stored[#productivity-module-3]
show "Room left" capacity - stored[#productivity-module-3]
show "Biter Eggs" feed[#biter-egg]
```

## Building it

1. **Electromagnetic plant:** turn on **Read contents** and leave **Include in crafting** off.
2. **Inserter from the requester chest into the plant:** turn on **Read hand contents**, mode **Hold**.
3. **Red wire to the input:** connect the plant and that inserter to the Ratio combinator's input.
4. **Passive provider chest:** turn on **Read contents** and run a **green** wire from it to the combinator's input.
5. **Red wire from the output:** connect the combinator's output to the requester chest, and nothing else. Turn on **Set requests**, turn **Read contents off**, and delete any requests set by hand.

The input and output red wires must stay separate networks. Hover over each entity to check: the plant and its inserter share one red network ID, and the requester chest has a different one, shared only with the combinator's output.

## How it works

- **`stock`** is requested every tick, so the chest always holds 100 of each long-lasting ingredient.
- **`egg_coming`** is true while an egg is in the plant or in the inserter's hand. Eggs in the requester chest, or on a robot flying to it, are already counted by the chest's own request.
- **`room`** is true while the module chest has more than `headroom` free spaces. It holds 48 stacks of 50, so 2,400 modules.
- **`want_egg`** puts 1 egg on the chest's request list. The other three items stay requested whatever happens to eggs.

The combinator shows whether an egg is requested, how many modules are stored, the room left and how many eggs are in the plant and the inserter's hand.

## Changing it

- **Bigger or smaller stocks:** edit `stock`.
- **A different module chest:** set `capacity` to its slot count times 50. A steel chest or any logistic chest has 48 slots.
- **Stop sooner:** raise `headroom`. To keep a fixed number of modules in stock rather than filling the chest, set `capacity` to that number.

## Things to know

- **Robots bring eggs in full loads.** A logistic robot fills its whole cargo even when the chest asks for less. With Worker robot cargo size research a robot carries 4, so a request for 1 egg brings 4. That's fine: no more are requested until all of them are used, which takes about 2 minutes at one craft per 30 seconds.
- **That is why `headroom` is 20.** Up to about 6 eggs can be in the chest, the plant and the inserter's hand at once, and each makes about 1.5 modules with the plant's +50% productivity. The module chest must have room for all of them, or the plant stops with eggs inside and they hatch.
- **Never turn on Read contents on the requester chest.** The chest would put its contents onto the wire it takes requests from. The two add up, so every item it holds raises its own request, and the chest fills without limit.
- **Keep the output wire to the chest alone.** Anything else on that network that reports items adds to the requests.
