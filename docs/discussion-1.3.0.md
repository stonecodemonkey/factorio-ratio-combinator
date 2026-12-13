# Ratio 1.3.0: values and icons inside show labels

Ratio 1.3.0 lets a `show` label hold values, and draws signals inside a label as icons. The main use is billboards that list things that change, such as the top items in a chest.

## Values inside the label

Until now, a `show` line was a fixed label and one value:

```
show "Empty slots" pad[#E]
```

Now you can put `{}` in the label for each value and list the values after it, separated by commas:

```
show "Empty slots: {}" pad[#E]
show "{}  {}" best, pad[best]
```

When a value is a signal, such as the result of `argmax`, it's drawn as the item's icon with its quality badge. So `show "{}  {}" best, pad[best]` gives one row with the icon of whatever is on top right now and its count.

- `{1}`, `{2}` pick a value by position and can repeat it: `show "{2} x {1}" best, pad[best]`.
- `{{` and `}}` are literal braces.
- Every `{}` needs a value and every value needs a `{}`. If one is missing, the editor tells you which.

The icons show everywhere a `show` line appears: on billboards, in the editor's live values, and in the alt-mode text above a combinator.

## Example: top 10 on a landing pad

Previously a billboard needed two rows per item, one for the name and one for the count, so an extra-large screen held five. Now each item takes one row. Wire a cargo landing pad (Read contents, and Read empty slots for `#E`) to an extra-large billboard with a red wire:

```
input pad = red_in

let items = pad where sig.kind == item and it > 0
let a1 = argmax(items)
let r1 = items where sig != a1
let a2 = argmax(r1)
let r2 = r1 where sig != a2
let a3 = argmax(r2)
-- ... and so on down to a10

show "Empty slots {}" pad[#E]
show "1.  {}  {}" a1, items[a1] when a1 != none
show "2.  {}  {}" a2, items[a2] when a2 != none
show "3.  {}  {}" a3, items[a3] when a3 != none
-- ... down to 10
```

The billboard tutorial on GitHub has a shorter version with the top 3: https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/billboards.md

## Billboard stacks

Billboards now stack to 50 (medium), 20 (large) and 10 (extra-large), and one full stack of each fills a rocket. Before, all three stacked to 10 and had no weight.

## Your scripts

Existing scripts work unchanged. A label without `{}` shows exactly as before. The only exception is a label that already contains `{}` or `{1}` as plain text: it now gets an error that points at the label. Write `{{}}` to keep the braces.

Questions, bugs and ideas are welcome in this thread.
