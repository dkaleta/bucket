"""Editable, metre-scale miniatures for the alpine winter diorama."""

import itertools
import math
import random

import bpy
from mathutils import Vector, noise

TAU = math.tau


def finish(
    name, light, dark=None, scale=2, relief=0.025, metal=0, rough=0.62, grain=(1, 1, 1)
):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*light, 1)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    link = mat.node_tree.links.new
    shader = nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = mat.diffuse_color
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    if dark:
        coord = nodes.new("ShaderNodeTexCoord")
        stretch = nodes.new("ShaderNodeVectorMath")
        stretch.operation = "MULTIPLY"
        stretch.inputs[1].default_value = grain
        link(coord.outputs["Object"], stretch.inputs[0])
        tex = nodes.new("ShaderNodeTexNoise")
        tex.inputs["Scale"].default_value = scale
        tex.inputs["Detail"].default_value = 3.5
        link(stretch.outputs[0], tex.inputs["Vector"])
        ramp = nodes.new("ShaderNodeValToRGB")
        for el, pos, col in zip(ramp.color_ramp.elements, (0.22, 0.78), (dark, light)):
            el.position = pos
            el.color = (*col, 1)
        link(tex.outputs["Fac"], ramp.inputs[0])
        link(ramp.outputs[0], shader.inputs["Base Color"])
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = 0.22
        bump.inputs["Distance"].default_value = relief
        link(tex.outputs["Fac"], bump.inputs["Height"])
        link(bump.outputs[0], shader.inputs["Normal"])
    return mat


def palette():
    p = {}
    p["snow"] = finish(
        "Wind-packed snow", (0.96, 0.98, 1), (0.79, 0.85, 0.96), 4, 0.055, rough=0.83
    )
    p["plaster"] = finish(
        "Limewashed stucco", (0.9, 0.82, 0.65), (0.66, 0.60, 0.50), 4, 0.04
    )
    p["stone"] = finish(
        "Gneiss masonry",
        (0.45, 0.44, 0.41),
        (0.18, 0.18, 0.19),
        1.4,
        0.15,
        grain=(1, 1, 2.1),
    )
    p["timber"] = finish(
        "Honey larch",
        (0.35, 0.168, 0.070),
        (0.12, 0.046, 0.019),
        2.8,
        0.026,
        grain=(0.25, 4, 3),
    )
    p["boards"] = finish(
        "Weathered spruce",
        (0.32, 0.153, 0.065),
        (0.105, 0.047, 0.024),
        3,
        0.025,
        grain=(0.35, 2.8, 3.4),
    )
    p["oak"] = finish(
        "Window joinery", (0.46, 0.255, 0.102), (0.25, 0.104, 0.033), 2.3, 0.023
    )
    p["slate"] = finish(
        "Graphite slate",
        (0.15, 0.17, 0.185),
        (0.051, 0.061, 0.083),
        4,
        0.036,
        metal=0.2,
    )
    p["metal"] = finish(
        "Brushed zinc",
        (0.42, 0.45, 0.47),
        (0.24, 0.27, 0.29),
        2,
        0.017,
        metal=0.55,
        rough=0.38,
    )
    p["glass"] = finish("Alpine glass", (0.085, 0.17, 0.21), metal=0.38, rough=0.18)
    p["lit"] = finish("Lamplit glass", (0.84, 0.52, 0.21), metal=0.1, rough=0.31)
    p["green"] = finish(
        "Fir needles", (0.055, 0.119, 0.083), (0.015, 0.044, 0.031), 3, 0.014
    )
    p["tip"] = finish(
        "Silver fir tips", (0.13, 0.22, 0.16), (0.035, 0.089, 0.056), 3, 0.02
    )
    p["red"] = finish("Vermilion enamel", (0.62, 0.061, 0.025), metal=0.28, rough=0.27)
    p["cliff"] = finish(
        "Fractured alpine rock",
        (0.56, 0.53, 0.48),
        (0.17, 0.175, 0.19),
        0.72,
        0.36,
        grain=(1, 1, 1.7),
    )
    p["road"] = finish(
        "Ploughed village lane", (0.49, 0.51, 0.52), (0.32, 0.34, 0.35), 1.7, 0.045
    )
    p["marker"] = finish("Piste vermilion", (0.95, 0.12, 0.028), rough=0.5)
    return p


