# /// script
# requires-python = "==3.11.*"
# dependencies = ["bpy==4.5.3"]
# ///
"""Build and light a standalone two-storey Tyrolean chalet."""

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector, noise

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from miniatures import Geometry, finish, palette

W, D = 4.1, 3.15  # Half-width and half-depth in metres.
FLOOR = 2.84
EAVE = 5.28
SLOPE = 0.405
RIDGE = EAVE + W * SLOPE
rng = random.Random(815)


def collection(parent, name):
    c = bpy.data.collections.new(name)
    parent.children.link(c)
    return c


def complete(g, parent, bevel=0.014):
    c = g.finish()
    parent.children.link(c)
    for obj in c.objects:
        if bevel:
            mod = obj.modifiers.new("Softly worn edges", "BEVEL")
            mod.width, mod.segments = bevel, 3
            mod.harden_normals = True
            mod = obj.modifiers.new("Face normals", "WEIGHTED_NORMAL")
            mod.keep_sharp = True
    return c


class Facade:
    """Build each elevation in horizontal, outward and vertical coordinates."""

    def __init__(self, g, side):
        self.g, self.side = g, side

    def point(self, u, v, z):
        return ((u, -D - v, z), (W + v, u, z), (-u, D + v, z), (-W - v, -u, z))[
            self.side
        ]

    def box(self, mat, u, v, z, w, d, h):
        self.g.box(mat, self.point(u, v, z), (d, w, h) if self.side % 2 else (w, d, h))

    def prism(self, mat, profile, inside, outside):
        # A moulding or sawn board extruded across its thickness.
        rows = [[self.point(x, v, z) for x, z in profile] for v in (inside, outside)]
        self.g.loft(mat, rows)

    def beam(self, mat, a, b, width, depth, v):
        du, dz = b[0] - a[0], b[1] - a[1]
        length = math.hypot(du, dz)
        x, z = -dz / length * width / 2, du / length * width / 2
        self.prism(
            mat,
            [
                (a[0] - x, a[1] - z),
                (b[0] - x, b[1] - z),
                (b[0] + x, b[1] + z),
                (a[0] + x, a[1] + z),
            ],
            v - depth / 2,
            v + depth / 2,
        )


def wall_body(parent, p):
    g = Geometry("01 • Masonry and larch shell", p)
    g.box("stone", (0, 0, 0.31), (2 * W + 0.07, 2 * D + 0.07, 0.67))
    g.box("plaster", (0, 0, 1.70), (2 * W, 2 * D, 2.38))
    g.box("boards", (0, 0, (FLOOR + EAVE) / 2), (2 * W, 2 * D, EAVE - FLOOR))
    for side in range(4):
        f = Facade(g, side)
        span = D if side % 2 else W
        # Staggered exposed stone courses continue around all four elevations.
        for row in range(3):
            x = -span
            while x < span - 0.05:
                end = min(span, x + rng.uniform(0.40, 1.05))
                f.box(
                    rng.choice(["stone", "gneiss", "granite"]),
                    (x + end) / 2,
                    0.056,
                    0.105 + row * 0.205,
                    max(0.02, end - x - 0.017),
                    0.085 + rng.uniform(0, 0.025),
                    0.192,
                )
                x = end
        rows = 11
        for i in range(rows):
            h = (EAVE - FLOOR) / rows
            f.box(
                "larch" + str(i % 3),
                0,
                0.039,
                FLOOR + (i + 0.5) * h,
                span * 2 + 0.04,
                0.095,
                h - 0.012,
            )
        f.box("dark", 0, 0.07, FLOOR - 0.04, span * 2 + 0.17, 0.13, 0.18)
        for end in (-1, 1):
            f.box(
                "dark",
                end * (span - 0.09),
                0.10,
                (EAVE + FLOOR) / 2,
                0.19,
                0.12,
                EAVE - FLOOR,
            )
        if side % 2 == 0:
            f.prism(
                "boards", [(-W, EAVE - 0.02), (W, EAVE - 0.02), (0, RIDGE)], -0.04, 0.07
            )
            for i in range(-15, 16):
                x = i * 0.262
                half = 0.126
                high = lambda xx: RIDGE - abs(xx) * SLOPE
                f.prism(
                    "oak" if i % 4 == 0 else "timber",
                    [
                        (x - half, EAVE - 0.01),
                        (x + half, EAVE - 0.01),
                        (x + half, high(x + half)),
                        (x - half, high(x - half)),
                    ],
                    0.071,
                    0.106,
                )
            f.box("dark", 0, 0.15, EAVE - 0.035, 2 * W + 0.15, 0.14, 0.14)
    complete(g, parent)


