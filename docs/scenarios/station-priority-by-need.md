# Station priority by need

Send each delivery train to the station that needs it most. When several unloading stations share one name, a train goes to the nearest free one, so the stations close to the loader stay full while the far ones run dry. Give each station a priority that rises as its chests empty, and trains go where the stock is lowest.

One Ratio combinator at each unloading station reads its chests and sets its train stop's priority.

![Three train stops named Iron drop along one track, each with four chests of iron plate and a Ratio combinator. They show "Stock, %: 90, Priority: 25", "Stock, %: 50, Priority: 128" and "Stock, %: 5, Priority: 242", and the delivery train has driven past the first two to the emptiest](images/station-priority-by-need.png)

## The script

```ratio
-- Station priority by need: the emptier the chests, the higher the stop's
-- priority, so trains go to the neediest station first.
-- Red input: the station's chests, wired together (Read contents).
-- Red output: the train stop, with "Set priority" on (reads P).

input chests = red_in

const item     = #iron-plate
const capacity = 4 * 48 * 100      -- chests x slots x stack size

let have  = chests[item]
let empty = clamp(1 - have / capacity, 0, 1)     -- 0 full, 1 empty

out #P = round(255 * empty)

show "Stock, %" 100 * have / capacity
show "Priority" round(255 * empty)
```

## Building it

1. **Wire the chests:** connect the station's chests to each other with red wire, and one of them to the Ratio combinator's **input**. Chests read their contents without any setting.
2. **Wire the train stop:** a red wire from the combinator's **output** to the train stop. In the stop's circuit settings, turn on **Set priority**. It reads `P`.
3. Set `item` and `capacity` for the station, and paste the script.
4. Do the same at every unloading station with that name.

## How it works

- **Priority picks the stop.** When a train leaves for a station name, it chooses among the stops with that name and a free train limit, highest priority first, and the nearest among equals.
- **Need sets the priority.** A station with empty chests sends 255, a full one 0, and everything in between in proportion. Measured in game, the stop keeps values between 0 and 255: higher numbers read as 255, negative ones as 0.
- **No back and forth.** A train chooses when it leaves. In game, swapping two stations' priorities while a train was on its way didn't turn it round, so a station that fills up quickly doesn't send trains bouncing between stops.

## Changing it

- **Several items:** work out each item's stock as a share of its capacity, and set the priority from the lowest share.
- **Keep trains away from full stations:** also set a train limit. Turn on **Set trains limit** at the stop and add `out #L = if have > capacity - train_load then 0 else 1` with `train_load` set to one train's cargo. The **Train limit** script in the editor's **Load script…** list does this on its own.
- **Prefer near stations a little:** use `round(200 * empty) + 50` so every station keeps some priority and distance breaks close ties.

## Things to know

- **Stations need the same name.** Priority only chooses among stops a train could go to anyway.
- **Train limits still apply.** A full stop is skipped whatever its priority.
- **The loading station** doesn't need this script. Keep its priority at the default, 50.