class Geometry:
    """One collection of editable meshes grouped by finish."""

    def __init__(self, name, p):
        self.col = bpy.data.collections.new(name)
        self.p = p
        self.parts = {}

    def surface(self, key, verts, faces, smooth=False):
        v, f, sh = self.parts.setdefault(key, ([], [], []))
        offset = len(v)
        v.extend(tuple(pt) for pt in verts)
        f.extend(tuple(offset + i for i in face) for face in faces)
        sh.extend([smooth] * len(faces))

    def loft(self, key, rows, smooth=False, cap=True):
        n = len(rows[0])
        faces = [
            (j * n + i, j * n + (i + 1) % n, (j + 1) * n + (i + 1) % n, (j + 1) * n + i)
            for j in range(len(rows) - 1)
            for i in range(n)
        ]
        if cap:
            faces.extend(
                [
                    tuple(reversed(range(n))),
                    tuple(range((len(rows) - 1) * n, len(rows) * n)),
                ]
            )
        self.surface(key, [pt for r in rows for pt in r], faces, smooth)

    def box(self, k, center, dims):
        x, y, z = center
        a, b, h = (s / 2 for s in dims)
        self.loft(
            k,
            [
                [
                    (x - a, y - b, kz),
                    (x + a, y - b, kz),
                    (x + a, y + b, kz),
                    (x - a, y + b, kz),
                ]
                for kz in (z - h, z + h)
            ],
        )

    def round(self, k, x, y, sections, n=16, smooth=True):
        self.loft(
            k,
            [
                [
                    (x + a * math.cos(i * TAU / n), y + b * math.sin(i * TAU / n), z)
                    for i in range(n)
                ]
                for z, a, b in sections
            ],
            smooth,
        )

    def rod(self, k, p, q, r, n=8):
        p, q = Vector(p), Vector(q)
        d = (q - p).normalized()
        a = (
            d.cross(
                Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))
            ).normalized()
            * r
        )
        b = d.cross(a)
        self.loft(
            k,
            [
                [
                    s + a * math.cos(i * TAU / n) + b * math.sin(i * TAU / n)
                    for i in range(n)
                ]
                for s in (p, q)
            ],
            True,
        )

    def finish(self):
        for key, (vs, fs, sh) in self.parts.items():
            m = bpy.data.meshes.new(key)
            m.from_pydata(vs, [], fs)
            m.polygons.foreach_set("use_smooth", sh)
            m.materials.append(self.p[key])
            m.update()
            ob = bpy.data.objects.new(self.col.name + " · " + key, m)
            self.col.objects.link(ob)
        return self.col


def snowy_roof(g, x, y, w, d, eave, rise):
    """Timber gable with a continuous lumpy snow skin and softly rounded eaves."""
    a, b = w / 2, d / 2
    for yy in (y - b, y + b):
        g.surface(
            "boards",
            [(x - a, yy, eave), (x + a, yy, eave), (x, yy, eave + rise)],
            [(0, 1, 2)],
        )
    e = 0.60
    a += e
    b += e
    nx, ny = 24, 16
    cloth = []
    for j in range(ny + 1):
        yy = y - b + 2 * b * j / ny
        for i in range(nx + 1):
            xx = x - a + 2 * a * i / nx
            line = eave - 0.16 + rise * (1 - abs(xx - x) / a)
            drift = 0.12 * noise.noise_vector(Vector((xx * 0.52, yy * 0.52, 3.1))).x
            z = line + 0.40 + drift + 0.06 * math.sin(yy * 0.85 + xx * 0.55)
            cloth.append((xx, yy, z))
    faces = [
        (
            j * (nx + 1) + i,
            j * (nx + 1) + i + 1,
            (j + 1) * (nx + 1) + i + 1,
            (j + 1) * (nx + 1) + i,
        )
        for j in range(ny)
        for i in range(nx)
    ]
    g.surface("snow", cloth, faces, True)
    perimeter = [
        *range(nx + 1),
        *(j * (nx + 1) + nx for j in range(1, ny + 1)),
        *(ny * (nx + 1) + i for i in range(nx - 1, -1, -1)),
        *(j * (nx + 1) for j in range(ny - 1, 0, -1)),
    ]
    top = [cloth[i] for i in perimeter]
    bottom = [(xx, yy, eave - 0.18 + rise * (1 - abs(xx - x) / a)) for xx, yy, z in top]
    middle = [
        (x + (xx - x) * 1.009, y + (yy - y) * 1.009, z + 0.11) for xx, yy, z in bottom
    ]
    g.loft("snow", [bottom, middle, top], True, False)
    g.loft(
        "boards", [[(xx, yy, z - 0.20) for xx, yy, z in bottom], bottom], False, False
    )