def window(f, u, z, w, h, shutters=True, door=False):
    base = 0.11
    f.box("dark", u, base, z, w + 0.26, 0.14, h + 0.24)
    f.box("glass", u, 0.20, z, w, 0.09, h)
    # Four separately glazed lights. The fine linen at the sides is behind the sash.
    for col in (-1, 1):
        for row in (-1, 1):
            f.box(
                "pane" if row == 1 else "amber",
                u + col * w * 0.244,
                0.256,
                z + row * h * 0.245,
                w * 0.466,
                0.027,
                h * 0.46,
            )
        f.prism(
            "linen",
            [
                (u + col * (w * 0.47), z + h * 0.476),
                (u + col * (w * 0.29), z + h * 0.476),
                (u + col * (w * 0.437), z - h * 0.065),
                (u + col * (w * 0.47), z - h * 0.10),
            ],
            0.274,
            0.281,
        )
    f.box("sash", u, 0.30, z, 0.055, 0.068, h + 0.03)
    f.box("sash", u, 0.30, z, w + 0.025, 0.067, 0.052)
    for sign in (-1, 1):
        f.box("oak", u + sign * (w / 2 + 0.046), 0.25, z, 0.10, 0.16, h)
        f.box("oak", u, 0.25, z + sign * (h / 2 + 0.055), w + 0.20, 0.16, 0.11)
    if door:
        f.box("dark", u + w * 0.36, 0.345, z - 0.24, 0.035, 0.055, 0.16)
    else:
        f.box("boards", u, 0.22, z - h / 2 - 0.12, w + 0.39, 0.33, 0.093)
        f.box("snow", u, 0.22, z - h / 2 - 0.056, w + 0.35, 0.29, 0.052)
    if shutters:
        for sign in (-1, 1):
            width = w * 0.34
            x = u + sign * (w / 2 + width / 2 + 0.17)
            f.box("shutter", x, 0.13, z, width, 0.087, h + 0.06)
            for j in (-1, 0, 1):
                f.box(
                    "shutter",
                    x + j * width * 0.32,
                    0.182,
                    z,
                    width * 0.294,
                    0.037,
                    h + 0.036,
                )
            for k in (-1, 1):
                f.box("dark", x, 0.215, z + k * h * 0.32, width * 0.85, 0.035, 0.051)
                f.box(
                    "iron",
                    x - sign * width * 0.22,
                    0.239,
                    z + k * h * 0.32,
                    width * 0.47,
                    0.026,
                    0.029,
                )


def joinery(parent, p):
    g = Geometry("02 • Casements and entrance", p)
    for side in range(4):
        f = Facade(g, side)
        if side % 2:
            for x in (-1.52, 1.52):
                window(f, x, 1.70, 1.05, 1.14)
                window(f, x, 4.00, 0.99, 1.26, False)
        else:
            for x in (-2.53, 2.53):
                window(f, x, 1.67, 1.18, 1.17)
                window(f, x, 4.13, 1.20, 1.48, False)
            window(f, 0, 4.00, 1.11, 1.94, False, True)
            window(f, 0, 5.87, 0.70, 0.60, False)
            if side == 2:
                window(f, 0, 1.70, 1.02, 1.15, False)
    f = Facade(g, 0)
    f.box("stone", 0, 0.122, 1.49, 1.59, 0.21, 2.29)
    f.box("dark", 0, 0.255, 1.46, 1.33, 0.16, 2.15)
    for i in range(6):
        f.box("timber", (i - 2.5) * 0.18, 0.35, 1.455, 0.168, 0.068, 1.99)
    f.box("oak", 0, 0.40, 1.91, 0.79, 0.09, 0.69)
    f.box("amber", 0, 0.453, 1.91, 0.64, 0.025, 0.54)
    f.box("sash", 0, 0.479, 1.91, 0.045, 0.035, 0.54)
    f.box("sash", 0, 0.479, 1.91, 0.64, 0.035, 0.045)
    f.box("iron", 0.39, 0.421, 1.25, 0.077, 0.065, 0.24)
    f.box("brass", 0.33, 0.478, 1.28, 0.18, 0.062, 0.038)
    for step in range(3):
        h = 0.16 * (3 - step)
        f.box("gneiss", 0, 0.36 + step * 0.32, h / 2, 1.93 + step * 0.14, 0.69, h)
        f.box("snow", 0, 0.36 + step * 0.32, h + 0.017, 1.91 + step * 0.14, 0.66, 0.037)
    # Small wall lantern on a shepherd's hook beside the door.
    x = 0.98
    f.box("iron", x, 0.12, 2.18, 0.12, 0.10, 0.26)
    g.rod("iron", f.point(x, 0.15, 2.31), f.point(x, 0.51, 2.31), 0.025)
    g.rod("iron", f.point(x, 0.51, 2.31), f.point(x, 0.51, 2.21), 0.019)
    xx, yy, _ = f.point(x, 0.51, 2)
    g.round("iron", xx, yy, [(2.11, 0.19, 0.19), (2.22, 0.045, 0.045)], 4, False)
    g.round("lamp", xx, yy, [(1.84, 0.09, 0.09), (2.11, 0.155, 0.155)], 4, False)
    g.round("iron", xx, yy, [(1.79, 0.045, 0.045), (1.84, 0.13, 0.13)], 4, False)
    for j in range(4):
        a = j * math.pi / 2
        g.rod(
            "iron",
            (xx + 0.09 * math.cos(a), yy + 0.09 * math.sin(a), 1.84),
            (xx + 0.155 * math.cos(a), yy + 0.155 * math.sin(a), 2.11),
            0.014,
        )
    complete(g, parent)


