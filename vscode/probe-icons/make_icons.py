"""V0 icon probe: crops a few game icons (and quality badges) into probe-icons/icons/.
The real extension does this with pngjs; this only feeds the decoration probe."""
import json
import pathlib

from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
DUMP = HERE.parents[2] / "_shared" / "data-raw-dump.json"
GAME = pathlib.Path(r"C:\Program Files (x86)\Steam\steamapps\common\Factorio\data")
OUT = HERE / "icons"
OUT.mkdir(exist_ok=True)

d = json.load(open(DUMP, encoding="utf-8"))


def find(name):
    for t in ("item", "module", "tool", "fluid", "virtual-signal", "capsule", "ammo"):
        if name in d.get(t, {}):
            return d[t][name]
    raise KeyError(name)


def load_icon(path):
    mod, rest = path.split("/", 1)
    img = Image.open(GAME / mod.strip("_") / rest).convert("RGBA")
    return img.crop((0, 0, 64, 64))


badges = {q: load_icon(d["quality"][q]["icon"]) for q in ("uncommon", "rare", "epic", "legendary")}
for name in ("iron-plate", "copper-plate", "steel-plate", "quality-module-2", "water", "signal-A", "coal"):
    icon = load_icon(find(name)["icon"])
    icon.save(OUT / f"{name}.png")
    for q, b in badges.items():
        img = icon.copy()
        small = b.resize((28, 28), Image.LANCZOS)
        img.alpha_composite(small, (0, 64 - 28))
        img.save(OUT / f"{name}@{q}.png")
print("icons in", OUT)