def window(g, x, y, z, w=0.85, h=1.12, lit=False, side=False):
    def piece(k, dx, dz, ww, hh, depth, out):
        pos = (x + out, y + dx, z + dz) if side else (x + dx, y - out, z + dz)
        g.box(k, pos, (depth, ww, hh) if side else (ww, depth, hh))

    piece("oak", 0, 0, w + 0.19, h + 0.16, 0.15, 0.06)
    piece("lit" if lit else "glass", 0, 0, w, h, 0.10, 0.16)
    piece("oak", 0, 0, 0.065, h, 0.075, 0.22)
    piece("oak", 0, 0.02, w, 0.067, 0.075, 0.22)
    piece("snow", 0, -h / 2 - 0.06, w + 0.30, 0.105, 0.34, 0.10)


def rail(g, x, y, w, z, height=0.80):
    for pos in (z + 0.15, z + height):
        g.box("timber", (x, y, pos), (w, 0.14, 0.13))
    for j in range(max(2, round(w / 0.37))):
        xx = x - w / 2 + 0.16 + j * (w - 0.32) / max(1, round(w / 0.37) - 1)
        g.box("oak", (xx, y, z + height / 2), (0.13, 0.10, height - 0.12))


def chalet(p, name, w, d, storeys, seed):
    r = random.Random(seed)
    g = Geometry(name, p)
    h = 2.15
    g.box("stone", (0, 0, -0.48), (w + 0.35, d + 0.33, 1.65))
    g.box("plaster", (0, 0, h / 2), (w, d, h))
    for k in range(1, storeys):
        g.box(
            "plaster" if (seed % 3 == 1 and k == 1) else "timber",
            (0, 0, (k + 0.5) * h),
            (w + 0.16, d + 0.1, h),
        )
        for j in range(1, 8) if not (seed % 3 == 1 and k == 1) else ():
            g.box("boards", (0, -d / 2 - 0.054, k * h + j * h / 8), (w, 0.055, 0.036))
    front = -d / 2
    for k in range(storeys):
        for i in range(4):
            xx = (i - 1.5) * w / 4.7
            if k == 0 and i == 2:
                g.box("oak", (xx, front - 0.10, 1.0), (1.04, 0.22, 2.0))
                g.box("glass", (xx, front - 0.225, 1.4), (0.73, 0.04, 0.72))
            else:
                window(g, xx, front, k * h + 1.17, lit=r.random() < 0.22)
        for yy in (-d * 0.31, 0, d * 0.31):
            window(
                g, w / 2 + 0.07, yy, k * h + 1.17, 0.80, 1.00, r.random() < 0.20, True
            )
            # Back and west windows keep the buildings readable from the reverse side.
            g.box("oak", (-(w / 2 + 0.085), yy, k * h + 1.17), (0.14, 1.04, 1.16))
            g.box("glass", (-(w / 2 + 0.17), yy, k * h + 1.17), (0.07, 0.84, 0.99))
            g.box("oak", (-(w / 2 + 0.21), yy, k * h + 1.17), (0.07, 0.058, 1.0))
        for xx in (-w * 0.31, 0, w * 0.31):
            g.box("oak", (xx, d / 2 + 0.08, k * h + 1.17), (1.05, 0.14, 1.16))
            g.box("glass", (xx, d / 2 + 0.17, k * h + 1.17), (0.84, 0.07, 0.99))
            g.box("oak", (xx, d / 2 + 0.21, k * h + 1.17), (0.06, 0.06, 1.0))
        if k:
            g.box("boards", (0, front - 0.56, k * h + 0.02), (w + 0.65, 1.22, 0.22))
            rail(g, 0, front - 1.10, w + 0.5, k * h + 0.13)
            for sx in (-1, 1):
                g.box(
                    "oak",
                    (sx * (w / 2 + 0.19), front - 0.60, k * h + 0.54),
                    (0.13, 0.97, 0.14),
                )
            for xx in (-w * 0.38, 0, w * 0.38):
                g.rod(
                    "boards",
                    (xx, front - 0.1, k * h - 0.65),
                    (xx, front - 0.98, k * h - 0.05),
                    0.105,
                    4,
                )
    eave = storeys * h
    snowy_roof(g, 0, 0, w, d, eave, w * 0.24)
    for xx in (-w * 0.27, 0, w * 0.27):
        window(g, xx, front - 0.06, eave + 0.50, 0.56, 0.55)
    if seed % 3 != 1:
        # A front cross-gable above the balcony breaks the long roofline.
        xx = -w * 0.25 if seed % 2 else w * 0.25
        g.box("timber", (xx, front + 0.19, eave + 0.56), (2.1, 2.4, 1.18))
        snowy_roof(g, xx, front + 0.18, 2.1, 2.3, eave + 1.05, 0.75)
        window(g, xx, front - 1.02, eave + 0.68, 0.71, 0.68)
    for i in range(9):
        xx = (i - 4) * w / 9
        roof_z = eave + w * 0.24 * (1 - abs(xx) / (w / 2 + 0.6))
        g.box("timber", (xx, front - 0.39, roof_z - 0.30), (0.13, 0.8, 0.19))
    xx, yy = w * 0.25, d * 0.18
    zz = eave + w * 0.24 * 0.5
    g.box("stone", (xx, yy, zz + 0.74), (0.65, 0.74, 1.95))
    g.box("slate", (xx, yy, zz + 1.77), (0.90, 0.94, 0.16))
    g.box("snow", (xx, yy, zz + 1.89), (0.88, 0.94, 0.13))
    return g


