# Nuclear fuel saver

Insert a fuel cell only when the reactor is empty and the steam is running low. A reactor burns a cell in 200 seconds whatever the load, so a plain inserter keeps it fuelled at night, at idle and during a quiet evening alike, and the heat it makes goes nowhere. Fed on demand, the reactor runs only as hard as the steam turbines need.

One Ratio combinator reads the reactor and the steam tanks, and lets the fuel inserter swing once each time a new cell is due.

![A nuclear reactor with a fuel-cell chest and inserter above it, two storage tanks of steam on the right, and a Ratio combinator reading both, showing "Steam, %: 20", "Reactor, °C: 421", "Cells in the reactor: 1" and "Cells loaded: 1"](images/nuclear-fuel-saver.png)

## The script

```ratio
-- Nuclear fuel saver: insert a cell only when the reactor is empty
-- and the steam store is low.
-- Red input: the reactor, with "Read fuel" and "Read temperature" on.
-- Green input: the steam storage tanks, wired together (Read contents).
-- Red output: the fuel inserter (chest -> reactor):
--   enable condition F > 0, and "Set stack size" on (S).

input reactor = red_in
input tanks   = green_in

const tank_count = 2          -- steam tanks on the green wire
const refuel_at  = 0.25       -- refuel when the steam store is below this share

let cells  = reactor[#uranium-fuel-cell]     -- counts the cell that is burning
let steam  = tanks[#fluid:steam]
let store  = tank_count * 25k                 -- a storage tank holds 25,000
let refuel = cells == 0 and steam < refuel_at * store

mem loaded = 0
loaded += 1 when rose(cells > 0)

out #F = 1 when refuel
out #S = 1                                    -- one cell a swing

show "Steam, %" 100 * steam / store
show "Reactor, °C" reactor[#T]
show "Cells in the reactor" cells
show "Cells loaded" loaded
```

## Building it

1. **Wire the reactor:** a red wire from the reactor to the Ratio combinator's **input**. In the reactor's circuit settings, turn on **Read fuel** and **Read temperature**.
2. **Wire the steam tanks:** connect the storage tanks that hold the heat exchangers' steam to each other with green wire, and one of them to the combinator's **input**. Storage tanks read their contents without any setting.
3. **Wire the fuel inserter:** a red wire from the combinator's **output** to the inserter that loads cells from a chest into the reactor. Set its enable condition to `F > 0` and turn on **Set stack size** (it reads `S`).
4. **Take the spent cells out:** an inserter from the reactor to a chest, as usual. A reactor full of depleted cells can't take a new one.
5. Set `tank_count` to the number of tanks, and paste the script.

## How it works

- **Empty means empty.** `Read fuel` counts the cell that is burning as well as the ones waiting, so `cells == 0` is true only when nothing is left to burn.
- **One cell at a time.** An inserter keeps loading a reactor as long as it is enabled, one cell a swing with a stack size of 1. The script enables it only while the reactor reads 0, and the new cell shows on the wire the moment it lands, a dozen ticks before the inserter could swing again, so the second cell stays in the chest. Measured in game with a fast inserter.
- **Steam decides when.** While the tanks hold enough steam the reactor can stay empty, even if it is cold. When the store drops below `refuel_at`, the next cell goes in. The reactor's heat, the heat exchangers and the tanks between them carry the load until it warms up.
- **`Cells loaded`** counts the cells loaded since the script started, to compare against the 18 an hour a plain inserter would burn.

## Changing it

- **Refuel earlier:** raise `refuel_at` if the turbines run dry while the reactor warms up. With few tanks or a big load you need more margin.
- **Bigger store, fewer cells:** more steam tanks let the reactor make full use of each cell. Every tank you add is another 25,000 steam of buffer.
- **Several reactors:** give each reactor its own combinator and inserter, all reading the same tanks. To keep the neighbour bonus, raise `refuel_at` on all of them alike so they run together.

## Things to know

- **A cell can't be paused.** Once in, it burns for 200 seconds whether the heat is used or not. The saving comes from not starting a cell while the steam store is full.
- **A cold reactor takes about two minutes to reach the 500 °C heat exchangers need**, measured at about 4 °C a second on its own. Give the first start more margin, or keep it warm.
- **The reactor holds heat.** A hot reactor keeps feeding the heat exchangers after its cell is spent, so the steam store lasts longer than the numbers suggest.
- **Steam signal.** `#fluid:steam` counts every temperature of steam together; heat exchangers make 500 °C steam, the kind steam turbines need.
