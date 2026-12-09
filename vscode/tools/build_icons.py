"""Draws a 64 x 64 icon for every signal in the game's export (vscode-spec 6), from the icon
files of the player's own Factorio install and mods. Writes data/icons/<kind>/<name>.png
and data/icons/badge/<quality>.png. Generated, never committed: the art is Wube's and the
mods' own.

The icon paths come from the prototype dump, the newer of script-output/data-raw-dump.json
and ../_shared/data-raw-dump.json; the runtime API doesn't give them. A prototype the dump
doesn't have (a mod that was off when the dump was made) gets no icon: run
factorio.exe --dump-data with that mod on.

    python tools/build_icons.py
"""
import io
import sys
import json
import os
import pathlib
import zipfile

from PIL import Image

VS = pathlib.Path(__file__).resolve().parent.parent
SHARED_DUMP = VS.parents[1] / "_shared" / "data-raw-dump.json"
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import paths  # noqa: E402

GAME_DATA = paths.game_data()
MODS = paths.user_data() / "mods"
SCRIPT_OUTPUT = paths.user_data() / "script-output"
EXPORT = SCRIPT_OUTPUT / "ratio-vscode-data.json"
# A dump made with the player's mods on (factorio.exe --dump-data writes it to script-output)
# has their icons too; the shared dump, made with mods off, is the fallback.
DUMPS = [SCRIPT_OUTPUT / "data-raw-dump.json", SHARED_DUMP]
OUT = VS / "data" / "icons"
SIZE = 64            # pixels of an output icon
UNITS = 32           # an icon's layers are laid out on a 32-unit square (IconData)

ITEM_TYPES = {
    "item", "ammo", "armor", "capsule", "gun", "item-with-entity-data", "module", "rail-planner",
    "repair-tool", "tool", "space-platform-starter-pack", "spidertron-remote", "item-with-inventory",
    "item-with-label", "item-with-tags", "selection-tool", "blueprint", "blueprint-book",
    "deconstruction-item", "upgrade-item", "copy-paste-tool",
}
NOT_ENTITY = ITEM_TYPES | {
    "fluid", "virtual-signal", "recipe", "space-location", "planet", "asteroid-chunk", "quality",
    "technology", "item-group", "item-subgroup", "tile", "equipment-grid", "achievement",
}


class Files:
    """Opens __mod__/path files from the game's data folder, mod folders and mod zips."""

    def __init__(self):
        self.zips = {}
        if MODS.is_dir():
            for z in MODS.glob("*.zip"):
                self.zips[z.stem.rsplit("_", 1)[0]] = z
        self.cache = {}

    def open(self, ref):
        if ref in self.cache:
            return self.cache[ref]
        mod, rest = ref.split("/", 1)
        mod = mod.strip("_")
        img = None
        for folder in (GAME_DATA / mod, MODS / mod):
            if (folder / rest).is_file():
                img = Image.open(folder / rest).convert("RGBA")
                break
        if img is None and mod in self.zips:
            with zipfile.ZipFile(self.zips[mod]) as z:
                names = [n for n in z.namelist() if n.split("/", 1)[-1] == rest]
                if names:
                    img = Image.open(io.BytesIO(z.read(names[0]))).convert("RGBA")
        self.cache[ref] = img
        return img


def tint_of(t):
    if not t:
        return None
    vals = [t.get(k, t[i] if isinstance(t, list) and i < len(t) else 1) if isinstance(t, dict) else (t[i] if i < len(t) else 1)
            for i, k in enumerate("rgba")]
    if any(v > 1 for v in vals[:3]):
        vals = [v / 255 for v in vals]
    return vals


