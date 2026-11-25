# /// script
# requires-python = "==3.11.*"
# dependencies = ["bpy==4.5.3"]
# ///
"""Build and render the self-contained Königsleiten-inspired winter miniature."""

import itertools
import random
from bisect import bisect_right
from math import atan2, ceil, cos, exp, hypot, pi, sin, sqrt
from pathlib import Path

import bpy
from mathutils import Vector, noise
from miniatures import (
    TAU,
    Geometry,
    chalet,
    chapel,
    dome,
    finish,
    fir,
    gondola,
    palette,
    station,
)
from penken import geographic_scene

ROOT = Path(__file__).resolve().parent
R = random.Random(2009)
# x, y, footprint width/depth, orientation, storeys; units are miniature scene metres.
HOUSES = [
    (-27, -7, 9, 6.8, -0.24, 2),
    (-17, -20, 10.5, 7, -0.37, 3),
    (-14, -3.5, 9, 7, 0.22, 3),
    (-2.9, 1.4, 8.4, 6.3, -0.32, 2),
    (17, -5.1, 8.3, 6.2, -0.26, 2),
    (26, -15, 10.1, 7.2, -0.36, 3),
]
CHURCH = (4, -18.8, 5.6, 8, -0.12)
OBS = (-22.3, 9.2, 11.5, 8, -0.24)
LOW = (28.0, 0.2)
HIGH = (9.3, 24.8)
AXIS = Vector((HIGH[0] - LOW[0], HIGH[1] - LOW[1], 0)).normalized()
PERP = Vector((AXIS.y, -AXIS.x, 0))
LIFT_ANGLE = atan2(-AXIS.x, AXIS.y)
PADS = [(*h[:5], 1.1) for h in HOUSES] + [
    (*CHURCH, 1.1),
    (*OBS, 1.8),
    (*LOW, 9, 9, LIFT_ANGLE, 1.1),
    (*HIGH, 8, 8, LIFT_ANGLE, 1.0),
]


def smooth(a, b, x):
    u = min(1, max(0, (x - a) / (b - a)))
    return u * u * (3 - 2 * u)


def field(x, y, s, seed):
    return noise.noise(Vector((x * s, y * s, seed)), noise_basis="PERLIN_ORIGINAL")


def raw_height(x, y):
    z = 2.65 + 0.053 * (y + 22) + 0.65 * field(x, y, 0.095, 7)
    # Overlapping ridge shoulders create snow bowls; crags break the summit silhouette.
    for px, py, amp, sx, sy in [
        (-4.5, 22, 14.2, 24, 18),
        (-18, 12, 4.8, 15, 13),
        (12, 22, 5.5, 17, 15),
    ]:
        z += amp * exp(-(((x - px) / sx) ** 2 + ((y - py) / sy) ** 2))
    summits = []
    for px, py, amp, r in [
        (-6, 22.8, 12.3, 13),
        (-14, 21, 8.3, 10),
        (1.2, 23, 8.5, 9),
        (-1.7, 17.4, 6.4, 8),
    ]:
        dist = hypot(x - px, (y - py) * 1.14)
        summits.append(max(0, 1 - dist / r) ** 1.12 * amp)
    z += max(summits)
    relief = smooth(15, 30, z)
    z += relief * (
        1.38 * field(x, y, 0.31, 4)
        + 0.79 * field(x, y, 0.69, 2)
        + 0.26 * field(x, y, 1.7, 3)
    )
    return z


PAD_LEVELS = [raw_height(x, y) for x, y, *_ in PADS]


def box_distance(x, y, pad):
    cx, cy, w, d, angle, _ = pad
    dx = x - cx
    dy = y - cy
    return max(
        abs(dx * cos(angle) + dy * sin(angle)) - w / 2,
        abs(-dx * sin(angle) + dy * cos(angle)) - d / 2,
    )


def height(x, y):
    z = raw_height(x, y)
    for pad, flat in zip(PADS, PAD_LEVELS):
        if abs(x - pad[0]) > pad[2] + 7 or abs(y - pad[1]) > pad[3] + 7:
            continue
        dist = box_distance(x, y, pad)
        f = 1 - smooth(pad[5], pad[5] + 5.8, dist)
        z = z * (1 - f) + flat * f
    return z


def collection(name):
    c = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(c)
    return c


