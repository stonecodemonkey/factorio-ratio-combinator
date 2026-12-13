# Thruster speed control

Hold a space platform at a chosen cruise speed instead of running its thrusters flat out, and spend far less fuel for a little more time. One Ratio combinator reads the thrusters' fuel level from a pipe, switches the fuel pump, and learns the fuel level that holds the speed.

It has two modes:

- **Smooth** (the default): ramps up to the cruise speed, holds it, then ramps down before arrival, like a train schedule.
- **Fast**: goes straight to the cruise speed and holds it all the way in.

On the test platform below (2,010 t, 7 thrusters, Nauvis to Vulcanus), smooth mode would use about a third of the fuel of full thrust, for a trip about twice as long.

![A space platform's seven thrusters in a staircase, firing, with a Ratio combinator wired to the fuel pump and to a pipe on the fuel line; the combinator shows "Fast mode: no", "Speed, km/s: 74.98", "Setpoint, km/s: 75" and "Fill, %: 26"](images/thruster-speed-control.png)

## The script

```ratio
-- Thruster speed control: hold a cruise speed with one fuel pump.
-- Red input:   a pipe on the thrusters' fuel line (its fill, in percent).
-- Green input: optional settings, for example from a constant combinator:
--   T = cruise speed, A = arrival speed (km/s), D = ramp-down distance (km),
--   F = 1 for fast mode.
-- Output: P = 1 while the fuel pump should run. Pump: enable when P > 0.
-- The oxidizer pump runs all the time: only the fuel is controlled.

input fill = red_in
input cfg  = green_in
const fast_default   = 0                     -- 0 = smooth (ramp up, cruise, ramp down); 1 = fast
const cruise_default = 75                    -- km/s
const arrive_default = 30                    -- km/s, smooth only
const down_default   = 6000                  -- km before arrival where the ramp down starts, smooth only
const ramp = 2                               -- km/s per second the setpoint may rise, smooth only
const lead   = 1.5                           -- s: switch to the second-half fill this long before halfway
const settle = 15s                           -- no second-half learning this long after the switch
const kp   = 1                               -- % fill per km/s of speed error
const kd   = 2                               -- % fill per km/s per second the error closes: brakes the approach
const steady = 0.3                           -- km/s per second: learn only while the speed is this steady
const ki   = 0.005                           -- learning rate: % fill per km/s of error per tick
const deadband = 0.2                         -- km/s: errors smaller than this aren't learned from
const band = 5                               -- fill error, in %, that runs the pump full time
const cap  = 80                              -- above 80 % a thruster gives no more thrust

let fast    = fast_default > 0 or cfg[#F] > 0
let cruise  = if cfg[#T] > 0 then cfg[#T] else cruise_default
let arrive  = if cfg[#A] > 0 then cfg[#A] else arrive_default
let down_km = if cfg[#D] > 0 then cfg[#D] else down_default
let v = platform.speed in /s
let accel = rate(v, 1s) in /s                -- km/s per second
let moving = platform.moving
let f = fill[#fluid:thruster-fuel]

-- distance left: the route's length is speed / (progress per second)
let p = platform.progress
let p_rate = rate(p, 5s) in /s
let left_km = if p_rate > 0 then (1 - p) * v / p_rate else 1000000
let to_mid_km = if p_rate > 0 then (0.5 - p) * v / p_rate else 1000000
let second_half = moving and (p > 0.5 or to_mid_km < v * lead)

-- speed profile: smooth = ramp up, cruise, straight line down to the arrival speed; fast = cruise
let descending = not fast and second_half and left_km < down_km
let down_sp = arrive + (cruise - arrive) * clamp(left_km / down_km, 0, 1)
mem sp = 0
let sp0 = if sp > 0 then sp else v           -- applied mid-trip: start from the current speed
let sp_now = if not moving then v
             else if fast then cruise
             else if descending then min(cruise, sp0 + ramp / 60, down_sp)
             else min(cruise, sp0 + ramp / 60)
sp := sp_now

-- learned cruise fills: `hold` for the first half, `hold2` for the second (less: the pull helps)
mem hold  = 20
mem hold2 = 10
let base = if second_half then hold2 else hold
let scale = sp_now / cruise
let ff = if descending then base * scale * scale else base
let err = sp_now - v
let sp_rate = rate(sp_now, 1s) in /s         -- how fast the setpoint itself moves
let raw = kp * err - kd * (accel - sp_rate) + ff
let winding = (raw >= cap and err > 0) or (raw <= 0 and err < 0)
let cruising = moving and not descending and sp_now >= cruise
let learn = cruising and not winding and abs(err) > deadband and abs(accel) < steady
hold  := clamp(hold  + ki * err, 10, cap) when learn and not second_half
hold2 := clamp(hold2 + ki * err, 0, cap) when learn and held(second_half, settle)
let fill_sp = if not moving then hold else clamp(raw, 0, cap)

-- the pump: fill error to a share of ticks, sent as pulses
let duty = clamp((fill_sp - f) / band, 0, 1)
mem acc = 0
let a = acc + duty
let on = a >= 1
acc := if on then a - 1 else a

mem arrived_at = 0
arrived_at := prev(v) when fell(moving)

-- trip timer: time since departure, kept after arrival
let trip_now = since(not moving)             -- 0 while parked; counts up while moving
mem trip = 0s                                -- last tick's trip time
trip := trip_now when moving
mem last_trip = 0s
last_trip := trip when fell(moving)

out #P = 1 when on
show "Fast mode" fast
show "Speed, km/s" v
show "Trip so far, s" trip_now in s
show "Last trip, s" last_trip in s
show "Setpoint, km/s" sp_now
show "Fill, %" f
show "Target fill, %" fill_sp
show "Learned fill 1st half, %" hold
show "Learned fill 2nd half, %" hold2
show "Km left" left_km
show "Ramping down" descending
show "Last arrival, km/s" arrived_at
warn "Can't reach the cruise speed" when moving and not descending and fill_sp >= cap and held(err > 1, 30s)
```

## Building it

1. **Fuel:** feed all the thrusters' fuel from one line through **one pump**. Thrusters placed in a staircase, each 4 tiles right and 2 tiles lower than the last, pass fuel from one to the next, so the pump only has to reach the first.
2. **Oxidizer:** feed it as usual, with its pump (if any) always on. The script controls only the fuel: a thruster runs at the lower of its two fill levels, so controlling one is enough.
3. **Place the Ratio combinator** and paste the script.
4. **Red wire** from a pipe on the fuel line, between the pump and the thrusters, to the combinator's **input**. A wired pipe reports its fill in percent.
5. **Green wire** from the combinator's **output** to the fuel pump. Pump: **Enable/disable**, condition `P > 0`.
6. **Optional:** a constant combinator on the combinator's green **input** with `T` (cruise speed), `A` (arrival speed), `D` (ramp-down distance in km) or `F` = 1 (fast mode). Anything you leave out uses the constant at the top of the script.

## How it works

- **Two loops.** The outer loop compares the speed with the setpoint and picks a target fill for the thrusters. The inner loop runs the pump in pulses to hold that fill. The fill is what sets the thrust, so the speed follows smoothly.
- **It learns the fill that holds the cruise.** The first trip or two settle it; after that it starts each trip already right. It learns only while the speed is steady, so a passing bump can't teach it a wrong value.
- **Two fills, one for each half.** Every platform is pulled toward the nearer planet: in the first half of a trip the pull holds it back by about 10 km/s, and in the second half it pushes it on by as much. Holding the same speed in the second half takes much less fuel, so the script learns a second fill for it and switches 1.5 s before halfway, which is about how long the extra fuel takes to burn off.
- **Damping.** Fuel already in the thrusters can't be taken back out, only burnt. The `kd` term lowers the fill while the speed is closing on the setpoint, so the platform arrives at the cruise speed without overshooting.
- **The ramp down** is a straight line from the cruise speed, `D` km before arrival, to the arrival speed. The fill is scaled down with it.
- **Trip timer.** `since(not moving)` counts the time since the platform last stood still, so it starts at departure. On arrival `fell(moving)` keeps the last moving tick's time as "Last trip", which makes it easy to compare cruise speeds or the smooth and fast modes.
- **Parked**, the script tops the thrusters up to the learned cruise fill, ready for departure.

![The combinator's editor near the end of a smooth trip: under its live values, "Ramping down: yes", "Speed, km/s: 36.04", "Setpoint, km/s: 32.46", "Fill, %: 1", "Learned fill 1st half, %: 28.13", "Learned fill 2nd half, %: 18.40", "Km left: 327.91". The pump is off, and the platform is still above the line: here drag sets the pace (see Things to know). The test platform's copy of the script ends with extra debug outputs.](images/thruster-ramping-down.png)

## Changing it

- **Cruise speed:** `T` on the green input, or `cruise_default`. If the platform can't reach it, the combinator warns "Can't reach the cruise speed" and the thrusters run flat out.
- **Fast mode:** `F` = 1 on the green input, or `fast_default = 1`.
- **A gentler arrival:** a larger `D` starts the ramp down earlier.
- **Several platforms:** each needs its own combinator; it learns its own fills.

## Things to know

- **The arrival speed is a target, not a promise.** In the second half the pull keeps pushing, and with the pump off, drag alone slows a platform only so fast. On the test platform smooth mode arrived at about 33 km/s with `A` at 30. Arriving fast does no harm: the game doesn't brake a platform at arrival.
- **Weight sets top speed, not shape.** Since 2.1, drag depends on the platform's weight only. Every foundation tile weighs 200 kg; the hub 40 t.
- **Speed carries over.** A parked platform's speed decays slowly, and the next departure starts from what's left. The script starts its ramp from the current speed.
- **Keep the fuel line small.** A storage tank between the pump and the thrusters makes the fill react slowly; put tanks before the pump.
- **Results from the test platform** (2,010 t, 7 thrusters, cruise 75 km/s, Nauvis ↔ Vulcanus, 15,000 km):

| | Speed held | Halfway | Arrival | Leg time | Fuel per leg |
| --- | --- | --- | --- | --- | --- |
| Smooth | 75.1 ± 0.02 | ±1 km/s | about 33 km/s | 250 s | 33,700 |
| Fast | 75.1 ± 0.02, top 75.26 | ±1 km/s | 75 km/s | 203 s | 39,700 |
| Full thrust, simulated | | | 131 km/s | 130 s | 102,600 |
