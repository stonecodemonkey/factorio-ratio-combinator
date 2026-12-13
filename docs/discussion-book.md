# The Book of Ratio: every guide in one PDF

Everything written about the Ratio combinator and billboard is now in one book, for reading offline or printing:

- **PDF** (173 pages): https://github.com/stonecodemonkey/factorio-ratio-combinator/releases/download/book/book-of-ratio.pdf
- **HTML**, a single file that opens in any browser, with every link between chapters working offline: https://github.com/stonecodemonkey/factorio-ratio-combinator/releases/download/book/book-of-ratio.html

## What's in it

1. **Learning Ratio:** the tutorial for players who build with vanilla combinators. Each lesson starts from a vanilla build and shows the Ratio line that does the same job.
2. **Billboards:** from one line on a sign to a status board.
3. **Scenarios:** 16 complete builds, each with a screenshot, the full script, wiring steps, how it works and the limits to know about.
4. **The language:** the manual, every construct with an example you can paste into the editor.
5. **Writing Ratio in VS Code:** error checks as you type, and AI instructions for writing scripts.
6. **Appendices:** the `#` name of every item, fluid, recipe and location, and what each building sends on a wire.

## 11 new scenario guides

The book brings 11 new scenario guides, each built and checked in game:

- **Power:** backup steam that only runs when the accumulators run low; a nuclear fuel saver that loads one cell at a time when the steam store needs it; Aquilo heating that fuels a heating tower between two temperatures and alerts before anything freezes.
- **Trains:** station priority that sends delivery trains to the emptiest station; outpost resupply that calls the train only when ammo, repair packs or walls run low, and unloads exactly what's missing.
- **Monitoring:** a belt throughput meter; an ore depletion forecast that tells you how long a patch has left.
- **Production:** a quality sorter that caps each quality and recycles the rest; Fulgora scrap overflow into a void loop; a one-assembler mall that makes whatever is furthest below target.
- **Space platforms:** asteroid crusher control, shown next to the same job built from 11 vanilla combinators.

The thruster speed control guide also gained a trip timer: it learns the fuel fill that holds your cruise speed, ramps down to an arrival speed, and now times every trip.

## Always up to date

The book is built from the guides on GitHub, so the links above always point to the latest version. Each guide can also be read on its own on GitHub: https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/docs/scenarios/README.md

No mod update is needed: the scripts work in Ratio 1.3.0.

Questions, corrections and ideas for new scenarios are welcome in this thread.
