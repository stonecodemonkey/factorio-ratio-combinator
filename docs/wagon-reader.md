# The wagon reader

A train stop's **Read train contents** gives you the whole train. The **wagon reader** gives you one wagon: a small cap that lies on the track under where a wagon stops, and tells the Ratio combinator or billboard wired to it what that wagon holds.

![The wagon reader, a round cap with a yellow ring, on the track between the rails, wired to a Ratio combinator](scenarios/images/two-way-cargo-cap.png)

## Contents

1. [Placing it](#1-placing-it)
2. [Wiring it](#2-wiring-it)
3. [What a script reads](#3-what-a-script-reads)
4. [Reaching further: a forwarder](#4-reaching-further-a-forwarder)
5. [Example: counting what a station unloads](#5-example-counting-what-a-station-unloads)
6. [When it shows nothing](#6-when-it-shows-nothing)
7. [Where next](#7-where-next)

## 1. Placing it

- **On a straight rail, on the track's centre line,** under the middle of where a wagon stops. On a curve, or off the centre line, it is picked back up and returned to you. It's made from 5 steel plates and 2 advanced circuits, and unlocked with the Ratio combinator.
- **Wagons stop on the same tiles every time.** At a station, with one locomotive in front, the first wagon's middle stops 10 tiles behind the train stop, and each next wagon 7 tiles further back. A reader anywhere within 2 tiles of a wagon's middle reads that wagon; in the gap between two wagons, or under a locomotive, it reads nothing.
- **Trains drive over it,** and it needs no power.
- **Open it** to see the wagon over it: which wagon of the train it is ("Wagon 2 of 3"), its items and its free slots. In alt mode, a small green lamp beside the track shows while a wagon stands over it.

![The wagon reader's window: "Wagon 2 of 3", big electric poles 10, rails 17, repair packs 18, "45 items, 37 of 40 slots free"](scenarios/images/two-way-cargo-reader.png)

## 2. Wiring it

- **Wire it straight to the input** of a Ratio combinator or billboard, in either colour, within 9 tiles. **Not through a pole or any other building:** the combinator finds its reader only at the other end of its own wires. A reader reached through a pole isn't found, and nothing warns you; the reader's own window still shows the wagon, so check the wiring first.
- **One reader per combinator.** Wired to two, it reads neither and warns "More than one wagon reader is wired". For several wagons, give each its own reader and combinator.
- **The reader sends no signals.** Its wire can carry other things too: the Biter farm guide puts it on the same red wire as the train stop.

## 3. What a script reads

The `wagon` built-in reads the wagon standing still over the reader:

| Field | Gives |
| --- | --- |
| `wagon.exists` | true while a cargo or fluid wagon stands still over the reader |
| `wagon.contents` | its items, by quality, or its fluid, as a Bundle |
| `wagon.free` | its empty slots, or a fluid wagon's unused capacity |
| `wagon.size` | its slots (up to its red bar), or a fluid wagon's capacity |
| `wagon.fluid` | true for a fluid wagon |
| `wagon.place` | its place in the train, counted from the front, locomotives included |
| `wagon.cars` | the carriages in its train |
| `wagon.at_station` | true while its train waits at a station, not at a signal |

With no wagon standing there, every field is 0, false or empty. A moving train is never read. The [manual's Wagons section](manual.md#wagons) has the details.

A wrong-item alarm, for a train that should carry only ore:

```ratio
const allowed = {#iron-ore: 1, #copper-ore: 1}   -- what this train may carry

let wrong = wagon.contents where allowed[sig] == 0
warn "Wrong item in the wagon" when count(wrong) > 0
show "Wrong item" argmax(wrong)
show "How many" sum(wrong)
```

## 4. Reaching further: a forwarder

When what needs the wagon is too far away, behind a pole, or a vanilla circuit, put a Ratio combinator beside the track as a **forwarder**. The reader is wired straight to it; it puts what the reader reads on an ordinary wire, and from there the signals go anywhere a wire goes:

```ratio
-- Wagon forwarder: puts what a wagon reader reads onto an ordinary wire.
-- Red input:    the wagon reader, wired straight to this combinator.
-- Green output: to whatever reads the wagon; through poles is fine.

out green wagon.contents
out green #signal-W = 1 when wagon.exists
out green #signal-H = 1 when wagon.at_station
out green #signal-F = wagon.free
out green #signal-N = wagon.size
out green #signal-O = wagon.place
out green #signal-K = wagon.cars

show "Wagon here" wagon.exists
show "Items in wagon" sum(wagon.contents)
```

- **W** wagon here, **H** halted at a station, **F** free slots, **N** number of slots, **O** order in the train, **K** cars. No building in the game uses these letters ([Appendix B](appendix-b-wire-signals.md)), so they don't upset a train stop, inserters or a roboport on the same network. Pick others if you like; that's the point of a script.
- **Send only what you need.** A forwarder can send one item, a total, or a single "full" flag instead of everything: `out green #signal-D = 1 when wagon.free == 0`.
- **Keep the output off inserters set to Set filters,** or the wagon's contents become their filters.
- **Forwarders on one network add up,** like any two buildings sending the same signal. For several wagons on one wire, give each its own signal: the same script in every forwarder, with `signal_of` turning the wagon's place into a signal of its own:

```ratio
-- Each wagon's load on its own signal: wagon 2 sends signal-2, wagon 3 signal-3.
let me = signal_of("signal-", wagon.place)
out green {me: sum(wagon.contents)}
```

## 5. Example: counting what a station unloads

An inserter unloads bioflux from a wagon into a chest that bots empty. A billboard shows how much comes in per minute and what each train brought. The inserter's pulses give an exact count; the forwarder from section 4 tells the board when a train comes and goes and what is in the wagon. Trains bring bioflux in bursts, so the rates are averaged over whole visits, not a few seconds.

Wiring:

- The inserter: **Read hand contents**, **Pulse**. A red wire to the billboard. More inserters on the same wagon can join that wire.
- The forwarder from section 4, beside the track, its reader wired straight to it. Its green output to the billboard, through poles if needed.

The billboard (large, 12 rows):

```ratio
input hand = red_in     -- one-tick pulses, one per inserter swing
input fwd  = green_in   -- from the forwarder

let flux     = (hand by sig.base)[#bioflux]   -- any quality
let present  = fwd[#signal-H] > 0
let in_wagon = (fwd by sig.base)[#bioflux]
let gone     = since(present) > 1s     -- a second after a train left

mem total    = 0
mem start    = 0      -- the total when this train arrived
mem brought  = 0      -- in the wagon when the last train arrived
mem unloaded = 0      -- taken from the last train, by the inserter count
mem stay     = 0s     -- how long the last train stood
mem cycle    = 0s     -- one departure to the next
mem arrived  = 0s
mem departed = 0s

total    += flux
start    := total - flux when rose(present)       -- before its first swing
brought  := in_wagon when rose(present)
arrived  := now when rose(present)
stay     := now - arrived when fell(present)
unloaded := total - start when rose(gone)
cycle    := now - departed when rose(gone) and departed > 0s
departed := now when rose(gone)

show "[item=bioflux] Bioflux unloaded, per min"
show "Last hour" rate(total, 1h) in /min
show "Last 10 min" rate(total, 10min) in /min
show "Last train cycle" unloaded / (cycle in min) when cycle > 0s
show "Train here, still in wagon" in_wagon when present
show "Train here, for s" since(not present) in s when present
show "Last train brought" brought
show "Last train unloaded in, s" stay in s
show "Between trains, min" cycle in min
show "Total" total
```

- **Why the inserter, not the chest:** bots empty the chest while it fills, so its contents say nothing about the flow. Every swing's pulse is counted once.
- **What came off is counted by the inserter, not the wagon.** With a wait condition such as *Bioflux = 0*, the inserter takes its last hand in the same tick the train leaves, so the wagon is never seen empty at the station: its last reading there is that final hand. The inserter's count misses nothing, and it is taken a second after the train leaves (`gone`), once the last swing's pulse is in.
- The rows about the last train fill once a train has arrived and left after you press **Apply**.

## 6. When it shows nothing

| What you see | Why, and the fix |
| --- | --- |
| The reader's window shows the wagon, the combinator reads nothing | The wire goes through a pole or another building. Wire the reader straight to the combinator, or use a [forwarder](#4-reaching-further-a-forwarder) |
| "More than one wagon reader is wired" | Two readers on the combinator's wires. One per combinator |
| The window says no wagon is standing there, with a train at the station | The reader is in the gap between two wagons or under the locomotive. Move it under a wagon's middle (section 1) |
| `wagon.exists` is true, `wagon.at_station` false | The train stands at a signal, or is driven by hand |
| Nothing while the train moves | As intended: only a wagon standing still is read |

## 7. Where next

- [Two-way cargo](scenarios/two-way-cargo.md): one wagon unloads and loads exact amounts at each station.
- [Biter farm delivery](scenarios/biter-farm-delivery.md#with-a-wagon-reader): loading exact amounts into one wagon of two.
- [The manual's Wagons section](manual.md#wagons): the `wagon` built-in in full.
