-- Example programs from the spec, loadable in game with /ratio-load <name>.
-- Programs that use later-milestone features show which milestone in /ratio-info.
return {
  copy = [==[
-- Copies each input colour to the same output colour.
out red red_in
out green green_in
]==],

  swap = [==[
-- Spec 2.3: both updates read the snapshot, so A and B swap every tick.
mem a = 1
mem b = 2
a := b
b := a
out #A = a
out #B = b
]==],

  shortfall = [==[
-- Spec 2.4: emit what is missing from the chest, and A=1 when it is empty.
input chest = both_in
let target = {#iron-gear-wheel: 200, #inserter: 100}
out target - chest where it > 0      -- only the shortfall, as positive numbers
out #A = 1 when sum(chest) == 0       -- scalar sugar for {#A: 1}
]==],

  collections = [==[
-- Spec 8.2: collections and aggregations.
input chest = red_in
const target = {#inserter: 200, #fast-inserter: 100, #transport-belt: 400, #iron-gear-wheel: 500}

let short = target - chest where it > 0
let need = short / target
let next_job = argmax(need)
show "Kinds short" count(short)
show "Items short" sum(short)
out red top(need, 3) each 1

let slots = sum(chest each ceil(it / sig.stack))
warn "Mall chest over 90%" when slots > 0.9 * 48

let modules = chest where sig.base == #quality-module-3 or sig.base == #speed-module-3
let tiers   = modules by sig.quality
show "Legendary modules" tiers[#quality:legendary]

input demand = green_in
let balance = chest - demand
let worst   = argmin(balance)
out green {next_job: 1, worst: 2}
]==],

  stock = [==[
-- Example 1: Stock level maintenance.
-- Keep each intermediate between a low and a high mark.
-- Each assembler's enable condition is "<its product> > 0".
input stock = both_in                         -- warehouse chests, read contents

const low  = {#iron-gear-wheel: 2k, #electronic-circuit: 4k,
              #advanced-circuit: 1k, #steel-plate: 2k}
const high = low * 2

mem running = {}                              -- 1 for every item being made

running := max(running where stock[sig] < high[sig],     -- keep going until high
               low - stock where it > 0 each 1)          -- start when below low

out running
show "Producing" count(running)
]==],

  timers = [==[
-- Milestone 4 test: timers, edges and every blocks.
-- Wire a constant combinator to the red input and switch #A on and off.
input c = red_in
let on = c[#A] > 0

mem rises = 0
rises += 1 when rose(on)

out #P = 1 when pulse(2s)                  -- a 1-tick pulse every 2 s
out #H = 1 when held(on, 3s)               -- on after A has been on for 3 s
out #L = 1 when latch(on: rose(on), off: since(on) > 5s)

show "Rises" rises
show "A on for" since(not on) in s
show "A off for" since(on) in s
show "Smoothed A" smooth(c[#A], 5s)

every 1s:
    let sampled = c[#A]
    show "A, sampled each second" sampled
    out #S = sampled
]==],

  gamedata = [==[
-- Milestone 5 test: game-data read-outs, with the expected value in brackets.
-- Needs no wires; open the editor to see every line.
const gear = recipe(#iron-gear-wheel)
const am2  = machine(#assembling-machine-2)
show "Gear assemblers for 20/s (13.33)" machines(gear, 20/s, am2)
show "With speed: 0.3 (10.26)" machines(gear, 20/s, am2, speed: 0.3)
show "Plates/min for 20 gears/s (2400)" inputs_for(gear, 20/s)[#iron-plate] in /min
show "Foundry base productivity (0.50)" machine(#foundry).base_prod
show "Legendary per 1000, normal at 24.8%" quality_odds(0.248)[#quality:legendary] * 1000
show "Normal share at 10% (0.90)" quality_odds(0.1)[#quality:normal]
show "Best quality unlocked" best_quality
show "Robots in the network" logistics.robots
show "Iron plates per rocket" #iron-plate.per_rocket
show "Rockets for 10k plates" rockets_for({#iron-plate: 10k})
show "Yumako spoil time, min (60)" #yumako.spoil_time in min
show "Gears made here, per min" made({#iron-gear-wheel: 1})[#iron-gear-wheel] in /min
show "Circuits used here, per min" used({#electronic-circuit: 1})[#electronic-circuit] in /min
]==],

  dispatch = [==[
-- Example 2: Train dispatching.
-- Depot dispatcher. The depot stop is set to "send to train". The train has one
-- interrupt: "signal parameter > 0 -> go to <that item> provider".
input demand = red_in     -- shared red wire: each requester adds its missing amount
input depot  = green_in   -- depot stop on green, "read stopped train" gives #signal-T

const load = {#iron-ore: 4k, #copper-ore: 4k, #coal: 4k, #stone: 4k}  -- 2 wagons

let wanted  = demand where load[sig] > 0
let loads   = wanted / load each floor(it)    -- whole train loads still needed
let pick    = argmax(loads where it >= 1)

let waiting = depot[#signal-T] > 0
let settled = since(fell(waiting)) > 3s       -- let stations update after a departure

out {pick: 1} when waiting and settled and pick != none
show "Next dispatch" loads[pick]
]==],

  station = [==[
-- Example 3: Smart requester station (unloading station for iron ore).
input chests = red_in     -- station warehouse on red, read contents
input stop   = green_in   -- this stop on green, "read trains count" gives #signal-C

const item     = #iron-ore
const capacity = 12 * 48 * 50                 -- 12 steel chests x 48 slots x 50 ore
const load     = 4k

let space    = capacity - chests[item]
let missing  = max(0, space - stop[#signal-C] * load)   -- not covered by trains en route

out red   #signal-L = clamp(floor(space / load), 0, 3)  -- train limit
out red   #signal-P = if chests[item] < capacity / 4 then 80 else 50   -- priority
out green {item: missing} when missing >= load            -- to the dispatcher wire
]==],

  launches = [==[
-- Example 4: Rocket launch counter.
-- The rocket silo is wired directly to this combinator's input (any colour).
input reset = green_in    -- constant combinator with a #signal-X toggle

let launched = fell(silo.ready)
let cleared  = rose(reset[#signal-X] > 0)

mem launches = 0
launches := if cleared then 0
            else launches + (if launched then 1 else 0)

mem lifetime = 0
lifetime += 1 when launched

let per_hour = rate(lifetime, 1h) in /h
out #signal-L = launches
show "Launches" launches
show "Per hour" per_hour
warn "No silo wired to the input" when not silo.exists
]==],

  platform = [==[
-- Example 5: Space platform supply management.
-- The hub has Read contents, Set requests and Send to platform on. It sends
-- on red only and reads green only, so its contents do not become requests.
-- The schedule waits for "#signal-D > 0" at each stop.
input hub = red_in                              -- hub contents

const reserve = {#piercing-rounds-magazine: 2k, #explosive-rocket: 200}
const export  = {#electronic-circuit: 10k, #low-density-structure: 500}

let at_nauvis = platform.at == #location:nauvis
let wanted    = reserve + (if at_nauvis then export else {})
let requests  = wanted - hub where it > 0
let armed     = all(hub >= reserve)

out green wanted when not platform.moving       -- hub: set requests
out green #signal-D = 1 when armed and (count(requests) == 0 or held(not platform.moving, 3min))

show "Rockets still needed" rockets_for(requests)
warn "Ammo low in flight" when platform.moving and not armed
]==],

  bottleneck = [==[
-- Example 6: Production bottleneck detection.
input buffers = both_in

every 5s:
    let trend    = rate(buffers, 2min)               -- Bundle of Rate
    let draining = trend where it < 0/s
    let eta      = buffers / -draining               -- Bundle of Duration
    let first    = argmin(eta)
    let deficit  = used(buffers) - made(buffers) where it > 0/s

    out {first: 1}                                   -- lamp or display per item
    show "Runs out first" eta[first] in min
    show "Biggest surface deficit" deficit[argmax(deficit)] in /min
    warn "Bottleneck under 10 min" when eta[first] < 10min
]==],

  upcycle = [==[
-- Example 7: Quality upcycling controller.
input stock = red_in        -- ingredient chest on red, read contents
input crafted = green_in    -- output chest on green, read contents

const product = #speed-module-3
const ing     = recipe(product).ingredients
const goal    = 50          -- legendary modules wanted
const batch   = 5           -- crafts of headroom required before using a tier

let ok_epic = all((stock where sig.quality == epic     by sig.base) >= ing * batch)
let ok_rare = all((stock where sig.quality == rare     by sig.base) >= ing * batch)
let ok_unc  = all((stock where sig.quality == uncommon by sig.base) >= ing * batch)
let tier    = if ok_epic then epic else if ok_rare then rare
              else if ok_unc then uncommon else normal

let done = crafted[with_quality(product, legendary)] >= goal

out red {with_quality(product, tier): 1} when not done      -- assembler: set recipe
out green crafted where sig.base == product and sig.quality < legendary each 1
                                                              -- recycler inserter filters
show "Crafting at tier" rank(tier)
show "Legendary per 1000 crafts" quality_odds(0.248, from: tier)[#quality:legendary] * 1000
]==],

  scrap = [==[
-- Example 8: Recycling loop optimisation (Fulgora scrap).
input sorted = both_in                   -- all sorting chests, read contents
const high = 4k                          -- per item, before voiding starts

let over     = sorted - high where it > 0
let fast     = over where self_recycles(sig)        -- voids in one pass (plates, ice...)
let slow     = over where not self_recycles(sig)    -- recycles into other items
let to_void  = top(fast, 4) + top(slow, 1)          -- prefer fast voiding
let all_full = count(sorted where it < high) == 0

out red  to_void each 1                             -- void-loop inserter filters
out green #signal-S = 1 when not all_full           -- scrap recyclers enable
show "Voiding" count(to_void)
warn "Every output full" when held(all_full, 30s)
]==],

  oil = [==[
-- Example 9: Multi-resource balancing (oil cracking).
input tanks = both_in                              -- three storage tanks, read contents
const cap = 25k

let heavy = tanks[#fluid:heavy-oil] / cap
let light = tanks[#fluid:light-oil] / cap
let gas   = tanks[#fluid:petroleum-gas] / cap

let crack_heavy = latch(on: heavy > 0.8 and light < 0.9, off: heavy < 0.5 or light > 0.95)
let crack_light = latch(on: light > 0.8 and gas   < 0.9, off: light < 0.5 or gas   > 0.95)
let fuel_light  = latch(on: light > 0.9 and gas > 0.9,  off: light < 0.7)

out #signal-H = 1 when crack_heavy
out #signal-L = 1 when crack_light
out #signal-F = 1 when fuel_light                  -- light oil to solid fuel
warn "Refinery backing up" when held(heavy > 0.95 and light > 0.95 and gas > 0.95, 10s)
]==],

  mall = [==[
-- Example 10: Automatic mall management.
input chest = both_in                          -- mall output chest, read contents

const target = {#transport-belt: 400, #underground-belt: 100, #splitter: 50,
                #inserter: 200, #fast-inserter: 100, #long-handed-inserter: 50,
                #small-electric-pole: 200, #medium-electric-pole: 100,
                #pipe: 200, #pipe-to-ground: 50, #assembling-machine-2: 20}

let need     = (target - chest where it > 0) / target    -- 0..1, fraction missing
let next_job = argmax(need where it >= 0.25)             -- only start when 25% short

mem job = none
let finished = job == none or chest[job] >= target[job]
job := next_job when finished

let r = recipe(job)
out red   {job: 1} when job != none                      -- assembler: set recipe
out green r.ingredients * 10 when job != none            -- requester chest: set requests
show "Making" chest[job]
show "Queue" count(need where it >= 0.25)
]==],
}
