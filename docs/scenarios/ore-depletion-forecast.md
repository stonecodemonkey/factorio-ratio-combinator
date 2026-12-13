# Ore depletion forecast

Know when an ore patch will run out while there is still time to build the next one. The script shows the ore left, how fast it's going and the time left at that pace, and raises an alarm when the time left drops below a few hours.

One Ratio combinator reads one mining drill set to report the whole patch.

![Two electric mining drills on a small iron patch, a Ratio combinator wired to one of them and a programmable speaker; the combinator shows "Ore left: 3592", "Mined per minute: 59.75" and "Minutes left: 60", with its warning on](images/ore-depletion-forecast.png)

## The script

```ratio
-- Ore depletion forecast: ore left in a patch, the pace, and the time left.
-- Red input: one mining drill on the patch, with "Read resources" on
--   and "Entire patch" chosen.
-- Red output: #D = 1 when the patch has less than warn_at left at this pace.
--   A programmable speaker: condition D > 0, alert "Ore patch running out".

input drill = red_in

const window  = 10min       -- average the pace over this
const warn_at = 4h          -- alarm below this much time left

let left    = sum(drill where sig.kind == item)    -- every ore in the patch
let pace    = -rate(left, window)                  -- how fast it goes down
let settled = held(left > 0, window)               -- a full window of readings
let mining  = settled and pace > 0/s
let time_left = if mining then left / pace else 0s

out #D = 1 when mining and time_left < warn_at

show "Ore left" left
show "Mined per minute" pace in /min when settled
show "Hours left" floor((time_left in h) * 10) / 10 when mining and time_left >= 2h
show "Minutes left" floor(time_left in min) when mining and time_left < 2h
show "Measuring, minutes to go" ceil((window - since(left == 0)) in min) when not settled
warn "Ore patch running out" when mining and time_left < warn_at
```

## Building it

1. **Pick one drill** on the patch, anywhere.
2. **Wire it:** a red wire from the drill to the Ratio combinator's **input**. In the drill's circuit settings, turn on **Read resources** and choose **Entire patch**.
3. **The alarm:** a programmable speaker on the combinator's **output**, with the condition `D > 0`, and **Show alert** with a message such as "Iron east running out".
4. Paste the script.

## How it works

- **Entire patch** sends the ore left in every tile of the patch, not only the ones under this drill. The script adds up every item it reports, so a mixed patch counts as one.
- **The pace** is how fast that total goes down, averaged over `window`. Measured in game, the drill's reading is an exact count with no noise, so the average settles as soon as the window is full.
- **Time left** is the ore left divided by the pace. It follows your factory: if the smelters back up and the drills stall, the pace drops and the forecast grows. It shows in hours, to a tenth, and switches to whole minutes below 2 hours, where "54" minutes reads better than "0.9" hours.
- **No early numbers.** For the first tick after the script starts, the drill's reading hasn't arrived and the patch reads 0. The pace and the forecast stay hidden until that has passed out of the window, one full `window` after the reading appears, so a fresh script never shows or warns on a guess.

## Changing it

- **Earlier warning:** raise `warn_at` for patches far from your base, where a new outpost takes longer to set up.
- **Quicker forecast:** a shorter `window` settles sooner but follows short stalls more closely.
- **Several patches:** one combinator per patch, all wired to one speaker if you like, each with its own message.

## Things to know

- **Mining productivity is free ore.** Productivity research makes the drills deliver more than they take from the patch. The forecast measures the patch itself, so it stays right.
- **One drill is enough.** Every drill on the patch reports the same total in Entire patch mode.
- **Big mining drills** take ore from the patch more slowly for the same output, which this forecast sees as a lower pace and more time left.
