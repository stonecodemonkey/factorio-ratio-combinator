# Overgrowth soil on demand

Make overgrowth soil on Gleba from biter eggs that come from Nauvis, and order the eggs only when everything else for a batch is ready, so none wait long enough to hatch. A dedicated shuttle platform waits at home on Nauvis, carries each order to Gleba and comes back. Three Ratio combinators, one on each planet and one on the shuttle, talk over one radar channel:

*Suggested by [Alfonse215](https://www.reddit.com/user/Alfonse215/) on r/factorio.*

| Signal | From | To | Means |
| --- | --- | --- | --- |
| `F` | Gleba | the platform | how many eggs Gleba wants: load them |
| `E` | the platform | Gleba | how many eggs are on board |
| `N` | Nauvis | Gleba | how many fresh eggs Nauvis has ready |
| `G` | the platform | its own schedule | the order is loaded and confirmed: go to Gleba |

Gleba asks only when a batch's soil, seeds and spoilage are in stock, no eggs are left from the last batch, and Nauvis has a full order of fresh eggs. It stops asking as soon as the platform reports the eggs on board, which is the shuttle's signal to leave, and sets the landing pad to receive them. Egg burners at both ends keep the eggs safe: on Nauvis, only eggs fresh enough to survive the flight are sent; on Gleba, eggs that wait too long burn instead of hatching.

The radar channel is new in Factorio 2.1: a radar in **universe** mode joins every radar on the same channel, on every planet and platform, into one circuit network.

## The scripts

### Gleba

```ratio
-- Overgrowth soil on demand: order biter eggs from Nauvis only when
-- everything else for a batch is ready, so no egg waits long enough to hatch.
-- Stand it in Gleba's logistic network.
-- Red in and out: a radar in universe mode. Gleba sends F (eggs wanted);
-- the platform answers E (eggs it has on board); Nauvis sends N (fresh eggs
-- it has ready).
-- Green in: the requester chest that feeds the assemblers, read contents.
-- Green out: the landing pad, set to Set requests.
input radio  = red_in
input buffer = green_in

const soil  = recipe(#overgrowth-yumako-soil)
const need  = soil.ingredients where sig.kind == item   -- per craft; water left out
const batch = 50                                        -- crafts per order
const order = need[#biter-egg] * batch                  -- 500 eggs

const IDLE  = 0     -- gathering soil, seeds and spoilage
const ASKED = 1     -- F sent; the shuttle is loading on Nauvis
const SENT  = 2     -- the platform has the eggs; the landing pad asks for them

let stock  = logistics.contents
let eggs   = stock[#biter-egg] + buffer[#biter-egg]
let aboard = radio[#E]
let nauvis = radio[#N]
-- The network's storage chests and the requester chest together: a
-- requester keeps topping itself up, so the rest of a batch may sit there.
let soils  = stock[#artificial-yumako-soil] + buffer[#artificial-yumako-soil]
let seeds  = stock[#yumako-seed] + buffer[#yumako-seed]
let spoil  = stock[#spoilage] + buffer[#spoilage]
let ready  = soils >= need[#artificial-yumako-soil] * batch
         and seeds >= need[#yumako-seed] * batch
         and spoil >= need[#spoilage] * batch

mem step = IDLE
let now_step = if step == IDLE and ready and eggs == 0 and nauvis >= order then ASKED
          else if step == ASKED and aboard >= order then SENT
          else if step == SENT and aboard == 0 and eggs > 0 then IDLE
          else step
step := now_step

out red #F = order when now_step == ASKED
out green #biter-egg = order when now_step == SENT

show "Gathering" when now_step == IDLE
show "Asked the platform" when now_step == ASKED
show "On the way" aboard when now_step == SENT
show "Eggs here" eggs
show "Fresh on Nauvis" nauvis
warn "Batch ready, Nauvis short of fresh eggs for 5 min" when held(now_step == IDLE and ready and eggs == 0 and nauvis < order, 5min)
warn "Asked 10 min ago, platform hasn't loaded" when held(now_step == ASKED, 10min)
alert "Eggs on the way 10 min, not landed" when held(now_step == SENT, 10min)
```

### The platform

```ratio
-- Overgrowth soil, the shuttle: its home is Nauvis. Load biter eggs when
-- Gleba asks, and tell Gleba what is on board.
-- Red in and out: a radar in universe mode, also wired to the hub. The hub
-- reads its requests from red and sends its contents on green, and sends
-- the signals to the platform's schedule.
-- Green in: the hub, read contents.
-- Schedule: Nauvis, wait until G > 0; Gleba, wait until biter eggs = 0.
input radio = red_in
input hub   = green_in

-- How long the last trip from Nauvis to Gleba took: set Nauvis's margin from it.
mem trip = 0s
trip := since(platform.at == #location:nauvis) when rose(platform.at == #location:gleba)

out red #biter-egg = radio[#F]          -- the hub's request while Gleba asks
out red #E = hub[#biter-egg]            -- the answer: eggs on board
out red #G = 1 when hub[#biter-egg] > 0 and radio[#F] == 0   -- loaded, and Gleba has confirmed: go

show "Gleba wants" radio[#F]
show "On board" hub[#biter-egg]
show "Last trip from Nauvis, min" trip in min
```

### Nauvis

This is the [Egg burner](egg-burner.md) with a longer margin and one more line, `out red #N = fresh when soon == 0`, which tells Gleba how many eggs are fresh enough to send, but only once the burner has nothing left to burn. It burns the spawners' spoilage too, as the Egg burner guide's [Spoilage too](egg-burner.md#spoilage-too) explains: the script sets the burner inserter's filter and hand size. The burner's signals go on the green wire, so they stay off the channel.

```ratio
-- Overgrowth soil, Nauvis side: the egg burner with a margin long enough for
-- the trip and the crafting, plus the count of fresh eggs for Gleba. It also
-- burns the spoilage the spawners put out with their eggs, as soon as it comes.
-- Wiring:
--   Egg chest (a logistic chest the rocket silo takes from) -> red wire ->
--     this combinator's input (straight to it, not through a pole).
--   This combinator's output -> green wire -> the inserter (chest to heating tower):
--     Spoil priority "Spoiled first", Set filters on (whitelist),
--     Set stack size on (signal S), Enable if E > 0.
--   This combinator's output -> red wire -> a radar in universe mode, on
--     Gleba's channel. Red, like the rest of the channel; the burner's signals
--     stay off it, because on the channel E is the shuttle's eggs on board.

-- At least the trip from Nauvis to Gleba (the platform combinator shows the
-- last one), plus the time Gleba needs to craft a batch, plus some spare.
const margin = 20min                   -- burn eggs that won't last the trip and the crafting

let due   = spoiling(margin) where sig.base == #biter-egg   -- every quality, for the burner
let soon  = sum(due)
let spoil = red_in where sig.base == #spoilage               -- from the spawners' bioflux
let fresh = red_in[#biter-egg] - spoiling(margin)[#biter-egg]  -- normal quality: what Gleba orders

-- The burner inserter's filter and hand, one kind at a time: due eggs first,
-- then spoilage. Every egg in a due stack is due, so a hand of soon takes no fresh egg.
out green due each 1 when soon > 0
out green spoil each 1 when soon == 0
out green #S = if soon > 0 then soon else sum(spoil)
out green #E = 1 when soon > 0 or sum(spoil) > 0
out red #N = fresh when soon == 0      -- to Gleba, once nothing old is left to burn

show "Eggs" red_in[#biter-egg]
show "Hatching soon" soon
show "Spoilage" sum(spoil)
show "Fresh for Gleba" fresh
```

### Gleba's egg burner

The [Egg burner](egg-burner.md) for biter eggs, on the chest that feeds the assemblers.

```ratio
-- Egg burner: burns eggs before they hatch. An inserter set to take
-- the most spoiled eggs first moves them into a heating tower, but only while
-- some stack in the chest hatches within the margin, so fresh eggs stay.
-- Guide: Egg burner.
--
-- Wiring:
--   Egg chest -> red wire -> this combinator's input (straight to it, not through a pole).
--   This combinator's output -> red wire -> the inserter (chest to heating tower):
--     Spoil priority "Spoiled first", Enable if E > 0.

const margin = 2min                    -- burn eggs that hatch within this

let soon = (spoiling(margin) by sig.base)[#biter-egg]

out red #E = 1 when soon > 0

show "Eggs" red_in[#biter-egg]
show "Hatching soon" soon
show "Burning" soon > 0
```

## Building it

Choose a channel first: any signal will do, as long as the three radars use the same one. The scripts' signals `F`, `E`, `N` and `G` travel on it, so keep those letters off anything else on that channel.

### Gleba

1. **Build the soil line:** a requester chest, an inserter into an assembling machine (2 or 3) set to **Overgrowth yumako soil**, and an inserter out of it. The recipe needs water and can only be made on Gleba. Set the requester chest to ask for one batch: with `batch = 50`, that's 100 artificial yumako soil, 250 yumako seeds, 500 biter eggs and 2500 spoilage. Tick **Read contents** on it.
2. **Build the egg burner on that chest:** an inserter from the requester chest into a heating tower, with spoil priority **Spoiled first**, stack size **1** and **Enable/disable** on **E > 0**, and a Ratio combinator running *Gleba's egg burner*. Red wire from the requester chest to its input, red wire from its output to the inserter.
3. **Place the overgrowth combinator** inside a roboport's logistic area, so `logistics.contents` sees the network's storage. Paste the *Gleba* script.
4. **Place a radar** and set it to **universe** mode on your channel. Run a red wire from the radar to the combinator's input, and another from the radar to its output.
5. **Run a green wire from the requester chest to the combinator's input**, and a **green wire from its output to the landing pad**. On the pad, tick **Set requests** and leave **Read contents** off.

### The platform

1. **Place a radar** in universe mode on the same channel, and a Ratio combinator running the *platform* script.
2. **Wire the radar, the hub and the combinator together on red:** radar to hub, radar to the combinator's input, radar to its output. Run a **green wire from the hub to the combinator's input**.
3. **Set the hub:** tick **Read contents** and send it on **green only**; tick **Set requests** and read them from **red only**; tick **Send to platform**, so the schedule sees the signals. With contents and requests on separate colours, the hub doesn't request what it already holds.
4. **Write the schedule:** two stops. **Nauvis**, waiting until the circuit condition **G > 0**, and **Gleba**, waiting until the item count of **biter eggs = 0**. The shuttle sits at Nauvis until an order is loaded, drops it at Gleba, and comes home.

### Nauvis

1. **Collect the spawners' eggs in a logistic chest** your rocket silo takes from, and set the silo to launch for orbital requests as you would for any other item.
2. **Build the egg burner on that chest:** an inserter set to **Spoiled first**, with **Set filters** (whitelist), **Set stack size** (signal S) and **Enable/disable** on **E > 0** in its circuit settings, into a heating tower, and a Ratio combinator running the *Nauvis* script. Red wire from the chest to its input, and a **green** wire from its output to the inserter.
3. **Place a radar** in universe mode on the same channel, and run a **red wire from the combinator's output to the radar**. Only `N` goes on the channel: the burner's signals stay on the green wire, because on the channel `E` means the shuttle's eggs on board.
4. **Set `margin`** to cover the flight, as below.

### Settings at a glance

Every entity, its settings and its wires. Radars use 300 kW, so each needs power, the shuttle's too.

**Gleba**

| Entity | Settings | Wires |
| --- | --- | --- |
| Requester chest | Requests one batch: 100 artificial yumako soil, 250 yumako seeds, 500 biter eggs, 2500 spoilage. **Read contents** on | Red to the egg burner combinator's input; green to the overgrowth combinator's input |
| Assembling machine 2 or 3 | Recipe **Overgrowth yumako soil**; water piped in. Inserters in from the requester chest and out to your soil storage | None |
| Burner inserter (requester chest to heating tower) | Spoil priority **Spoiled first**; stack size **1**; **Enable/disable** on **E > 0** | Red from the egg burner combinator's output |
| Heating tower | Nothing to set | None |
| Egg burner combinator | The *Gleba's egg burner* script | Red in from the requester chest; red out to the burner inserter |
| Overgrowth combinator | The *Gleba* script. Inside a roboport's logistic area. **Game alerts** if you want the alarms anywhere | Red in and red out to the radar; green in from the requester chest; green out to the landing pad |
| Radar | Mode **Universe**, your channel | Red to the overgrowth combinator's input and to its output |
| Landing pad | **Set requests** on; **Read contents** off | Green from the overgrowth combinator's output |

**The shuttle**

| Entity | Settings | Wires |
| --- | --- | --- |
| Hub | **Read contents** on, sent on **green** only; **Set requests** on, read from **red** only; **Send to platform** on | Red to the radar; green to the shuttle combinator's input |
| Radar | Mode **Universe**, the same channel | Red to the hub, to the shuttle combinator's input and to its output |
| Shuttle combinator | The *platform* script | Red in and red out to the radar; green in from the hub |
| Schedule | Stop 1 **Nauvis**: wait until circuit condition **G > 0**. Stop 2 **Gleba**: wait until item count **biter eggs = 0**. No interrupts | None |

**Nauvis**

| Entity | Settings | Wires |
| --- | --- | --- |
| Egg chest | A logistic chest, such as a passive provider, in the silo's network. The spawners' eggs go into it | Red to the Nauvis combinator's input |
| Burner inserter (egg chest to heating tower) | Spoil priority **Spoiled first**; circuit: **Set filters** (whitelist), **Set stack size** (signal S), **Enable/disable** on **E > 0** | Green from the Nauvis combinator's output |
| Heating tower | Nothing to set | None |
| Nauvis combinator | The *Nauvis* script, with `margin` set for your flight | Red in from the egg chest; green out to the burner inserter; red out to the radar |
| Radar | Mode **Universe**, the same channel | Red from the Nauvis combinator's output |
| Rocket silo | Launches automatically for orbital requests, as for any other item | None |

## How it works

- **Three steps on Gleba.** A `mem` cell holds where Gleba is, and the editor shows it:

  | Step | Gleba sends | Moves on when |
  | --- | --- | --- |
  | Gathering | nothing | a batch is in stock, no eggs are left, and Nauvis reports `N` of at least 500 |
  | Asked | `F` = 500 to the platform | the platform reports `E` of at least 500: the eggs are on board |
  | Sent | the landing pad's request for 500 eggs | the platform has none on board, and eggs are on Gleba |

- **The shuttle answers.** It waits at Nauvis. Its script turns `F` into a hub request for biter eggs, the silo fills it, and the script reports what's on board as `E`. When Gleba sees the full order on board it drops `F`, and the script sends `G`, so the wait at Nauvis ends and the shuttle leaves. A partial load never sends it: `G` needs `F` to be off, and Gleba keeps `F` on until the whole order is aboard. Because `F` is already off, the hub's own request has ended too, so the shuttle hands the eggs over at Gleba instead of keeping them. With no eggs left on board, it goes home.
- **A reply makes the order safe.** Without `E`, Gleba couldn't tell an order in flight from one never sent, and would keep asking. With it, each order goes out once.
- **"Sent" waits for the landing.** A cargo pod takes about 20 seconds from the platform to the pad. Gleba leaves "Sent" only once the platform has nothing on board *and* eggs have arrived, so it never orders again in that gap.
- **The landing pad isn't in `logistics.contents`.** That's why the requester chest is wired in: the eggs count once robots have moved them there. The requester chest also counts toward the next batch's soil, seeds and spoilage, because it tops itself up from the network.
- **The next order goes out a little early.** Eggs inside the assembler aren't counted, so Gleba asks again while the last crafts of a batch are running. That's lead time: the next eggs arrive about when the last ones are used.
- **Burners at both ends.** On Nauvis, `spoiling(margin)` burns every egg that wouldn't last the flight and the crafting, and `N` counts only the rest. The silo's robots take whatever eggs are in the chest, fresh or not, so `N` stays at 0 while the burner is working: Gleba can only order once nothing old is left. An egg that comes due while the shuttle is loading has only just crossed the margin, so it still lasts the trip. On Gleba, the 2-minute burner catches eggs left waiting if the assembler stalls.

## Changing it

- **The margin.** Set Nauvis's `margin` to the flight from Nauvis to Gleba, plus the time Gleba needs to craft a batch, plus some spare. The platform combinator shows **Last trip from Nauvis** after each trip; use the slowest you've seen. One assembling machine 3 crafts a batch of 50 in about 7 minutes.
- **How many spawners.** The margin caps how many fresh eggs Nauvis can hold: a captive spawner makes 30 eggs a minute and an egg lasts 30 minutes, so with a 20-minute margin each spawner keeps at most 10 minutes of eggs, about 300. A 500-egg order then needs two spawners. A slower platform means a bigger margin, and more spawners. The chart under [Eggs per second for a trip](#eggs-per-second-for-a-trip) gives the numbers.
- **The batch.** `batch` is crafts per order; each craft takes 10 eggs. Change the requester chest's requests to match.
- **Jellynut soil.** Use `#overgrowth-jellynut-soil`, `#artificial-jellynut-soil` and `#jellynut-seed` instead of the yumako names.
- **Alarms anywhere.** Tick **Game alerts** on the Gleba combinator, and its three alarms reach you on any planet: a batch ready but Nauvis short of fresh eggs for 5 minutes, eggs not loaded after 10 minutes, and eggs not landed after 10 minutes. See [Remote alarms](remote-alarms.md).

### Eggs per second for a trip

The production a trip needs is **eggs per second = eggs per trip ÷ ((30 − margin) × 60)**, and it climbs fast past 20 minutes:

![Minimum biter eggs per second against the freshness margin, for trips of 100, 250, 500 and 1000 eggs. At the guide's 20-minute margin they need 0.17, 0.42, 0.83 and 1.67 eggs a second; all four curves rise steeply past 20 minutes.](images/overgrowth-egg-rate.png)

| Margin | 100 eggs a trip | 250 | 500 | 1000 |
| --- | --- | --- | --- | --- |
| 10 min | 1 spawner | 1 | 1 | 2 |
| 15 min | 1 | 1 | 2 | 3 |
| 20 min | 1 | 1 | 2 | 4 |
| 25 min | 1 | 2 | 4 | 7 |

Captive spawners, rounded up, at 0.5 eggs a second each. That is the least for having one trip's eggs fresh at once. If trips leave more often than every (30 − margin) minutes, production must also cover eggs per trip ÷ the time between trips, whichever is higher. Build one spare: new eggs that join an older stack share its timer, so a few fresh ones burn early.

### Where an egg's 30 minutes go

The margin has to cover everything after an egg leaves the Nauvis chest, not just the flight. Here it is for the guide's 20-minute margin, a 5-minute flight and one assembling machine 3:

![One biter egg's 30 minutes as a timeline: up to 10 minutes waiting on Nauvis, then 30 s of robots, a 30 s rocket launch, a 5-minute flight, a 20 s cargo pod, 30 s of robots, 6.7 minutes crafting the batch, Gleba's 2-minute burner margin, and 4.5 minutes spare.](images/overgrowth-egg-timeline.png)

| Stage | Time | Where the figure comes from |
| --- | --- | --- |
| Waiting on Nauvis | up to 10 min | 30 − margin; the burner takes any egg older than that |
| Robots to the silo | about 30 s | assumed; depends on distance |
| Rocket launch | about 30 s | estimate: the silo's doors, rise and engines take 17 s, then the climb to the platform |
| Flight to Gleba | 5 min | your platform; the shuttle combinator's **Last trip** shows it |
| Cargo pod to the pad | about 20 s | measured |
| Robots to the requester | about 30 s | assumed; depends on distance |
| Crafting the batch | 6.7 min | 50 crafts × 10 s ÷ 1.25: the batch's last eggs wait for every craft before theirs |
| Gleba's burner margin | 2 min | Gleba's egg burner takes eggs with less than that left |
| Spare | 4.5 min | what is left for a slower trip or a busy robot network |

Crafting takes more of the margin than the flight. Two assemblers cut it to 3.3 minutes and four to 1.7, which is the cheapest way to make room for a slower platform, or to lower the margin and need fewer spawners.

## Things to know

- **Biter eggs last 30 minutes** and every 25 hatch a big biter, as an enemy. Keep both burners running.
- **Normal quality.** Gleba orders normal eggs, and `N` counts only normal eggs. The burners burn eggs of every quality.
- **The channel has two colours.** A radar in universe mode carries red and green separately. Everything here uses red: on Gleba and on the shuttle, the scripts read the channel on red.
- **The channel adds up.** Every radar on the channel joins one network, so signals from all three ends add together. The scripts use separate letters for that reason; anything else you put on the channel must not use `F`, `E`, `N` or `G`.
- **No interrupt needed.** Each stop waits for exactly the moment the shuttle should leave: `G` at Nauvis, an empty hold at Gleba. A timed wait at either end would only add delay.
- **New eggs join old stacks.** On Nauvis, eggs from the spawners land on whatever stack has room, and the game averages that stack's freshness, as the [Egg burner](egg-burner.md) guide explains. If they join a stack the burner is emptying, they can lift its average back above the margin; the burner, taking one egg at a time, stops right there. Nothing old is sent, and little fresh is burned.