def chapel(p):
    g = Geometry("Village chapel", p)
    g.box("stone", (0, 0, -0.22), (5.85, 8.3, 1.2))
    g.box("plaster", (0, 0, 2.75), (5.6, 8.0, 5.10))
    snowy_roof(g, 0, 0, 5.6, 8, 5.3, 2.9)
    g.surface(
        "plaster",
        [(-2.78, -4.025, 5.29), (2.78, -4.025, 5.29), (0, -4.025, 8.12)],
        [(0, 1, 2)],
    )
    # Arched timber door and round tracery in the front gable.
    for y, r, k in [(-4.10, 1.00, "stone"), (-4.17, 0.80, "oak")]:
        arc = [(r, y, 0.35), (-r, y, 0.35)] + [
            (r * math.cos(a * math.pi / 20), y, 2.05 + r * math.sin(a * math.pi / 20))
            for a in range(20, -1, -1)
        ]
        g.surface(k, arc, [tuple(range(len(arc)))])
    for dx in (-0.5, -0.25, 0, 0.25, 0.5):
        g.rod(
            "boards",
            (dx, -4.19, 0.4),
            (dx, -4.19, 2.02 + math.sqrt(0.8**2 - dx * dx)),
            0.022,
        )
    for k, r, y in [("stone", 0.70, -4.07), ("glass", 0.55, -4.15)]:
        pts = [
            (r * math.cos(i * TAU / 32), y, 5.83 + r * math.sin(i * TAU / 32))
            for i in range(32)
        ]
        g.surface(k, pts, [tuple(range(32))])
    for i in range(8):
        a = i * TAU / 8
        g.rod(
            "oak",
            (0, -4.17, 5.83),
            (0.54 * math.cos(a), -4.17, 5.83 + 0.54 * math.sin(a)),
            0.029,
        )
    for y in (-2, 0, 2):
        window(g, 2.82, y, 3.0, 0.55, 1.75, True, True)
    for j in range(3):
        g.box("stone", (0, -4.26 - 0.27 * j, 0.30 - 0.14 * j), (2.6, 0.65, 0.35))
    y = 1.45
    g.box("plaster", (0, y, 7.78), (2.08, 2.08, 4.55))
    for dx in (-0.38, 0.38):
        window(g, dx, y - 1.05, 9.26, 0.41, 0.96)
    g.round(
        "slate",
        0,
        y,
        [
            (9.92, 1.70, 1.70),
            (10.3, 1.47, 1.47),
            (11.4, 1.00, 1.00),
            (13.5, 0.46, 0.46),
            (14.65, 0.055, 0.055),
        ],
        8,
        False,
    )
    for i in range(8):
        a = i * TAU / 8
        g.rod(
            "metal",
            (1.45 * math.cos(a), y + 1.45 * math.sin(a), 10.28),
            (0.08 * math.cos(a), y + 0.08 * math.sin(a), 14.6),
            0.035,
        )
    g.rod("oak", (0, y, 14.6), (0, y, 16.2), 0.075)
    g.rod("oak", (-0.43, y, 15.73), (0.43, y, 15.73), 0.067)
    return g.finish()


