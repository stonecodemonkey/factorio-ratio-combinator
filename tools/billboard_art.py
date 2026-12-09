"""Art for the Ratio billboard (spec section 14.7): the release art, by the user's decision (Dec 9, 2026).

    python tools/billboard_art.py

Writes into ratio-combinator/graphics/billboard/: billboard-<size>.png (the body),
billboard-<size>-shadow.png, billboard-<size>-light.png (the screen-shaped light layer, shown
while powered) and billboard-<size>-icon.png (the item and entity icon); and ratio-combinator/ratio/billboard_geometry.lua, which
data.lua and the screen code read, so the sprites, the boxes and the drawn screen agree.

Vanilla style, roughly: 64 px a tile drawn at scale 0.5, seen from above and the south, lit
from the top left, shadows falling east. A south-facing sign on two legs: a steel frame in
the combinators' blue-grey, a dark glass screen, red and green wire terminals on top, a
status lamp, foot plates. Drawn 4x larger and scaled down for smooth edges. Adapted from the
art test (_research/billboard-lab/make_art.py in the workspace, Dec 9, 2026).
"""
import pathlib
import random

from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent / "ratio-combinator"
OUT = ROOT / "graphics" / "billboard"
GEOMETRY = ROOT / "ratio" / "billboard_geometry.lua"
PX = 64            # pixels a tile in the final sprite
SS = 4             # supersampling
T = PX * SS        # pixels a tile while drawing

# name: frame width and height in tiles (the footprint is width x 1).
# Decided Dec 9, 2026 (spec 14.2).
SIZES = {"medium": (5, 3), "large": (8, 4), "xl": (10, 6)}
LEGS = 1.0         # screen raised this far above the ground
FEET = 0.2         # ground line (where the feet stand), y in tiles from the entity's centre
BORDER = 0.22      # frame border around the screen
TOP_EXTRA = 0.4    # room above the frame for the terminals

STEEL = (74, 92, 104)
STEEL_DARK = (44, 54, 62)
STEEL_LIGHT = (140, 158, 168)
FRAME_EDGE = (30, 32, 34)
GLASS = (14, 17, 19)
POST = (58, 60, 62)
POST_LIGHT = (118, 120, 118)
FOOT = (70, 68, 64)


def snap(v):
    """Round tiles to a whole number of final pixels, even, so shifts stay exact."""
    return round(v * PX / 2) * 2 / PX


def geometry(w, h):
    frame_bottom = FEET - LEGS
    frame_top = frame_bottom - h
    return {
        "w": w, "h": h,
        "frame": (-w / 2, frame_top, w / 2, frame_bottom),
        "screen": (-w / 2 + BORDER, frame_top + BORDER, w / 2 - BORDER, frame_bottom - BORDER),
        "body": (snap(-w / 2 - 0.1), snap(frame_top - TOP_EXTRA), snap(w / 2 + 0.1), snap(0.5)),
        "shadow": (snap(-w / 2 - 0.1), snap(-0.6), snap(w / 2 + (LEGS + h) * 0.9 + 0.4), snap(0.5 + (LEGS + h) * 0.12)),
    }


