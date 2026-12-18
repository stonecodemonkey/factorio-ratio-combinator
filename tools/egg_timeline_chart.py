"""Draw docs/scenarios/images/overgrowth-egg-timeline.png for the Overgrowth soil guide.

Where one biter egg's 30 minutes go, for the guide's 20-minute margin, a
5-minute flight and one assembling machine 3 crafting a 500-egg batch.

    python tools/egg_timeline_chart.py
"""
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

SPOIL = 30.0
MARGIN = 20.0
FLIGHT = 5.0
CRAFTS, CRAFT_S, SPEED = 50, 10, 1.25          # 500 eggs, overgrowth soil, assembling machine 3
CRAFTING = CRAFTS * CRAFT_S / SPEED / 60       # 6.67 min: the last egg waits for every craft
GLEBA_BURNER = 2.0                             # the egg burner's margin on Gleba

NAUVIS, TRANSIT, GLEBA, SPARE = "#257de0", "#f47230", "#00b894", "#c2c2c2"
INK, MUTED, GRID, AXIS = "#191919", "#666666", "#e7e7e7", "#c2c2c2"

# (label, minutes, colour, note)
STAGES = [
    ("Waiting on Nauvis", SPOIL - MARGIN, NAUVIS, "up to 30 − margin; older eggs are burned"),
    ("Robots to the silo", 0.5, NAUVIS, "assumed; depends on distance"),
    ("Rocket launch", 0.5, TRANSIT, "estimate: the silo's sequence is 17 s, then the climb"),
    ("Flight to Gleba", FLIGHT, TRANSIT, "the shuttle's Last trip reading"),
    ("Cargo pod to the pad", 20 / 60, TRANSIT, "about 20 s, measured"),
    ("Robots to the requester", 0.5, GLEBA, "assumed; depends on distance"),
    ("Crafting the batch", CRAFTING, GLEBA, "50 crafts × 10 s ÷ 1.25, one assembler"),
    ("Gleba's burner margin", GLEBA_BURNER, GLEBA, "eggs with less left are burned"),
]
STAGES.append(("Spare", SPOIL - sum(s[1] for s in STAGES), SPARE, "what is left for slower trips"))

OUT = os.path.join(os.path.dirname(__file__), "..", "docs", "scenarios", "images", "overgrowth-egg-timeline.png")


def fmt(minutes):
    return f"{minutes * 60:.0f} s" if minutes < 1 else f"{minutes:.1f} min".replace(".0 min", " min")


def main():
    plt.rcParams.update({"font.family": "Segoe UI", "font.size": 11})
    fig, ax = plt.subplots(figsize=(10, 5.4), dpi=160)
    fig.patch.set_facecolor("white")

    n = len(STAGES)
    ax.axvspan(SPOIL - MARGIN, SPOIL, color="#f4f4f4", zorder=0)
    start = 0.0
    for i, (label, dur, color, note) in enumerate(STAGES):
        row = n - 1 - i
        hatch = "////" if label == "Spare" else None
        ax.barh(row, dur, left=start, height=0.62, color="white" if hatch else color,
                edgecolor=SPARE if hatch else "white", hatch=hatch, linewidth=1, zorder=2)
        ax.text(-0.4, row, label, ha="right", va="center", color=INK, fontsize=10.5)
        bold = "bold" if label == "Crafting the batch" else None
        if start + dur > 24:   # late stages: the duration goes before the bar, inside the chart
            ax.text(start - 0.25, row, fmt(dur), ha="right", va="center", color=INK, fontsize=10, fontweight=bold)
        else:
            ax.text(start + dur + 0.25, row, fmt(dur), ha="left", va="center", color=INK, fontsize=10, fontweight=bold)
        start += dur

    # the two spans along the top
    top = n - 0.25
    for a, b, text in ((0, SPOIL - MARGIN, "fresh window: 10 min"), (SPOIL - MARGIN, SPOIL, "margin: 20 min")):
        ax.annotate("", (a, top + 0.35), (b, top + 0.35), arrowprops=dict(arrowstyle="<->", color=MUTED, lw=1))
        ax.text((a + b) / 2, top + 0.55, text, ha="center", va="bottom", color=MUTED, fontsize=10)

    ax.set_xlim(0, SPOIL)
    ax.set_ylim(-0.6, n + 0.6)
    ax.set_xticks(range(0, 31, 5))
    ax.set_yticks([])
    ax.set_xlabel("Minutes since the egg was laid (it hatches at 30)", color=MUTED)
    ax.grid(axis="x", color=GRID, lw=1, zorder=1)
    ax.set_axisbelow(True)
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_color(AXIS)
    ax.tick_params(colors=MUTED, length=0)
    fig.text(0.01, 0.95, "Where one biter egg's 30 minutes go: 20 min margin, 5 min flight, one assembler",
             ha="left", va="top", color=INK, fontsize=13)

    handles = [plt.Rectangle((0, 0), 1, 1, color=c) for c in (NAUVIS, TRANSIT, GLEBA)]
    handles.append(plt.Rectangle((0, 0), 1, 1, facecolor="white", edgecolor=SPARE, hatch="////"))
    fig.legend(handles, ["Nauvis", "In transit", "Gleba", "Spare"], loc="lower left", ncol=4,
               frameon=False, fontsize=10, bbox_to_anchor=(0.01, 0.0))
    fig.subplots_adjust(left=0.2, right=0.97, top=0.86, bottom=0.2)
    fig.savefig(OUT)
    print("wrote", os.path.normpath(OUT), "| crafting", round(CRAFTING, 2), "| spare", round(STAGES[-1][1], 2))


if __name__ == "__main__":
    main()
