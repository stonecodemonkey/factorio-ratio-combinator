# Steered belt split

Split one belt evenly three ways, or in any shares you like, with a plain staircase of splitters and no balancer. Splitters split 1:1, so a vanilla 1 → 3 split needs a balancer that loops items back into itself. Here, each splitter gets a Ratio combinator that counts what comes in and what goes out its left side, and switches the splitter's output priority to whichever side is behind its share.

The same build gives weighted splits, such as 40/30/20/10 or 2:1, that no arrangement of splitters makes on its own. It works the same on every belt, from yellow to turbo.

![A full turbo belt running north into a staircase of two turbo splitters with three outputs. Two Ratio combinators beside the splitters show "Target share left, %: 50" with "Measured share left, %: 49.96", and "Target share left, %: 33.33" with "Measured share left, %: 33.32"](images/steered-belt-split.png)

## The script

```ratio
-- Steered splitter: sends a set share of the items coming in to the left
-- output, by switching the splitter's output priority between left and right.
-- One Ratio combinator per splitter.
-- Red input: the belt piece just after the splitter's left output.
-- Green input: the belt piece just before the splitter.
--   Both belt pieces: Read belt contents, Pulse.
-- Red output: #L = 1 or #R = 1, to the splitter.
--   Splitter: Set output side, left condition L > 0, right condition R > 0.

const share = 1/3        -- of the items coming in, this share goes left
const slack = 8          -- items the left side may run ahead or behind

mem owed = 0             -- items the left output is behind its share
let behind = clamp(owed + sum(green_in) * share - sum(red_in), -slack, slack)
owed := behind

out red #L = 1 when behind > 0
out red #R = 1 when behind <= 0

mem came = 0             -- counted since the start, to check the split
mem went = 0
came += sum(green_in)
went += sum(red_in)

show "Target share left, %" 100 * share
show "Measured share left, %" if came > 0 then 100 * went / came else 0
```

Each splitter runs this script with its own `share`. For three equal outputs, the first splitter sends 1/3 left and the second sends 1/2 of the rest.

![Close-up of the two splitters and their combinators: a red wire from the belt piece after each splitter's left output and a green wire from the piece before it go to the combinator's input, and a red wire from its output goes to the splitter. The readings are 50 and 49.99, and 33.33 and 33.33](images/steered-belt-split-readings.png)

## Building it

1. **Lay the staircase.** Run the belt into the left input of the first splitter. Its left output is output 1. Its right output runs one tile on into the second splitter, placed one column to the right so that this belt enters its left input. The second splitter's left output is output 2 and its right output is output 3.
2. **Turn on two belt readers per splitter.** On the belt piece just before the splitter and the one just after its left output, open the belt, tick **Read belt contents** and pick **Pulse**.

   ![A turbo belt's window with its red wire: Read belt contents ticked and Pulse selected under Output](images/steered-belt-split-reader.png)
3. **Place a Ratio combinator beside each splitter.**
   - A **red wire** from the belt piece after the left output to the combinator's input.
   - A **green wire** from the belt piece before the splitter to the combinator's input.
   - A **red wire** from the combinator's output to the splitter.
4. **Set each splitter.** Open it, tick **Set output side**, and set the left condition to **L > 0** and the right condition to **R > 0**.

   ![A turbo splitter's window with its red wire. Under Circuit connection, Set output side is ticked with Left L > 0 and Right R > 0; the R signal shows 1. The splitter's own Output priority setting is greyed out and set to Right, following the circuit](images/steered-belt-split-splitter.png)

   While **Set output side** is ticked, the splitter's own **Output priority** switch is greyed out and follows the circuit, and the switch's position shows the side it's on right now.
5. **Paste the script** into both combinators. Set `share` to `1/3` in the first and `1/2` in the second, and press **Apply**.

Keep each combinator's wires to its own splitter's belt pieces. If two combinators share a wire, they read each other's belts.

## How it works

- **It keeps a running account.** Every item that enters the splitter adds `share` to what the left side is owed, and every item that leaves on the left pays one back. The splitter gets left priority while the left side is owed something, and right priority otherwise.
- **Priority, not a gate.** Output priority sends everything to one side while that side has room, and overflows to the other side when it's full. No item is held back, so the split never costs throughput.
- **It switches fast.** A splitter takes its new priority 2 ticks after the signal changes. On a full turbo belt each splitter switches several times a second, and that's fine.
- **`slack` caps the account.** It stops the count running away while one side is backed up. Without it, a left belt that was blocked for a minute would take everything for a minute afterwards to catch up.
- **Counts, not items.** `sum` adds every item on the belt, so mixed belts split by total count, and the lanes stay as they are.

Measured in game over two minutes, on yellow, red, blue and turbo belts, both full and part full, with every output flowing: each steered output was within 0.1 percentage points of its target. In any 10 seconds, the worst was under 2 points on a yellow belt, a handful of items. The throughput matched a vanilla splitter tree carrying the same belt.

## Changing it

- **Weighted shares:** set each splitter's `share` to its output's part of what reaches that splitter. For 3:2:1, the first sends 3/6 left, so `share = 1/2`, and the second sends 2/3 of the rest, so `share = 2/3`. For 40/30/20/10 over three splitters: `0.4`, `0.5` and `2/3`.
- **A two-way split, such as 70/30:** one splitter, one combinator, `share = 0.7`.
- **More outputs:** add a splitter to the staircase for each extra output. For N equal outputs, the shares are 1/N, 1/(N-1), and so on down to 1/2. Five outputs: `1/5`, `1/4`, `1/3`, `1/2`.
- **Tighter in the short run:** `slack` is how far, in items, an output may drift from its share before the account stops counting. The tests used 8.

## Things to know

- **For 1 → 2, 1 → 4 or 1 → 8, use plain splitters.** A tree of splitters already splits a power of two evenly, with no combinators. This build is for the other counts and for weighted shares.
- **A blocked output doesn't move the others.** Each splitter keeps its own share of what reaches it. With output 2 of an even three-way split blocked, output 1 still gets a third and output 3 the rest.
- **Nothing may take from the reader belts.** The pulse counts items entering a belt piece from the belt. An inserter taking from, or putting onto, a reader piece upsets the count. The game says so in the setting's tooltip.
- **One combinator per splitter.** A combinator has only a red and a green input, and the outputs carry the same items, so one combinator can't tell them apart. Each splitter's combinator only needs its own two belts.
- **It splits; it can't merge.** Balancing several input belts onto several outputs at full throughput still needs a balancer, because items must cross between belts. Splitters don't move items between lanes either.
