# To do

Everything waiting to be done, in one place. Tick items off by deleting them once they're committed. Larger ideas that aren't scheduled yet stay in the roadmap, section 13.7 of the [spec](ratio-spec.md).

## Next bug-fix release

Fixes already made in the code, waiting for the next release. When a release is prepared, add each to `changelog.txt`, check it in game, and clear this section. Small fixes are made right away and wait here, rather than getting a release of their own.

- **Feature for the next release (1.3.0): `show` templates** (spec 15, user's request Dec 13, 2026). Values inside a show label with `{}` / `{n}`, signals drawn as icons on billboards, in the editor and in alt-mode. Tests, manual, AI reference done. Left: check in game (`/ratio-probe board` scene or a billboard by hand), the changelog entry, README mention.
- Billboards had no weight, and all three stacked to 10. Now medium stacks to 50, large to 20 and extra-large to 10, and one full stack of each fills a rocket (weights 20, 50 and 100 kg). Not yet checked in game.

## Features

- **The Ratio billboard (1.2), branch `billboard`:** designed in spec section 14 (Dec 9, 2026); art from `tools/billboard_art.py`. B0 done (probe run Dec 9, 2026; spec 14.9). B1 done (checked in game Dec 9, 2026; spec 14.9). B2 and B3 done (checked in game Dec 9, 2026). B4: cost measured and accepted (spec 14.6); README section, manual section 10, 1.2.0 changelog and version written; `tools/package.py` builds the zip. The user's screenshots are in the README and the new billboard tutorial (`docs/billboards.md`, its examples compiled as board programs). Merged into `main` and pushed Dec 9, 2026, with 1.2.0 in the changelog but not yet on the mod portal. The release zip was tested in game Dec 9, 2026. Left: the user uploads it to the mod portal and updates the page from `docs/portal.md`; then tag `v1.2.0` and push the tag. The script's art is the release art (user's decision, Dec 9, 2026).

Ideas waiting for evidence are in the roadmap, spec section 13.7.
