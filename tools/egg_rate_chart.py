"""Draw docs/scenarios/images/overgrowth-egg-rate.png for the Overgrowth soil guide.

Minimum biter eggs per second so that one trip's eggs are fresh at once:
an egg lasts 30 min and the burner takes it once it has less than `margin`
left, so each egg can wait (30 - margin) min to be shipped, and
    eggs per second = eggs per trip / ((30 - margin) * 60).
A captive spawner makes 5 eggs every 10 s, 0.5 eggs/s.

    python tools/egg_rate_chart.py
"""
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

SPOIL_MIN = 30
TRIPS = [100, 250, 500, 1000]
GUIDE_MARGIN = 20
COLORS = ["#257de0", "#f47230", "#00b894", "#6a4ce2"]  # reference palette slots 1, 2, 3, 7
INK, MUTED, GRID, AXIS = "#191919", "#666666", "#e7e7e7", "#c2c2c2"

OUT = os.path.join(os.path.dirname(__file__), "..", "docs", "scenarios", "images", "overgrowth-egg-rate.png")


def rate(trip, margin):
    return trip / ((SPOIL_MIN - margin) * 60)


def main():
    margins = [m / 10 for m in range(0, 271)]
    plt.rcParams.update({"font.family": "Segoe UI", "font.size": 11})
    fig, ax = plt.subplots(figsize=(9, 5), dpi=160)
    fig.patch.set_facecolor("white")

    ax.axvline(GUIDE_MARGIN, color=MUTED, lw=1, ls=(0, (4, 4)))
    ax.text(GUIDE_MARGIN - 0.3, 5.95, "guide's 20 min", color=MUTED, ha="right", va="top", fontsize=10)

    ends = []
    for trip, color in zip(TRIPS, COLORS):
        ys = [rate(trip, m) for m in margins]
        ax.plot(margins, ys, color=color, lw=2, solid_capstyle="round")
        ends.append([ys[-1], trip, color])
        y20 = rate(trip, GUIDE_MARGIN)
        ax.plot([GUIDE_MARGIN], [y20], "o", ms=6, color=color, mec="white", mew=2, zorder=3)
        below = trip == TRIPS[0]  # the lowest label goes under its point, clear of the next one
        ax.annotate(f"{y20:.2f}", (GUIDE_MARGIN, y20), xytext=(8, 5) if below else (-6, 6),
                    textcoords="offset points", ha="left" if below else "right", fontsize=9.5, color=INK)

    ends.sort()
    for k in range(1, len(ends)):  # keep end labels apart
        ends[k][0] = max(ends[k][0], ends[k - 1][0] + 0.32)
    for y, trip, color in ends:
        ax.text(27.4, y, f"{trip} eggs", color=INK, va="center", fontsize=10.5)

    ax.set_xlim(0, 27)
    ax.set_ylim(0, 6)
    ax.set_xticks(range(0, 28, 5))
    ax.set_xlabel("Freshness margin (minutes left when the egg is shipped)", color=MUTED)
    ax.set_ylabel("Eggs per second", color=MUTED)
    ax.set_title("Minimum biter eggs per second to have one trip ready", loc="left", color=INK, fontsize=13, pad=12)
    ax.grid(axis="y", color=GRID, lw=1)
    ax.set_axisbelow(True)
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_color(AXIS)
    ax.tick_params(colors=MUTED, length=0)
    fig.text(0.01, 0.01, "eggs per second = eggs per trip ÷ ((30 − margin) × 60).  One captive spawner makes 0.5 eggs a second.",
             color=MUTED, fontsize=9.5)
    fig.subplots_adjust(left=0.08, right=0.86, top=0.9, bottom=0.17)
    fig.savefig(OUT)
    print("wrote", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
