#!/usr/bin/env python3
"""Builds index.html, one page showing every mockup in project/, so they open without a network.

Run it again after changing anything in project/.
"""
import html
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent
PROJECT = ROOT / "project"


def markup_of(source):
    """The drawing itself: what sits inside <x-dc>, without the viewer's <helmet> block."""
    found = re.search(r"<x-dc>(.*)</x-dc>", source, re.S)
    if found is None:
        raise ValueError("no <x-dc> block")
    return re.sub(r"<helmet>.*?</helmet>", "", found.group(1), flags=re.S)


def frame(name, board):
    document = '<!doctype html><meta charset="utf-8"><style>body{margin:0}</style>' + markup_of(
        (PROJECT / name).read_text(encoding="utf-8"))
    title = html.escape(board.get("title", name))
    return (f'<figure><figcaption>{title}</figcaption>'
            f'<iframe title="{title}" width="{board["w"]}" height="{board["h"]}" '
            f'srcdoc="{html.escape(document)}"></iframe></figure>')


def section(page, canvas):
    names = [name for name in canvas["order"] if canvas["boards"][name].get("page") == page["id"]]
    frames = "".join(frame(name, canvas["boards"][name]) for name in names)
    return f'<h2 id="{page["id"]}">{html.escape(page["name"])}</h2><div class="boards">{frames}</div>'


def main():
    canvas = json.loads((PROJECT / "canvas.json").read_text(encoding="utf-8"))
    links = " · ".join(f'<a href="#{page["id"]}">{html.escape(page["name"])}</a>' for page in canvas["pages"])
    sections = "".join(section(page, canvas) for page in canvas["pages"])
    document = f"""<!doctype html>
<html lang="th">
<meta charset="utf-8">
<title>{html.escape(canvas["title"])}</title>
<style>
body {{ margin: 24px; background: #8a8a8f; color: #fff; font: 13px -apple-system, Thonburi, sans-serif }}
a {{ color: #fff }}
.boards {{ display: flex; flex-wrap: wrap; gap: 32px; align-items: flex-start }}
figure {{ margin: 0 }}
figcaption {{ margin-bottom: 6px }}
iframe {{ display: block; border: 0 }}
</style>
<h1>{html.escape(canvas["title"])}</h1>
<p>{links}</p>
{sections}
</html>
"""
    (ROOT / "index.html").write_text(document, encoding="utf-8")
    print("Wrote", ROOT / "index.html")


if __name__ == "__main__":
    main()