def put(name, asset, group, location, angle=0, scale=1):
    o = bpy.data.objects.new(name, None)
    group.objects.link(o)
    o.instance_collection = asset
    o.instance_type = "COLLECTION"
    o.empty_display_size = 0.18
    o.location = location
    o.rotation_euler.z = angle
    o.scale = (scale, scale, scale)
    return o


def assign(group, obj):
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    group.objects.link(obj)


def top_xy(u, v):
    # Rounded rectangular footprint with a gently chipped natural rim.
    x = 43 * u * sqrt(1 - 0.32 * v * v)
    y = 34 * v * sqrt(1 - 0.32 * u * u)
    rim = max(abs(u), abs(v)) ** 8
    return (
        x + rim * (0.50 * sin(y * 0.66) + 0.28 * sin(y * 1.6)),
        y + rim * (0.48 * sin(x * 0.44) + 0.23 * sin(x * 1.5)),
    )


def terrain(group, p):
    g = Geometry("Snowfield and rock foundation", p)
    n = 217
    coords = [
        top_xy(2 * i / (n - 1) - 1, 2 * j / (n - 1) - 1)
        for j in range(n)
        for i in range(n)
    ]
    verts = [(x, y, height(x, y)) for x, y in coords]
    faces = [
        (i, i + 1, i + n + 1, i + n)
        for j in range(n - 1)
        for i in range(j * n, (j + 1) * n - 1)
    ]
    # Snow coverage varies with surface angle. Object-space noise breaks up the rock line.
    snow = p["snow"].copy()
    snow.name = "Snow drifts over exposed gneiss"
    nodes = snow.node_tree.nodes
    link = snow.node_tree.links.new
    shader = nodes.get("Principled BSDF")
    col_in = shader.inputs["Base Color"].links[0].from_socket
    tex = nodes.new("ShaderNodeTexNoise")
    tex.inputs["Scale"].default_value = 0.72
    tex.inputs["Detail"].default_value = 4
    coord = nodes.new("ShaderNodeTexCoord")
    link(coord.outputs["Object"], tex.inputs[0])
    geo = nodes.new("ShaderNodeNewGeometry")
    sep = nodes.new("ShaderNodeSeparateXYZ")
    link(geo.outputs["Normal"], sep.inputs[0])
    add = nodes.new("ShaderNodeMath")
    add.operation = "MULTIPLY_ADD"
    link(tex.outputs["Fac"], add.inputs[0])
    add.inputs[1].default_value = 0.26
    link(sep.outputs["Z"], add.inputs[2])
    ramp = nodes.new("ShaderNodeValToRGB")
    for e, pos, color in zip(
        ramp.color_ramp.elements, (0.43, 0.62), ((0, 0, 0, 1), (1, 1, 1, 1))
    ):
        e.position = pos
        e.color = color
    link(add.outputs[0], ramp.inputs[0])
    mix = nodes.new("ShaderNodeMixRGB")
    link(ramp.outputs[0], mix.inputs[0])
    rock = nodes.new("ShaderNodeValToRGB")
    rock.color_ramp.elements[0].color = (0.11, 0.105, 0.116, 1)
    rock.color_ramp.elements[1].color = (0.52, 0.46, 0.42, 1)
    link(tex.outputs[0], rock.inputs[0])
    link(rock.outputs[0], mix.inputs[1])
    link(col_in, mix.inputs[2])
    link(mix.outputs[0], shader.inputs["Base Color"])
    p["drifts"] = snow
    g.surface("drifts", verts, faces, True)
    ids = [
        *range(n),
        *(j * n + n - 1 for j in range(1, n)),
        *(n * (n - 1) + i for i in range(n - 2, -1, -1)),
        *(j * n for j in range(n - 2, 0, -1)),
    ]
    perimeter = [verts[i] for i in ids]

    def rim(scale, fraction):
        return [
            (x * scale, y * scale, -0.60 + (z + 0.60) * fraction)
            for x, y, z in perimeter
        ]

    melt = [
        (x * 1.003, y * 1.003, z - 0.35 - 0.32 * (1 + sin(i * 0.33)))
        for i, (x, y, z) in enumerate(perimeter)
    ]
    g.loft("snow", [melt, perimeter], True, False)
    g.loft(
        "cliff", [rim(0.987, 0), rim(1.002, 0.17), rim(0.998, 0.48), melt], False, False
    )
    group.children.link(g.finish())


