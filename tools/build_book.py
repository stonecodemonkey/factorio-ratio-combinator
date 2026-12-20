"""Build the Book of Ratio: the player docs joined into one self-contained HTML file.

    python tools/build_book.py            # writes dist/book-of-ratio.html
    python tools/build_book.py --pdf      # also prints it to dist/book-of-ratio.pdf with Edge

The book is made from the docs as they are, so it never drifts from them:
links between docs become jumps inside the book, links to anything left out
go to GitHub, images are embedded (shrunk to WebP), and Ratio code is
highlighted. Needs mistune and Pillow (pip install mistune pillow).
"""
import base64
import datetime
import html
import io
import json
import os
import re
import subprocess
import sys

import mistune
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOCS = os.path.join(ROOT, "docs")
DIST = os.path.join(ROOT, "dist")
REPO = "https://github.com/stonecodemonkey/factorio-ratio-combinator/blob/main/"
ROMAN = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

# The book's parts, in order. Each chapter is a doc path under docs/.
# "toc_depth" 2 lists a chapter's ## sections in the contents too.
PARTS = [
    ("Learning Ratio", [("tutorial.md", 2)]),
    ("Billboards", [("billboards.md", 2)]),
    ("The wagon reader", [("wagon-reader.md", 2)]),
    ("Scenarios", "scenarios"),          # read from docs/scenarios/README.md
    ("The language", [("manual.md", 2)]),
    ("Coming from fCPU", [("fcpu-users.md", 2)]),
    ("Writing Ratio in VS Code", [("vscode-tutorial.md", 2)]),
    ("Appendices", [
        ("appendix-a-signal-names.md", 1), ("appendix-b-wire-signals.md", 1),
        ("appendix-c-virtual-signals.md", 1), ("appendix-d-recipe-names.md", 1),
        ("appendix-e-locations-and-qualities.md", 1),
    ]),
]


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read().replace("\r\n", "\n")


def slugify(text):
    """GitHub's heading anchors: lower case, punctuation dropped, spaces to hyphens."""
    text = html.unescape(re.sub(r"<[^>]+>", "", text)).strip().lower()
    text = re.sub(r"[^\w\- ]", "", text)
    return text.replace(" ", "-")


def chapter_id(doc):
    return re.sub(r"[^a-z0-9]+", "-", doc.lower().replace(".md", "")).strip("-")


# ---------------------------------------------------------------------------
# Ratio highlighting, from the compiler's own word lists
# ---------------------------------------------------------------------------
def ratio_words():
    lexer = read(os.path.join(ROOT, "ratio-combinator", "ratio", "lexer.lua"))
    kw = re.search(r"for w in \(\[\[(.*?)\]\]\)", lexer, re.S).group(1).split()
    builtins = read(os.path.join(ROOT, "ratio-combinator", "ratio", "builtins.lua"))
    fns = set(re.findall(r'add\(G, "(?:fn|global)", "([a-z_]+)"', builtins))
    return set(kw), fns


KEYWORDS, BUILTINS = ratio_words()
TOKEN = re.compile(r"""
    (?P<comment>--[^\n]*)
  | (?P<string>"(?:[^"\\\n]|\\.)*"?)
  | (?P<signal>\#[A-Za-z0-9_\-:@]+)
  | (?P<number>\b\d[\d_]*(?:\.\d+)?(?:[kMG])?(?:\s?(?:ticks?|s|min|h|/s|/min|/h)\b)?)
  | (?P<word>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<other>.)
""", re.X | re.S)


def highlight_ratio(code):
    out = []
    for m in TOKEN.finditer(code):
        kind, text = m.lastgroup, m.group()
        esc = html.escape(text, quote=False)
        if kind == "word":
            kind = "kw" if text in KEYWORDS else "fn" if text in BUILTINS else None
        elif kind == "other":
            kind = None
        out.append(f'<span class="r-{kind}">{esc}</span>' if kind else esc)
    return "".join(out)


# ---------------------------------------------------------------------------
# Images: embedded as WebP (GIFs stay GIF, so they still move)
# ---------------------------------------------------------------------------
_image_cache = {}


def embed_image(path):
    if path in _image_cache:
        return _image_cache[path]
    if path.lower().endswith(".gif"):
        with open(path, "rb") as f:
            uri = "data:image/gif;base64," + base64.b64encode(f.read()).decode()
    else:
        im = Image.open(path)
        im = im.convert("RGBA") if im.mode in ("RGBA", "LA", "P") else im.convert("RGB")
        if im.width > 1800:
            im = im.resize((1800, round(im.height * 1800 / im.width)), Image.LANCZOS)
        buf = io.BytesIO()
        im.save(buf, "WEBP", quality=82, method=6)
        uri = "data:image/webp;base64," + base64.b64encode(buf.getvalue()).decode()
    _image_cache[path] = uri
    return uri


