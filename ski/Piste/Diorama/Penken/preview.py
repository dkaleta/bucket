# /// script
# requires-python = ">=3.11"
# dependencies = ["Pillow"]
# ///
"""Typeset the printable trail guide from the same calibrated mobile camera."""

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "Piste/MapAssets"
d = json.loads((ASSETS / "PenkenTrails.json").read_text())
art = json.loads((ASSETS / "PanoramaLines.json").read_text())
im = Image.open(HERE / "Penken-winter.jpg").convert("RGBA")
w, h = im.size
cam = art["camera"]
cx, cy, cz = cam["target"]
pitch = cam["pitch"]
scale = w / cam["width"]


def project(point):
    x, y, z = point
    return (
        (x - cx) * scale + w / 2,
        h / 2 - ((y - cy) * math.cos(pitch) - (z - cz) * math.sin(pitch)) * scale,
    )


def font(name, size):
    try:
        return ImageFont.truetype(name, size)
    except OSError:
        return ImageFont.load_default(size)


bold = font("Arial Bold.ttf", 24)
small = font("Arial.ttf", 21)
number = font("Arial Bold.ttf", 23)
title = font("Georgia Bold.ttf", 85)
eyebrow = font("Arial Bold.ttf", 20)
overlay = Image.new("RGBA", im.size)
draw = ImageDraw.Draw(overlay)
for y in range(300):
    draw.line((0, y, w, y), fill=(15, 34, 55, round(130 * (1 - y / 300) ** 1.8)))
im = Image.alpha_composite(im, overlay)
dr = ImageDraw.Draw(im)
dr.text((60, 47), "Z I L L E R T A L    /    P E N K E N", font=eyebrow, fill="white")
dr.text(
    (54, 67),
    "Mayrhofen",
    font=title,
    fill="white",
    stroke_width=1,
    stroke_fill=(70, 90, 110),
)
colors = {"easy": "#1279d7", "intermediate": "#c53531", "advanced": "#272c3a"}
occupied = []


def intersects(a, b, pad=8):
    return (
        a[0] < b[2] + pad
        and a[2] > b[0] - pad
        and a[1] < b[3] + pad
        and a[3] > b[1] - pad
    )


# Anchor the numbers to actual trail vertices. Schedule short branches first.
for r in sorted(d["runs"], key=lambda q: sum(len(a) for a in art["runs"][q["id"]])):
    chosen = None
    lines = sorted(art["runs"][r["id"]], key=len, reverse=True)
    for line in lines:
        for f in (0.50, 0.32, 0.68, 0.18, 0.80, 0.90, 0.11):
            x, y = project(line[int(f * (len(line) - 1))])
            box = (x - 24, y - 18, x + 24, y + 18)
            if all(not intersects(box, b, 14) for b in occupied):
                chosen = box
                break
        if chosen:
            break
    assert chosen, r
    occupied.append(chosen)
    x = (chosen[0] + chosen[2]) / 2
    y = (chosen[1] + chosen[3]) / 2
    dr.rounded_rectangle(
        chosen, radius=18, fill=colors[r["grade"]], outline="white", width=3
    )
    dr.text((x, y + 1), r["number"], font=number, fill="white", anchor="mm")
