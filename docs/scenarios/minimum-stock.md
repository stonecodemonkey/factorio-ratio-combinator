# Minimum stock

Keep a minimum stock of one item in the logistic network. The machines that make it run only while the network is short. When the stock falls below a low mark, the combinator turns them on. It turns them off again once the stock reaches a high mark. The machines don't sit idle in front of full chests, and on Gleba they don't fill storage with something that will spoil there.

This is a general template: change the item and the two marks, and it suits any item made by machines that can be switched on and off by a circuit condition. The example keeps nutrients on Gleba, with a Ratio combinator switching four biochambers.

![Four biochambers making nutrients around a Ratio combinator whose alt-mode text shows "Item: nutrients", "Manufacturing: no" and "Planet Wide: 11440"](images/minimum-stock.png)

## The script

```ratio
-- Minimum stock: runs the machines that make an item only while the
-- logistic network is short of it, from a low mark up to a high mark.
-- No input wire: reads the logistic network the combinator stands in.
-- Green output: #E = 1 while the machines should run.
--   Each machine: Enable/disable, condition E > 0.

const item = #nutrients
const ON_BELOW = 10k   -- turn on below this many nutrients
const OFF_AT   = 15k   -- turn off at or above this

every 1s:
    let current = logistics.contents[item]

let enabled = latch(on: current < ON_BELOW, off: current >= OFF_AT)

out green #E = 1 when enabled

show "Item" item
show "Manufacturing" enabled
show "Planet Wide" current
```

## Building it

1. **Place the Ratio combinator inside a roboport's area.** It has no input wire, because it reads the logistic network it stands in.
2. **Paste the script** and set `item`, `ON_BELOW` and `OFF_AT`.
3. **Run a green wire** from the combinator's **output** to each machine that makes the item. You can chain the wire from one machine to the next.
4. **On each machine,** turn on **Enable/disable** and set the condition to `E > 0`.

## How it works

- **Two marks, not one.** `latch` turns the machines on when the stock drops below `ON_BELOW`, and turns them off when it reaches `OFF_AT`. Between the two marks the machines keep doing what they were doing. With a single mark the machines would flicker on and off around it, a few items at a time. With two marks they make one full batch of `OFF_AT - ON_BELOW`, here 5,000 nutrients, and then rest.
- **Read once a second.** The stock of a whole network changes slowly, so `every 1s` reads it once a second instead of 60 times. The `let` declared inside the block keeps its value between samples, and the rest of the program uses it as usual. Naming the item, `logistics.contents[item]`, asks the game for that one item only, so the read stays cheap however large the network is.
- **One signal to the machines.** `#E` is 1 while the latch is on, and nothing at all while it is off. The machines need no other logic.
- **Showing the state.** The alt-mode text shows the item, whether the machines are running and the network's current stock. In the screenshot the stock is 11,440, between the two marks, and the machines are off, because the stock last reached 15,000 and hasn't fallen below 10,000 since.

## Changing it

- **Another item:** set `item`, for example `#iron-gear-wheel` or `#bioflux`. Look up a name in [Appendix A: Signal names](../appendix-a-signal-names.md), or in VS Code with `ratio-check --signal "<words>"`.
- **Larger or smaller batches:** move the marks apart for longer runs and fewer switches, or closer together to hold the stock in a narrower band.
- **Faster reaction:** use `every 10t` or remove the `every` block, if the item is used up quickly. A whole second is plenty for most stocks.
- **Many items:** use one combinator per item. Each one's work stays small, and each set of machines gets its own switch.

## Things to know

- **It reads storage and provider chests.** Items in requester chests, in the machines or on belts don't count. A machine's output that hasn't been picked up yet doesn't count either, so the stock can rise a little past `OFF_AT` after the machines stop.
- **It sees only the network it stands in.** On Gleba, one network often covers the whole base, which is what "Planet Wide" means here. If a combinator stands outside every roboport's area, the network reads as empty, so the machines would run without stopping.
- **A stopped machine keeps its contents.** A disabled biochamber holds its ingredients and its unfinished product. On Gleba these still spoil, so keep the batch size to what the base uses before spoilage matters.
- **Biochambers need nutrients themselves.** When this combinator controls the biochambers that make nutrients, keep `ON_BELOW` high enough that the base never runs dry, or keep a separate nutrient supply for them.
