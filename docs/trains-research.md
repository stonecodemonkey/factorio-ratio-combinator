# Trains: what a script can know

Research for a possible `trains` built-in (spec section 13.7). Read from the Factorio Lua API, version 2.1.26, on Dec 1, 2026. Every item first marked (verify) was checked in game by `/ratio-probe trains` on Dec 1, 2026; see [Confirmed in game](#confirmed-in-game).

## The question

Can a Ratio combinator tell a player that trains are stuck: waiting at a signal, without a path, or unable to reach a full station, and for how long? And what else about the train network could it report?

## Short answer

- **Each train's state is readable.** Every train has one of ten states, including "waiting at a signal", "no path" and "destination full".
- **How long it has been in that state is not readable.** The API has no timer for it. The mod can measure it by listening for the event the game raises whenever a train changes state, and noting the tick. That is cheap and deterministic.
- **There are no train statistics in the game.** There are no trips completed, travel times or throughput history. The mod would have to count these itself from the same events.

## Per train (`LuaTrain`)

| Member | Gives |
| --- | --- |
| `state` | One of the ten states below |
| `has_path` | Whether the train has a path |
| `path_end_stop`, `path_end_rail` | Where it is heading |
| `station` | The stop it is standing at, if any |
| `signal` | The signal it is arriving at or waiting at, if any |
| `speed`, `max_forward_speed` | Current and top speed |
| `manual_mode` | Driven by a player or script rather than its schedule |
| `id`, `group` | Train ID and train group name |
| `carriages`, `locomotives`, `cargo_wagons`, `fluid_wagons`, `weight` | Make-up of the train |
| `get_contents()`, `get_item_count()`, `get_fluid_contents()` | Cargo |
| `passengers`, `kill_count` | Riders and kills |
| `get_schedule()` | The full schedule (`LuaSchedule`, below) |

### The ten states (`defines.train_state`)

| State | Meaning | Stuck? |
| --- | --- | --- |
| `on_the_path` | Following its path | No |
| `arrive_signal` | Braking for a signal | No |
| `wait_signal` | Waiting at a signal | Only if it lasts |
| `arrive_station` | Braking for a station | No |
| `wait_station` | Waiting at a station | Only if it lasts (its wait conditions decide) |
| `no_path` | Has no path and is stopped | Yes |
| `destination_full` | As `no_path`, but every matching stop is full | Usually, if it lasts |
| `no_schedule` | Nowhere to go | Yes, unless intended |
| `manual_control`, `manual_control_stop` | Under manual control | Not a network problem |

### Schedule timing (`LuaSchedule`)

| Member | Gives |
| --- | --- |
| `current` | Index of the current destination in the schedule |
| `ticks_in_station` | Documented as time at the current station, but reads infinity (`math.huge`) for a train waiting at a stop. **Not usable.** |
| `tick_of_last_activity` | The last tick the train counted as active, for the "inactivity" wait condition. Resets when a train arrives at a stop, but not while it drives, so it says nothing about time stuck. |
| `tick_of_last_schedule_change` | When the schedule last changed |

These are the only durations the API gives. Neither measures time stuck: **nothing gives time spent waiting at a signal, or time without a path.**

## Finding trains (`game.train_manager`)

- `get_trains(filter)` returns trains matching a filter. The filter fields are surface, force, train ID, rolling-stock type, minimum and maximum stock count, `is_moving`, `has_passenger`, `is_manual` and `group`. **There is no filter by state**, so counting trains by state means checking each train.
- `get_train_stops(filter)` returns stops matching a filter: surface, force, station name, type, `is_full`, `is_disabled`, `is_connected_to_rail` and `limit_set_by_control_behavior`.
- `get_train_by_id(id)`.
- There are no counts or statistics here, only lists.

## Events

| Event | When | Fields |
| --- | --- | --- |
| `on_train_changed_state` | A train changes state | `train`, `old_state`, `tick` |
| `on_train_created` | A train is built, split or joined | `train`, `old_train_id_1`, `old_train_id_2` |
| `on_train_schedule_changed` | A schedule is changed by a player or script | `train`, `player_index` |

`on_train_changed_state` is the key to durations. Store `tick` per train ID each time a train changes state; `game.tick` minus that value is how long it has been in its current state. `on_train_created` says when IDs are replaced by splitting and joining.

## Stops and signals (`LuaEntity`)

| Member | Entity | Gives |
| --- | --- | --- |
| `trains_count` | Train stop | Trains stopped at or heading to it. A train may be counted more than once. |
| `trains_limit`, `train_reservations_count` | Train stop | Its limit and the reservations taken |
| `get_stopped_train()`, `get_train_stop_trains()` | Train stop | The train at the stop, and the trains scheduled to it |
| `signal_state` | Rail signal | Open, closed, reserved, or closed by the circuit network |
| `chain_signal_state` | Chain signal | None, all open, partially open, none open |
| `trains_in_block` | Rail | Trains in that rail block |

Most of these already reach a wire through the stop's or signal's own circuit settings, so a built-in adds little here.

## Alerts

The game has its own `train_no_path` and `train_out_of_fuel` alerts. It has no alert for a train that waits at a signal too long, or for "destination full".

## Confirmed in game

`/ratio-probe trains` (Factorio 2.1.25, Dec 1, 2026) built five test tracks and watched them for 30 seconds. Every train reached the state it was set up for.

| Question | Answer |
| --- | --- |
| State values | `on_the_path`=0, `no_schedule`=1, `no_path`=2, `arrive_signal`=3, `wait_signal`=4, `arrive_station`=5, `wait_station`=6, `manual_control_stop`=7, `manual_control`=8, `destination_full`=9 |
| `on_train_changed_state` fields | `name`, `old_state`, `tick`, `train`. `tick` equals `game.tick`. |
| States a trip passes through | `on_the_path` → `arrive_signal` → `wait_signal` at a red signal; `on_the_path` → `arrive_station` → `wait_station` at a stop. Every change raised an event. |
| Events when a schedule is set by script | Two per train in the same tick: one from `manual_control`, then one from `no_schedule`. Harmless for timers, which only keep the latest tick. |
| `has_path` | True while waiting at a signal; false for `no_path`, `destination_full`, `no_schedule` and while waiting at a stop |
| `signal` | The rail signal entity while arriving at or waiting at it |
| `ticks_in_station` | Infinity while waiting at a stop: not usable |
| `tick_of_last_activity` | Resets on arrival at a stop, not while driving: not a stuck timer |
| `trains_count` | Counts trains heading to or stopped at the stop. A train with no path or a full destination is not counted. |
| `get_train_stop_trains()` | Counts every train whose schedule names the stop, including ones with no path |
| `get_trains` filters | Surface and force, `is_moving`, `is_manual` and `group` all work |
| `get_train_stops{is_full = true}` | Returns the stop whose limit is 0 |
| Train groups | Setting `train.group` works, keeps the schedule and doesn't change the state; `get_trains{group = ...}` finds it |
| Rail signals | For trains running east, a signal placed on the stop's side faces west in `defines.direction` terms |

**For the design:** time stuck has to be measured from `on_train_changed_state`, as planned. Counting by state means walking `get_trains{surface, force}` and reading `state`, which is cheap once a second. Arrivals are changes into `wait_station`.

## What a `trains` built-in could offer

Scope: the trains on the combinator's surface that belong to its force, like `logistics` and `made`.

| Field | Type | How |
| --- | --- | --- |
| `trains.count` | Number | `get_trains{surface, force}` |
| `trains.moving` | Number | Trains with speed other than 0 |
| `trains.at_signal`, `trains.no_path`, `trains.full`, `trains.no_schedule`, `trains.manual` | Number | Trains in each state |
| `trains.stuck(d)` | Number | Trains in `wait_signal`, `no_path` or `destination_full` for longer than `d`, using the event ticks |
| `trains.longest_stuck` | Duration | The longest time any train has been in one of those states |
| `trains.arrivals` | Rate | Arrivals at stations (changes to `wait_station`) per minute, counted from events |

A group filter, such as `trains.group("Ore").stuck(2min)`, would let one combinator watch one line.

Example of what it would let a player write:

```text
warn "A train has been stuck for 2 minutes" when trains.stuck(2min) > 0
show "Waiting at signals" trains.at_signal
show "Longest stuck, s" trains.longest_stuck in s
```

### Cost

- Counting by state means walking the trains, so cache the counts once a second, as `logistics` does. A few hundred trains is a few hundred cheap reads a second.
- The state-change event fires only when a train changes state. Keeping one tick per train ID is a small table.
- Event handlers run identically on every multiplayer client, so this stays deterministic.

### Decisions (Dec 1, 2026)

1. **This surface only**, like the other built-ins.
2. **`destination_full` is not stuck.** It is normal at depots with train limits. `trains.stuck` and `trains.longest_stuck` count `wait_signal` and `no_path` only; `trains.full` still reports `destination_full` trains.
3. **Group filter in the first version.**
4. **The state-change ticks live in `storage`.** Lua variables outside `storage` are lost when a game loads. A player who joins a multiplayer game loads it from the host's save, so their copy would have no ticks while the host's has them, and the two would compute different results: a desync. Saving them also keeps "stuck for 10 minutes" correct across a save and load. Trains that exist when the mod is added to a running game, or that the mod has no tick for, start counting from that moment.
5. This is the first built-in that sees beyond the combinator's own wires and its logistic network. Spec principle 2.8.5, no hidden effects, still holds because it only reads.