def spline(points, steps=26):
    pts = [Vector(p) for p in points]
    result = []
    for i in range(len(pts) - 1):
        a, b, c, d = (
            pts[max(i - 1, 0)],
            pts[i],
            pts[i + 1],
            pts[min(len(pts) - 1, i + 2)],
        )
        for j in range(steps):
            t = j / steps
            result.append(
                (
                    b * 2
                    + (-a + c) * t
                    + (2 * a - 5 * b + 4 * c - d) * t * t
                    + (-a + 3 * b - 3 * c + d) * t**3
                )
                * 0.5
            )
    return result + [pts[-1]]


ROAD = spline(
    [
        (-33, -15),
        (-27, -15.8),
        (-17, -12.8),
        (-9, -14),
        (-5, -21.8),
        (0, -25.0),
        (10, -24.8),
        (18, -21),
        (27, -21.5),
        (34, -16),
        (34, -5.2),
        (31, -3),
    ]
)
PISTE = spline(
    [
        (4, 27),
        (6.4, 20),
        (3.9, 14.8),
        (1.1, 10),
        (5.5, 7.2),
        (12.7, 8.3),
        (18.5, 10.4),
        (21.3, 8.1),
        (20.5, 3.8),
        (24, 1.4),
    ]
)


def path_edges(path):
    for i, point in enumerate(path):
        d = (path[min(len(path) - 1, i + 1)] - path[max(0, i - 1)]).normalized()
        yield point, Vector((-d.y, d.x))


def ribbon(g, key, path, width, offset=0, lift=0.08):
    coords = []
    stripes = max(1, ceil(width / 0.26))
    for pt, n in path_edges(path):
        for k in range(stripes + 1):
            x, y = pt + n * (offset + (k / stripes - 0.5) * width)
            coords.append((x, y, height(x, y) + lift))
    stride = stripes + 1
    faces = [
        (
            j * stride + k,
            (j + 1) * stride + k,
            (j + 1) * stride + k + 1,
            j * stride + k + 1,
        )
        for j in range(len(path) - 1)
        for k in range(stripes)
    ]
    g.surface(key, coords, faces, True)


def ways(group, p):
    g = Geometry("Piste, village lanes and fences", p)
    ribbon(g, "road", ROAD, 2.55, lift=0.135)
    for offset in (-1.42, 1.42):
        ribbon(g, "snow", ROAD, 0.52, offset, 0.165)
    p["groom"] = finish(
        "Groomed snow", (0.86, 0.91, 0.99), (0.80, 0.86, 0.96), 4, 0.018, rough=0.81
    )
    ribbon(g, "groom", PISTE, 4.35, lift=0.13)
    p["track"] = finish("Fine ski grooves", (0.70, 0.77, 0.88), rough=0.83)
    for offset in (-1.65, -1.51, -0.18, -0.05, 0.86, 0.98, 1.72, 1.84):
        ribbon(g, "track", PISTE, 0.033, offset, 0.143)
    for j, (pt, n) in enumerate(path_edges(PISTE)):
        if j % 27:
            continue
        for sign in (-1, 1):
            x, y = pt + n * sign * 2.36
            z = height(x, y)
            g.rod("marker", (x, y, z), (x + 0.04, y, z + 0.98), 0.042, 7)
    last = None
    for j, (pt, n) in enumerate(path_edges(ROAD)):
        if j % 8:
            continue
        x, y = pt - n * 2.2
        if any(box_distance(x, y, d) < 0.55 for d in PADS) or 28 < j < 84:
            last = None
            continue
        z = height(x, y)
        g.box("timber", (x, y, z + 0.48), (0.17, 0.17, 1.1))
        if last:
            for k in (0.39, 0.79):
                g.rod("boards", (last[0], last[1], last[2] + k), (x, y, z + k), 0.07, 5)
        last = (x, y, z)
    group.children.link(g.finish())


