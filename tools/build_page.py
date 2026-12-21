"""Turn one doc into a self-contained HTML page, styled like the Book of Ratio.

    python tools/build_page.py docs/syntax-tree.md     # writes dist/syntax-tree.html

Ratio and Lua code blocks are highlighted, images are embedded, and links to
other docs go to GitHub. Uses build_book.py's renderer and styles.
"""
import html
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_book as bb  # noqa: E402

LUA_KEYWORDS = set("""and break do else elseif end false for function goto if in local nil not or
repeat return then true until while""".split())
LUA_TOKEN = re.compile(r"""
    (?P<comment>--[^\n]*)
  | (?P<string>"(?:[^"\\\n]|\\.)*"?|'(?:[^'\\\n]|\\.)*'?)
  | (?P<number>\b\d+(?:\.\d+)?\b)
  | (?P<word>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<other>.)
""", re.X | re.S)


def highlight_lua(code):
    out = []
    for m in LUA_TOKEN.finditer(code):
        kind, text = m.lastgroup, m.group()
        esc = html.escape(text, quote=False)
        if kind == "word":
            kind = "kw" if text in LUA_KEYWORDS else None
        elif kind == "other":
            kind = None
        out.append(f'<span class="r-{kind}">{esc}</span>' if kind else esc)
    return "".join(out)


class PageRenderer(bb.BookRenderer):
    def heading(self, text, level, **attrs):
        # A stand-alone page keeps GitHub's anchors, so its own #links work unchanged.
        slug = bb.slugify(text)
        n = self.seen.get(slug, 0)
        self.seen[slug] = n + 1
        if n:
            slug = f"{slug}-{n}"
        return f'<h{level} id="{slug}">{text}</h{level}>\n'

    def block_code(self, code, info=None):
        lang = (info or "").split()[0] if info else ""
        if lang == "lua":
            return f'<pre class="lua"><code>{highlight_lua(code)}</code></pre>\n'
        return super().block_code(code, info)


class Page:
    """What the renderer needs from a book: no other docs are in it, so links leave for GitHub."""
    def __init__(self):
        self.problems = []
        self.in_book = set()

    def resolve_link(self, doc, url):
        if url.startswith("#"):
            return url
        return bb.Book.resolve_link(self, doc, url)


TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<style>{css}</style>
</head>
<body>
<main>
{body}
<p class="meta">Ratio combinator {version} &middot; built {date}</p>
</main>
</body>
</html>
"""


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    path = os.path.abspath(sys.argv[1])
    doc = os.path.relpath(path, bb.DOCS).replace("\\", "/")
    page = Page()
    renderer = PageRenderer(page)
    md = bb.mistune.create_markdown(renderer=renderer, plugins=["table", "strikethrough", "url"])
    renderer.start(doc)
    body = md(bb.read(path))

    ids = set(re.findall(r'id="([^"]+)"', body))
    for href in set(re.findall(r'href="#([^"]+)"', body)):
        if href not in ids:
            page.problems.append(f"link to a missing anchor: #{href}")

    title = re.search(r"<h1[^>]*>(.*?)</h1>", body, re.S)
    info = bb.json.loads(bb.read(os.path.join(bb.ROOT, "ratio-combinator", "info.json")))
    out_html = TEMPLATE.format(
        title=html.escape(re.sub(r"<[^>]+>", "", title.group(1))) if title else "Ratio",
        css=bb.CSS + "\n.meta { color: var(--muted); font-size: .9em; margin-top: 3em; }\n",
        body=body, version=info["version"], date=bb.datetime.date.today().isoformat(),
    )
    os.makedirs(bb.DIST, exist_ok=True)
    out = os.path.join(bb.DIST, os.path.splitext(os.path.basename(path))[0] + ".html")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(out_html)
    print(f"{out}: {len(out_html) // 1024} KB")
    for p in page.problems:
        print("  problem:", p)
    return 1 if page.problems else 0


if __name__ == "__main__":
    sys.exit(main())