# ---------------------------------------------------------------------------
# Markdown to HTML, one doc at a time
# ---------------------------------------------------------------------------
class BookRenderer(mistune.HTMLRenderer):
    def __init__(self, book):
        super().__init__(escape=False)
        self.book = book
        self.doc = None          # path of the doc being rendered, relative to docs/
        self.seen = {}
        self.headings = []       # (level, text, id) of this doc

    def start(self, doc):
        self.doc, self.seen, self.headings = doc, {}, []

    def heading(self, text, level, **attrs):
        slug = slugify(text)
        n = self.seen.get(slug, 0)
        self.seen[slug] = n + 1
        if n:
            slug = f"{slug}-{n}"
        cid = chapter_id(self.doc)
        hid = cid if level == 1 else f"{cid}--{slug}"
        self.headings.append((level, text, hid))
        return f'<h{level} id="{hid}">{text}</h{level}>\n'

    def link(self, text, url, title=None):
        return f'<a href="{html.escape(self.book.resolve_link(self.doc, url))}">{text}</a>'

    def image(self, text, url, title=None):
        path = os.path.normpath(os.path.join(DOCS, os.path.dirname(self.doc), url))
        if not os.path.exists(path):
            self.book.problems.append(f"{self.doc}: missing image {url}")
            return f"<em>[missing image: {html.escape(url)}]</em>"
        return f'<img src="{embed_image(path)}" alt="{html.escape(text)}" loading="lazy">'

    def block_code(self, code, info=None):
        lang = (info or "").split()[0] if info else ""
        if lang == "ratio":
            return f'<pre class="ratio"><code>{highlight_ratio(code)}</code></pre>\n'
        return f'<pre class="plain"><code>{html.escape(code, quote=False)}</code></pre>\n'


class Book:
    def __init__(self):
        self.problems = []
        self.chapters = []       # (part, doc, toc_depth)
        for part, chapters in PARTS:
            if chapters == "scenarios":
                chapters = [("scenarios/README.md", 1)] + [
                    ("scenarios/" + m, 1) for m in
                    re.findall(r"^\| \[[^\]]+\]\(([a-z0-9-]+\.md)\)", read(os.path.join(DOCS, "scenarios", "README.md")), re.M)
                ]
            for doc, depth in chapters:
                self.chapters.append((part, doc, depth))
        self.in_book = {doc for _, doc, _ in self.chapters}
        self.renderer = BookRenderer(self)
        self.md = mistune.create_markdown(renderer=self.renderer, plugins=["table", "strikethrough", "url"])

    def resolve_link(self, doc, url):
        if re.match(r"^[a-z]+:", url) or url.startswith("#") and not url[1:]:
            return url
        if url.startswith("#"):
            return f"#{chapter_id(doc)}--{url[1:]}"
        target, _, anchor = url.partition("#")
        rel = os.path.normpath(os.path.join(os.path.dirname(doc), target)).replace("\\", "/")
        if rel in self.in_book:
            return f"#{chapter_id(rel)}--{anchor}" if anchor else f"#{chapter_id(rel)}"
        if rel.startswith("../"):
            return REPO + rel[3:] + (f"#{anchor}" if anchor else "")
        return REPO + "docs/" + rel + (f"#{anchor}" if anchor else "")

    def render_doc(self, doc):
        text = read(os.path.join(DOCS, doc))
        # The book has its own contents: drop each doc's "## Contents" section.
        text = re.sub(r"^## Contents\n.*?(?=^## )", "", text, flags=re.S | re.M)
        self.renderer.start(doc)
        body = self.md(text)
        return body, list(self.renderer.headings)

    def build(self):
        info = json.loads(read(os.path.join(ROOT, "ratio-combinator", "info.json")))
        parts_html, toc = [], []
        current = None
        for part, doc, depth in self.chapters:
            if part != current:
                current = part
                pid = "part-" + chapter_id(part)
                # Roman numerals, so the book's parts don't clash with the tutorial's own "Part 1".
                n = ROMAN[len([p for p in toc if p[0] == "part"])]
                parts_html.append(f'<section class="part" id="{pid}"><p class="part-no">Part {n}</p><h1>{html.escape(part)}</h1></section>')
                toc.append(("part", f"Part {n}: {part}", pid))
            body, headings = self.render_doc(doc)
            parts_html.append(f'<article class="chapter">\n{body}</article>')
            for level, text, hid in headings:
                if level == 1 or level <= depth:
                    toc.append((f"h{level}", re.sub(r"<[^>]+>", "", text), hid))

        toc_html = ["<nav class=\"toc\"><h1>Contents</h1><ul>"]
        for kind, text, hid in toc:
            toc_html.append(f'<li class="toc-{kind}"><a href="#{hid}">{html.escape(html.unescape(text))}</a></li>')
        toc_html.append("</ul></nav>")

        ids =set(re.findall(r'id="([^"]+)"', "".join(parts_html)))
        for href in set(re.findall(r'href="#([^"]+)"', "".join(parts_html))):
            if href not in ids:
                self.problems.append(f"link to a missing anchor: #{href}")

        today = datetime.date.today().isoformat()
        return TEMPLATE.format(
            version=info["version"], date=today, css=CSS,
            toc="\n".join(toc_html), body="\n".join(parts_html),
        )