def buildings(group, p):
    for i, (x, y, w, d, angle, k) in enumerate(HOUSES):
        asset = chalet(p, f"Chalet {i + 1:02}", w, d, k, i + 31).finish()
        put(asset.name, asset, group, (x, y, height(x, y)), angle)
    x, y, w, d, angle = OBS
    observatory = chalet(p, "Mountain observatory", w, d, 2, 901)
    dome(observatory, -2, -0.35, 6.75, 2.45)
    dome(observatory, 3.4, 1.05, 5.94, 1.49)
    put("Observatory lodge", observatory.finish(), group, (x, y, height(x, y)), angle)
    x, y, _, _, angle = CHURCH
    put("Chapel and bell tower", chapel(p), group, (x, y, height(x, y)), angle)
    # Individually laid dry stone on the downhill face of the observatory terrace.
    wall = Geometry("Observatory retaining wall", p)
    for j in range(5):
        for i in range(13):
            xx = -6 + i * 0.98 + (j % 2) * 0.25
            wall.box(
                "stone",
                (xx, -4.9, -2.45 + j * 0.49),
                (0.94, 0.72 + R.random() * 0.18, 0.47),
            )
    wall.box("snow", (0, -4.88, -0.13), (13, 0.90, 0.22))
    x, y, _, _, angle = OBS
    put("Lookout terrace", wall.finish(), group, (x, y, height(x, y)), angle)


def outcrops(group, p):
    g = Geometry("Schist outcrops and cornices", p)

    def rock(x, y, z, w, d, h, angle, cap):
        n = R.randint(6, 9)
        ring = []
        for j in range(n):
            a = TAU * (j + R.uniform(-0.13, 0.13)) / n
            rr = R.uniform(0.83, 1.15)
            ring.append((cos(a) * w * rr, sin(a) * d * rr, R.uniform(-0.20, 0.18)))

        def row(scale, shift, level, rough):
            points = []
            for xx, yy, q in ring:
                a = xx * scale + shift * w
                b = yy * scale
                points.append(
                    (
                        x + a * cos(angle) - b * sin(angle),
                        y + a * sin(angle) + b * cos(angle),
                        z + h * (level + rough * q),
                    )
                )
            return points

        base = row(0.93, -0.12, -0.44, 0.35)
        middle = row(1, 0.015, 0.20, 0.65)
        top = row(0.72, 0.21, 0.77, 0.90)
        peak = row(0.32, 0.30, 0.96, 0.43)
        g.loft("cliff", [base, middle, top, peak], False)
        if cap:
            cover = [(a, b, c + 0.09) for a, b, c in top]
            for j in range(n):
                a, b, c = cover[j]
                cover[j] = (a, b, c + R.uniform(-0.10, 0.11))
            g.loft("snow", [cover, [(a, b, c + 0.11) for a, b, c in peak]], True)

    # Short, tilted rock bands interrupt the snow on the summit ridges.
    for _ in range(83):
        x, y = R.uniform(-20, 5.5), R.uniform(16, 27)
        z = height(x, y)
        if z < 21 or field(x, y, 0.30, 2) < -0.17:
            continue
        rock(
            x,
            y,
            z,
            R.uniform(0.8, 2.4),
            R.uniform(0.39, 0.92),
            R.uniform(0.53, 1.77),
            -0.55,
            True,
        )
    for _ in range(95):
        x, y = top_xy(R.uniform(-0.96, 0.96), R.uniform(-0.92, 0.94))
        if any(box_distance(x, y, d) < 2.1 for d in PADS) or any(
            (q.x - x) ** 2 + (q.y - y) ** 2 < 3.4**2 for q in PISTE[::5] + ROAD[::6]
        ):
            continue
        if field(x, y, 0.17, 3) < 0.15:
            continue
        rock(
            x,
            y,
            height(x, y) - 0.05,
            R.uniform(0.26, 0.84),
            R.uniform(0.27, 0.66),
            R.uniform(0.33, 0.85),
            R.random() * pi,
            True,
        )
    # The cut edge exposes individual blocks, including a few wind-blown snow lips.
    for side in range(4):
        for j in range(52):
            t = -0.98 + 1.96 * j / 51
            if field(t * 8, side, 0.6, 1) < -0.05:
                continue
            u, v = [(t, -1), (1, t), (t, 1), (-1, t)][side]
            x, y = top_xy(u, v)
            top = height(x, y)
            if top < 0.8:
                continue
            rock(
                x * 0.996,
                y * 0.996,
                top * 0.27,
                0.61 if side % 2 else 1.27,
                1.05 if side % 2 else 0.49,
                max(0.85, top * 0.63),
                R.uniform(-0.22, 0.22),
                False,
            )
    group.children.link(g.finish())


