# Aquilo heating

Keep an Aquilo base warm without burning more fuel than it needs, and know before anything freezes. Every building on Aquilo needs heat from heating towers and heat pipes, and a frozen inserter or belt stops a line silently.

One Ratio combinator reads a heating tower and its fuel chest. It feeds the tower while the heat is low, stops when it's well up, warns when the fuel chest runs low, and raises an alert if the heat drops towards freezing.

![A heating tower fed coal from the left by an inserter, heat pipes keeping two inserters warm, and a Ratio combinator showing "Tower, °C: 56", "Fuel in the tower: 0" and "Fuel in the chest: 27", with its low-fuel warning](images/aquilo-heating.png)

## The script

```ratio
-- Aquilo heating: fuel the heating tower between two temperatures,
-- warn when the fuel runs low, alert before anything freezes.
-- Red input: the heating tower, with "Read temperature" (T) and "Read fuel" on.
-- Green input: the tower's fuel chest (Read contents).
-- Red output: #H = 1 while the tower should be fed.
--   The fuel inserter (chest -> tower): enable condition H > 0.

input tower = red_in
input chest = green_in

const low     = 100        -- °C: start feeding below this
const high    = 250        -- °C: stop above this
const freezing = 50        -- °C: alert below this; buildings freeze at about 30
const reserve = 200        -- warn below this: one warm-up from low to high takes about 190 coal

let temp  = tower[#T]
let fuel  = sum(tower where sig.kind == item)    -- fuel in the tower, burning included; mostly 0
let stock = sum(chest where sig.kind == item)
let feed  = latch(on: temp < low, off: temp > high)

out #H = 1 when feed

show "Tower, °C" temp
show "Fuel in the tower" fuel
show "Fuel in the chest" stock
warn "Fuel chest running low" when stock < reserve
alert "Heat is near freezing" when temp < freezing
```

## Building it

1. **Wire the heating tower:** a red wire from the tower to the Ratio combinator's **input**. In the tower's circuit settings, turn on **Read temperature** and **Read fuel**.
2. **Wire the fuel chest:** a green wire from the chest that feeds the tower to the combinator's **input**.
3. **Wire the fuel inserter:** a red wire from the combinator's **output** to the inserter between the chest and the tower. Set its enable condition to `H > 0`. A fast or bulk inserter warms the tower sooner (see below).
4. Paste the script.

## How it works

- **Feed between two marks.** `latch` turns feeding on below `low` and off above `high`. A tower burns every item put into it, so the marks decide how much heat is stored; nothing is lost by feeding in bursts.
- **The tower stores a lot of heat, and burns fast.** It holds 5 MJ for every degree, and a coal is 4 MJ, so one warm-up from 100 to 250 °C takes about 190 coal. While it has fuel it burns at its full 40 MW, 10 coal a second, faster than any inserter brings it. So "Fuel in the tower" reads 0 most of the time, and the temperature climbs as fast as the inserter delivers: a fast or bulk inserter shortens a warm-up.
- **Heat stays put.** Measured in game, a heat network loses almost nothing on its own: a tower at 209 °C keeping one inserter warm dropped 0.2 °C in 70 seconds. The heat goes only into the buildings that need warming, so the tower needs fuel far less often than a boiler.
- **Freezing.** In the same test an inserter worked at 50 °C and froze at 30 °C. `freezing` sits above that, so the alert comes while there is still time to bring fuel.

## Changing it

- **Bigger base:** heat flows from hot to cold, so buildings at the far end of a long heat pipe run see less than the tower. Raise `low` and `high` for long pipe runs, or read the tower nearest the far end.
- **Other fuel:** any burnable item works; the script adds up every item in the tower and the chest. Solid fuel (12 MJ) and rocket fuel (100 MJ) last longer per item than coal, so lower `reserve` to match: about 65 solid fuel or 8 rocket fuel make one warm-up.
- **Several towers on one heat network:** they share heat, so one combinator reading one tower can feed them all. Wire every fuel inserter to the same output.

## Things to know

- **A plain inserter condition, `T < 250`, also works.** The script adds the second mark, the fuel stock and the freeze alert.
- **Heat pipes don't freeze**, but buildings next to cold pipes do. Watch the far ends of the network.
- **On a new base** the tower starts cold. Everything is frozen until the first fuel burns, so the alert stays on until the tower has burned enough to warm itself and its pipes past `freezing`: about 45 coal for the tower alone.
