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
2. **Set the inserter's spoil priority to Spoiled first.** Open the inserter and pick it under **Spoil priority**. It then takes from the stalest stack in the chest, wherever it is. Set its **stack size to 1** too, so it takes one egg at a time and stops the moment no stack is due.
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

- **A wider margin:** raise `margin` if the inserter can't keep up, such as a full chest of stacks that all come due together. The heating tower burns each egg as it arrives, so the inserter's speed is the only limit: a fast inserter moves about 150 eggs a minute one at a time, and a bulk inserter swings just as fast. In practice the 2-minute margin is plenty: a bulk inserter set to a stack size of 1 kept a buffer chest of 800 eggs from hatching, with no misses.
- **Other items:** any item that spoils works, such as `#bioflux` or `#yumako`, but most items only turn into spoilage, which is harmless. Eggs are the ones worth burning: pentapod eggs on Gleba, and biter eggs (`#biter-egg`), which last 30 minutes and hatch big biters.
- **Use them instead:** point the inserter at a biochamber or a chest that feeds one, instead of a heating tower, and the eggs that are about to hatch are used first.
- **Several chests:** wire each egg chest to the combinator's input. `spoiling` adds them all up. Give each chest its own inserter and tower, or one combinator per chest.

## Spoilage too

Captive biter spawners run on bioflux, and bioflux spoils. The inserter that takes the eggs out of a spawner takes its spoilage too, so the egg chest collects both. The same burner can burn the spoilage, the moment it arrives: heating towers burn spoilage like any other fuel.

