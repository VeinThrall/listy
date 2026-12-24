#!/usr/bin/env python3
"""Makes Support/Guide.html, the guide inside the app (Help > Listy Guide), from docs/GUIDE.md.

Run it after changing the guide: a test fails if the two don't match.
It reads the little Markdown the guide uses: headings, paragraphs, lists, tables, bold, code and links.
"""
import hashlib
import html
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "docs/GUIDE.md"
MADE = ROOT / "Support/Guide.html"

STYLE = """
:root { color-scheme: light dark; --page: #f7f6f3; --ink: #1d1d1f; --soft: #6b6b70; --line: rgba(0,0,0,.12); --code: rgba(0,0,0,.055); --link: #00603a; }
@media (prefers-color-scheme: dark) { :root { --page: #1c1c1e; --ink: #f2f2f4; --soft: #a5a5ab; --line: rgba(255,255,255,.16); --code: rgba(255,255,255,.09); --link: #6fd3a0; } }
* { box-sizing: border-box; }
body { margin: 0; background: var(--page); color: var(--ink); font: 16px/1.6 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; }
main { max-width: 720px; margin: 0 auto; padding: 48px 24px 96px; }
h1 { font-size: 32px; line-height: 1.2; margin: 0 0 8px; }
h2 { font-size: 22px; line-height: 1.3; margin: 48px 0 8px; padding-top: 24px; border-top: 1px solid var(--line); }
h3 { font-size: 17px; margin: 28px 0 4px; }
p, ul, ol, .table { margin: 0 0 14px; }
ul, ol { padding-left: 22px; }
li { margin: 4px 0; }
a { color: var(--link); }
code { font: 0.88em ui-monospace, Menlo, monospace; background: var(--code); padding: 1px 5px; border-radius: 5px; overflow-wrap: anywhere; }
.table { overflow-x: auto; }
table { border-collapse: collapse; width: 100%; }
th, td { text-align: left; vertical-align: top; padding: 8px 16px 8px 0; border-bottom: 1px solid var(--line); }
th { color: var(--soft); font-size: 13px; font-weight: 600; }
"""


def words(text: str) -> str:
    """One line of Markdown, as HTML. Code comes first, so nothing in it is read as anything else."""
    out = []
    for i, part in enumerate(text.split("`")):
        if i % 2:
            out.append("<code>" + html.escape(part) + "</code>")
            continue
        part = re.sub(r"<(https://[^>\s]+)>", r"[\1](\1)", part)
        part = html.escape(part, quote=False)
        part = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", part)
        part = re.sub(r"\[([^\]]+)\]\((#[a-z0-9-]+|https://[^)\s]+)\)", r'<a href="\2">\1</a>', part)
        out.append(part)
    return "".join(out)


def anchor(title: str) -> str:
    """The same name for a heading's link as GitHub gives it."""
    return re.sub(r"[^a-z0-9 -]", "", title.lower()).replace(" ", "-")


def cells(line: str) -> list:
    return [words(c.strip()) for c in line.strip().strip("|").split("|")]


def body(text: str) -> str:
    out, lines, i = [], text.splitlines(), 0
    while i < len(lines):
        line = lines[i]
        if not line.strip():
            i += 1
        elif m := re.match(r"(#{1,3}) (.+)", line):
            level, title = len(m[1]), m[2]
            out.append(f'<h{level} id="{anchor(title)}">{words(title)}</h{level}>')
            i += 1
        elif line.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append(lines[i])
                i += 1
            head = "".join(f'<th scope="col">{c}</th>' for c in cells(rows[0]))
            rest = "".join("<tr>" + "".join(f"<td>{c}</td>" for c in cells(r)) + "</tr>\n" for r in rows[2:])
            out.append(f'<div class="table"><table><thead><tr>{head}</tr></thead>\n<tbody>\n{rest}</tbody></table></div>')
        elif re.match(r"(- |\d+\. )", line):
            kind = "ul" if line.startswith("- ") else "ol"
            items = []
            while i < len(lines) and (m := re.match(r"(?:- |\d+\. )(.+)", lines[i])):
                items.append(f"<li>{words(m[1])}</li>")
                i += 1
            out.append(f"<{kind}>\n" + "\n".join(items) + f"\n</{kind}>")
        else:
            para = []
            while i < len(lines) and lines[i].strip() and not re.match(r"(#|\||- |\d+\. )", lines[i]):
                para.append(lines[i].strip())
                i += 1
            out.append(f"<p>{words(' '.join(para))}</p>")
    return "\n".join(out)


def page(source: bytes) -> str:
    made_from = hashlib.sha256(source).hexdigest()
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<!-- Made by scripts/make-guide.py from docs/GUIDE.md {made_from} -->
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
<meta name="viewport" content="width=device-width">
<title>The Listy guide</title>
<style>{STYLE}</style>
</head>
<body>
<main>
{body(source.decode("utf-8"))}
</main>
</body>
</html>
"""


if __name__ == "__main__":
    MADE.write_text(page(SOURCE.read_bytes()), encoding="utf-8")
    print("Made", MADE.relative_to(ROOT))