CSS = """
:root { --ink:#1d1f21; --muted:#5b6168; --rule:#d9dcdf; --code-bg:#f5f6f7; --accent:#b5651d; }
* { box-sizing: border-box; }
body { font: 16px/1.6 Georgia, "Times New Roman", serif; color: var(--ink); margin: 0; background: #fff; }
main { max-width: 860px; margin: 0 auto; padding: 0 28px 80px; }
h1, h2, h3, h4 { font-family: "Segoe UI", Helvetica, Arial, sans-serif; line-height: 1.25; }
h1 { font-size: 2em; margin: 1.2em 0 .5em; }
h2 { font-size: 1.45em; margin: 1.6em 0 .5em; border-bottom: 1px solid var(--rule); padding-bottom: .2em; }
h3 { font-size: 1.15em; margin: 1.4em 0 .4em; }
a { color: #1f5fa8; text-decoration: none; } a:hover { text-decoration: underline; }
img { max-width: 100%; height: auto; display: block; margin: 1em auto; border-radius: 4px; }
table { border-collapse: collapse; margin: 1em 0; font-size: .92em; width: 100%; }
th, td { border: 1px solid var(--rule); padding: .35em .6em; vertical-align: top; text-align: left; }
th { background: #f0f1f2; font-family: "Segoe UI", Helvetica, Arial, sans-serif; }
td img { margin: .3em auto; }
code { font: .88em/1.45 Consolas, "Cascadia Mono", monospace; background: var(--code-bg); padding: .1em .3em; border-radius: 3px; }
pre { background: var(--code-bg); border: 1px solid var(--rule); border-radius: 5px; padding: .8em 1em; overflow-x: auto; }
pre code { background: none; padding: 0; font-size: .85em; white-space: pre; }
blockquote { margin: 1em 0; padding: .2em 1em; border-left: 4px solid var(--accent); color: var(--muted); background: #fbf8f4; }
.r-comment { color: #6a737d; font-style: italic; } .r-string { color: #22863a; }
.r-signal { color: #b5651d; } .r-number { color: #005cc5; }
.r-kw { color: #a626a4; font-weight: bold; } .r-fn { color: #4078c0; }
.cover { min-height: 92vh; display: flex; flex-direction: column; justify-content: center; text-align: center; }
.cover h1 { font-size: 3.4em; margin: 0; letter-spacing: .02em; }
.cover .sub { font-size: 1.25em; color: var(--muted); margin: .6em 0 2.5em; }
.cover .meta { color: var(--muted); font-size: .95em; }
.toc ul { list-style: none; padding: 0; }
.toc li { margin: .15em 0; }
.toc .toc-part { font-family: "Segoe UI", Helvetica, Arial, sans-serif; font-weight: bold; margin-top: 1em; font-size: 1.08em; }
.toc .toc-h1 { padding-left: 1.2em; } .toc .toc-h2 { padding-left: 2.6em; font-size: .92em; }
.part { min-height: 40vh; display: flex; flex-direction: column; justify-content: center; border-top: 3px solid var(--accent); margin-top: 3em; }
.part h1 { font-size: 2.6em; margin: 0; } .part-no { color: var(--accent); font-family: "Segoe UI", Arial, sans-serif; letter-spacing: .15em; text-transform: uppercase; margin: 0; }
.chapter { margin-top: 3em; }
@media print {
  body { font-size: 11pt; } main { max-width: none; padding: 0; }
  .cover, .toc, .part, .chapter { break-before: page; }
  .part { min-height: 60vh; border-top: none; }
  pre, img, table, blockquote { break-inside: avoid; }
  h1, h2, h3 { break-after: avoid; }
  a { color: inherit; }
  pre code { white-space: pre-wrap; }
}
@page {
  margin: 18mm 16mm;
  @bottom-center { content: counter(page); font: 9pt "Segoe UI", Helvetica, Arial, sans-serif; color: #6a737d; }
}
@page :first { @bottom-center { content: none; } }
"""

TEMPLATE = """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>The Book of Ratio</title>
<style>{css}</style>
</head>
<body>
<main>
<section class="cover">
<h1>The Book of Ratio</h1>
<p class="sub">Programming the Ratio combinator and billboard<br>for Factorio 2.1 and Space Age</p>
<p class="meta">Ratio combinator {version} &middot; built {date}</p>
</section>
{toc}
{body}
</main>
</body>
</html>
"""


def main():
    book = Book()
    page = book.build()
    os.makedirs(DIST, exist_ok=True)
    out = os.path.join(DIST, "book-of-ratio.html")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(page)
    print(f"{out}: {len(book.chapters)} chapters, {len(page) // 1024} KB")
    for p in book.problems:
        print("  problem:", p)
    if "--pdf" in sys.argv:
        pdf = os.path.join(DIST, "book-of-ratio.pdf")
        subprocess.run([EDGE, "--headless=new", "--disable-gpu", "--no-pdf-header-footer",
                        f"--print-to-pdf={pdf}", "file:///" + out.replace("\\", "/")], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
        print(f"{pdf}: {os.path.getsize(pdf) // 1024} KB")
    return 1 if book.problems else 0


if __name__ == "__main__":
    sys.exit(main())