def balcony(parent, p):
    g = Geometry("03 • Balcony and carved balusters", p)
    depth = 1.11
    z = FLOOR + 0.075
    # Continuous L-shaped deck and handrail, closed at both exposed ends.
    for side in (0, 1):
        f = Facade(g, side)
        lo, hi = (-W - 0.20, W + depth) if side == 0 else (-D, D + 0.05)
        for i in range(7):
            f.box(
                "timber",
                (lo + hi) / 2,
                (i + 0.5) * depth / 7,
                z,
                hi - lo,
                depth / 7 - 0.008,
                0.15,
            )
        # The right-hand railing continues to meet the front corner post.
        rlo, rhi = (lo, hi) if side == 0 else (-D - depth, D + 0.05)
        f.box("dark", (rlo + rhi) / 2, depth, z - 0.015, rhi - rlo, 0.155, 0.235)
        f.box("oak", (rlo + rhi) / 2, depth, z + 0.96, rhi - rlo + 0.10, 0.17, 0.105)
        f.box("snow", (rlo + rhi) / 2, depth, z + 1.03, rhi - rlo + 0.06, 0.158, 0.060)
        f.box("boards", (rlo + rhi) / 2, depth, z + 0.16, rhi - rlo, 0.09, 0.117)
        count = round((rhi - rlo) / 1.55)
        for j in range(count + 1):
            x = rlo + (rhi - rlo) * j / count
            f.box("timber", x, depth, z + 0.50, 0.16, 0.18, 1.12)
            f.box("oak", x, depth, z + 1.04, 0.205, 0.215, 0.065)
            f.box("snow", x, depth, z + 1.096, 0.196, 0.207, 0.063)
            if j == count:
                continue
            span = (rhi - rlo) / count
            for k in range(4):
                cx = x + (k + 0.5) * span / 4
                profile = [
                    (0.20, 0.115),
                    (0.27, 0.11),
                    (0.34, 0.065),
                    (0.42, 0.08),
                    (0.53, 0.13),
                    (0.61, 0.117),
                    (0.68, 0.064),
                    (0.77, 0.049),
                    (0.83, 0.083),
                    (0.92, 0.088),
                ]
                outline = [(cx - w, z + h) for h, w in profile] + [
                    (cx + w, z + h) for h, w in reversed(profile)
                ]
                f.prism("oak", outline, depth - 0.046, depth + 0.046)
        for j in range(6 if side == 0 else 4):
            x = lo + 0.34 + j * (hi - lo - 0.68) / (5 if side == 0 else 3)
            f.box("dark", x, 0.53, z - 0.175, 0.16, 1.16, 0.16)
            g.rod(
                "boards",
                f.point(x, 0.14, z - 0.76),
                f.point(x, 0.92, z - 0.20),
                0.105,
                4,
            )
    for f, u in [(Facade(g, 0), -W - 0.20), (Facade(g, 1), D + 0.05)]:
        for h in (0.19, 0.96):
            f.box("oak", u, depth / 2, z + h, 0.13, depth, 0.115)
        for j in range(3):
            f.box("timber", u, (j + 1) * depth / 4, z + 0.55, 0.11, 0.13, 0.79)
    complete(g, parent)


