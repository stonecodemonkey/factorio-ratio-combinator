# Belt throughput meter

See how much a belt really carries: items per minute, averaged over a minute, and how full the belt is compared with its top speed. Use it to find the line that is starving a build, to check a balancer, or to size a smelter column before you build the next one.

One Ratio combinator counts the items passing one belt piece.

![A full turbo transport belt with a Ratio combinator wired to one belt piece, showing "Items per minute: 3600", "Belt use, %: 100" and "Counted since the start: 3852"](images/belt-throughput-meter.png)

## The script

```ratio
-- Belt throughput meter: items per minute on a belt, and how full it is.
-- Red input: one belt piece, with "Read belt contents" on in Pulse mode.
-- Red output: #R = items per minute (for a lamp, a speaker or another combinator).

input belt = red_in

const window    = 1min      -- average over this
const top_speed = 60/s      -- turbo belt; express 45/s, fast 30/s, yellow 15/s

mem passed = 0
passed += sum(belt)         -- every item entering the piece, of any kind

let flow = rate(passed, window)

out #R = flow in /min

show "Items per minute" flow in /min
show "Belt use, %" 100 * flow / top_speed
show "Counted since the start" passed
```

## Building it

1. **Pick a belt piece** on the line you want to measure, away from splitters and side-loading so both lanes are settled.
2. **Wire it:** a red wire from the belt piece to the Ratio combinator's **input**. In the belt's circuit settings, turn on **Read belt contents** and choose **Pulse**.
3. Set `top_speed` to the belt's tier and paste the script.

## How it works

- **Pulse mode sends each item once,** on the tick it enters the belt piece. Adding the pulses up in `passed` counts every item that goes past. Measured in game on a full turbo belt: 1,200 pulses for the 1,200 items that passed in 20 seconds, so one piece misses nothing even at top speed.
- **`rate(passed, window)`** is how fast the count grows, averaged over the window: items per second as a Rate, shown per minute with `in /min`.
- **Belt use** compares that with the belt's top speed. A full belt reads 100%; a belt that is only half compressed reads less even while it's moving.

## Changing it

- **Steadier or quicker reading:** a longer `window` smooths out bursts from inserters and trains; a shorter one reacts faster.
- **One item only:** count `belt[#iron-plate]` in place of `sum(belt)`.
- **Show it on a screen:** put the same script on a Ratio billboard, without the `out` line, and wire the belt piece to the billboard.

## Things to know

- **The first minute reads low.** The average fills up over one `window` after the script starts.
- **Both lanes count.** A belt with one lane full reads 50%.
- **A stopped belt reads 0,** even when it's full of items: this meter measures flow, not contents. A belt piece in **Hold** mode shows what is on it.
