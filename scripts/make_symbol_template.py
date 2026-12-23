#!/usr/bin/env python3
"""Turn the BUAA emblem SVG into an SF Symbols Template v.7.0 template.

Usage: make_symbol_template.py <emblem.svg> <out.svg> <symbol-name>
The emblem SVG is expected to use M/m/c/l/z paths under a
translate(0,H) scale(0.1,-0.1) group (the export from Resources/BUAALogo.svg).
"""
import re
import sys

if len(sys.argv) < 4:
    sys.exit("usage: make_symbol_template.py <emblem.svg> <out.svg> <symbol-name>")

emblem_path, out_path, symbol_name = sys.argv[1:4]
svg = open(emblem_path, encoding="utf-8").read()

view = re.search(r'viewBox="0 0 ([\d.]+) ([\d.]+)"', svg)
if not view:
    sys.exit("emblem svg has no viewBox")
src_h = float(view.group(2))

TOKEN = re.compile(r"[A-Za-z]|-?\d*\.?\d+(?:[eE][-+]?\d+)?")
NUMERIC = re.compile(r"^-?\d*\.?\d+(?:[eE][-+]?\d+)?$")


def parse_path(d):
    tokens = TOKEN.findall(d)
    i = 0
    cmd = None
    x = y = 0.0
    start_x = start_y = 0.0
    out = []  # (command, [points]) in emblem SVG user space

    def nums(n):
        nonlocal i
        vals = []
        for _ in range(n):
            if i >= len(tokens) or not NUMERIC.match(tokens[i]):
                raise ValueError(f"expected number near token {i} in {d[:60]}")
            vals.append(float(tokens[i]))
            i += 1
        return vals

    while i < len(tokens):
        if tokens[i].isalpha():
            cmd = tokens[i]
            i += 1
            if cmd in ("z", "Z"):
                out.append(("Z", []))
                x, y = start_x, start_y
                continue
        if cmd not in ("M", "m", "C", "c", "L", "l"):
            raise ValueError(f"unsupported path command {cmd}")
        rel = cmd.islower()
        upper = cmd.upper()
        if upper == "M":
            nx, ny = nums(2)
            x, y = (x + nx, y + ny) if rel else (nx, ny)
            start_x, start_y = x, y
            out.append(("M", [x, y]))
            cmd = "l" if rel else "L"
        elif upper == "L":
            nx, ny = nums(2)
            x, y = (x + nx, y + ny) if rel else (nx, ny)
            out.append(("L", [x, y]))
        elif upper == "C":
            x1, y1, x2, y2, nx, ny = nums(6)
            if rel:
                x1 += x; y1 += y; x2 += x; y2 += y; nx += x; ny += y
            out.append(("C", [x1, y1, x2, y2, nx, ny]))
            x, y = nx, ny
    return out


# Final coordinates inside the 558-unit emblem viewBox (y-down).
def to_view(px, py, shrink=None):
    vx, vy = px * 0.1, src_h - py * 0.1
    if shrink is not None:
        vx = 279.0 + (vx - 279.0) * shrink
        vy = 279.0 + (vy - 279.0) * shrink
    return (vx, vy)


CAP_HEIGHT = 70.459
SIDE_BEARING = 9.766
BASELINE = 696.0
LEFT = 505.702
RIGHT = 2877.35
TOP = 625.541
GUIDE_LEFT = 263.0
GUIDE_RIGHT = 3036.0
MARGIN_TOP = 600.785
MARGIN_BOTTOM = 720.121

scale = CAP_HEIGHT / src_h
tx = LEFT + SIDE_BEARING
ty = TOP


def fmt(v):
    return f"{v:.3f}".rstrip("0").rstrip(".")


# The emblem's outer ring is path 0 (two contours). Shrinking its inner contour
# makes the outer border bold enough to stay visible at Finder's ~14 px sidebar size.
OUTER_RING_SHRINK = 0.86


def glyph_path_data(column_x):
    tx = column_x + SIDE_BEARING
    parts = []
    for path_index, d in enumerate(re.findall(r'<path[^>]*\sd="([^"]+)"', svg)):
        cmds = parse_path(d)
        subpaths = []
        current = []
        for cmd, pts in cmds:
            if cmd == "M" and current:
                subpaths.append(current)
                current = []
            current.append((cmd, pts))
        if current:
            subpaths.append(current)
        for sub_index, sub in enumerate(subpaths):
            shrink = OUTER_RING_SHRINK if path_index == 0 and sub_index == 1 else None
            for cmd, pts in sub:
                if cmd == "Z":
                    parts.append("Z")
                    continue
                coords = []
                for j in range(0, len(pts), 2):
                    vx, vy = to_view(pts[j], pts[j + 1], shrink=shrink)
                    coords.append(fmt(tx + vx * scale))
                    coords.append(fmt(ty + vy * scale))
                parts.append(cmd + " ".join(coords))
    return " ".join(parts)


advance = CAP_HEIGHT + 2 * SIDE_BEARING
guides = []
for size, y in (("S", 696.0), ("M", 1126.0), ("L", 1556.0)):
    guides.append(f'  <line id="Baseline-{size}" style="fill:none;stroke:#00AEEF;stroke-width:0.5;" x1="{fmt(GUIDE_LEFT)}" y1="{fmt(y)}" x2="{fmt(GUIDE_RIGHT)}" y2="{fmt(y)}"/>')
for size, y in (("S", 625.541), ("M", 1055.54), ("L", 1485.54)):
    guides.append(f'  <line id="Capline-{size}" style="fill:none;stroke:#00AEEF;stroke-width:0.5;" x1="{fmt(GUIDE_LEFT)}" y1="{fmt(y)}" x2="{fmt(GUIDE_RIGHT)}" y2="{fmt(y)}"/>')
for weight, x in (("Ultralight", 505.702), ("Regular", 1394.79), ("Black", 2877.35)):
    right = x + advance
    guides.append(f'  <line id="left-margin-{weight}-S" style="fill:none;stroke:#00AEEF;stroke-width:0.5;" x1="{fmt(x)}" y1="{fmt(MARGIN_TOP)}" x2="{fmt(x)}" y2="{fmt(MARGIN_BOTTOM)}"/>')
    guides.append(f'  <line id="right-margin-{weight}-S" style="fill:none;stroke:#00AEEF;stroke-width:0.5;" x1="{fmt(right)}" y1="{fmt(MARGIN_TOP)}" x2="{fmt(right)}" y2="{fmt(MARGIN_BOTTOM)}"/>')

glyphs = []
for weight, x in (("Ultralight", LEFT), ("Regular", 1394.79), ("Black", RIGHT)):
    glyphs.append(f'    <g id="{weight}-S"><path d="{glyph_path_data(x)}"/></g>')

template = f'''<?xml version="1.0" encoding="UTF-8"?>
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 3300 2200">
 <g id="Notes">
  <text id="template-version" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;" transform="matrix(1 0 0 1 3036 1933)"><tspan x="0" y="0">Template v.7.0</tspan></text>
  <text id="descriptive-name" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;" transform="matrix(1 0 0 1 3036 1969)"><tspan x="0" y="0">{symbol_name}</tspan></text>
 </g>
 <g id="Guides">
{chr(10).join(guides)}
 </g>
 <g id="Symbols">
{chr(10).join(glyphs)}
 </g>
</svg>
'''
open(out_path, "w", encoding="utf-8").write(template)
print(f"wrote {out_path}")