def street_furniture(group, p):
    g = Geometry("Street lamps and benches", p)
    for x, y in [(-30, -16), (-9, -16), (1, -26), (14, -24), (32, -17)]:
        z = height(x, y)
        g.round(
            "slate",
            x,
            y,
            [(z, 0.14, 0.14), (z + 0.22, 0.14, 0.14), (z + 1.87, 0.062, 0.062)],
            10,
        )
        g.round("lit", x, y, [(z + 1.85, 0.12, 0.12), (z + 2.23, 0.21, 0.21)], 4, False)
        g.round(
            "slate", x, y, [(z + 2.23, 0.26, 0.26), (z + 2.42, 0.03, 0.03)], 4, False
        )
    for x, y in [(9, -21), (-4, -23.4), (16, 1)]:
        z = height(x, y)
        g.box("timber", (x, y, z + 0.50), (1.85, 0.52, 0.14))
        g.box("timber", (x, y + 0.22, z + 0.85), (1.85, 0.11, 0.38))
        for dx in (-0.63, 0.63):
            g.box("slate", (x + dx, y, z + 0.25), (0.12, 0.4, 0.5))
    # Parked cars and a pair of ski racks give the foreground a familiar scale.
    for x, y, ang, body in [
        (-18, -14.5, 0.11, "red"),
        (12.0, -23.35, 0.35, "slate"),
        (29.8, -18.8, 0.77, "metal"),
    ]:
        car = Geometry("Parked estate car", p)

        def outline(a, b, z):
            return [
                (a * xx, b * yy, z)
                for xx, yy in [
                    (1, 0.74),
                    (0.89, 1),
                    (-0.83, 1),
                    (-1, 0.71),
                    (-1, -0.71),
                    (-0.83, -1),
                    (0.89, -1),
                    (1, -0.74),
                ]
            ]

        car.loft(
            body,
            [
                outline(1.82, 0.73, 0.31),
                outline(1.95, 0.83, 0.52),
                outline(1.87, 0.82, 0.74),
            ],
            True,
        )
        car.loft("glass", [outline(1.48, 0.76, 0.75), outline(1.01, 0.65, 1.22)], True)
        car.loft(body, [outline(1.01, 0.65, 1.21), outline(0.97, 0.61, 1.31)], True)
        for sx in (-1.22, 1.18):
            for side in (-1, 1):
                car.rod(
                    "slate", (sx, side * 0.71, 0.35), (sx, side * 0.86, 0.35), 0.29, 12
                )
                car.rod(
                    "metal", (sx, side * 0.858, 0.35), (sx, side * 0.87, 0.35), 0.14, 10
                )
        for side in (-1, 1):
            car.box("lit", (1.87, side * 0.53, 0.61), (0.06, 0.28, 0.13))
        put("Parked car", car.finish(), group, (x, y, height(x, y) + 0.10), ang)
    for x, y in [(24, -2), (7, -2)]:
        z = height(x, y)
        g.rod("timber", (x - 1, y, z + 1), (x + 1, y, z + 1), 0.07)
        for dx in (-0.96, 0.96):
            g.rod("timber", (x + dx, y, z), (x + dx, y, z + 1.08), 0.075)
        for j in range(6):
            dx = -0.63 + j * 0.22
            g.rod(
                "red" if j % 3 else "metal",
                (x + dx, y - 0.35, z),
                (x + dx + 0.14, y + 0.20, z + 1.55),
                0.057,
                5,
            )
    group.children.link(g.finish())


def forest(group, p):
    specimens = [fir(p, 49 + i) for i in range(4)]
    planted = []
    for _ in range(3100):
        u, v = R.uniform(-0.96, 0.96), R.uniform(-0.96, 0.96)
        x, y = top_xy(u, v)
        if any(box_distance(x, y, d) < 2.1 for d in PADS):
            continue
        if any((x - q.x) ** 2 + (y - q.y) ** 2 < 3.65**2 for q in PISTE[::3]):
            continue
        if any((x - q.x) ** 2 + (y - q.y) ** 2 < 2.8**2 for q in ROAD[::4]):
            continue
        d = Vector((x - LOW[0], y - LOW[1], 0))
        if -3 < d.dot(AXIS) < 36 and abs(d.dot(PERP)) < 3.2:
            continue
        z = height(x, y)
        if (
            z > 27
            or (y < 4 and field(x, y, 0.135, 3) < 0.01)
            or (y < -11 and R.random() < 0.69)
        ):
            continue
        if any((x - a) ** 2 + (y - b) ** 2 < 3.0**2 for a, b in planted):
            continue
        # Leave the view of the chapel and the chalet façades open from the principal camera.
        if y < -18 and -24 < x < 24 and R.random() < 0.89:
            continue
        if max(abs(height(x + 0.4, y) - z), abs(height(x, y + 0.4) - z)) > 0.54:
            continue
        planted.append((x, y))
        size = R.uniform(0.49, 1.20) * (1 - 0.16 * smooth(15, 27, z))
        put(
            f"Fir {len(planted):03}",
            R.choice(specimens),
            group,
            (x, y, z - 0.12),
            R.random() * TAU,
            size,
        )
        if len(planted) == 155:
            break
    return specimens


