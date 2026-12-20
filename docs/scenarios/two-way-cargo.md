# Two-way cargo

Send one wagon out with supplies and bring it back with products, with exact amounts both ways. At each station, the wagon unloads everything that isn't on that station's list, then loads the list. On Fulgora, one train can take rails, poles and repair packs from the landing pad to an outpost, and bring holmium plates and superconductors back for production or a rocket.

The station needs a **wagon reader**: a small sensor cap that lies on the track, under where the wagon stops, and tells the Ratio combinator wired to it what that one wagon holds. A station's train stop can only report the whole train's contents, so it can't tell you what is in each wagon.

![The landing pad: a two-way train with one cargo wagon, an unloading and a loading inserter beside it, two chests, and the Ratio combinator showing "Unloading: holmium-plate", "Loading: none", "Still to unload: 49", "Still to load: 80"](images/two-way-cargo.png)

## The script

The same script runs at both stations. Only the `send` line differs. This is the landing pad's:

```ratio
-- Two-way cargo: one wagon takes supplies out and brings products back.
-- The same script at both stations; only the send list differs.
-- Red input:    the wagon reader under the wagon.
-- Green output: both inserters, each with Set filters and Set stack size (S).
--               Unloader (wagon to chest): enable when U > 0.
--               Loader (chest to wagon): enable when L > 0.
-- Red output:   #D = 1 when the wagon is done, to the train stop.
--               Schedule at this stop: wait until D > 0.

const send = {#rail: 50, #big-electric-pole: 10, #repair-pack: 20}   -- what the wagon leaves with

let cargo  = wagon.contents
let docked = held(wagon.exists, 1s)        -- a wagon has stood here for a second
let off    = cargo - send where it > 0     -- not on the list, or over it: unload
let short  = send - cargo where it > 0     -- on the list and missing: load

let unload = if docked then argmax(off) else none
let load   = if docked and unload == none then argmax(short) else none
let done   = held(docked and count(off) == 0 and count(short) == 0, 1s)

out green {unload: 1} when unload != none  -- the unloader's filter
out green #U = 1 when unload != none
out green {load: 1} when load != none      -- the loader's filter
out green #L = 1 when load != none
out green #S = off[unload] + short[load]   -- hand size: never more than needed
out red   #D = 1 when done

show "Unloading" unload
show "Loading" load
show "Still to unload" sum(off)
show "Still to load" sum(short)
```

At the outpost, change one line:

```text
const send = {#holmium-plate: 100, #superconductor: 20}   -- what the wagon leaves with
```

## Building it

Build the same thing at both stations.

1. **Wagon reader:** place it on the straight track where the wagon stops: under its middle, on the track's centre line. It only goes on a straight rail; anywhere else it is picked back up. It's made from 5 steel plates and 2 advanced circuits, and unlocked with the Ratio combinator. The [wagon reader guide](../wagon-reader.md) has more on placing and wiring it.

   ![The wagon reader, a round cap with a yellow ring, on the track between the rails, wired to the combinator; its window says "No wagon standing here."](images/two-way-cargo-cap.png)

2. **Inserters:** one inserter unloads (wagon to chest) and one loads (chest to wagon), side by side along the wagon. Bulk inserters are best. In each inserter's circuit settings, turn on **Enable/disable**, **Set filters** and **Set hand size** with signal `S`. The enable condition is `U > 0` for the unloader and `L > 0` for the loader.

   ![The unloader's circuit settings: Enable if U > 0, Set filters on, Set hand size with control signal S](images/two-way-cargo-inserter.png)

3. **Chests:** the unloader drops into one chest; the loader takes from another that holds the station's `send` items. A requester chest asking for them works well.
4. **Ratio combinator:** paste the script and set `send` for this station.
5. **Wires:**
   - **Red:** the wagon reader to the combinator's input.
   - **Green:** the combinator's output to both inserters.
   - **Red:** the combinator's output to the train stop.
6. **Train schedule:** at both stations, wait for the **circuit condition `D > 0`**.

Opening the wagon reader shows the wagon standing over it: its place in the train, its items, and its free slots.

![The wagon reader's window: "Wagon 2 of 3", big electric poles 10, rails 17, repair packs 18, "45 items, 37 of 40 slots free"](images/two-way-cargo-reader.png)

## How it works

- **`cargo`** is what this one wagon holds, read through the wagon reader. With no wagon standing over the reader, it's empty.
- **`off`** is `cargo - send`, keeping what is above 0. Anything not on the list counts in full, and anything on the list counts by how much it is over. At the landing pad, that's all the holmium plates and superconductors the train brought back.
- **`short`** is `send - cargo`, keeping what is above 0: what the wagon still lacks.
- **Unloading comes first.** While anything is in `off`, the unloader is filtered to the item with the most to take off, and its hand is capped at that amount (`S`). The loader waits.

  ![The combinator unloading at the outpost: cargo and off both hold repair packs 13, rails 12 and big electric poles 10; short is holmium plates 100 and superconductors 20](images/two-way-cargo-unloading.png)

- **Then loading.** Once `off` is empty, the loader is filtered to the item furthest short, with its hand capped at what is still missing. So the wagon never gets more than its list.

  ![The combinator loading at the outpost: cargo holmium plates 50, off empty, short holmium plates 50 and superconductors 20, loading holmium-plate](images/two-way-cargo-loading.png)

- **`docked`** waits until a wagon has stood over the reader for a second. Until then, and while no train is there, neither inserter is enabled, so neither picks up a hand that has nowhere to go.
- **`done`** is true once nothing is left to unload or load, for a second, so the last hands have landed. Then `D` goes to the train stop and the train leaves.

In the test scene, the wagon left each station with exactly its list, five times in a row. It arrived at the pad with 5 stone that didn't belong, and they came off at the first stop.

## Changing it

- **Other items or amounts:** edit `send`. Add or remove entries freely; the rest of the script follows.
- **A station that only unloads:** set `send` to `{}`. Everything comes off.
- **A station that only loads:** leave out the unloader. Then also make sure nothing else rides in the wagon, or `off` never empties and the train waits.
- **More stations:** each station gets its own combinator with its own `send`. The train carries whatever the last station sent.

## Things to know

- **One inserter each way.** The hand size cap is what makes the amounts exact, and it works per inserter: two loaders with the same cap would both take a full hand. So loading is slow for big amounts. Inserter capacity research helps a lot: in the test scene, with no research, each stop took about 80 seconds for 120 items each way.
- **A station that only unloads** can use many unloaders, since taking everything off can't overshoot.
- **The wagon has to fit the list.** If the wagon fills up before the list is aboard, the loader waits and the train never leaves. Keep `send` within the wagon's 40 slots.
- **An empty chest pauses loading.** If the loader's chest runs out of the item it's filtered to, the inserter waits for it, and so does the train.
- **One wagon reader per combinator.** A combinator wired to two readers reads neither and warns "More than one wagon reader is wired". For a train with more wagons, give each wagon its own reader, inserters and combinator.
- **Only a wagon that stands still is read.** A train passing over the reader is never seen, so a reader on a through track costs nothing.
