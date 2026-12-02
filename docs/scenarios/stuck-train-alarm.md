# Stuck train alarm

Sound an alarm when a train has been stuck too long, and find it in one click. In a big network a train stuck at a signal, or one that can't find a path, can hold up a whole line long before anyone notices.

One Ratio combinator does the watching. It needs no input wire: the `trains` built-in reads every train on its surface. A programmable speaker on its output raises the alarm, and the combinator's editor lists the stuck trains, each with a **Show** button that takes you there.

![A train with no path on a broken track, and a Ratio combinator showing "Stuck: 2", "Longest stuck: 71 s" and "No path: 1", wired to a programmable speaker](images/stuck-train-alarm.png)

## The script

```ratio
-- Stuck train alarm: sound an alarm when a train has been stuck too long.
-- No input wire: reads the trains on this surface.
-- Red output: #T = 1 while a train has been stuck too long.
--   Programmable speaker: condition T > 0, alert "Train stuck".
-- The editor lists the stuck trains, with a Show button for each.

const too_long = 1min                 -- short waits at signals are normal

let stuck_long = trains.longest_stuck > too_long

out red #T = 1 when stuck_long

show "Stuck" trains.stuck
show "Longest stuck" trains.longest_stuck
show "No path" trains.no_path
show "Arrivals, per min" trains.arrivals in /min
warn "A train has been stuck too long" when stuck_long
```

## Building it

1. **Place the Ratio combinator** anywhere on the planet whose trains you want to watch, and paste the script.
2. **Place a programmable speaker** and run a red wire from the combinator's **output** to it.
3. **Speaker:** set the circuit condition to `T > 0`. Under the alert settings, turn on **Show alert** and **Show on map**, pick the locomotive icon and type "Train stuck". Set playback to global if you want to hear it anywhere.

## How it works

- **Stuck** means waiting at a signal, or having no path to the destination. A train waiting because every stop it could go to is full isn't stuck: that's normal at stations with train limits, and the script doesn't alarm on it.
- **`trains.longest_stuck`** is how long the worst train has been stuck. Comparing it with `too_long` ignores the short waits at signals that are part of normal traffic, and sounds only for a real problem.
- **The counts update once a second.** Stuck times are kept in the save, so they carry on after loading.

## Finding the stuck train

Open the combinator. Under the live values, **Stuck trains** lists up to 10 trains, longest first: how long each has waited, why, and where it's heading. **Show** takes you to that train in remote view.

![The Ratio editor with the script, and under its live values the Stuck trains list: "1 min 54 s no path → Copper drop" and "1 min 52 s at a signal → Iron pickup", each with a Show button](images/stuck-train-list.png)

In remote view you see the train live where radars cover the track, which a rail network usually has.

## Changing it

- **Sooner or later:** change `too_long`. A few minutes suits a large, busy network.
- **One line only:** put the trains in a train group and read it with `trains("Ore")` in place of `trains`, for example `trains("Ore").longest_stuck`. The editor's list then shows only that group.
- **Several lines:** one combinator and speaker per group, each with its own alert message.

## Things to know

- **One planet at a time.** The combinator sees the trains on its own surface.
- **Trains with no path count right away.** A schedule pointing at a stop that's been removed or renamed shows up as "no path", and so does a train cut off by missing track.
- **A gridlock shows as many stuck trains.** When the stuck count keeps rising, look for a junction or roundabout where trains block each other. The list's longest-stuck trains are usually at its heart.
- **Cost.** Counting every train costs about a quarter of a millisecond once a second with 370 trains, measured at 60 UPS on a 12 × 12 roundabout grid.
