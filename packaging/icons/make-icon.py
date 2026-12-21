#!/usr/bin/env python3
"""Draw a CrossBar icon: columns of rounded desktop tiles, one highlighted.

The defaults produce crossbar-pager.svg, the pager's icon:

    packaging/icons/make-icon.py > packaging/icons/crossbar-pager.svg

A layout is one entry per column, each the rows that column occupies, so
"1;0,1,2,3;1;1" is a bar on row 1 crossed by a four-row column. Rows may start
anywhere, so irregular layouts work: "0,1;0,1,2;1,2;1".

The tiles grow to fill the canvas (less the margin) and are centred in it.
"""

import argparse


def parse_layout(text):
    return [[int(r) for r in col.split(",")] for col in text.split(";")]


def draw(cols, current, ratio, gap, radius, margin, size, tile, tile_end, accent, accent_end):
    rows = [r for col in cols for r in col]
    first_row = min(rows)
    n_cols = len(cols)
    n_rows = max(rows) - first_row + 1
    room = size - 2 * margin

    w = (room - (n_cols - 1) * gap) / n_cols
    h = w * ratio
    if n_rows * h + (n_rows - 1) * gap > room:
        h = (room - (n_rows - 1) * gap) / n_rows
        w = h / ratio
    x0 = (size - (n_cols * w + (n_cols - 1) * gap)) / 2
    y0 = (size - (n_rows * h + (n_rows - 1) * gap)) / 2

    out = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size:g} {size:g}" width="{size:g}" height="{size:g}">',
        "<defs>",
        f'<linearGradient id="t" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{tile}"/><stop offset="1" stop-color="{tile_end}"/></linearGradient>',
        f'<linearGradient id="a" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{accent}"/><stop offset="1" stop-color="{accent_end}"/></linearGradient>',
        "</defs>",
    ]
    for c, col in enumerate(cols):
        for r in col:
            fill = "url(#a)" if (c, r) == current else "url(#t)"
            x = x0 + c * (w + gap)
            y = y0 + (r - first_row) * (h + gap)
            out.append(
                f'<rect x="{x:.2f}" y="{y:.2f}" width="{w:.2f}" height="{h:.2f}" rx="{radius:g}" fill="{fill}"/>'
            )
    out.append("</svg>")
    return "\n".join(out) + "\n"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--layout", default="1;0,1,2,3;1;1", help="columns separated by ';', rows by ','")
    p.add_argument("--current", default="1,1", help="highlighted tile as column,row (default 1,1)")
    p.add_argument("--ratio", type=float, default=0.8, help="tile height / width (default 0.8, 5:4)")
    p.add_argument("--gap", type=float, default=2.0, help="space between tiles")
    p.add_argument("--radius", type=float, default=1.6, help="tile corner radius")
    p.add_argument("--margin", type=float, default=2.0, help="space around the tiles")
    p.add_argument("--size", type=float, default=64, help="canvas size (square)")
    p.add_argument("--tile", default="#8f9ba7", help="tile colour, top of the gradient")
    p.add_argument("--tile-end", default="#6f7d8b", help="tile colour, bottom of the gradient")
    p.add_argument("--accent", default="#5cc2f2", help="highlighted tile, top of the gradient")
    p.add_argument("--accent-end", default="#2c9bd6", help="highlighted tile, bottom of the gradient")
    a = p.parse_args()

    current = tuple(int(v) for v in a.current.split(","))
    print(
        draw(parse_layout(a.layout), current, a.ratio, a.gap, a.radius, a.margin, a.size,
             a.tile, a.tile_end, a.accent, a.accent_end),
        end="",
    )


if __name__ == "__main__":
    main()
