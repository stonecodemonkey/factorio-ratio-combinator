"""Art for the wagon reader (spec section 18.2).

    python tools/wagon_reader_art.py

Writes into ratio-combinator/graphics/wagon-reader/:
  wagon-reader.png       the sensor, drawn as a ground patch under trains. The canvas is the
                         entity's 2 x 2 tiles (128 px at scale 0.5); the sensor itself is a round
                         cap about 0.8 tiles across in the middle, so it sits between the rails
  wagon-reader-icon.png  the item and entity icon, 64 px
  wagon-reader-on.png    the alt-mode marker shown beside the track while a wagon stands over it

Vanilla train style (the user's reference, images/train-vibe.png, Dec 16, 2026): rusty
cast iron and dark steel on gravel, the yellow of the sleepers, small and low. Round, so it
looks the same on straight, vertical and diagonal track. 64 px a tile drawn at scale 0.5,
lit from the top left, a soft shadow falling down-right. Drawn 4x larger and scaled down.
"""
import math
import pathlib

from PIL import Image, ImageDraw, ImageFilter

ROOT = pathlib.Path(__file__).resolve().parent.parent / "ratio-combinator"
OUT = ROOT / "graphics" / "wagon-reader"
SS = 4
TILE = 64

IRON = (78, 64, 54)            # rusty cast iron
IRON_DARK = (42, 34, 30)
IRON_LIGHT = (128, 104, 84)
RUST = (122, 70, 40)
YELLOW = (196, 150, 40)        # the sleepers' yellow, weathered
YELLOW_DARK = (120, 88, 26)
LENS = (14, 18, 20)
LENS_RIM = (70, 78, 82)


def cap(canvas_px, diameter_px):
    """A round cast-iron sensor cap, diameter_px across, centred on a canvas_px square."""
    n, dia = canvas_px * SS, diameter_px * SS
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    c, r = n / 2, dia / 2
    # Soft shadow, down-right.
    sh = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    o = r * 0.12
    ImageDraw.Draw(sh).ellipse([c - r + o, c - r + o * 1.4, c + r + o, c + r + o * 1.4], fill=(0, 0, 0, 120))
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(r * 0.12)))
    d = ImageDraw.Draw(img)
    # Iron body with a light top-left edge.
    d.ellipse([c - r, c - r, c + r, c + r], fill=IRON_DARK)
    d.ellipse([c - r * 0.96, c - r * 0.98, c + r * 0.92, c + r * 0.92], fill=IRON_LIGHT)
    d.ellipse([c - r * 0.92, c - r * 0.92, c + r * 0.92, c + r * 0.92], fill=IRON)
    # Yellow paint ring, worn.
    d.ellipse([c - r * 0.78, c - r * 0.78, c + r * 0.78, c + r * 0.78], fill=YELLOW_DARK)
    d.ellipse([c - r * 0.74, c - r * 0.76, c + r * 0.72, c + r * 0.72], fill=YELLOW)
    d.ellipse([c - r * 0.56, c - r * 0.56, c + r * 0.56, c + r * 0.56], fill=IRON_DARK)
    # Rust specks on the ring.
    for k in range(9):
        a = k * 2.3 + 0.4
        rr = r * (0.62 + 0.08 * ((k * 7) % 3) / 2)
        s = r * (0.04 + 0.02 * (k % 2))
        x, y = c + rr * math.cos(a), c + rr * math.sin(a)
        d.ellipse([x - s, y - s, x + s, y + s], fill=RUST)
    # Bolts round the rim.
    for k in range(6):
        a = k * math.pi / 3 + math.pi / 6
        x, y = c + r * 0.85 * math.cos(a), c + r * 0.85 * math.sin(a)
        b = r * 0.075
        d.ellipse([x - b, y - b, x + b, y + b], fill=IRON_DARK)
        d.ellipse([x - b * 0.8, y - b * 0.8, x + b * 0.4, y + b * 0.4], fill=IRON_LIGHT)
    # Lens in a dark steel bezel.
    d.ellipse([c - r * 0.5, c - r * 0.5, c + r * 0.5, c + r * 0.5], fill=LENS_RIM)
    d.ellipse([c - r * 0.38, c - r * 0.38, c + r * 0.38, c + r * 0.38], fill=LENS)
    g = r * 0.1
    d.ellipse([c - r * 0.18 - g, c - r * 0.18 - g, c - r * 0.18 + g, c - r * 0.18 + g], fill=(120, 140, 150, 170))
    return img.resize((canvas_px, canvas_px), Image.LANCZOS)


def marker(size_px):
    """A small green signal lamp in a dark housing, like the rail signals' lights."""
    n = size_px * SS
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    glow = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([n * 0.1, n * 0.1, n * 0.9, n * 0.9], fill=(60, 255, 90, 120))
    img.alpha_composite(glow.filter(ImageFilter.GaussianBlur(n * 0.08)))
    d = ImageDraw.Draw(img)
    d.ellipse([n * 0.24, n * 0.24, n * 0.76, n * 0.76], fill=(26, 28, 30))
    d.ellipse([n * 0.31, n * 0.31, n * 0.69, n * 0.69], fill=(60, 220, 80))
    d.ellipse([n * 0.37, n * 0.36, n * 0.5, n * 0.49], fill=(200, 255, 205))
    return img.resize((size_px, size_px), Image.LANCZOS)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    cap(2 * TILE, int(0.8 * TILE)).save(OUT / "wagon-reader.png")
    cap(64, 60).save(OUT / "wagon-reader-icon.png")
    marker(64).save(OUT / "wagon-reader-on.png")
    for f in sorted(OUT.glob("*.png")):
        print(f.relative_to(ROOT.parent).as_posix(), Image.open(f).size)


if __name__ == "__main__":
    main()