def lift(group, p):
    lift_house = station(p, "Glazed lift terminal")
    a = Vector((*LOW, height(*LOW)))
    b = Vector((*HIGH, height(*HIGH)))
    for name, pt, rot in [
        ("Valley station", a, LIFT_ANGLE),
        ("Ridge station", b, LIFT_ANGLE + pi),
    ]:
        put(name, lift_house, group, pt, rot)
    geom = Geometry("Steel pylons and running cables", p)
    anchors = []
    for j, t in enumerate([0, 0.31, 0.62, 0.82, 1]):
        v = a.lerp(b, t)
        v.z = height(v.x, v.y) + (4.46 if j in (0, 4) else (7.0 if j == 1 else 6.15))
        anchors.append(v)
        if j in (0, 4):
            continue
        floor = height(v.x, v.y)
        geom.round(
            "stone",
            v.x,
            v.y,
            [(floor - 0.4, 0.64, 0.64), (floor + 0.48, 0.62, 0.62)],
            12,
        )
        geom.round(
            "metal",
            v.x,
            v.y,
            [(floor + 0.45, 0.40, 0.40), (v.z - 0.55, 0.245, 0.245)],
            12,
        )
        geom.rod("metal", v - PERP * 2.15, v + PERP * 2.15, 0.16)
        for side in (-1, 1):
            q = v + PERP * side * 1.77
            geom.rod("metal", v + Vector((0, 0, -1.24)), q, 0.115)
            geom.rod("slate", q - AXIS * 0.73, q + AXIS * 0.73, 0.135)
    up = []
    for j, (a0, b0) in enumerate(itertools.pairwise(anchors)):
        for k in range(0 if not j else 1, 25):
            t = k / 24
            q = a0.lerp(b0, t)
            q.z -= 0.27 * 4 * t * (1 - t)
            up.append(q)
    paths = []
    for side in (1, -1):
        lane = [pt + PERP * 1.77 * side for pt in up]
        for v, w in itertools.pairwise(lane):
            geom.rod("slate", v, w, 0.052, 6)
        paths.append(lane)
    group.children.link(geom.finish())
    # Close the continuous circuit inside each boarding hall.
    arc_top = [
        up[-1] + PERP * 1.77 * cos(pi * j / 16) + AXIS * 1.77 * sin(pi * j / 16)
        for j in range(1, 17)
    ]
    arc_low = [
        up[0] - PERP * 1.77 * cos(pi * j / 16) - AXIS * 1.77 * sin(pi * j / 16)
        for j in range(1, 17)
    ]
    path = paths[0] + arc_top + list(reversed(paths[1]))[1:] + arc_low
    distances = [0.0]
    for u, v in itertools.pairwise(path):
        distances.append(distances[-1] + (u - v).length)
    frames = 960
    cabin = gondola(p)
    for j in range(10):
        ob = put(f"Gondola {j + 1:02}", cabin, group, (0, 0, 0), LIFT_ANGLE)
        # Phase the same sampled 3D route around the circuit and interpolate linearly.
        phase = distances[-1] * (j + 0.26) / 10
        stops = [(1, phase)]
        for dist in distances[:-1]:
            dt = (dist - phase) % distances[-1]
            stops.append((1 + frames * dt / distances[-1], dist))
        stops.append((frames + 1, phase))
        prev_yaw = None
        for f, dist in sorted(stops):
            idx = min(len(path) - 2, bisect_right(distances, dist) - 1)
            t = (dist - distances[idx]) / (distances[idx + 1] - distances[idx])
            ob.location = path[idx].lerp(path[idx + 1], t)
            direct = path[idx + 1] - path[idx]
            yaw = atan2(-direct.x, direct.y)
            if prev_yaw is not None:
                yaw = prev_yaw + (yaw - prev_yaw + pi) % TAU - pi
            ob.rotation_euler.z = yaw
            ob.keyframe_insert(data_path="location", frame=f)
            ob.keyframe_insert(data_path="rotation_euler", index=2, frame=f)
            prev_yaw = yaw
        for curve in ob.animation_data.action.fcurves:
            for key in curve.keyframe_points:
                key.interpolation = "LINEAR"
    return frames, cabin