def dome(g, x, y, z, r):
    g.round(
        "plaster",
        x,
        y,
        [(z, r * 0.93, r * 0.93), (z + r * 0.26, r * 0.93, r * 0.93)],
        32,
    )
    base = z + r * 0.26
    g.round(
        "metal",
        x,
        y,
        [(base - 0.12, r * 1.05, r * 1.05), (base + 0.14, r * 1.05, r * 1.05)],
        40,
    )
    angles = [i * math.pi / 2 / 14 for i in range(15)]
    sections = [
        (
            base + r * math.sin(t),
            max(0.001, r * math.cos(t)),
            max(0.001, r * math.cos(t)),
        )
        for t in angles
    ]
    g.round("plaster", x, y, sections, 48)
    for i in range(12):
        a = i * TAU / 12
        pts = [
            (x + rr * math.cos(a), y + rr * math.sin(a), zz + 0.018)
            for zz, rr, _ in sections
        ]
        for a, b in itertools.pairwise(pts):
            g.rod("metal", a, b, 0.024, 5)


def fir(p, seed, tiers=range(12)):
    r = random.Random(seed)
    g = Geometry(f"Silver fir {seed}", p)
    g.round("boards", 0, 0, [(0, 0.16, 0.16), (6.2, 0.045, 0.045)], 7)
    # Individual flattened boughs carry irregular pads of snow over darker needles.
    for tier in tiers:
        frac = tier / 12
        z = 0.85 + tier * 0.47
        basew = (1 - frac) ** 0.79 * 1.46 + 0.13
        count = 8 if tier < 9 else 6
        for j in range(count):
            a = TAU * (j + r.uniform(-0.19, 0.19)) / count + tier * 1.87
            dx, dy = math.cos(a), math.sin(a)
            length = basew * r.uniform(0.82, 1.15)
            wide = length * r.uniform(0.20, 0.26)

            # Each shoot fans into shorter drooping fronds, with a broken snow line.
            def shoot(start, end, width, thickness, key):
                sx, sy, sz = start
                ex, ey, ez = end
                dl = math.hypot(ex - sx, ey - sy)
                nx, ny = -(ey - sy) / dl, (ex - sx) / dl
                rows = []
                for t, w, arch in [
                    (0, 0.18, 0),
                    (0.34, 0.78, 0.06),
                    (0.65, 1, 0.03),
                    (0.83, 0.68, 0),
                    (1, 0.025, 0),
                ]:
                    xx = sx + (ex - sx) * t
                    yy = sy + (ey - sy) * t
                    zz = sz + (ez - sz) * t + arch
                    rows.append(
                        [
                            (
                                xx + nx * width * w * math.cos(q * TAU / 6),
                                yy + ny * width * w * math.cos(q * TAU / 6),
                                zz + thickness * w * math.sin(q * TAU / 6),
                            )
                            for q in range(6)
                        ]
                    )
                g.loft(key, rows, True)

            start = (0, 0, z + 0.30)
            end = (dx * length, dy * length, z - 0.26 * length)
            shoot(start, end, wide * 0.66, 0.11, "green")
            for k in range(3):
                t = 0.16 + 0.20 * k
                for side in (-1, 1):
                    width = wide * (1.3 - 0.20 * k)
                    tip = t + 0.28 + r.uniform(0, 0.11)
                    bx = dx * length * t
                    by = dy * length * t
                    bz = z + 0.29 - 0.49 * t
                    tx = dx * length * tip - dy * side * width
                    ty = dy * length * tip + dx * side * width
                    tz = z + 0.14 - 0.38 * length * tip + r.uniform(-0.07, 0.055)
                    shoot(
                        (bx, by, bz),
                        (tx, ty, tz),
                        width * 0.46,
                        0.08,
                        "tip" if k == 2 else "green",
                    )
                    if r.random() < 0.74:
                        shoot(
                            (bx, by, bz + 0.065),
                            (tx * 0.96, ty * 0.96, tz + 0.065),
                            width * 0.36,
                            0.074,
                            "snow",
                        )
            if r.random() < 0.91:
                shoot(
                    (0, 0, z + 0.39),
                    (dx * length * 0.86, dy * length * 0.86, z - 0.18 * length + 0.095),
                    wide * 0.55,
                    0.10,
                    "snow",
                )
    g.round(
        "snow", 0, 0, [(6.15, 0.18, 0.18), (6.36, 0.11, 0.11), (6.56, 0.012, 0.012)], 9
    )
    return g.finish()