def draw(layers, files, default_size=64):
    """Composes IconData layers into one SIZE x SIZE image."""
    canvas = Image.new("RGBA", (SIZE, SIZE))
    px = SIZE / UNITS
    for layer in layers:
        src = files.open(layer["icon"])
        if src is None:
            if layer is layers[0]:
                return None
            continue
        size = layer.get("icon_size", default_size)
        src = src.crop((0, 0, size, size))
        scale = layer.get("scale", (64 / 2) / size)  # IconData default: (expected_icon_size / 2) / icon_size
        w = max(1, round(size * scale * px))
        img = src.resize((w, w), Image.LANCZOS)
        t = tint_of(layer.get("tint"))
        if t:
            r, g, b, a = img.split()
            r = r.point(lambda v: v * t[0]); g = g.point(lambda v: v * t[1]); b = b.point(lambda v: v * t[2])
            a = a.point(lambda v: v * t[3])
            img = Image.merge("RGBA", (r, g, b, a))
        shift = layer.get("shift") or [0, 0]
        sx, sy = (shift.get("x", 0), shift.get("y", 0)) if isinstance(shift, dict) else shift
        x = round(SIZE / 2 + sx * px - w / 2)
        y = round(SIZE / 2 + sy * px - w / 2)
        layer_img = Image.new("RGBA", (SIZE, SIZE))
        layer_img.paste(img, (x, y))
        canvas = Image.alpha_composite(canvas, layer_img)
    return canvas


def layers_of(p):
    if p.get("icons"):
        return p["icons"], p.get("icon_size", 64)
    if p.get("icon"):
        return [{"icon": p["icon"], "icon_size": p.get("icon_size", 64)}], p.get("icon_size", 64)
    return None, 64


def main():
    found = [p for p in DUMPS if p.is_file()]
    if not found:
        sys.exit("No prototype dump: run factorio.exe --dump-data (with your mods on), then build again.")
    dump_path = max(found, key=lambda p: p.stat().st_mtime)
    print("icon paths from", dump_path)
    dump = json.loads(dump_path.read_text(encoding="utf-8"))
    export = json.loads(EXPORT.read_text(encoding="utf-8"))
    by_name = {}
    for t, ps in dump.items():
        for n, p in ps.items():
            if isinstance(p, dict):
                by_name.setdefault(n, []).append((t, p))

    def find(kind, name):
        for t, p in by_name.get(name, []):
            if (kind == "item" and t in ITEM_TYPES) or (kind == "fluid" and t == "fluid") \
                    or (kind == "virtual" and t == "virtual-signal") or (kind == "recipe" and t == "recipe") \
                    or (kind == "location" and t in ("space-location", "planet")) \
                    or (kind == "asteroid" and t == "asteroid-chunk") or (kind == "quality" and t == "quality") \
                    or (kind == "entity" and t not in NOT_ENTITY):
                return t, p
        return None, None

    files = Files()
    made = missing = 0
    for kind, protos in export["kinds"].items():
        (OUT / kind).mkdir(parents=True, exist_ok=True)
        for e in protos:
            t, p = find(kind, e["name"])
            if p is None:
                missing += 1
                continue
            layers, size = layers_of(p)
            if layers is None and kind == "recipe":
                # A recipe without its own icon shows its main product's.
                main = p.get("main_product") or (p.get("results") or [{}])[0].get("name")
                for k in ("item", "fluid"):
                    _, q = find(k, main) if main else (None, None)
                    if q:
                        layers, size = layers_of(q)
                        break
            img = draw(layers, files, size) if layers else None
            if img is None:
                missing += 1
                continue
            img.save(OUT / kind / f"{e['name']}.png", optimize=True)
            made += 1

    # Quality badges, drawn over an icon's lower left corner.
    (OUT / "badge").mkdir(parents=True, exist_ok=True)
    for q in export["kinds"]["quality"]:
        _, p = find("quality", q["name"])
        layers, size = layers_of(p) if p else (None, 64)
        img = draw(layers, files, size) if layers else None
        if img:
            img.save(OUT / "badge" / f"{q['name']}.png", optimize=True)
    total = sum(f.stat().st_size for f in OUT.rglob("*.png"))
    print(f"{made} icons, {missing} without one -> data/icons/ ({total / 1e6:.1f} MB)")


main()
