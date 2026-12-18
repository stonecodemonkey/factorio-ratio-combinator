-- Ratio scripts used by the /ratio-scene builds, one per scenario guide.
-- Kept apart from scenes.lua, which needs the game, so tests can compile them.
-- Each must match the script in its guide under docs/scenarios/.
return {
  cargo = [==[
-- Two-way cargo: one wagon takes supplies out and brings products back.
-- The same script at both stations; only the send list differs.
-- Red input:    the wagon reader under the wagon.
-- Green output: both inserters, each with Set filters and Set stack size (S).
--               Unloader (wagon to chest): enable when U > 0.
--               Loader (chest to wagon): enable when L > 0.
-- Red output:   #D = 1 when the wagon is done, to the train stop.
--               Schedule at this stop: wait until D > 0.

const send = {#rail: 50, #big-electric-pole: 10, #repair-pack: 20}   -- what the wagon leaves with

let cargo  = wagon.contents
let docked = held(wagon.exists, 1s)        -- a wagon has stood here for a second
let off    = cargo - send where it > 0     -- not on the list, or over it: unload
let short  = send - cargo where it > 0     -- on the list and missing: load

let unload = if docked then argmax(off) else none
let load   = if docked and unload == none then argmax(short) else none
let done   = held(docked and count(off) == 0 and count(short) == 0, 1s)

out green {unload: 1} when unload != none  -- the unloader's filter
out green #U = 1 when unload != none
out green {load: 1} when load != none      -- the loader's filter
out green #L = 1 when load != none
out green #S = off[unload] + short[load]   -- hand size: never more than needed
out red   #D = 1 when done

show "Unloading" unload
show "Loading" load
show "Still to unload" sum(off)
show "Still to load" sum(short)
]==],
  unload = [==[
-- Even train unloading: one Ratio combinator per wagon, the same script on
-- each. A wagon unloads only while it is the fullest at the station, or
-- within a margin of it, so the wagons empty together.
-- Red input: the wagon reader under this wagon.
-- Green input and output: one wire joining every combinator of the station.
-- Red output: #U = 1, to this wagon's inserters (enable condition U > 0).

const margin = 200          -- items a wagon may be below the fullest and still unload
const places = {#signal-1: 1, #signal-2: 2, #signal-3: 3, #signal-4: 4, #signal-5: 5,
                #signal-6: 6, #signal-7: 7, #signal-8: 8, #signal-9: 9}

let mine = sum(wagon.contents)
let me = argmax(places where it == wagon.place)   -- this wagon's own signal
out green {me: mine} when wagon.exists
let fullest = max(green_in)

out red #U = 1 when wagon.exists and mine >= fullest - margin

show "This wagon" mine
show "Fullest wagon" fullest
show "Place in the train" wagon.place
]==],
  unload_staggered = [==[
-- Even train unloading: one Ratio combinator per wagon, the same script on
-- each. A wagon unloads only while it is the fullest at the station, or
-- within a margin of it, so the wagons empty together.
-- Red input: the wagon reader under this wagon.
-- Green input and output: one wire joining every combinator of the station.
-- Red output: #U = 1, to this wagon's inserters (enable condition U > 0).
-- Wagons further back get a bigger margin, so they don't all stop and start together.

const margin = 200          -- items per place in the train a wagon may be below the fullest
const places = {#signal-1: 1, #signal-2: 2, #signal-3: 3, #signal-4: 4, #signal-5: 5,
                #signal-6: 6, #signal-7: 7, #signal-8: 8, #signal-9: 9}

let mine = sum(wagon.contents)
let me = argmax(places where it == wagon.place)   -- this wagon's own signal
out green {me: mine} when wagon.exists
let fullest = max(green_in)

out red #U = 1 when wagon.exists and mine >= fullest - margin * (wagon.place - 1)

show "This wagon" mine
show "Fullest wagon" fullest
show "Place in the train" wagon.place
]==],
  drain = [==[
-- Steered merge: takes a set share of the merged belt from the splitter's
-- left input, by switching its input priority between left and right.
-- One Ratio combinator per splitter.
-- Red input: the belt piece just before the splitter's left input.
-- Green input: the belt piece just after the splitter's output.
--   Both belt pieces: Read belt contents, Pulse.
-- Red output: #L = 1 or #R = 1, to the splitter.
--   Splitter: Set input side, left condition L > 0, right condition R > 0.

const share = 1/2        -- of the items going out, this share comes from the left
const slack = 8          -- items the left side may run ahead or behind

mem owed = 0             -- items the left input is behind its share
let behind = clamp(owed + sum(green_in) * share - sum(red_in), -slack, slack)
owed := behind

out red #L = 1 when behind > 0
out red #R = 1 when behind <= 0

mem went = 0             -- counted since the start, to check the split
mem took = 0
went += sum(green_in)
took += sum(red_in)

show "Target share from the left, %" 100 * share
show "Measured share from the left, %" if went > 0 then 100 * took / went else 0
]==],

  balance = [==[
-- Steered splitter: sends a set share of the items coming in to the left
-- output, by switching the splitter's output priority between left and right.
-- One Ratio combinator per splitter.
-- Red input: the belt piece just after the splitter's left output.
-- Green input: the belt piece just before the splitter.
--   Both belt pieces: Read belt contents, Pulse.
-- Red output: #L = 1 or #R = 1, to the splitter.
--   Splitter: Set output side, left condition L > 0, right condition R > 0.

const share = 1/3        -- of the items coming in, this share goes left
const slack = 8          -- items the left side may run ahead or behind

mem owed = 0             -- items the left output is behind its share
let behind = clamp(owed + sum(green_in) * share - sum(red_in), -slack, slack)
owed := behind

out red #L = 1 when behind > 0
out red #R = 1 when behind <= 0

mem came = 0             -- counted since the start, to check the split
mem went = 0
came += sum(green_in)
went += sum(red_in)

show "Target share left, %" 100 * share
show "Measured share left, %" if came > 0 then 100 * went / came else 0
]==],

  eggs = [==[
-- Egg burner: burns pentapod eggs before they hatch. An inserter set to take
-- the most spoiled eggs first moves them into a heating tower, but only while
-- some stack in the chest hatches within the margin, so fresh eggs stay.
-- Red input: the egg chest, wired straight to this combinator.
-- Red output: #E = 1 while eggs are close to hatching.
--   Burner inserter (chest -> heating tower): spoil priority "Spoiled first",
--   Enable/disable with condition E > 0.

const margin = 2min                    -- burn eggs that hatch within this

let soon = spoiling(margin)[#pentapod-egg]

out red #E = 1 when soon > 0

show "Eggs in chest" red_in[#pentapod-egg]
show "Hatching within 2 min" soon
show "Burning" soon > 0
]==],

  alarms = [==[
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
]==],

  trains = [==[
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
]==],

  -- /ratio-scene billboard (spec 14.4). A board's program: the spec 14.3 example, on a
  -- constant combinator with 12,400 iron plates and 300 coal and no water: both the
  -- warning and the alert fire.
  billboard_example = [==[
input c = red_in
show "Iron smelting"
show "[item=iron-plate] Iron plates" c[#iron-plate]
show "Ore in, per min" rate(c[#iron-ore], 1min) in /min
warn "Coal low" when c[#coal] < 500
alert "No water" when c[#fluid:water] == 0
]==],

  -- Ten lines on a large board's seven rows: six rows, then "+4 more". A long label is cut,
  -- and the tick counter shows rows updating in place.
  billboard_more = [==[
mem n = 0
n += 1
warn "Check the coal"
show "Status board"
show "Ticks since built" n
show "Belt throughput, items per minute" 2700
show "[item=iron-plate] Iron" 1
show "[item=copper-plate] Copper" 2
show "[item=steel-plate] Steel" 3
show "[fluid=water] Water" 4
show "Line 8" 8
show "Line 9" 9
]==],

  -- Exactly twelve lines on an extra-large board: every colour, nothing cut.
  billboard_full = [==[
mem s = 0
every 1s:
    s += 1
alert "Alert rows are red"
warn "Warning rows are yellow"
show "Headings are orange"
show "Seconds since built" s
show "[item=iron-gear-wheel] Gears" 1234
show "[item=electronic-circuit] Green circuits" 56
show "[item=advanced-circuit] Red circuits" 7.5
show "[item=processing-unit] Blue circuits" 0
show "[fluid=petroleum-gas] Petroleum gas" 25000
show "A label as long as a row can be on this size" 1
show "Row eleven" 11
show "Row twelve, the last that fits" 12
]==],

  -- A program a board refuses: the screen shows the error, not old rows.
  billboard_error = [==[
input c = red_in
show "Iron" c[#iron-plate]
out #A = c[#iron-plate]
]==],

  -- /ratio-scene crusher: the user's crusher quality feed (_scripts/crusher-most-common-quality.ratio),
  -- run beside a vanilla build of the same job (scene_crusher.lua).
  crusher = [==[
-- Crusher feed: picks the metallic chunk quality with the most chunks on the belt,
-- sets the inserter's filter to it and the crusher's recipe to the same quality.
--
-- Wiring:
--   Belt (Read belt contents, Hold, Entire belt) -> red wire -> this combinator's input.
--   This combinator's output -> green wire -> the inserter.
--     Inserter: Set filters, whitelist.
--   This combinator's output -> red wire -> the crusher.
--     Crusher: Set recipe on; nothing else on that wire.
-- Keep the crusher off the green wire: an item signal there would set a recipe that
-- makes metallic chunks (reprocessing).

const crushing = #metallic-asteroid-crushing   -- or #advanced-metallic-asteroid-crushing

input belt = red_in

let chunks = belt where sig.base == #metallic-asteroid-chunk and it > 0
let best = argmax(chunks)

-- A recipe change interrupts the crusher, so only switch when the current
-- quality has run out or another has half as many again.
mem pick = none
pick := best when pick == none or chunks[pick] == 0 or chunks[best] > chunks[pick] * 1.5

out green {pick: 1} when pick != none
out red {with_quality(crushing, pick.quality): 1} when pick != none

show "Loading" pick.quality
show "Chunks on belt" sum(chunks)
show "Legendary" chunks[#metallic-asteroid-chunk@legendary]
show "Epic" chunks[#metallic-asteroid-chunk@epic]
show "Rare" chunks[#metallic-asteroid-chunk@rare]
show "Uncommon" chunks[#metallic-asteroid-chunk@uncommon]
show "Normal" chunks[#metallic-asteroid-chunk]
]==],

  backup_steam = [==[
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
]==],

  nuclear = [==[
-- Nuclear fuel saver: insert a cell only when the reactor is empty
-- and the steam store is low.
-- Red input: the reactor, with "Read fuel" and "Read temperature" on.
-- Green input: the steam storage tanks, wired together (Read contents).
-- Red output: the fuel inserter (chest -> reactor):
--   enable condition F > 0, and "Set stack size" on (S).

input reactor = red_in
input tanks   = green_in

const tank_count = 2          -- steam tanks on the green wire
const refuel_at  = 0.25       -- refuel when the steam store is below this share

let cells  = reactor[#uranium-fuel-cell]     -- counts the cell that is burning
let steam  = tanks[#fluid:steam]
let store  = tank_count * 25k                 -- a storage tank holds 25,000
let refuel = cells == 0 and steam < refuel_at * store

mem loaded = 0
loaded += 1 when rose(cells > 0)

out #F = 1 when refuel
out #S = 1                                    -- one cell a swing

show "Steam, %" 100 * steam / store
show "Reactor, °C" reactor[#T]
show "Cells in the reactor" cells
show "Cells loaded" loaded
]==],

  aquilo = [==[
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
]==],

  belt = [==[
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
]==],

  ore = [==[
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
]==],

  priority = [==[
-- Station priority by need: the emptier the chests, the higher the stop's
-- priority, so trains go to the neediest station first.
-- Red input: the station's chests, wired together (Read contents).
-- Red output: the train stop, with "Set priority" on (reads P).

input chests = red_in

const item     = #iron-plate
const capacity = 4 * 48 * 100      -- chests x slots x stack size

let have  = chests[item]
let empty = clamp(1 - have / capacity, 0, 1)     -- 0 full, 1 empty

out #P = round(255 * empty)

show "Stock, %" 100 * have / capacity
show "Priority" round(255 * empty)
]==],

  outpost = [==[
-- Outpost resupply: open this outpost's stop when stock runs low, unload
-- exactly what is missing, then send the train back.
-- Red input:    the outpost chest (Read contents).
-- Green input:  the train stop, with "Read train contents" and
--               "Read stopped train" (#T) on.
-- Red output:   the train stop. Enable/disable: E > 0.
--               In the schedule, leave the outpost on "Circuit condition: check > 0".
-- Green output: the unloading inserter (wagon -> chest), with "Set filters",
--               "Set stack size" (S) and the enable condition I > 0.

input chest = red_in
input stop  = green_in

const target  = {#piercing-rounds-magazine: 400, #repair-pack: 100, #stone-wall: 200}
const reorder = 0.5        -- call the train when an item is below half its target
const hand    = 16         -- the inserter's largest hand size

let missing = target - chest where it > 0
let low     = target * reorder - chest where it > 0
let docked  = stop[#T] > 0
let unload  = missing where stop[sig] > 0          -- missing, and on the train
let open    = latch(on: count(low) > 0, off: count(missing) == 0)
let done    = docked and held(count(unload) == 0, 2s)

out red #E = 1 when open
out red #signal-check = 1 when done

when docked and not done:
    out green unload each 1
    out green #I = 1 when count(unload) > 0
    out green #S = clamp(min(unload), 1, hand)

show "Items short" count(missing)
show "Most short" argmax(missing / target)
show "Calling the train" open
]==],

  sorter = [==[
-- Quality sorter: keep each quality from keep_from up until the kept chest
-- holds `cap` of it; everything else goes back to recycling.
-- Red input:    the kept chest (Read contents).
-- Green input:  the buffer chest the assembler fills (Read contents).
-- Red output:   the inserter buffer -> kept chest, with "Set filters" (whitelist).
-- Green output: the inserter buffer -> recycler, with "Set filters" (whitelist).

input kept   = red_in
input buffer = green_in

const keep_from = rare     -- the lowest quality worth keeping
const cap       = 50       -- keep at most this many of each item and quality

let wanted  = buffer where sig.quality >= keep_from and (sig.quality == legendary or kept[sig] < cap)
let rest    = buffer where not (sig.quality >= keep_from and (sig.quality == legendary or kept[sig] < cap))

out red wanted each 1
out green rest each 1

show "Kept" sum(kept)
show "Legendary kept" sum(kept where sig.quality == legendary)
show "Going to recycling" count(rest)
]==],

  scrap = [==[
-- Fulgora scrap overflow: when a product's storage passes its cap, take the
-- surplus out to a void recycler loop, until it's back below the cap by a margin.
-- Red input:  the storage chests, wired together (Read contents).
-- Red output: every overflow inserter (storage chest -> void loop),
--   with "Set filters" (whitelist).

input store = red_in

const cap      = 4k                     -- most to keep of each product
const margin   = 0.1                    -- dump down to 10% below the cap
const keep_all = {#holmium-ore: 1}      -- never dump these

mem dumping = {}
let dump = max(dumping where store[sig] > cap * (1 - margin),     -- keep on until below the margin
               store where it > cap and keep_all[sig] == 0 each 1) -- start above the cap
dumping := dump

out dump

show "Products over the cap" count(dump)
show "Fullest" argmax(store where keep_all[sig] == 0)
warn "Holmium storage full" when store[#holmium-ore] > cap
]==],

  mall = [==[
-- One-assembler mall: make whichever item is furthest below its target,
-- and request its ingredients.
-- No input wire: reads the logistic network the combinator stands in.
-- Red output:   the assembler, with "Set recipe" on. Nothing else on this wire.
-- Green output: the requester chest that feeds the assembler, with "Set requests"
--               and "Trash unrequested" on.

const target = {#transport-belt: 400, #underground-belt: 100, #splitter: 50,
                #inserter: 200, #fast-inserter: 100, #electric-mining-drill: 50}
const batch  = 10          -- crafts' worth of ingredients to request

let stock = logistics.contents
let short = target - stock where it > 0
let worst = argmax(short / target)

-- Stay on an item until it's at target, so the assembler isn't switched
-- in the middle of a batch.
mem pick = none
pick := worst when pick == none or short[pick] == 0

out red {pick: 1} when pick != none
out green recipe(pick).ingredients * batch when pick != none

show "Making {}" pick when pick != none
show "Items short" count(short)
show "Most short {}  {} of {}" worst, stock[worst], target[worst] when worst != none
warn "No logistic network here" when not logistics.exists
]==],

  -- /ratio-scene power: a tick counter on the red output, to see whether the program
  -- and its outputs keep going with no power, low power and power cut.
  power_counter = [==[
mem n = 0
n += 1
out red #N = n
show "Ticks counted" n
]==],

  -- The same counter on a billboard (boards have no outputs).
  power_board = [==[
mem n = 0
n += 1
show "Ticks counted" n
]==],
  overgrowth_gleba = [==[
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
]==],
  overgrowth_platform = [==[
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
]==],
  overgrowth_nauvis = [==[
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
]==],
  overgrowth_burner = [==[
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
]==],
}
