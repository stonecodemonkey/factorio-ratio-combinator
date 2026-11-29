# Next release

Small fixes waiting for the next bug-fix release. None of them is urgent enough to ship on its own. When a release is prepared, do every open item, add each to `changelog.txt`, and clear the list.

Larger features belong in the roadmap, section 13.7 of the [spec](ratio-spec.md).

## Open

| Found | Fix | Where | Notes |
| --- | --- | --- | --- |
| 2026-11-29 | Set the item weight to 20 kg, so 50 fit in a rocket like vanilla combinators (now 44) | `data.lua`, item section: `item.weight = 20 * kg` | The weight is computed from the recipe, which is heavier than a vanilla combinator's. The selector combinator gets a fixed 20 kg for the same reason. Prototype change: needs a full restart to test. |