class Canvas:
    """Draws in tile coordinates relative to the entity's centre."""

    def __init__(self, bounds):
        self.x0, self.y0, x1, y1 = bounds
        self.size = (round((x1 - self.x0) * T), round((y1 - self.y0) * T))
        self.im = Image.new("RGBA", self.size, (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.im)

    def p(self, x, y):
        return ((x - self.x0) * T, (y - self.y0) * T)

    def rect(self, x0, y0, x1, y1, fill, radius=0.0):
        a, b = self.p(x0, y0), self.p(x1, y1)
        if radius:
            self.d.rounded_rectangle([a, b], radius=radius * T, fill=fill)
        else:
            self.d.rectangle([a, b], fill=fill)

    def ellipse(self, cx, cy, rx, ry, fill):
        self.d.ellipse([self.p(cx - rx, cy - ry), self.p(cx + rx, cy + ry)], fill=fill)

    def polygon(self, pts, fill):
        self.d.polygon([self.p(x, y) for x, y in pts], fill=fill)

    def final(self):
        return self.im.resize((self.size[0] // SS, self.size[1] // SS), Image.LANCZOS)


def grain(im, mask_colour_min_alpha=200, amount=7, seed=1):
    """Fine noise on opaque pixels, so the metal isn't flat."""
    rnd = random.Random(seed)
    px = im.load()
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            r, g, b, a = px[x, y]
            if a >= mask_colour_min_alpha:
                n = rnd.randint(-amount, amount)
                px[x, y] = (max(0, min(255, r + n)), max(0, min(255, g + n)), max(0, min(255, b + n)), a)
    return im


def vertical_gradient(c, x0, y0, x1, y1, top, bottom, steps=24):
    for i in range(steps):
        f = i / (steps - 1)
        col = tuple(round(top[k] + (bottom[k] - top[k]) * f) for k in range(3))
        ya = y0 + (y1 - y0) * i / steps
        yb = y0 + (y1 - y0) * (i + 1) / steps
        c.rect(x0, ya, x1, yb, col)


def body(g):
    c = Canvas(g["body"])
    fx0, fy0, fx1, fy1 = g["frame"]
    sx0, sy0, sx1, sy1 = g["screen"]
    w = g["w"]

    # Legs and foot plates, behind the frame.
    for lx in (fx0 + 0.55, fx1 - 0.55):
        c.rect(lx - 0.45, FEET - 0.06, lx + 0.45, FEET + 0.2, FOOT, 0.04)              # plate, front face
        c.rect(lx - 0.45, FEET - 0.14, lx + 0.45, FEET - 0.04, (98, 96, 90), 0.03)     # plate, top face
        c.rect(lx - 0.12, fy1 - 0.1, lx + 0.12, FEET - 0.08, POST)
        c.rect(lx - 0.12, fy1 - 0.1, lx - 0.06, FEET - 0.08, POST_LIGHT)               # lit left edge
        c.rect(lx + 0.07, fy1 - 0.1, lx + 0.12, FEET - 0.08, (36, 37, 38))             # dark right edge
        for by in (FEET - 0.03, FEET + 0.1):                                           # bolts
            c.ellipse(lx - 0.3, by, 0.035, 0.03, (40, 40, 40))
            c.ellipse(lx + 0.3, by, 0.035, 0.03, (40, 40, 40))

    # Wire terminals on top: red left, green right, like the combinators'.
    for tx, col in ((fx0 + 0.35, (190, 40, 30)), (fx1 - 0.35, (40, 160, 50))):
        c.rect(tx - 0.08, fy0 - 0.3, tx + 0.08, fy0 + 0.05, (170, 170, 165), 0.03)
        c.ellipse(tx, fy0 - 0.3, 0.1, 0.05, col)
        c.rect(tx - 0.1, fy0 - 0.3, tx + 0.1, fy0 - 0.18, col, 0.03)

    # The frame: a top face (seen from above), then the front with a gradient and a bevel.
    c.rect(fx0 + 0.03, fy0 - 0.12, fx1 - 0.03, fy0 + 0.06, STEEL_LIGHT, 0.05)
    c.rect(fx0, fy0, fx1, fy1, FRAME_EDGE, 0.08)
    vertical_gradient(c, fx0 + 0.03, fy0 + 0.03, fx1 - 0.03, fy1 - 0.03, (92, 112, 124), STEEL_DARK)
    c.rect(fx0 + 0.03, fy0 + 0.03, fx1 - 0.03, fy0 + 0.07, STEEL_LIGHT)               # lit top edge
    c.rect(fx0 + 0.03, fy0 + 0.03, fx0 + 0.07, fy1 - 0.03, (110, 128, 138))           # lit left edge
    c.rect(fx0 + 0.03, fy1 - 0.07, fx1 - 0.03, fy1 - 0.03, (34, 40, 46))              # dark bottom edge

    # Rivets along the border, about one a tile.
    n = max(2, round(w))
    for i in range(n + 1):
        x = fx0 + 0.11 + (fx1 - fx0 - 0.22) * i / n
        for y in (fy0 + 0.11, fy1 - 0.11):
            c.ellipse(x, y, 0.035, 0.035, (150, 160, 165))
            c.ellipse(x + 0.01, y + 0.012, 0.022, 0.022, (60, 66, 70))

    # Screen: a dark inset with a shadowed top edge (it sits behind the frame).
    c.rect(sx0 - 0.03, sy0 - 0.03, sx1 + 0.03, sy1 + 0.03, (22, 24, 26))
    vertical_gradient(c, sx0, sy0, sx1, sy1, (10, 12, 14), GLASS)
    c.rect(sx0, sy0, sx1, sy0 + 0.05, (4, 5, 6))

    # Status lamp, bottom right of the frame.
    c.ellipse(fx1 - 0.13, fy1 - 0.12, 0.05, 0.04, (60, 220, 90))

    im = c.final()
    grain(im)
    # A faint glass sheen, added after the grain so the screen stays smooth.
    sheen = Canvas(g["body"])
    sheen.polygon([(sx0, sy0), (sx0 + (sx1 - sx0) * 0.35, sy0), (sx0, sy0 + (sy1 - sy0) * 0.7)], (255, 255, 255, 10))
    return Image.alpha_composite(im, sheen.final())


def shadow(g):
    """The sign's shadow on the ground, falling east: a point at height z lands 0.9 z east."""
    c = Canvas(g["shadow"])
    fx0, _, fx1, _ = g["frame"]
    h = g["h"]
    k, j = 0.9, 0.12
    ground = FEET

    def on_ground(x, z):
        return (x + z * k, ground + z * j - 0.1)

    c.polygon([on_ground(fx0, LEGS), on_ground(fx1, LEGS), on_ground(fx1, LEGS + h + 0.1), on_ground(fx0, LEGS + h + 0.1)], (0, 0, 0, 170))
    for lx in (fx0 + 0.55, fx1 - 0.55):
        c.polygon([on_ground(lx - 0.1, 0), on_ground(lx + 0.1, 0), on_ground(lx + 0.1, LEGS), on_ground(lx - 0.1, LEGS)], (0, 0, 0, 170))
        c.rect(lx - 0.45, ground - 0.1, lx + 0.55, ground + 0.25, (0, 0, 0, 120), 0.05)
    im = c.final()
    return im.filter(ImageFilter.GaussianBlur(1.5))


def light(g):
    """A draw_as_light layer the shape of the screen: at night it lights the screen and the text
    drawn on it, as a lit display would, with a soft edge spilling onto the frame."""
    c = Canvas(g["body"])
    sx0, sy0, sx1, sy1 = g["screen"]
    c.rect(sx0 - 0.05, sy0 - 0.05, sx1 + 0.05, sy1 + 0.05, (120, 135, 150, 255))
    c.rect(sx0, sy0, sx1, sy1, (215, 228, 240, 255))
    return c.final().filter(ImageFilter.GaussianBlur(2))


# Each size's icon, so the three items can be told apart in an inventory: the board drawn
# at a width that grows with its size (as the small and big power poles are), standing on
# the icon's bottom edge, with lit rows on its screen.
ICON_WIDTH = {"medium": 44, "large": 54, "xl": 62}
ICON_ROWS = {"medium": 2, "large": 3, "xl": 5}
ICON_HEADING = (255, 168, 51, 255)   # the screen's orange heading
ICON_TEXT = (230, 230, 217, 255)     # the screen's off-white label
ICON_VALUE = (255, 255, 255, 255)


def icon(name, body, g):
    im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    bx0, by0, bx1, by1 = g["body"]
    k = ICON_WIDTH[name] / body.size[0]
    b = body.resize((ICON_WIDTH[name], max(1, round(body.size[1] * k))), Image.LANCZOS)
    ox = (64 - b.size[0]) // 2
    oy = 64 - b.size[1] - 1
    im.alpha_composite(b, (ox, oy))
    # The screen in icon pixels.
    px = b.size[0] / (bx1 - bx0)          # icon pixels a tile
    sx0, sy0, sx1, sy1 = g["screen"]
    x0 = ox + (sx0 - bx0) * px
    x1 = ox + (sx1 - bx0) * px
    y0 = oy + (sy0 - by0) * px
    y1 = oy + (sy1 - by0) * px
    d = ImageDraw.Draw(im)
    rows = ICON_ROWS[name]
    pad = (x1 - x0) * 0.1
    step = (y1 - y0) / (rows + 1)
    for i in range(rows):
        y = round(y0 + step * (i + 1))
        colour = ICON_HEADING if i == 0 else ICON_TEXT
        label_end = x0 + pad + (x1 - x0 - 2 * pad) * (0.55 if i == 0 else 0.45)
        d.rectangle([round(x0 + pad), y - 1, round(label_end), y], fill=colour)
        if i > 0:
            d.rectangle([round(x1 - pad - (x1 - x0) * 0.15), y - 1, round(x1 - pad), y], fill=ICON_VALUE)
    return im


def lua_table(geo):
    def nums(t):
        return "{ " + ", ".join(f"{v:.4f}" for v in t) + " }"
    lines = ["-- Written by tools/billboard_art.py: do not edit.", "return {"]
    for name, g in geo.items():
        lines.append(f'  {name} = {{ w = {g["w"]}, h = {g["h"]}, frame = {nums(g["frame"])}, screen = {nums(g["screen"])}, '
                     f'body = {nums(g["body"])}, shadow = {nums(g["shadow"])}, '
                     f'body_px = {{ {g["body_px"][0]}, {g["body_px"][1]} }}, shadow_px = {{ {g["shadow_px"][0]}, {g["shadow_px"][1]} }} }},')
    lines.append("}")
    return "\n".join(lines) + "\n"


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    geo = {}
    bodies = {}
    for name, (w, h) in SIZES.items():
        g = geometry(w, h)
        b, s = body(g), shadow(g)
        b.save(OUT / f"billboard-{name}.png")
        s.save(OUT / f"billboard-{name}-shadow.png")
        light(g).save(OUT / f"billboard-{name}-light.png")
        g["body_px"], g["shadow_px"] = b.size, s.size
        geo[name] = g
        bodies[name] = b
        print(f"{name}: body {b.size}, shadow {s.size}")
    for name, b in bodies.items():
        icon(name, b, geo[name]).save(OUT / f"billboard-{name}-icon.png")
    GEOMETRY.write_text(lua_table(geo), encoding="utf-8")


if __name__ == "__main__":
    main()
