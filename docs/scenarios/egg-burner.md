# Egg burner

Burn pentapod eggs before they hatch. A chest of eggs on Gleba is safe only while the eggs are fresh: a stack that spoils hatches into a wriggler, right inside your base. A Ratio combinator reads how many eggs in the chest hatch within the next 2 minutes and switches on an inserter set to take the most spoiled eggs first. It feeds them to a heating tower until they're gone, and leaves the fresh eggs alone.

![A steel chest of pentapod eggs, a fast inserter moving eggs into a burning heating tower, and the Ratio combinator below the chest showing "Eggs in chest: 43", "Hatching within 2 min: 5" and "Burning: yes"](images/egg-burner.png)

## The script

```ratio
-- Egg burner: burns pentapod eggs before they hatch. An inserter set to take
-- the most spoiled eggs first moves them into a heating tower, but only while
-- some stack in the chest hatches within the margin, so fresh eggs stay.
-- Red input: the egg chest, wired straight to this combinator.
-- Red output: #E = 1 while eggs are close to hatching.
--   Burner inserter (chest -> heating tower): spoil priority "Spoiled first",
--   Enable/disable with condition E > 0.

const margin = 2min                    -- burn eggs that hatch within this

let soon = spoiling(margin)[#pentapod-egg]

out red #E = 1 when soon > 0

show "Eggs in chest" red_in[#pentapod-egg]
show "Hatching within 2 min" soon
show "Burning" soon > 0
```

## Building it

1. **Place the egg chest, an inserter and a heating tower** in a row: the inserter takes from the chest and puts into the tower. A fast inserter is plenty; a heating tower burns 8 eggs a second.
2. **Set the inserter's spoil priority to Spoiled first.** Open the inserter and pick it under **Spoil priority**. It then takes from the stalest stack in the chest, wherever it is.
3. **Place a Ratio combinator** and run a **red wire from the chest to the combinator's input**. The wire must go straight from the chest to the combinator, with nothing in between; see [Things to know](#things-to-know).
4. **Run a red wire from the combinator's output to the inserter.** On the inserter, tick **Enable/disable** with the condition **E > 0**.
5. **Paste the script** and press **Apply**.

![The same build about 80 seconds later: "Eggs in chest: 37", "Hatching within 2 min: 17", "Burning: yes", as the second stack comes within 2 minutes of hatching](images/egg-burner-burning.png)

## How it works

- **`spoiling(margin)` looks inside the chest.** A wire carries only how many of each item a chest holds, not how fresh they are. `spoiling(2min)` reads the chests wired straight to the combinator's input and counts the items in stacks that spoil within 2 minutes. `[#pentapod-egg]` picks out the eggs.
- **The inserter does the choosing.** Ratio only says when to burn. Spoiled first makes the inserter take from the stalest stack, which is the one about to hatch, so the script never needs to know which slot it's in.
- **It stops on its own.** Once the last near-hatching egg is in the tower, `soon` falls to 0, `E` goes off, and the inserter stops. The fresh eggs stay in the chest until they too come within 2 minutes.
- **A whole stack hatches at once.** Every egg in a stack shares one spoil timer, so a stack is either all safe or all due. The count jumps from 0 to the size of a stack, and the burner takes the whole stack. In the picture above, the second stack has just come into the window, and its 17 remaining eggs are all due.
- **Heat isn't the point.** A heating tower burns fuel even when it is already hot, so it's a safe sink for eggs. Its heat can warm nearby buildings, or go to waste.

![Near the end: "Eggs in chest: 24", "Hatching within 2 min: 5". The second stack is almost gone and the fresh stack of 20 is untouched](images/egg-burner-end.png)

## Changing it

- **A wider margin:** raise `margin` if the inserter can't keep up, such as a full chest of stacks that all come due together. A fast inserter moves about 150 eggs a minute.
- **Other items:** any item that spoils works, such as `#bioflux` or `#yumako`, but most items only turn into spoilage, which is harmless. Eggs are the ones worth burning.
- **Use them instead:** point the inserter at a biochamber or a chest that feeds one, instead of a heating tower, and the eggs that are about to hatch are used first.
- **Several chests:** wire each egg chest to the combinator's input. `spoiling` adds them all up. Give each chest its own inserter and tower, or one combinator per chest.

## Things to know

- **Wired straight to the combinator.** `spoiling` reads the chests whose red or green wire runs directly to the combinator's input: the wooden, iron and steel chests and the logistic chests. A chest reached through a pole or another building on the way isn't found. A chest that isn't there just reads 0.
- **Read once a second.** The chest is looked at, at most, once a second, so the count can trail by up to a second. Near the end, the inserter can take an egg or two more after the near-hatching stack is gone. With Spoiled first, those come from the next stalest stack.
- **Don't top up stacks.** When fresh eggs land on a stack, the game averages the stack's freshness by count: 10 eggs due in 10 seconds plus 10 fresh eggs make 20 eggs due in about 7.5 minutes. Nothing is lost, but the stack you see as "fresh" holds eggs that were close to hatching. Where you can, let each batch start its own stack, so it keeps its own timer.
- **Eggs spoil in 15 minutes.** A fresh egg lasts 15 minutes on Gleba; the 2-minute margin leaves 13 minutes for them to be used first.
- **Pentapods die off Gleba.** A wriggler that hatches on another planet dies at once, so this build matters on Gleba.
