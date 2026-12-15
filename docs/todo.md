# To do

Everything waiting to be done, in one place. Tick items off by deleting them once they're committed. Larger ideas that aren't scheduled yet stay in the roadmap, section 13.7 of the [spec](ratio-spec.md).

## Next bug-fix release

Fixes already made in the code, waiting for the next release. When a release is prepared, add each to `changelog.txt`, check it in game, and clear this section. Small fixes are made right away and wait here, rather than getting a release of their own.

- `logistics.contents` costs far less in big networks: a program that only names items (`logistics.contents[#spoilage]`) asks for those counts alone, and a full read happens once a tick per network, shared by every combinator in it. Each run also reads it once however often the program uses it. Its op count for a named read is now the items named, not the whole network, so a program that went over budget only because of a big network now runs. Found on the user's Gleba base (Ratio 9.12 ms of an 18 ms tick, Dec 15, 2026). Checked in game Dec 15, 2026: `/ratio-probe logistics` found no differences in 12 networks (118 item kinds, 32,931 bots); a full read cost 0.073 ms, two named reads 0.0008 ms; Ratio went from 9.12 ms to about 2.2 ms a tick.
- The Ratio combinator needs no power (void energy source). Its program never depended on power, but it drew 1 kW and showed the game's no-power icon while running. Billboards still need power for their screens. A portal request; checked with `/ratio-scene power` on Dec 14, 2026. Checked in game Dec 14, 2026: no power icon on the combinator in any of the four cases.

## Features


- **The Ratio billboard (1.2), branch `billboard`:** designed in spec section 14 (Dec 9, 2026); art from `tools/billboard_art.py`. B0 done (probe run Dec 9, 2026; spec 14.9). B1 done (checked in game Dec 9, 2026; spec 14.9). B2 and B3 done (checked in game Dec 9, 2026). B4: cost measured and accepted (spec 14.6); README section, manual section 10, 1.2.0 changelog and version written; `tools/package.py` builds the zip. The user's screenshots are in the README and the new billboard tutorial (`docs/billboards.md`, its examples compiled as board programs). Merged into `main` and pushed Dec 9, 2026, with 1.2.0 in the changelog but not yet on the mod portal. The release zip was tested in game Dec 9, 2026. Left: the user uploads it to the mod portal and updates the page from `docs/portal.md`; then tag `v1.2.0` and push the tag. The script's art is the release art (user's decision, Dec 9, 2026).

Ideas waiting for evidence are in the roadmap, spec section 13.7.