def roof(parent, p):
    g = Geometry("04 • Roof framing and chimney", p)
    ax, front, back = 5.49, -4.86, 3.98

    def height(x):
        return RIDGE - abs(x) * SLOPE

    for a, b in [(-ax, 0), (0, ax)]:
        for y0, y1 in [(front, back)]:
            horizontal = [(a, y0), (b, y0), (b, y1), (a, y1)]
            g.loft(
                "boards",
                [
                    [(x, y, height(x) + dz) for x, y in horizontal]
                    for dz in (-0.11, 0.03)
                ],
            )
    for side, extent in [(0, -front - D), (2, back - D)]:
        f = Facade(g, side)
        for sign in (-1, 1):
            f.beam(
                "timber",
                (0, RIDGE - 0.08),
                (sign * ax, height(ax) - 0.08),
                0.24,
                0.17,
                extent - 0.03,
            )
            f.beam(
                "oak",
                (0, RIDGE - 0.17),
                (sign * ax, height(ax) - 0.17),
                0.05,
                0.075,
                extent + 0.065,
            )
        for x in (-4.05, -2.18, 0, 2.18, 4.05):
            f.box("dark", x, extent * 0.53, height(x) - 0.26, 0.20, extent + 0.14, 0.27)
            f.box("oak", x, extent + 0.045, height(x) - 0.245, 0.18, 0.09, 0.22)
    for y in [-4.35 + i * 0.83 for i in range(10)]:
        for sign in (-1, 1):
            x = sign * (W + 0.58)
            g.rod(
                "timber",
                (sign * (W - 0.1), y, height(W - 0.1) - 0.20),
                (sign * (ax - 0.09), y, height(ax - 0.09) - 0.20),
                0.115,
                4,
            )
    x, y = 1.90, 1.16
    base = height(x)
    g.box("slate", (x, y, base + 0.15), (0.90, 0.92, 0.27))
    g.box("plaster", (x, y, base + 0.97), (0.67, 0.65, 1.84))
    g.box("stone", (x, y, base + 1.82), (0.79, 0.76, 0.14))
    g.box("dark", (x, y, base + 1.995), (0.47, 0.44, 0.27))
    g.box("slate", (x, y, base + 2.16), (0.91, 0.86, 0.10))
    g.box("snow", (x, y, base + 2.245), (0.88, 0.84, 0.12))
    complete(g, parent)
    # Rounded perimeter and slight channels in the snow follow the roof pitches.
    s = Geometry("05 • Sculpted roof snow", p)
    nx, ny = 80, 54
    verts = []
    for j in range(ny + 1):
        v = j / ny
        for i in range(nx + 1):
            u = 2 * i / nx - 1
            x = u * (ax + 0.062 + abs(u) ** 6 * 0.035 * math.sin(21 * v + u))
            y = (
                front
                + (back - front) * v
                + (0.045 * math.sin(x * 2.2) + 0.027 * math.sin(4 * x + 0.8))
                * abs(2 * v - 1) ** 6
            )
            n = noise.noise_vector(Vector((x * 0.49, y * 0.45, 3.2))).x
            edge = abs(u) ** 5
            line = RIDGE - SLOPE * math.sqrt(x * x + 0.10)
            z = (
                line
                + 0.322
                + 0.094 * n
                + 0.035 * math.cos(y * 1.7 + u * 1.8)
                + edge * 0.04 * math.sin(y * 2.4)
            )
            verts.append((x, y, z))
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
    s.surface("snow", verts, faces, True)
    border = [
        *range(nx + 1),
        *(j * (nx + 1) + nx for j in range(1, ny + 1)),
        *(ny * (nx + 1) + i for i in range(nx - 1, -1, -1)),
        *(j * (nx + 1) for j in range(ny - 1, 0, -1)),
    ]
    rings = []
    for scale, t in [(0.996, 0), (1.009, 0.16), (1.014, 0.52), (1.009, 0.81), (1, 1)]:
        row = []
        for idx in border:
            x, y, z = verts[idx]
            bottom = height(x) + 0.02 + 0.028 * math.sin(y * 1.73 + x)
            row.append(
                (x * scale, (y + 0.44) * scale - 0.44, bottom + (z - bottom) * t)
            )
        rings.append(row)
    s.loft("snow", rings, True, False)
    complete(s, parent, 0)


