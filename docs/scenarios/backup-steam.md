# Backup steam

Burn fuel only when the solar field can't keep up. Solar panels and accumulators carry the base, and a row of boilers and steam engines stands by for long nights and busy evenings. The boilers start when the accumulators run low and keep going until they are well charged again, so they don't flicker on and off around one level.

One Ratio combinator reads the accumulators' charge and switches the inserter that feeds the boilers.

![Solar panels and accumulators on the left, a boiler with its fuel inserter and two steam engines in the middle, and a Ratio combinator wired to an accumulator and the fuel inserter, showing "Charge, %: 24", "Backup steam: yes" and "Running for, s: 1.67"](images/backup-steam.png)

## The script

```ratio
-- Backup steam: feed the boilers only while the accumulators are low,
-- and keep feeding until they are well charged again.
-- Red input: one accumulator, with "Read charge" on (sends #A, a percent).
-- Red output: #S = 1 while the backup runs.
--   The boiler fuel inserter (chest -> first boiler): enable condition S > 0.

input acc = red_in

const low  = 20     -- percent: start the boilers below this
const high = 80     -- percent: stop them above this

let charge = acc[#A]
let backup = latch(on: charge < low, off: charge > high)

out #S = 1 when backup

show "Charge, %" charge
show "Backup steam" backup
show "Running for, s" since(not backup) in s when backup
warn "Accumulators nearly empty" when charge < 5
```

## Building it

1. **Wire one accumulator:** a red wire from any accumulator on the network to the Ratio combinator's **input**. In the accumulator's circuit settings, turn on **Read charge**: it sends `A`, its charge in percent.
2. **Place the backup:** boilers and steam engines on the same power network as the solar field. Fuel them from a chest through one inserter into the first boiler, with inserters passing fuel down the row as usual.
3. **Wire the fuel inserter:** a red wire from the combinator's **output** to the inserter between the chest and the first boiler. Set its enable condition to `S > 0`.
4. Paste the script.

## How it works

- **Two marks, not one.** `latch` turns the backup on when the charge drops below `low` and off when it rises above `high`. Between them it keeps whatever it was doing. With a single mark, the boilers would start, push the charge just over the line, stop and start again a minute later.
- **The boilers charge the accumulators too.** Steam engines supply the load first, and anything they make beyond it goes into the accumulators. That is what carries the charge from `low` up to `high`.
- **The accumulators go first.** While the backup is off, the accumulators cover the night until they reach `low`; steam engines only take over once the boilers have fuel.

## Changing it

- **Start earlier or later:** raise `low` to keep more charge in reserve for a sudden load, such as a turret line under attack.
- **Run longer:** raise `high` towards 100 for fewer starts, lower it to burn less fuel in the morning, when the panels would have charged the accumulators anyway.
- **More than one row of boilers:** wire each row's fuel inserter to the same output.

## Things to know

- **A boiler keeps running for a short while after its inserter stops.** An inserter puts 5 items of fuel into a boiler, measured in game: at full load that is about 11 seconds of coal, or 33 of solid fuel. So the backup always stops a little after the charge passes `high`.
- **Any accumulator will do.** Accumulators on one network charge and discharge together, so one shows the level of them all.
- **Fuel chest empty?** The script can't see it. Wire the chest to the green input and add a `warn` on its contents if your fuel supply is unreliable.