def stage(scene, p):
    studio = collection("Studio · camera and winter sun")
    ground = Geometry("Seamless blue backdrop", p)
    p["backdrop"] = finish("Powder blue cyclorama", (0.355, 0.473, 0.67), rough=0.90)
    ground.box("backdrop", (0, 0, -1.06), (1600, 1600, 0.85))
    studio.children.link(ground.finish())
    world = bpy.data.worlds.new("Blue-hour ambient fill")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.66, 0.77, 1, 1)
    bg.inputs["Strength"].default_value = 0.65
    bpy.ops.object.light_add(type="SUN")
    sun = bpy.context.object
    sun.name = "Low sun · southwest"
    sun.rotation_euler = Vector((1.20, 0.23, -1.00)).to_track_quat("-Z", "Y").to_euler()
    sun.data.energy = 4.2
    sun.data.color = (1, 0.82, 0.65)
    sun.data.angle = 0.084
    assign(studio, sun)
    bpy.ops.object.camera_add()
    cam = bpy.context.object
    assign(studio, cam)
    target = Vector((-0.3, 0, 11.1))
    cam.location = target + Vector((57, -144, 110))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 103
    cam.data.clip_end = 2000
    cam.name = "Village · three-quarter overview"
    # Fit the actual rock perimeter and summit with a margin on a 3:2 frame.
    inverse = cam.rotation_euler.to_matrix().transposed()
    top = next(o for o in bpy.data.objects if o.name.endswith("· drifts"))
    points = [inverse @ v.co for v in top.data.vertices]
    points.extend(
        inverse @ Vector((*top_xy(u, v), -0.65))
        for u, v in [(u, v) for u in (-1, 0, 1) for v in (-1, 0, 1)]
    )
    xmin, xmax = min(v.x for v in points), max(v.x for v in points)
    ymin, ymax = min(v.y for v in points), max(v.y for v in points)
    projected = inverse @ target
    delta = Vector(
        ((xmin + xmax) / 2 - projected.x, (ymin + ymax + 1.0) / 2 - projected.y, 0)
    )
    cam.location += cam.rotation_euler.to_matrix() @ delta
    cam.data.ortho_scale = max((xmax - xmin) / 0.93, (ymax - ymin + 2.0) * 1.5 / 0.93)
    scene.camera = cam
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            view = area.spaces.active
            view.overlay.show_overlays = False
            view.region_3d.view_perspective = "CAMERA"
            view.region_3d.view_rotation = cam.rotation_euler.to_quaternion()
            view.region_3d.view_location = target
            view.region_3d.view_distance = 110
            view.shading.type = "MATERIAL"
            view.shading.use_scene_lights = True
            view.shading.use_scene_world = True
            view.shading.color_type = "MATERIAL"
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 36
    scene.cycles.use_denoising = True
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.render.resolution_x, scene.render.resolution_y = 1536, 1024
    scene.render.resolution_percentage = 100
    scene.render.fps = 24
    scene.render.filepath = "//Alpine-village.png"


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.name = "Königsleiten · alpine village study"
    scene["design"] = (
        "Art-directed winter miniature inspired by Königsleiten. Illustrative geography and clear winter lighting."
    )
    p = palette()
    land = collection("01 · Mountain")
    terrain(land, p)
    outcrops(land, p)
    roads = collection("02 · Piste and village lanes")
    ways(roads, p)
    street_furniture(roads, p)
    buildings(collection("03 · Village and observatory"), p)
    trees = forest(collection("04 · Snow-laden forest"), p)
    scene.frame_end, cabin = lift(collection("05 · Gondola circuit"), p)
    scene.frame_set(1)
    stage(scene, p)
    penken = geographic_scene(scene, p, trees, cabin)
    bpy.data.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(
        filepath=str(ROOT / "Alpine-village.blend"), compress=True, relative_remap=False
    )
    bpy.ops.render.render(write_still=True)
    bpy.ops.render.render(write_still=True, scene=penken.name)


if __name__ == "__main__":
    main()
