# To do

Everything waiting to be done, in one place. Tick items off by deleting them once they're committed. Larger ideas that aren't scheduled yet stay in the roadmap, section 13.7 of the [spec](ratio-spec.md).

## Next bug-fix release

Fixes already made in the code, waiting for the next release. When a release is prepared, add each to `changelog.txt`, check it in game, and clear this section. Small fixes are made right away and wait here, rather than getting a release of their own.

Both fixes below are in the 1.2.0 changelog (Dec 9, 2026), which ships them with the billboards instead of a 1.1.1. Check them in game with the release zip, then clear this section.

| Fixed | Change | Changelog line | Check in game |
| --- | --- | --- | --- |
| Dec 9, 2026, on branch `billboard` (`ratio/undo.lua`) | Undo (Ctrl+Z) after mining or deconstructing a Ratio combinator rebuilt it with an empty program; the program is now kept as an undo tag and put back into the ghost | Ctrl+Z after mining a Ratio combinator brings it back with its program | Mine a programmed combinator, Ctrl+Z, let robots build it: same program. Also with the deconstruction planner |
| Dec 9, 2026, on branch `billboard` (`ratio/gui.lua`) | The editor's live values coloured every alert line yellow: it tested for the level `"error"`, but alert lines have the level `"alert"`. Alert lines are now red, warn lines yellow | The editor shows alert lines in red | A program with an `alert` and a `warn` that both fire: the alert row is red, the warn row yellow |

## Features

- **The Ratio billboard (1.2), branch `billboard`:** designed in spec section 14 (Dec 9, 2026); art from `tools/billboard_art.py`. B0 done (probe run Dec 9, 2026; spec 14.9). B1 done (checked in game Dec 9, 2026; spec 14.9). B2 and B3 done (checked in game Dec 9, 2026). B4: cost measured and accepted (spec 14.6); README section, manual section 10, 1.2.0 changelog and version written; `tools/package.py` builds the zip. The user's screenshots are in the README and the new billboard tutorial (`docs/billboards.md`, its examples compiled as board programs). Merged into `main` and pushed Dec 9, 2026, with 1.2.0 in the changelog but not yet on the mod portal. Left: release steps 4 and 5 (test the zip, the user uploads, tag `v1.2.0`). The script's art is the release art (user's decision, Dec 9, 2026).

Ideas waiting for evidence are in the roadmap, spec section 13.7.
