# Steered belt merge

Merge several full belts onto one and take the same amount from each, or any shares you choose. Merging with plain splitters favours the last belt in: three belts merged in a staircase give 25%, 25% and 50%. Here, each splitter gets a Ratio combinator that counts what comes out and what came in on its left, and switches the splitter's input priority to whichever side is behind its share.

Use it to drain several mining fields evenly, so no patch runs dry long before the others, or to take evenly from several smelter columns or unloading stations. It works the same on every belt, from yellow to turbo.

![Three full turbo belts of iron, copper and stone running north into a staircase of two turbo splitters, merged onto one belt carrying all three. Two Ratio combinators beside the splitters show "Target share from the left, %: 50" with "Measured share from the left, %: 50.26", and "Target share from the left, %: 66.67" with "Measured share from the left, %: 66.83"](images/steered-belt-merge.png)

## The script

```ratio
-- Steered merge: takes a set share of the merged belt from the splitter's
-- left input, by switching its input priority between left and right.
-- One Ratio combinator per splitter.
-- Red input: the belt piece just before the splitter's left input.
-- Green input: the belt piece just after the splitter's output.
--   Both belt pieces: Read belt contents, Pulse.
-- Red output: #L = 1 or #R = 1, to the splitter.
--   Splitter: Set input side, left condition L > 0, right condition R > 0.

const share = 1/2        -- of the items going out, this share comes from the left
const slack = 8          -- items the left side may run ahead or behind

mem owed = 0             -- items the left input is behind its share
let behind = clamp(owed + sum(green_in) * share - sum(red_in), -slack, slack)
owed := behind

out red #L = 1 when behind > 0
out red #R = 1 when behind <= 0

mem went = 0             -- counted since the start, to check the split
mem took = 0
went += sum(green_in)
took += sum(red_in)

show "Target share from the left, %" 100 * share
show "Measured share from the left, %" if went > 0 then 100 * took / went else 0
```

Each splitter runs this script with its own `share`. For three equal sources, the first splitter takes 1/2 from each of its two sources, and the second takes 2/3 from the first splitter's belt and 1/3 from the third source.

![Close-up of the two splitters and their combinators: a red wire from the belt piece before each splitter's left input and a green wire from the piece after its output go to the combinator's input, and a red wire from its output goes to the splitter. The readings are 50 and 50.17, and 66.67 and 66.79](images/steered-belt-merge-readings.png)

The measured share starts a little high while the belts fill, then settles on the target.

## Building it

1. **Lay the staircase.** Sources 1 and 2 run into the first splitter's left and right inputs. Only its right output gets a belt, which runs two tiles on into the left input of the second splitter, placed one column to the right. Source 3 runs into the second splitter's right input. Its right output is the merged belt; its left output gets no belt.
2. **Turn on two belt readers per splitter.** On the belt piece just before the splitter's left input and the one just after its output, open the belt, tick **Read belt contents** and pick **Pulse**. The two tiles between the splitters give each combinator its own piece.
3. **Place a Ratio combinator beside each splitter.**
   - A **red wire** from the belt piece before the left input to the combinator's input.
   - A **green wire** from the belt piece after the output to the combinator's input.
   - A **red wire** from the combinator's output to the splitter.
4. **Set each splitter.** Open it, tick **Set input side**, and set the left condition to **L > 0** and the right condition to **R > 0**.

   ![A turbo splitter's window with its red wire. Under Circuit connection, Set input side is ticked with Left L > 0 and Right R > 0; the R signal shows 1. The splitter's own Input priority setting is greyed out and set to Right, following the circuit](images/steered-belt-merge-splitter.png)

   While **Set input side** is ticked, the splitter's own **Input priority** switch is greyed out and follows the circuit.
5. **Paste the script** into both combinators. Set `share` to `1/2` in the first and `2/3` in the second, and press **Apply**.

## How it works

- **It's the split, run backwards.** Every item that leaves the splitter adds `share` to what the left input is owed, and every item that came in on the left pays one back. The splitter takes from the left while it's owed, and from the right otherwise. The [steered belt split](steered-belt-split.md) uses the same account on its outputs.
- **It only matters when the merged belt is full.** If the sources together carry less than one belt, everything flows and there's nothing to choose. Once the merged belt is the bottleneck, input priority decides which source waits, and the steering takes from each in turn.
- **Priority, not a gate.** An input that has nothing to give doesn't hold the other one back. The splitter takes from the other side, and the merged belt stays full.
- **`slack` caps the account,** so a source that was empty for a while doesn't take everything for a while once it comes back.

Measured in game over two minutes, with three full sources on yellow, red, blue and turbo belts: every steered source was within 0.1 percentage points of its third, and a 50/30/20 split came out exact. The merged belt stayed 100% full, the same as the plain staircase beside it, which gave 25/25/50.

## Changing it

- **Weighted shares:** set each splitter's `share` to the left side's part of what leaves it. For 50/30/20, the first splitter takes 50 of its 80 from source 1, so `share = 5/8`, and the second takes 80 of 100 from the first splitter's belt, so `share = 4/5`.
- **Two sources, such as 70/30:** one splitter, one combinator, `share = 0.7`.
- **More sources:** add a splitter to the staircase for each extra source. For N equal sources, the shares are 1/2, 2/3, 3/4, and so on up to (N-1)/N. Five sources: `1/2`, `2/3`, `3/4`, `4/5`.

## Things to know

- **A short source gives all it has, and its partner makes up the rest.** Each splitter only knows its own two inputs. If source 1 can't fill its third, source 2, its partner at the first splitter, gives more, and source 3 still gives its third. In the test, a source that could only manage 20% of a turbo belt gave its 20%; source 2 gave 46.7% and source 3 33.3%.
- **Mixed items are fine.** `sum` counts every item, so sources carrying different items are drained by count, and the merged belt carries them all.
- **Nothing may take from the reader belts.** The pulse counts items entering a belt piece from the belt. An inserter taking from, or putting onto, a reader piece upsets the count. The game says so in the setting's tooltip.
- **One combinator per splitter.** A combinator has only a red and a green input, so each splitter's combinator reads only its own two belts.
- **Lanes stay as they are.** Splitters keep items in their lanes, so a source that only fills one lane still fills only that lane on the merged belt.