def station(p, name):
    g = Geometry(name, p)
    # Local +Y is the line. The dark glazed barrel spans two open tracks.
    for x in (-3.65, 3.65):
        g.box("plaster", (x, 0, 1.55), (1.00, 6.6, 4.5))
        g.box("stone", (x, 0, 0.05), (1.28, 6.85, 1.35))
    g.box("stone", (0, 0, 1.24), (8.6, 7.1, 0.35))
    g.box("metal", (0, 0, 4.99), (9.0, 8.4, 0.25))
    for key, extra, start, end in [
        ("glass", 0, 0, math.pi),
        ("snow", 0.10, 0.39, math.pi - 0.39),
    ]:
        rows = []
        for j in range(13):
            y = -4.55 + 9.1 * j / 12
            for i in range(33):
                a = start + (end - start) * i / 32
                rows.append(
                    (
                        (4.55 + extra) * math.cos(a),
                        y,
                        4.98 + (2.15 + extra) * math.sin(a),
                    )
                )
        g.surface(
            key,
            rows,
            [
                (j * 33 + i, j * 33 + i + 1, (j + 1) * 33 + i + 1, (j + 1) * 33 + i)
                for j in range(12)
                for i in range(32)
            ],
            True,
        )
    for y in (-4.55, -3, -1.5, 0, 1.5, 3, 4.55):
        pts = [
            (
                4.57 * math.cos(i * math.pi / 20),
                y,
                4.99 + 2.22 * math.sin(i * math.pi / 20),
            )
            for i in range(21)
        ]
        for a, b in itertools.pairwise(pts):
            g.rod("metal", a, b, 0.072)
    # End glazing above the portals.
    for y in (-4.56, 4.56):
        pts = [
            (
                4.48 * math.cos(i * math.pi / 32),
                y,
                4.99 + 2.09 * math.sin(i * math.pi / 32),
            )
            for i in range(33)
        ]
        g.surface("glass", pts, [tuple(range(33))])
        for x in (-3, -1.5, 0, 1.5, 3):
            g.rod(
                "metal",
                (x, y - 0.015, 5),
                (x, y - 0.015, 5 + 2.05 * math.sqrt(1 - (x / 4.5) ** 2)),
                0.065,
            )
    return g.finish()


def gondola(p):
    g = Geometry("Red gondola", p)

    def ring(z, a, b):
        ans = []
        for i in range(32):
            t = i * TAU / 32

            def rnd(v):
                return math.copysign(abs(v) ** 0.56, v)

            ans.append((a * rnd(math.cos(t)), b * rnd(math.sin(t)), z))
        return ans

    levels = [
        (-2.10, 0.54, 0.55),
        (-2.01, 0.74, 0.71),
        (-1.75, 0.79, 0.76),
        (-1.66, 0.80, 0.77),
        (-0.94, 0.77, 0.73),
        (-0.85, 0.75, 0.71),
        (-0.79, 0.60, 0.60),
    ]
    for (a, b), k in zip(
        itertools.pairwise(levels), ["red", "red", "slate", "glass", "red", "metal"]
    ):
        g.loft(k, [ring(*a), ring(*b)], True)
    for i in (4, 12, 20, 28):
        g.rod("slate", ring(*levels[3])[i], ring(*levels[4])[i], 0.027)
    g.rod("slate", (0, 0, -0.78), (0, -0.20, -0.36), 0.073)
    g.rod("slate", (0, -0.20, -0.36), (0, 0.11, -0.02), 0.068)
    g.box("slate", (0, 0, 0), (0.26, 0.60, 0.12))
    return g.finish()
