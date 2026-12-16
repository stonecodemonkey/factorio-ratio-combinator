# Remote alarms

Hear about trouble on a planet you're not on. Tick **Game alerts** in a Ratio combinator's or billboard's editor, and its `alert` and `warn` lines also go to your alert bar, on every planet and platform, with a marker on the map. An alert line plays an alarm sound when it turns on. No programmable speakers, no wires to them, and the message can name the item that's short.

This guide has two builds:

- **An egg alarm.** One combinator on a biochamber, one line of script: an alert when the biochamber runs out of pentapod eggs.
- **A raw materials board.** An extra-large billboard on Nauvis shows the stock of nine raw materials. It raises an alert, naming the item, when one of them runs low.

![The Alert overview on Gleba, listing "Biochamber has zero eggs" with the pentapod egg's icon in the message, and the Ratio combinator above the biochamber showing its yellow warning sign](images/remote-alarms.png)

## The script

### Egg alarm

```ratio
-- Egg alarm: a game alert when a biochamber runs out of pentapod eggs.
-- Red input: the biochamber, with Read contents on.
-- Tick Game alerts in this combinator's editor.

const wait = 5s     -- empty this long before the alarm sounds

let eggs = red_in[#pentapod-egg]
alert "Biochamber has zero [item=pentapod-egg] eggs" when held(eggs == 0, wait)
```

### Raw materials board

```ratio
-- Nauvis raw materials: the logistic network's stock of each raw material,
-- with an alert naming the item when one runs low.
-- No wire: place the billboard inside Nauvis's main roboport network.
-- Extra-large board (12 rows). Tick Game alerts in its editor.

const low = {
    #iron-ore: 20k,
    #copper-ore: 20k,
    #stone: 10k,
    #coal: 10k,
    #uranium-235: 200,
    #uranium-fuel-cell: 100,
    #iron-plate: 10k,
    #copper-plate: 10k,
    #steel-plate: 2k
}
const margin = 0.2      -- an alarm clears only 20% above its mark

every 1s:
    let s = logistics.contents where low[sig] > 0

mem low_on = {}         -- items in alarm
low_on := max(low_on where s[sig] < low[sig] * (1 + margin),   -- stays until well above low
              low - s where it > 0 each 1)                       -- sets below low

alert "[item=iron-ore] Nauvis: iron ore low" when low_on[#iron-ore] > 0
alert "[item=copper-ore] Nauvis: copper ore low" when low_on[#copper-ore] > 0
alert "[item=stone] Nauvis: stone low" when low_on[#stone] > 0
alert "[item=coal] Nauvis: coal low" when low_on[#coal] > 0
alert "[item=uranium-235] Nauvis: uranium-235 low" when low_on[#uranium-235] > 0
alert "[item=uranium-fuel-cell] Nauvis: fuel cells low" when low_on[#uranium-fuel-cell] > 0
alert "[item=iron-plate] Nauvis: iron plates low" when low_on[#iron-plate] > 0
alert "[item=copper-plate] Nauvis: copper plates low" when low_on[#copper-plate] > 0
alert "[item=steel-plate] Nauvis: steel low" when low_on[#steel-plate] > 0
warn "No logistic network here" when not logistics.exists

show "Nauvis raw materials"
show "[item=iron-ore] Iron ore" s[#iron-ore]
show "[item=copper-ore] Copper ore" s[#copper-ore]
show "[item=stone] Stone" s[#stone]
show "[item=coal] Coal" s[#coal]
show "[item=uranium-235] Uranium-235" s[#uranium-235]
show "[item=uranium-fuel-cell] Fuel cells" s[#uranium-fuel-cell]
show "[item=iron-plate] Iron plates" s[#iron-plate]
show "[item=copper-plate] Copper plates" s[#copper-plate]
show "[item=steel-plate] Steel" s[#steel-plate]
```

![An extra-large Ratio billboard headed "Nauvis raw materials", listing iron ore, copper ore, stone, coal, uranium-235, fuel cells, iron plates, copper plates and steel, each with its icon and count; nothing is low, so no alert rows show](images/remote-alarms-board.png)

## Building it

### Egg alarm

1. **Place a Ratio combinator** next to the biochamber.
2. **Run a red wire** from the biochamber to the combinator's **input**. On the biochamber, turn on **Read contents**.
3. **Paste the script** and press **Apply**.
4. **Tick Game alerts** at the end of the editor's toolbar. It takes effect at once.

![The Ratio combinator's editor with the Game alerts checkbox ticked at the end of the toolbar, marked with a red arrow. The program is an earlier one-line version of the egg alarm; the live values show eggs 0 and the alert line in red, with the egg icon in its text](images/remote-alarms-tick.png)

### Raw materials board

1. **Place an extra-large Ratio billboard inside Nauvis's main roboport network.** It needs no wire: it reads the logistic network it stands in. The screen needs power; the program and its alerts don't.
2. **Paste the script**, set the items and marks in `low`, and press **Apply**.
3. **Tick Game alerts** in the billboard's editor, at the end of its toolbar, as on the combinator.

## How it works

- **One alert per building.** The game keeps one alert for each building, so a building's active lines share one alert, joined with a dot: "Nauvis: iron ore low · Nauvis: coal low". The alert bar groups it under the building's planet, and clicking it opens the map at the building.
- **Kept up while it's true.** The alert stays for as long as any of the building's alert or warn lines is active. Once they all clear, it goes within 10 seconds.
- **Alerts beep, warnings don't.** An `alert` line plays the speaker's alarm sound once when it turns on. A `warn` line, such as "No logistic network here", only shows. Pick `alert` for what you must act on and `warn` for what can wait.
- **Item tags become icons.** `[item=pentapod-egg]` in a label is drawn as the egg's icon in the alert bar, in the editor and on the billboard's screen.
- **No nuisance alarms.** A level that hovers around its mark would turn its line on and off again and again. The egg alarm waits until the chamber has been empty for 5 seconds, so a moment between one egg being used and the next arriving doesn't count. The board remembers which items are in alarm in `low_on`, as in the [logistics stock alarms](logistics-stock-alarms.md) guide: an item sets its alarm below its mark and clears it only 20% above. As a safety net, a line that turns off and back on within 10 seconds doesn't beep again.
- **The board reads once a second.** A whole network's stock changes slowly, and `every 1s` keeps the read cheap. `where low[sig] > 0` keeps only the items listed in `low`, and the `let` declared inside the block keeps its value between samples.

## Changing it

- **Your items:** edit `low`, then add or remove the matching `alert` and `show` lines. Any item that robots store works, such as `#low-density-structure`. Fluids don't, because they aren't kept in logistic chests.
- **Quieter:** change `alert` to `warn` for items that can wait. They still show in the alert bar, without the sound.
- **One alert for all items:** replace the nine `alert` lines with `alert "Nauvis: raw materials low" when count(low_on) > 0`. The board's rows then show which item it is.
- **More stock alarms on one planet:** use one board or combinator per network. Each one raises its own alert.
- **Any other alarm:** tick Game alerts on any Ratio combinator. The [Aquilo heating](aquilo-heating.md), [ore depletion forecast](ore-depletion-forecast.md) and [stuck train alarm](stuck-train-alarm.md) scripts already have `alert` lines that then reach you anywhere.

## Things to know

- **Game alerts is a setting of the building, not part of the script.** It travels with blueprints, copy and paste (Shift+right-click, Shift+left-click), and undo. Pasting the script alone into another building's editor doesn't tick it.
- **Every player on the force gets the alert,** on any planet or platform.
- **The board shows alerts above its rows.** Each active alert takes one of the 12 rows, so when three or more items are low, the last show rows give way to "+N more". The alerts are what matter then.
- **Outside a network, everything is low.** A board that isn't inside a roboport's area reads every item as 0 and raises every alarm, along with "No logistic network here". Move it into the network.
- **An unwired egg alarm sounds.** With no wire, the combinator reads 0 eggs. That's on purpose: a broken wire shouldn't hide an empty chamber.
- **Speakers still have their place.** A speaker can play a sound to players nearby only, or play notes. For an alarm you should notice anywhere, game alerts are simpler.