![Three captive biter spawners fed bioflux from requester chests, their eggs on a belt into a buffer chest, a burner inserter from the chest onto a belt that feeds three heating towers, and the Ratio combinator showing "Eggs: 443", "Hatching soon: 0", "Spoilage: 0" and "Hand: 0". A billboard beside it shows the eggs per second: Live 1.43, Last full minute 1.50, Spawners' worth 2.85, Total 2505](images/egg-burner-spawners.png)

This version sets the burner inserter's filter and its hand size by circuit, as well as switching it on:

```ratio
-- Egg burner with spoilage: burns eggs before they hatch, and sends spoilage
-- to the burner as soon as no eggs are due. An inserter set to take the most
-- spoiled items first moves them to the heating tower; this script sets its
-- filter and its hand size, so each swing takes as many as are due and never
-- a fresh egg.
-- Red input: the egg chest, wired straight to this combinator.
-- Red output: the burner inserter (chest -> heating tower): spoil priority
--   "Spoiled first", Set filters on (whitelist), Set stack size on (signal S),
--   Enable/disable with condition E > 0.

const margin = 2min                     -- burn eggs that hatch within this

input chest = red_in

let soon  = spoiling(margin)[#biter-egg]
let spoil = chest[#spoilage]
let eggs_due = soon > 0                 -- eggs first; spoilage waits for them

-- One kind at a time, so the hand can't fill up with fresh eggs:
-- a stack's eggs share one timer, so every egg counted in soon is due.
out red #biter-egg = 1 when eggs_due
out red #spoilage = 1 when not eggs_due and spoil > 0
out red #S = if eggs_due then soon else spoil   -- hand size: all that is due
out red #E = 1 when eggs_due or spoil > 0

show "Eggs" chest[#biter-egg]
show "Hatching soon" soon
show "Spoilage" spoil
show "Hand" if eggs_due then soon else spoil
```

- **On the inserter,** tick **Set filters** (whitelist) and **Set stack size** (signal S) in its circuit settings, beside **Enable/disable** on **E > 0** and spoil priority **Spoiled first**. The circuit replaces any filter or stack size set by hand.
- **Spoilage goes at once.** Whenever no egg is due, the filter is spoilage and the hand takes all of it.
- **One kind at a time.** While eggs are due, the filter is eggs only. With both filters set, Spoiled first would rank fresh eggs above spoilage, which has no timer, and a big hand could fill up with fresh eggs. Spoilage waits only the few swings it takes to burn a due stack.
- **A hand of everything due.** Every egg in a stack shares one timer, so all the eggs `soon` counts are due, and Spoiled first takes them before any other. A bulk inserter's hand holds up to 16 with research, so a due stack of 100 burns in 7 swings instead of 100.
- **Pentapod eggs** work the same way: use `#pentapod-egg`.

**Counting the eggs.** The billboard in the picture counts what the spawners make. The inserter that fills the egg chest is set to **Read hand contents**, **Pulse**, and wired red to a Ratio billboard running:

```ratio
-- Biter eggs per second: counts the eggs an inserter puts into a chest.
-- Red input: the inserter that fills the chest, set to Read hand contents, Pulse.

input hand = red_in      -- one-tick pulses, one per inserter swing

let eggs = (hand by sig.base)[#biter-egg]   -- any quality

mem total = 0
total += eggs

let per_s = rate(total, 1min) in /s      -- averaged over the last minute

every 1min:
    let last = (total - prev(total)) / 60   -- per second

show "[item=biter-egg] Eggs per second"
show "Live" per_s
show "Last full minute" last
show "Spawners' worth" per_s / 0.5   -- a captive spawner makes 0.5 a second
show "Total" total
```

It counts the inserter rather than the chest, because the burner and the robots take eggs out of the chest too. A captive spawner makes 0.5 eggs a second, so **Spawners' worth** below the number you built means some spawners are short of bioflux.

To build it, copy the string, click **Import string** in the game's blueprint library, and paste it. It is the build in the picture: three captive spawners with their bioflux requester chests, the egg chest, the burner and three heating towers, and the billboard. The combinator and the billboard come with the two scripts above already in them.

```text
0eNrlWktv4zgS/isE59DJjpS2ZMmO3UgDs0CAPSywi8ncksCgbNomIlNuUoon28h/36qiXknLHcua2/RFNB9ffVWsKhaZ/s6TtJB7o3TO59+5Wmba8vn9d27VRosU+7TYST7nS7HP1bP0E5VL49u9OGhp+KvHlV7JP/k8eH30uNS5ypV0EPTjZaGLXQIz54FXQdkisbnIVaa5x/eZVdQEUQgzHsUef+Fz/3o0e331foAJe8JMZ0EXzLiGMfJbIS0qtdzCtxNrclWTiq9iULpctFirFFZanGnlEhc53SujeLye8aa3lJ2obJ0Wf4LMb4VIgR/06czswPIeX2a7vTAiz4Auv6GOArcpGI3A6rt9ZkC+yXYwukllIvjrI+5BboTdLnSWLyrNVnyem0K2WMOqRVKs10QMx7pMFNU088IkmV8Ae7MxQGLlJzL90FIRWWqljDMMn18DuZc9Aiq9L3LeITM+d1tGf5ttmQzalulsdnxbsiI/si/Td0JBG21R1ZNEXv8gskPE9SAR01NEzAaJmJwiIhgN3J74jKgJgvPCZjqL/jZhE4QDN2Z8TtwE40EuF76XGXXJaBJ1UqRPvtJWGtilTvDp+5OsBR6EXejxeejRSdQn54GPTqM+PQe9I0N2Ur8+Dzw+CXx2Hnh0kl3CUX+nnPZ0yjDoL+O6r4ywv4xZXxlNAHdXwB1CglHjqZMywS7V3qVIXCs3G151Ln7IlV0somEsgr+GRTyERXWADmYx6b3rbRKn7Xr/eicI+sroX/AEYV8Z/SueYNxTxrh/NgmixjXxWO1CDQahhkdQw0GowRHU8SDU0RHUaACqO8S6UONBqNdHUCeDUKdHUKeDUCdHUHsc3G24rsJ8mencZOkikVvxrLC0/c6XyiwLlS+kFknaVKtVNyxZ1ULWykAB27y1lPXkszJ5QVVz9dRBM/xbfG/BJ5pcYOk8eldVf6XhUo6VrXr+LQUcAojlE0j+nyxLZo8XVr5fAcZW6WJvQDWXlqlDrnwi3pWdx+3KBUvy4/eQtnFd4fIzc9Z2awy7FqmVPa4vcKPoeuYYnecP457+YKRYLbZCr1CVHEj87OklGOT5J+XtKOyhd/w2YX9cY0bj89BPq+yj6Bz0jleCbvTWKxS+L/oQZYnSFGVdAtq39yNeLCB+tjuZq2XjyJWjZs4lmqDO9tK4d805/wcH/+C52NBs6l7YrDBLZOf77HazYUlhoPpiBxDBKEDFRs6p1zIoryxL5DozkuVb+cK2Il9uPQZ+yKzUK1uveNAAl2c4q0IUMJplGr86c1ACcFaFvGK/aVZZHYByWimeSAjbZTYnuDJdMKj0dpZR0oDBZ2lx2q6StpWglt7Az4M0X6BLgdylUfsckS2stoTm4puoQxfbkg6QwTxgyaRYgvYHwgEeFknvhH7Bb0maVmr5LA3BCbY20m5Rryvq+B2Z4hvLnGhBP6Pk5YFpDYxZiEK12TpdkWTjFw2AewuYt81Y2+mC4Jj/9a3Kl3NnKFYlWgJj7IHflfYjyz1wj92Bpcs0x2BjLg5bMG2qbH7pxiitk1Fo2J0b7O7SKyFvKXd+XimLX+cytUOyW/aVjUCVB03+CPYzG6XZDQt38On6B6CopPONHHzL+RcBwxK0EsKRVZ0xAQ1suVAa+1OkjB4GvWQCsMmFk3p5/0t9QXgsZ5KRbhzO/S+V45ajSGGBu3zjIEGVLrrElOz5pXZ9dhDoUBAk5JfIDGb+R0v2BGcHA60Ey9XOORp5LHrSUuhPtBspK/bOlLVD2XnpYrQhn8o4tFv0xAxwEc04vwV3fHG+hg9i5IJOAXAwjLQHDS6FNmONQUDHgB22Utdat2bVWtWTdNYyD0UNWRIs1Fp2B/PVupmX40oiIuGYLZeQCevAmzMBytO2O7ItuNsfOTKwb0vyg7bb7ABeDjnMPvBqW9u7Xk74F/oUhgvSgZn0qQbvqvzFHXhrlV5B50c68c4DuCloy1D1KVQ78//0w9tMND0P7sjVILo+B+5onR3N3p13Cfh0kgmz8ndypYpdJ27rJcU9Lxw/pP6JW+pCYE/HBaacuXN4W+VaSNOtIwXyBSR+DZlWOMfoTNH1dPJBDEUHV6bt8lz6HSqvMmTLystj/y3AAa6a3ETDVWqqkwWEqg9n9hPQgemwDGN3307pdOJUqYy0uGEXBJa8QIxsrhJh5Ztc5pDxZCpfO3D1jk7DXGB6g9BwzV9vCLFCB7kLhAf7ygua4bEAEvMlZozPtiYtIKNAPMBR9EyWkSwVmMyVLnKJYC7l4FLIUrgI0WkOcHeifTiL5LP7cXnJPrPJyIE3+9cK4Hs8329aKt6+3eoHXk/9t3rGSCVdmk6UvS4gl5QkOdFphTi9L9lP7AAl8LZaD7QgQEqlWfkkxcrHKDi8sArACaJmXOL9gWoBCqnXGf9xcykwWZJh5d0VBPjKWb7zDb6HxK2aX9pU+FD5G/mB2LATKeyNBDf7TqTxiX9tx2fSn/zRPo564tBf7R89joUXGu8+8GIv9OJHj1rAC5shNiNqwq0+8KBwH2N75toBtOF2B+0ZtXGVmw/I6LJ4faj/+4PHISwskYkn4SyOwng0CqcjfOhPBVy7YPaxaht86P9ENwkB
```

## A complete egg cell

The build above protects a chest of eggs. The egg cell below is a whole egg farm in one blueprint: one biochamber making eggs, its burner, its nutrients and its spoilage, with nothing to wire between cells. Stamp out as many as you need. Each one makes **36 eggs a minute** with 4 speed module 3s; 17 of them make a flat 612 a minute, with no hatches.

![The egg cell, top to bottom: the heating tower; the burner inserter and the Ratio combinator, showing "Eggs: 95", "Hatching soon: 0" and "Burning: no"; the egg chest, the seed chest and the inserter between them; the biochamber with 4 speed modules, fed water from the pipe on the left; and the spoilage chest, the lamp and the nutrients requester along the bottom](images/egg-cell.png)

```text
0eNrNWNtu4zYQ/RWC+9CkkILIsnMxugFaIGjft0AfkkCg7LFERCK1JOXUDfzvOxzJVuzQ7ibdbRsEsUQOD8+cGQ7HeeZ51UJjpHJ8+szlTCvLp3fP3MpCicqPKVEDn/IShJOqiJ1+AsPXEZdqDn/yabKOAta51LNS1PmO6Wj9EHFQTjoJ3S70sspUS5bTJNqsb2QDPOKNtmislUf2eyXnZ5OIr/BpPDqbrP3WexCjN0CkYYj0DRDjMMR4BwI1iwujWzU/DjYJg022YHlbPcZSWTAOJwJYyQYrvUasiM+lgVlncRVxDK4zuspyKMVSauOXzaSZtdJloERewZxPnWkh2g7jkvl2i4U01mVDrN2q8ayW0rgWR7Y0O4v41ofeJ5QTPrvO/UvdCCOc35rfcHSW6yUYI+eQodXsEcH/AsoD22hZZZiY2qAWHtQPwDwmEjwg08WgubBWLiFujF4itIlnJeCaY3qNz0mvYwptpXiXVhtqSFo0eh5DUezKk4T0Cbh5+Y5sGCfkXS2N8dAd7YWscF13DjdnOQryjPhnjG8XBqVNTbHe4fqR+6PdWsi2qH6TAP2r99CfEP2jhCk9RAHflOz1Fl7gKXpjRl2ET7OPc7CkBsBG2+N8eQAs+Xo5R3u5/qI2jP+D3Dh09ENeDkX9xb1y1MV030WPETrdBsTcn1yHe24TAUdnsgn42o1nAZelg7rXa/7ivNsGsGbVet5WEKd0F3aGXtdMqiXia7Pqhd6+YUBIFKyaXo/gTHJwZnRwJl0/rPE3IPFw6Vl0qIorUTfHJZ78bcX8LnXy/HV6YVyK/OvvJYOUCLLSJsPQACnWvVNKULIXtFVOf4VXO6Ta+D3H7yJw/P792pYMbQUuljpGnFwqwgnQTw/1FYcOlsB7u6zBydkQcMp7C/4924moboBIIB7/kfoCJwqypuHM6tbMPNU4ZrdFwfLWKDBT+rRskywMk8WyHBbaAHMlrFgp3Kw8Yz8rtgkNs+CY08yJR7hXCId2rNbWsb7B6EAoLXF8CdZb1LgeFwnWl2xGJTvC/R3TqlqxpxLXEp7VNTA6briG0Omu6Kgg2hPK0k/UwhRSRbiELQzYstsa167OCOrXFqvj9IXDNExTf0hs2YspPTOy6HaJbximN26CCuAzbmXZENgfLHJqkPOJdUbIoiQppIuY0vhYYo9alOhloys4PevBf3+FoVvnQV7tBYPKJx0dRN9R7HTDmLFPXm62afDYPf/U60/S3/OI3VL5YHLBbtkNO0c+94qypheOfWSjGj8CP7iHV6wT1KH0nfyD+NJ6tApzwWrtkSj6yPOkwz69+/CyBD14a3SbHP5wi/YJhhxUtxrJ+Xlb6if0A4Nh77m3xPr+CqY3+s3T8bJ4ALSmj83kL0gd5/rhDp4H68/Q81oHUB1uS9Kdyz8E9Ya+Mt3rK3e/Zfwfuszk6j3eTALeHOWvWmckNQ7/oA16+zedZOhLDXxuMeTHOtJ07+L57t9xBlX2vuDsX90/UaXvXRhkoSuivy52VP+GsfADrWc18axk3WiDDIyucbaoIBcYLR+vLTmcyvJ2sRiyzk/72uf53E2iJMIbNX2I7i66xwQf8W7E5xSfH7rGz+fj9v8tEccG2JKWk4vR9WQ8QjKjy/Pkar3+AmQQ6IM=
```

To use it, copy the string, click **Import string** in the game's blueprint library, and paste it. The Ratio combinator comes with the egg burner script already in it.

**What's in it, top to bottom:**

- **Heating tower and burner inserter.** The bulk inserter takes from the egg chest into the tower, with spoil priority **Spoiled first**, **Enable/disable** on **E > 0**, and a stack size of 1, so it takes eggs one at a time and stops as soon as `E` goes off.
- **The Ratio combinator** runs the script above. A red wire goes from the egg chest to its input, and a red wire from its output to the burner inserter.
- **The egg chest** is a passive provider. The biochamber's output inserter, filtered to eggs, fills it, and your robots take the eggs from it for the rest of the base.
- **The seed chest** is a steel chest beside it. An inserter with a stack size of 1 moves eggs into it from the egg chest, and another feeds the biochamber from it. The egg recipe uses an egg to make eggs, so the cell feeds itself.
- **The biochamber** runs the pentapod egg recipe with 4 speed module 3s.
- **Nutrients** come from a requester chest asking for 500, through an inserter set to **Spoiled first**, so the oldest nutrients are used first.
- **Spoilage** goes out to an active provider: one inserter takes it from the biochamber, another from the requester, both filtered to spoilage.
- **The lamp** is wired to the biochamber (it reads its contents) and lights red when the biochamber holds no eggs, which means the cell has stopped.

**How many eggs.** A biochamber with 4 speed module 3s crafts 24 times a minute. Each craft turns 1 egg into 2, plus half an egg from the biochamber's built-in 50% productivity, so 60 eggs come out a minute. 24 of them go back in through the seed chest, which leaves 36 for you. The game's production graph shows the 36; a machine's own figures, such as Factory Stats', show the 60.

**An alert instead of the lamp.** The lamp shows a stopped cell only to someone standing next to it. To hear about it wherever you are, run a green wire from the biochamber to the combinator's input, add this line to the script, and tick **Game alerts** in the editor:

```ratio
alert "[item=pentapod-egg] Egg cell stopped: no egg in the biochamber" when held(green_in[#pentapod-egg] == 0, 30s)
```

`held(..., 30s)` waits out the short moments between crafts when the egg slot is empty. Use green for the biochamber: the red input must carry only the egg chest, which `spoiling` reads.

**Watch the wire colours.** The burner inserter listens for `E` on the red wire. If the wire from the combinator's output to the inserter is green, the inserter never burns, the eggs hatch, and the wrigglers start on the cell.

## Things to know

- **Wired straight to the combinator.** `spoiling` reads the chests whose red or green wire runs directly to the combinator's input: the wooden, iron and steel chests and the logistic chests. A chest reached through a pole or another building on the way isn't found. A chest that isn't there just reads 0.
- **Quality eggs need `by sig.base`.** `#pentapod-egg` is the normal-quality egg only; rare or legendary eggs are signals of their own, and the script reads 0 for them. To burn eggs of every quality, add the qualities together: `let soon = (spoiling(margin) by sig.base)[#pentapod-egg]`.
- **Read once a second.** The chest is looked at, at most, once a second, so the count can trail by up to a second. Near the end, the inserter can take an egg or two more after the near-hatching stack is gone. With Spoiled first, those come from the next stalest stack.
- **Topped-up stacks share one timer.** When fresh eggs land on a stack, the game averages the stack's freshness by count: 10 eggs due in 10 seconds plus 10 fresh eggs make 20 eggs due in about 7.5 minutes. You can't choose where new eggs go, and you don't need to: the burner reads the stack's own timer, and with a stack size of 1 it stops as soon as the stack is no longer due, so nothing hatches and little is burned.
- **Eggs spoil in 15 minutes.** A fresh egg lasts 15 minutes on Gleba; the 2-minute margin leaves 13 minutes for them to be used first.
- **Pentapods die off Gleba.** A wriggler that hatches on another planet dies at once, so this build matters on Gleba.