def studio(scene):
    group = collection(scene.collection, "Studio")

    def place(obj):
        group.objects.link(obj)
        return obj

    floor = Geometry(
        "Backdrop",
        {"floor": finish("Glacier blue studio", (0.335, 0.415, 0.55), rough=0.9)},
    )
    floor.box("floor", (0, 0, -0.135), (300, 300, 0.20))
    complete(floor, group, 0)
    world = bpy.data.worlds.new("Winter skylight")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.59, 0.72, 1, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.56
    scene.world = world

    def light(name, location, target, power, color, size):
        data = bpy.data.lights.new(name, "AREA")
        data.energy, data.color, data.shape, data.size = power, color, "DISK", size
        o = place(bpy.data.objects.new(name, data))
        o.location = location
        o.rotation_euler = (
            (Vector(target) - o.location).to_track_quat("-Z", "Y").to_euler()
        )

    light("Winter sun", (-6, -10, 14), (0, 0, 1.6), 5200, (1, 0.83, 0.63), 4.1)
    light("Snow bounce", (9, -7, 7), (0, 0, 2.9), 1700, (0.80, 0.87, 1), 8.5)
    light("Ridge light", (2, 7, 13), (0, 0, 3), 4200, (0.78, 0.86, 1), 6)
    camera = place(
        bpy.data.objects.new("Chalet portrait", bpy.data.cameras.new("Portrait lens"))
    )
    target = Vector((0.18, -0.35, 3.62))
    camera.location = target + Vector((11.2, -24.5, 8.7))
    camera.rotation_euler = (
        (target - camera.location).to_track_quat("-Z", "Y").to_euler()
    )
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 16.2
    scene.camera = camera
    for a in bpy.context.screen.areas:
        if a.type == "VIEW_3D":
            space = a.spaces.active
            space.overlay.show_overlays = False
            space.region_3d.view_perspective = "CAMERA"
            space.region_3d.view_location = target
            space.region_3d.view_distance = 17
            space.region_3d.view_rotation = camera.rotation_euler.to_quaternion()
            space.shading.color_type = "MATERIAL"


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.name = "Winter chalet"
    scene.unit_settings.system = "METRIC"
    p = palette()
    for i, (light, dark) in enumerate(
        [
            ((0.38, 0.18, 0.071), (0.14, 0.053, 0.019)),
            ((0.32, 0.14, 0.052), (0.11, 0.039, 0.015)),
            ((0.43, 0.206, 0.090), (0.17, 0.066, 0.025)),
        ]
    ):
        p["larch" + str(i)] = finish(
            "Larch course " + str(i + 1),
            light,
            dark,
            2.1,
            0.012,
            grain=(0.22, 0.22, 5.6),
        )
    for key, name, a, b in [
        ("gneiss", "Grey split gneiss", (0.36, 0.35, 0.33), (0.20, 0.21, 0.23)),
        ("granite", "Warm alpine granite", (0.44, 0.40, 0.33), (0.24, 0.22, 0.21)),
        ("dark", "Smoked beams", (0.17, 0.076, 0.032), (0.062, 0.023, 0.008)),
        (
            "shutter",
            "Faded pine-green shutters",
            (0.142, 0.195, 0.148),
            (0.072, 0.105, 0.078),
        ),
        ("sash", "Dark oiled sash", (0.23, 0.12, 0.054), (0.10, 0.042, 0.015)),
    ]:
        p[key] = finish(name, a, b, 3, 0.012)
    for key, name, rgb, strength in [
        ("pane", "Amber upper panes", (1, 0.57, 0.20), 0.95),
        ("amber", "Hearthlit glass", (1, 0.38, 0.084), 1.2),
        ("linen", "Linen curtains", (1, 0.75, 0.43), 0.4),
        ("lamp", "Lantern glass", (1, 0.43, 0.09), 3.5),
    ]:
        glazed = key in ("pane", "amber")
        dark = (0.31, 0.105, 0.025) if glazed else None
        p[key] = finish(name, rgb, dark, 1.5, 0.001, rough=0.23 if glazed else 0.35)
        bs = p[key].node_tree.nodes["Principled BSDF"]
        bs.inputs["Emission Color"].default_value = (*rgb, 1)
        bs.inputs["Emission Strength"].default_value = strength
        if glazed:
            tree = p[key].node_tree
            tree.links.new(
                bs.inputs["Base Color"].links[0].from_socket,
                bs.inputs["Emission Color"],
            )
    p["brass"] = finish("Aged brass", (0.48, 0.27, 0.085), metal=0.62, rough=0.36)
    p["iron"] = finish("Blackened iron", (0.052, 0.048, 0.045), metal=0.65, rough=0.44)
    hut = collection(scene.collection, "Chalet • building")
    wall_body(hut, p)
    joinery(hut, p)
    balcony(hut, p)
    roof(hut, p)
    studio(scene)
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 48
    scene.cycles.use_denoising = True
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.render.resolution_x, scene.render.resolution_y = 1440, 1152
    scene.render.resolution_percentage = 100
    scene.render.filepath = "//Winter-chalet.png"
    bpy.data.orphans_purge(do_recursive=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(
        filepath=str(HERE / "Winter-chalet.blend"), compress=True
    )
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
