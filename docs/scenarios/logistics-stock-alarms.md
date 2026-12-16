# Logistics stock alarms

Watch chosen items in your logistic network and raise a real game alert, with a sound, an alert-bar entry and a map marker, when one runs low or piles up too high. No nuisance alarms: a level that hovers around its mark sounds once, not every few seconds.

The work is split in two:

- **The Ratio combinator decides.** It reads the logistic network directly, compares each item with its own low and high marks, and puts `L` (something is low) or `H` (something is high) on a wire.
- **Programmable speakers raise the alarm.** Each one listens for one signal and does what speakers already do: play a sound and show an alert with an icon and a message.

![A roboport, five storage chests, a Ratio combinator showing "Items low: 1", "Most short: iron-plate", "Items high: 1" and "Most over: processing-unit", and two programmable speakers on its red output](images/logistics-stock-alarms.png)

## The script

```ratio
-- Stock alarms with hysteresis: an alarm sets when an item crosses its mark
-- and clears only once it is back past the mark by the margin.
-- No input wire: reads the logistic network the combinator stands in.
-- Red output: #L = items too low, #H = items too high.
--   Speaker 1: condition L > 0, alert "Stock low".
--   Speaker 2: condition H > 0, alert "Stock high".

const low    = {#iron-plate: 5k, #copper-plate: 5k, #steel-plate: 1k, #processing-unit: 200}
const high   = {#iron-plate: 50k, #copper-plate: 50k, #processing-unit: 2k}
const margin = 0.1                     -- clear 10% past the mark
const settle = 30s                     -- must be out of range this long to sound

let stock = logistics.contents

mem low_on  = {}                       -- items in low alarm
mem high_on = {}                       -- items in high alarm
low_on  := max(low_on where stock[sig] < low[sig] * (1 + margin),     -- stays until well above low
               low - stock where it > 0 each 1)                         -- sets below low
high_on := max(high_on where stock[sig] > high[sig] * (1 - margin),   -- stays until well below high
               stock where high[sig] > 0 and it > high[sig] each 1)    -- sets above high

out red #L = count(low_on) when held(count(low_on) > 0, settle)
out red #H = count(high_on) when held(count(high_on) > 0, settle)

show "Items low" count(low_on)
show "Most short" argmax(low_on * (low - stock) / low)
show "Items high" count(high_on)
show "Most over" argmax(high_on * (stock - high) / high)
warn "No logistic network here" when not logistics.exists
```

## Building it

1. **Place the Ratio combinator inside a roboport's area.** It has no input wire: it reads the logistic network it stands in.
2. **Paste the script** and set `low` and `high` to your own items.
3. **Place two programmable speakers** and run a red wire from the combinator's **output** to both.
4. **Speaker 1:** set the circuit condition to `L > 0`. Under the alert settings, turn on **Show alert** and **Show on map**, pick an icon and type "Stock low". Set playback to global if you want to hear it anywhere.
5. **Speaker 2:** the same, with `H > 0` and "Stock high".

## How it works

- **Your items, your marks.** Only items listed in `low` get a low alarm, and only items listed in `high` get a high alarm. An item can have one limit, the other, or both. An item missing from the network counts as 0, so running out sets its low alarm.
- **Hysteresis.** `low_on` and `high_on` remember which items are in alarm. An alarm sets when an item crosses its mark, and clears only once the item is back past the mark by `margin`. With a low mark of 5,000, iron sets the alarm below 5,000 and clears it above 5,500. Each item clears on its own.
- **Settle time.** `held(..., settle)` keeps a brief dip, such as robots emptying a chest, from sounding at all. A level must be out of range for 30 seconds first.
- **Which item.** "Most short" and "Most over" name the item furthest out of range among those in alarm. The editor's live values list every item in alarm.

Tested tick by tick with iron hovering around its 5,000 mark: the alarm sounded once after 30 seconds, stayed on through dips and recoveries up to 5,400, and cleared at 5,600. Without hysteresis it would have sounded three times.

## Changing it

- **Your items:** edit `low` and `high`.
- **Fewer, later all-clears:** raise `margin`. 0.2 clears 20% past the mark.
- **Faster or slower alarms:** change `settle`.
- **Game alerts instead of speakers:** tick **Game alerts** in the combinator's editor and replace the two `out` lines with alert lines. No speakers and no wires are needed, the alert shows on every planet and platform, and an `alert` line can name its item:

  ```text
  alert "[item=iron-plate] Iron plates low" when held(low_on[#iron-plate] > 0, settle)
  alert "[item=copper-plate] Copper plates low" when held(low_on[#copper-plate] > 0, settle)
  warn "Stock high" when held(count(high_on) > 0, settle)
  ```

  Items in alarm together share one alert, "Iron plates low · Copper plates low". The `alert` lines beep once when they turn on; the `warn` line is silent.
- **One alarm per item:** replace the two `out` lines with `out red low_on` (or `high_on`). That puts a 1 on each item in alarm. Then give each item its own speaker, for example condition `iron-plate > 0` with the message "Iron low" and the iron icon. The alert then names the item, at the cost of one speaker per item.

## Things to know

- **It reads storage and provider chests.** Items in requester chests, in assemblers or on belts don't count.
- **It sees only the network it stands in.** A combinator outside every roboport's area shows "No logistic network here", and with no network it would report every listed item as low.
- **Cost grows with the network.** Reading `logistics.contents` costs one op per kind of item in the network, every tick. A few hundred kinds is well within the default budget of 2,500 ops, and one combinator per network is enough.
- **Speakers can't name the item** in the two-speaker setup. Their message is fixed text. The combinator's alt-mode text shows which item it is, and so do game alerts (see "Changing it").
