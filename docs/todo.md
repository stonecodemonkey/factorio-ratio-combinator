# To do

Everything waiting to be done, in one place. Tick items off by deleting them once they're committed. Larger ideas that aren't scheduled yet stay in the roadmap, section 13.7 of the [spec](ratio-spec.md).

## Next bug-fix release

Fixes already made in the code, waiting for the next release. When a release is prepared, add each to `changelog.txt`, check it in game, and clear this section. Small fixes are made right away and wait here, rather than getting a release of their own.

- **Wagon readers in blueprints:** a blueprint pasted with its track lost every wagon reader (the check found only rail ghosts under it and removed it), robots building a reader before its rail took it back, and a rotated blueprint dropped readers altogether (the not-rotatable flag). Readers now stay over rail ghosts, and the flag is gone (`wagon_reader.lua`, `data.lua`; needs a game restart). Checked with `/ratio-probe wagonbp` on Dec 17, 2026: all six cases keep the reader, registered and wired. Found by the open "wagon reader blueprint check".

## Features

- **Later, not scheduled (the user's decision Dec 16, 2026: "still at 60 UPS, revisit in the future"):** two run-overhead cuts measured with `/ratio-probe cost` (phase lines) in the user's save, 242 combinators, 3.0 ms: (1) reuse each combinator's run context table instead of building one per tick, about 1.5 µs a run, ~0.35 ms there; needs tests that a reused table never leaks a field into the next run; (2) the logistics path makes six API calls a run (game.tick three times, net.valid twice, network_id), cut to about one by taking the tick from ctx and checking validity once a tick, ~1.5 µs per logistics reader, ~0.15 ms there. Phase split for a Gleba logistics reader (~11.4 µs): setup 3.8, inputs 1.2, program 5.7, commit 0.1, outputs 0.6. Logistics readers can never skip a run (not pure).

## Guides

- **Belt balancing with Ratio (after game alerts; agreed Dec 15, 2026).** Balancers get complex because fixed 1:1 splitters reach evenness only by mixing again and again. A Ratio combinator can steer a splitter's input priority, output priority and filter through its circuit conditions (API 2.1.27), so a plain splitter row plus a script can do the evening out. Ratio steers items; it can't move them, so designs that need more connections than a plain row stay vanilla.

  | Guide | What it replaces | The Ratio build | Include |
  | --- | --- | --- | --- |
  | Even split, 1 → N | A 1 → N balancer | A plain row of N-1 splitters; Ratio steers each one's output priority from the flow measured on each output belt | Yes |
  | Weighted split | Splitter chains (powers of two only) or feedback loops that fail when a belt backs up | The even-split build and script with different target shares, such as 2:1 or 70/30; forum requests since 2013, a niche | Yes, in the even-split guide |
  | Even drain, N → 1 | An input-balanced N → 1 balancer | The same plain row; Ratio steers input priority so every source is drained evenly, such as mining fields | Yes; may share the even-split guide |
  | Even train unloading | TU balancers behind an unloading station | Dropped (user, Dec 16, 2026): Ratio can't read one chest or wagon at a time, and the vanilla minus-the-average circuit needs only one arithmetic combinator | No |
  | N → M, throughput unlimited | Full TU balancers | Still needs a splitter network that connects every input to every output; Ratio could make it shallower, not simple | No |
  | Lane balancing | Lane balancers | Splitters don't move items between lanes; lane balancers work by sideloading | No |

  Status (Dec 16, 2026): `/ratio-probe splitter` answered the circuit semantics; `/ratio-scene balance` showed the steered chain matching the vanilla tree on all four tiers (within 0.1 points, no throughput loss). The even/weighted split guide is written (`steered-belt-split.md`, scene `/ratio-scene split`), done with screenshots (commit 8a2cb96). `/ratio-scene drain` showed steered merges even on all tiers (vanilla staircase 25/25/50); the merge guide is written (`steered-belt-merge.md`, scene `/ratio-scene merge`), with screenshots (commit e2fc7fd). Train unloading dropped. The belt-balancing guides are finished; they ship with the next release.

  Before writing: read the `SplitterPriority` page of the API docs for the exact conditions; then a test scene (`/ratio-scene balance`) with a steered 1 → 4 row beside a vanilla 1 → 4 balancer, both fed the same partial belt, reporting each output's share over a few minutes, plus one weighted case and one blocked output. Write the guides from the scene only if the steered row matches the balancer.

- **Overgrowth soil on demand (a player's suggestion, Dec 17, 2026).** A state machine across two surfaces: on Gleba, wait until there is artificial soil, seeds and spoilage for 50 crafts (each craft: 2 soil, 5 seeds, 10 biter eggs, 50 spoilage, 100 water), then send a "fetch eggs" signal through a radar in universe mode (2.1.7: cross-surface radar channels); on the platform, the signal sets the hub's egg request and its schedule interrupt makes the trip to Nauvis; back on Gleba, request the eggs at the landing pad, craft, start again. Biter eggs spoil in 30 min and hatch, so ordering them only when everything else is ready is the point. Offered to the player as a guide; we build it either way (the user's decision, Dec 17, 2026).

  Before writing: a test command that builds both ends and checks (1) universe radar between a planet and a platform, (2) a platform schedule interrupt on a radar-delivered signal, (3) cargo landing pad requests set from a wire. Write the guide only if all three work.

  Probe result (`/ratio-probe overgrowth`, Dec 17, 2026): all three work. (1) A signal on a Gleba radar in universe mode reached the same channel's radars on a platform over Gleba and on Nauvis within 1 tick; a radar on another channel and a surface-mode radar stayed separate. (2) With the platform radar wired to the hub and `send_to_platform` on, the "F > 0 -> nauvis" interrupt added its record; it fired when the current wait at Gleba ended (60 ticks into a 2 s wait), not at once, so the guide's wait condition at Gleba decides how fast the platform reacts. It never fired with F off. (3) The landing pad's `set_requests` turned a wired biter-egg = 500 into a `circuit_controlled` section, which the game set to import from Nauvis by itself. Next: design the Gleba script and the platform side, then a `/ratio-scene overgrowth` for the guide.

  Scene result (`/ratio-scene overgrowth`, Dec 17, 2026): PASS, 2 orders and 10 soil from stock for 2 batches, no third order, no eggs left over. Design: a request-and-reply sequence over one universe radar channel (Gleba sends F = eggs wanted; the platform answers E = eggs on board). Gleba steps Gathering -> Asked (F on) -> Sent (F off once E reaches the order; the landing pad requests the eggs) -> Gathering once the platform has none on board and eggs are on Gleba. The platform script turns F into a hub request and reports E; its schedule waits at Gleba until E = 0, with the Fetch eggs interrupt (F > 0) to Nauvis until all requests are satisfied. Trips and the Nauvis rocket are scripted. Findings: (1) `logistics.contents` doesn't count the landing pad, so the script also reads the requester chest on green; (2) the requester chest tops itself up with the next batch's soil, seeds and spoilage, so those count too (the first run stalled without this); (3) a cargo pod takes about 20 s from the platform to the pad, and Sent correctly waits it out; (4) the second order went out while the assembler still held 20 eggs (two crafts), because eggs inside the assembler aren't counted: decide whether the guide counts them or calls the early order a feature. Decided (the user, Dec 17, 2026): keep the early order; the guide presents it as lead time.

Ideas waiting for evidence are in the roadmap, spec section 13.7.
