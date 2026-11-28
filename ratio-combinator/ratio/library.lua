-- The script library: the programs a player picks from the editor's dropdown.
-- Each one does a job players already build from vanilla combinators but find
-- fiddly. The header says what to wire where; the numbers to change are the
-- consts at the top. The spec's own examples stay in examples.lua.
-- Order is the dropdown's order. `name` is for /ratio-load, `title` for the list.
return {
  ---------------------------------------------------------------------------
  -- Logic and timing
  ---------------------------------------------------------------------------
  {
    name = "latch",
    title = "Latch: on below low, off at high",
    source = [==[
-- Latch: switch on below a low mark and stay on until a high mark.
-- The default is backup steam: run the steam engines from 20% to 90% charge.
-- Red input: what to watch. Here an accumulator, read charge (#A).
-- Output: 1 on each signal that is on. Power switch: "A > 0".
-- More signals: add them to both lists, e.g. {#A: 20, #fluid:petroleum-gas: 5k}.
input reading = red_in

const low  = {#A: 20}    -- switch on below this
const high = {#A: 90}    -- switch off at this

mem was = {}                                    -- what was on last tick
let on = max(was where reading[sig] < high[sig],    -- stay on until high
             low - reading where it > 0 each 1)     -- switch on below low
was := on

out on
show "On" count(on)
]==],
  },
  {
    name = "clock",
    title = "Clock: pulse and timed on/off",
    source = [==[
-- Clock: a 1-tick pulse every period, and an on/off signal for part of it.
-- Output #P: 1 for one tick every period, to step a counter or an inserter.
-- Output #S: 1 for the first on_for of every period, for blinking lamps
--            or loading for a set time.
-- Output #T: ticks since the last pulse, 0 to period - 1, for your own conditions.
const period = 10s
const on_for = 2s

let tock  = pulse(period)
let phase = since(tock)

out #P = 1 when tock
out #S = 1 when phase < on_for
out #T = phase in t
show "Seconds into the period" phase in s
]==],
  },
  {
    name = "delay",
    title = "Delay: on after a while, off after a while",
    source = [==[
-- Delay: turns on only after the input has been on for a while, and turns off
-- only after it has been off for a while. Stops flicker from short blips.
-- Red input: the signal to watch, #A, e.g. a chest or tank level from a
--            decider, or a sensor that blinks.
-- Output #D: 1 while the delayed signal is on.
input c = red_in

const on_after  = 5s     -- #A must be on this long before #D turns on
const off_after = 10s    -- #A must be off this long before #D turns off

let a  = c[#A] > 0
let on = latch(on: held(a, on_after), off: held(not a, off_after))

out #D = 1 when on
show "Input on for" since(not a) in s
show "Input off for" since(a) in s
]==],
  },
  {
    name = "counter",
    title = "Counter: count arrivals, with reset",
    source = [==[
-- Counter: counts each time a signal turns on.
-- Red input: the signal to count, #T. A train stop set to Read stopped train
--            gives #T while a train is in it, so this counts arrivals.
--            For rockets, use the silo's Read launched (#R) and change #T below.
-- Green input: #R from a constant combinator; switch it on to reset to 0.
-- Output #C: the count.
input c     = red_in
input reset = green_in

let arrived = rose(c[#T] > 0)

mem last = 0
let n = if rose(reset[#R] > 0) then 0
        else last + (if arrived then 1 else 0)
last := n

mem lifetime = 0
lifetime += 1 when arrived

out #C = n
show "Count" n
show "Per hour" rate(lifetime, 1h) in /h
]==],
  },
  {
    name = "memory",
    title = "Memory: hold the last values",
    source = [==[
-- Memory: remembers the last non-zero value of every signal on the red input,
-- and keeps sending it after the input goes back to zero.
-- Use it to hold a reading that arrives as a pulse, or the last train's cargo.
-- Red input: the signals to remember. A new value replaces the old one.
-- Green input: #R from a constant combinator; switch it on to clear.
-- Output: the remembered signals.
input c     = red_in
input reset = green_in

mem stored = {}
let kept = if reset[#R] > 0 then {}
           else (stored where c[sig] == 0) + c    -- keep the old, take the new
stored := kept

out kept
show "Signals held" count(kept)
]==],
  },
  {
    name = "average",
    title = "Average: smooth noisy signals",
    source = [==[
-- Average: smooths noisy signals such as a tank level, a chest that is emptied
-- in bursts, or a belt count, and shows whether each one is rising or falling.
-- Red input: the signals to smooth.
-- Red output: each signal, averaged over about the window.
-- Green output: how fast each one changes, per minute (negative: falling).
input c = red_in

const window = 30s       -- longer is smoother but slower to follow changes

out red   smooth(c, window)
out green rate(c, 1min) in /min
]==],
  },

  ---------------------------------------------------------------------------
  -- Logistics
  ---------------------------------------------------------------------------
  {
    name = "topup",
    title = "Top-up: send what a chest is missing",
    source = [==[
-- Top-up: sends what a chest is missing to reach its targets, and nothing else.
-- Use it for an inserter set to Set filters that loads the chest from a belt
-- or a train, or to tell a supply train what to bring.
-- Red input: the chest, read contents.
-- Output: target minus contents, for the missing items only.
input chest = red_in

const target = {#iron-plate: 400, #iron-gear-wheel: 200, #electronic-circuit: 200}

let missing = target - chest where it > 0

out missing
show "Kinds short" count(missing)
show "Items short" sum(missing)
]==],
  },
  {
    name = "pick",
    title = "Pick: make the most needed item",
    source = [==[
-- Pick: one assembler makes whichever item is furthest below its target, and
-- sticks with it until that item reaches its target, so it does not flip recipes.
-- Red input: the assembler's output chest, read contents.
-- Red output: the chosen item = 1. Assembler: Set recipe.
-- Green output: its ingredients for 10 crafts. Requester chest: Set requests.
input chest = red_in

const target = {#transport-belt: 400, #inserter: 200, #small-electric-pole: 200,
                #pipe: 200, #iron-gear-wheel: 500}
const start_at = 0.25    -- start an item once this share of its target is missing

let need     = (target - chest where it > 0) / target    -- 0 to 1
let next_job = argmax(need where it >= start_at)

mem job = none
let finished = job == none or chest[job] >= target[job]
let making   = if finished then next_job else job
job := making

out red   {making: 1} when making != none
out green recipe(making).ingredients * 10 when making != none
show "Making" chest[making]
show "Waiting" count(need where it >= start_at)
]==],
  },
  {
    name = "balance",
    title = "Balance: load a row of chests evenly",
    source = [==[
-- Balance: fills a row of chests evenly, e.g. at a train loading station.
-- Wiring:
--   Green input: every chest, chained with green wire, read contents.
--   Green output: to every inserter that loads a chest.
--   Each inserter: red wire to its own chest only. Enable: "<item> < 1".
-- Each inserter then sees its own chest minus the average, so only chests
-- below the average (plus the slack) are filled.
input chests = green_in

const chest_count = 6    -- how many chests are on the green wire
const slack       = 50   -- how far a chest may run ahead of the average

out green -(chests / chest_count) - slack
show "Average per chest" sum(chests) / chest_count
]==],
  },
  {
    name = "trainlimit",
    title = "Train limit: as many trains as the station can serve",
    source = [==[
-- Train limit: lets in only as many trains as the station can fill (loading)
-- or empty (unloading), and never more than it has room for.
-- Red input: the station's chests, read contents.
-- Output #L: to the train stop, with Set trains limit on.
input chests = red_in

const item      = #iron-ore
const wagons    = 4              -- cargo wagons per train
const room      = 2              -- trains the station can hold, stop plus waiting bays
const unloading = false          -- true for a station that unloads trains
const capacity  = 12 * 48 * 50   -- unloading only: what the chests can hold

const train_load = wagons * 40 * item.stack     -- a cargo wagon has 40 slots

let have   = chests[item]
let trains = if unloading then (capacity - have) / train_load
             else have / train_load

out #L = clamp(floor(trains), 0, room)
show "Trains it can serve" floor(trains)
]==],
  },

  ---------------------------------------------------------------------------
  -- Production
  ---------------------------------------------------------------------------
  {
    name = "cracking",
    title = "Cracking: balance heavy, light and gas",
    source = [==[
-- Cracking: cracks heavy oil and light oil only when there is too much of it
-- and room for what it becomes, with hysteresis so pumps do not flicker.
-- Red input: the heavy oil, light oil and petroleum gas tanks, read contents.
-- Output #H: 1 to crack heavy oil. Pump into the heavy cracking plants: "H > 0".
-- Output #L: 1 to crack light oil. Pump into the light cracking plants: "L > 0".
input tanks = red_in

const cap = 25k          -- fluid per type: one storage tank holds 25k

let heavy = tanks[#fluid:heavy-oil] / cap
let light = tanks[#fluid:light-oil] / cap
let gas   = tanks[#fluid:petroleum-gas] / cap

let crack_heavy = latch(on: heavy > 0.8 and light < 0.9, off: heavy < 0.5 or light > 0.95)
let crack_light = latch(on: light > 0.8 and gas < 0.9,   off: light < 0.5 or gas > 0.95)

out #H = 1 when crack_heavy
out #L = 1 when crack_light
warn "Refinery backing up" when held(heavy > 0.95 and light > 0.95 and gas > 0.95, 10s)
]==],
  },

  ---------------------------------------------------------------------------
  -- Space Age
  ---------------------------------------------------------------------------
  {
    name = "asteroids",
    title = "Asteroids: collect and crush what you need",
    source = [==[
-- Asteroids: collect only the chunks you are short of, and crush the one
-- whose product the platform needs most.
-- Red input: the belt loop that carries the chunks (belts: Read contents,
--            Hold all belts) and the hub (Read contents), on one red wire.
-- Red output: chunk types to collect. Asteroid collectors: Set filters.
-- Green output: a crushing recipe. Crushers: Set recipe.
-- Keep the outputs off the input wire.
input seen = red_in

const chunk_cap = 30     -- stop collecting a chunk type with this many on the belt
const target = {#iron-ore: 1k, #carbon: 500, #ice: 500}    -- in the hub

const chunks = {#metallic-asteroid-chunk: 1, #carbonic-asteroid-chunk: 1,
                #oxide-asteroid-chunk: 1}
out red chunks where seen[sig] < chunk_cap

-- How short each product is, 0 to 1, and only if its chunk is on the belt.
let short = (target - seen where it > 0) / target
let crush = {
    #recipe:metallic-asteroid-crushing: short[#iron-ore] * min(1, seen[#metallic-asteroid-chunk]),
    #recipe:carbonic-asteroid-crushing: short[#carbon]   * min(1, seen[#carbonic-asteroid-chunk]),
    #recipe:oxide-asteroid-crushing:    short[#ice]      * min(1, seen[#oxide-asteroid-chunk]),
}

mem job = none
let finished = job == none or crush[job] == 0    -- target reached, or no chunks
let crushing = if finished then argmax(crush where it > 0) else job
job := crushing

out green {crushing: 1} when crushing != none
show "Collecting" count(chunks where seen[sig] < chunk_cap)
]==],
  },
  {
    name = "gleba",
    title = "Gleba: harvest only on demand",
    source = [==[
-- Gleba: harvest fruit only when the buffers need it.
-- Fewer harvests means fewer spores, and the fruit is fresher.
-- Red input: each fruit's buffer chests, wired together, read contents.
--            Both fruits' chests can share the wire.
-- Output: each fruit that needs harvesting = 1.
-- Agricultural towers: Enable harvesting condition "<their fruit> > 0".
-- Fruit spoils 1 h after harvest: keep high below what you use in that time.
input buffer = red_in

const low  = {#yumako: 2k, #jellynut: 2k}    -- start harvesting below this
const high = {#yumako: 8k, #jellynut: 8k}    -- stop at this (160 of 5 chests' 240 stacks)

mem was = {}                                         -- what was harvesting last tick
let harvest = max(was where buffer[sig] < high[sig],    -- keep going until high
                  low - buffer where it > 0 each 1)     -- start when below low
was := harvest

out harvest
show "Harvesting" count(harvest)
warn "Spoilage is not being removed" when held(buffer[#spoilage] > 0, 30s)
]==],
  },
}