# Lift captions sit beside their cables, with tiny leaders where runs are dense.
offsets = {
    "Penkenbahn": (-110, 15),
    "Kombibahn": (-56, -55),
    "Penken Express": (-35, -80),
    "Lärchwald": (-25, 65),
    "Knorren": (145, -12),
    "Sun-Jet": (91, 55),
}
for l in d["lifts"]:
    line = art["lifts"][l["id"]]
    px, py = project(line[len(line) // 2])
    dx, dy = offsets[l["name"]]
    tw = dr.textlength(l["name"], font=bold) + 64
    best = None
    for ox, oy in [
        (0, 0),
        (0, -34),
        (0, 39),
        (-42, 0),
        (48, 0),
        (0, -76),
        (0, 80),
        (-75, 50),
        (80, 64),
        (0, -119),
        (105, -58),
    ]:
        x = max(tw / 2 + 12, min(w - tw / 2 - 12, px + dx + ox))
        y = py + dy + oy
        box = (x - tw / 2, y - 22, x + tw / 2, y + 22)
        if all(not intersects(box, b) for b in occupied):
            best = box
            break
    assert best, l
    box = best
    occupied.append(box)
    x = (box[0] + box[2]) / 2
    y = (box[1] + box[3]) / 2
    ex = max(box[0] + 12, min(box[2] - 12, px))
    ey = max(box[1], min(box[3], py))
    dr.line((px, py, ex, ey), fill="#fbfcfd", width=5)
    dr.line((px, py, ex, ey), fill="#3d4957", width=2)
    dr.ellipse((px - 3, py - 3, px + 3, py + 3), fill="#26394b")
    dr.rounded_rectangle(box, radius=14, fill="#233447", outline="#eeeeed", width=2)
    ix = box[0] + 22
    dr.line((ix - 8, y - 8, ix + 9, y - 13), fill="white", width=2)
    dr.line((ix, y - 10, ix, y - 3), fill="white", width=2)
    if l["kind"] != "chair_lift":
        dr.rounded_rectangle(
            (ix - 7, y - 3, ix + 8, y + 8), radius=3, outline="white", width=2
        )
        dr.line((ix, y - 3, ix, y + 4), fill="white", width=1)
    else:
        dr.line((ix - 7, y - 3, ix - 5, y + 6, ix + 9, y + 6), fill="white", width=2)
    dr.text((box[0] + 44, y + 1), l["name"], font=bold, fill="white", anchor="lm")
# Draw operating carriers in the still from the same cables as the live marker layer.
for l in d["lifts"]:
    line = art["lifts"][l["id"]]
    for frac in (0.15, 0.38, 0.66, 0.84):
        pt = line[int(frac * (len(line) - 1))]
        x, y = project(pt)
        if any(intersects((x - 9, y - 5, x + 9, y + 16), b, 1) for b in occupied):
            continue
        dr.line((x, y, x + 1, y + 6), fill="#414349", width=2)
        if l["kind"] != "chair_lift":
            dr.rounded_rectangle(
                (x - 6, y + 5, x + 7, y + 15),
                radius=3,
                fill="#bc3a28",
                outline="#622622",
            )
            dr.rounded_rectangle(
                (x - 5, y + 6, x + 6, y + 11), radius=2, fill="#344854"
            )
        else:
            dr.line(
                (x - 4, y + 5, x - 4, y + 11, x + 7, y + 11), fill="#313c44", width=3
            )
bw, bh = 395, 125
bx, by = w - bw - 36, h - bh - 49
dr.rounded_rectangle(
    (bx, by, bx + bw, by + bh), radius=23, fill="#f6f7f3", outline="#c3c7cb", width=2
)
dr.text((bx + 21, by + 16), "Piste difficulty", font=bold, fill="#1f3443")
for j, (label, color) in enumerate(
    zip(["Easy", "Intermediate", "Difficult"], colors.values())
):
    x = bx + [23, 116, 282][j]
    y = by + 67
    dr.ellipse((x, y - 6, x + 12, y + 6), fill=color)
    dr.text(
        (x + 18, y + 1), label, font=font("Arial.ttf", 18), fill="#233649", anchor="lm"
    )
dr.text(
    (bx + 22, by + 96),
    "Selected pistes  ·  Illustrated scale",
    font=font("Arial.ttf", 17),
    fill="#4f5e68",
)
dr.text(
    (33, h - 23),
    "Geometry © OpenStreetMap contributors  ·  Modified elevation data © Land Tirol, CC BY 4.0",
    font=font("Arial.ttf", 15),
    fill="#243744",
    stroke_width=2,
    stroke_fill="#eef1f4",
)
im.convert("RGB").save(HERE / "Mayrhofen-piste-map.jpg", quality=95)
