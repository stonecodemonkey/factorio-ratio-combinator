# To do

Everything waiting to be done, in one place. Tick items off by deleting them once they're committed. Larger ideas that aren't scheduled yet stay in the roadmap, section 13.7 of the [spec](ratio-spec.md).

## Next bug-fix release

Fixes already made in the code, waiting for the next release. When a release is prepared, add each to `changelog.txt`, check it in game, and clear this section. Small fixes are made right away and wait here, rather than getting a release of their own.

- **Faster logistics reads through a let:** `let c = logistics.contents` used only as `c[#item]` now reads those items by name instead of the whole network (spec 2.7 list; manual Logistics). Check in game with `/ratio-probe cost` on a board written that way.

## Features

- **Queued for the next release (not pushed; releases are batched, the user's decision Dec 16, 2026):** the `spoiling(d)` built-in (spec 17) and the Egg burner guide, `/ratio-scene eggs`; the steered belt split and merge guides; the **wagon reader** building and the `wagon` built-in (spec 18), with the Two-way cargo guide (`/ratio-scene cargo`), the Biter farm guide's wagon reader section, the manual's Wagons section and its wrong-item alarm. Changelog entry to write at release.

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

Ideas waiting for evidence are in the roadmap, spec section 13.7.
