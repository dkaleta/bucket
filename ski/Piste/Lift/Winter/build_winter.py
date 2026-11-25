# /// script
# requires-python = "==3.11.*"
# dependencies = ["bpy==4.5.3", "numpy<2"]
# ///
"""Build the self-contained animated winter art study from the Penkenbahn test."""

import argparse
import math
import random
import subprocess
import tempfile
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parent
rng = random.Random(1912)


def paint(name, rgb, rough=0.42, metal=0):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    p = m.node_tree.nodes.get("Principled BSDF")
    p.inputs["Base Color"].default_value = m.diffuse_color
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    return m


def mesh(c, name, verts, faces, mat, smooth=False):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    c.objects.link(obj)
    data.materials.append(mat)
    if smooth:
        for f in data.polygons:
            f.use_smooth = True
    return obj


def bevel(ob, width, segments=3):
    mod = ob.modifiers.new("Soft silhouette", "BEVEL")
    mod.width, mod.segments = width, segments
    mod = ob.modifiers.new("Panel normals", "WEIGHTED_NORMAL")
    mod.keep_sharp = True


def rings(c, name, loops, mat, smooth=True):
    n = len(loops[0])
    faces = [tuple(reversed(range(n)))]
    for j in range(len(loops) - 1):
        for k in range(n):
            a = j * n + k
            b = j * n + (k + 1) % n
            faces.append((a, b, b + n, a + n))
    faces.append(tuple(range((len(loops) - 1) * n, len(loops) * n)))
    return mesh(c, name, [v for loop in loops for v in loop], faces, mat, smooth)


def rounded(c, name, center, dims, mat, radius=0.25):
    x, y, z = center
    a, b, h = (v / 2 for v in dims)
    loops = [
        [(x - a, y - b, k), (x + a, y - b, k), (x + a, y + b, k), (x - a, y + b, k)]
        for k in (z - h, z + h)
    ]
    ob = rings(c, name, loops, mat, False)
    bevel(ob, radius)
    return ob


def tube(c, name, points, radius, mat):
    data = bpy.data.curves.new(name, "CURVE")
    data.dimensions = "3D"
    data.bevel_depth = radius
    data.bevel_resolution = 3
    data.resolution_u = 1
    data.use_fill_caps = True
    spline = data.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for p, xyz in zip(spline.points, points):
        p.co = (*xyz, 1)
    obj = bpy.data.objects.new(name, data)
    c.objects.link(obj)
    data.materials.append(mat)
    return obj


def dial(c, position, radius):
    x, y, z = position
    n = 48
    for dx, r, mat in [(0, radius, ink), (0.10, radius * 0.87, cream)]:
        pts = [
            (
                x + dx,
                y + r * math.cos(i * math.tau / n),
                z + r * math.sin(i * math.tau / n),
            )
            for i in range(n)
        ]
        mesh(c, "Clock face", pts, [tuple(range(n))], mat)
    for i in range(12):
        a = i * math.tau / 12
        tube(
            c,
            "Enamel hour marker",
            [
                (x + 0.14, y + math.cos(a) * r, z + math.sin(a) * r)
                for r in (radius * 0.67, radius * 0.77)
            ],
            0.045,
            ink,
        )
    for dy, dz in [(-0.50, 0.36), (0.38, 0.57)]:
        tube(
            c,
            "Clock hand",
            [(x + 0.16, y, z), (x + 0.16, y + dy * radius, z + dz * radius)],
            0.066,
            ink,
        )


def lettering(c, value, p, size, mat):
    data = bpy.data.curves.new(value, "FONT")
    data.body = value
    data.align_x = "CENTER"
    data.size = size
    data.extrude = 0.015
    data.bevel_depth = 0.009
    ob = bpy.data.objects.new(value, data)
    c.objects.link(ob)
    ob.location = p
    ob.rotation_euler = (math.pi / 2, 0, math.pi / 2)
    data.materials.append(mat)


def station_art(c, upper):
    for ob in list(c.objects):
        if ob.type == "FONT":
            c.objects.unlink(ob)
        elif ob.type == "MESH":
            bevel(ob, 0.24)
    x, rail = (33, 9) if upper else (27.4, 16)
    deck = rail - 5.8
    # A shallow arched canopy over the two open tracks, with a rolled, snow-capped brow.
    n = 32
    for zoff, thick, mat, name in [
        (0, 1.05, red, "Vermilion canopy"),
        (1.00, 0.50, snow, "Cornice snow"),
    ]:
        verts = []
        for depth in (-20, 1.6):
            for h in (0, thick):
                for j in range(n + 1):
                    t = j / n
                    verts.append(
                        (
                            x + depth,
                            -10 + 20 * t,
                            rail + 2.75 + 4.35 * math.sin(math.pi * t) + zoff + h,
                        )
                    )
        faces = []
        m = n + 1
        for j in range(n):
            for a, b in [(0, 2 * m), (2 * m, 3 * m), (3 * m, m), (m, 0)]:
                faces.append((a + j, a + j + 1, b + j + 1, b + j))
        faces.extend([(0, 2 * m, 3 * m, m), (n, m + n, 3 * m + n, 2 * m + n)])
        ob = mesh(c, name, verts, faces, mat)
        bevel(ob, 0.20)
    # The timber gable carries the clock and closes the end of the barrel roof.
    front_x = x + 1.54
    gable = [(front_x, -9.8, rail + 2.77), (front_x, 9.8, rail + 2.77)]
    for j in range(31, -1, -1):
        y = -9.8 + 19.6 * j / 31
        gable.append((front_x, y, rail + 2.82 + 4.28 * math.cos(math.pi * y / 20)))
    mesh(c, "Clock gable", gable, [tuple(range(len(gable)))], wood)
    for j in range(-9, 10):
        top = rail + 2.78 + 4.23 * math.cos(math.pi * j / 20)
        tube(
            c,
            "Timber joint",
            [(front_x + 0.025, j, rail + 2.8), (front_x + 0.025, j, top)],
            0.027,
            cream,
        )
    for side in (-1, 1):
        rounded(
            c,
            "Portal foot",
            (x + 0.10, side * 9, (rail - 4.2 - 3.6) / 2),
            (2.5, 1.65, rail - 4.2 + 3.6),
            teal,
            0.36,
        )
        rounded(
            c,
            "Portal cheek",
            (x + 0.1, side * 9.0, rail - 1.1),
            (2.4, 1.6, 7.0),
            red,
            0.6,
        )
        rounded(
            c,
            "Portal trim",
            (x + 1.2, side * 9.0, rail - 1.1),
            (0.35, 0.32, 6.1),
            cream,
            0.15,
        )
    rounded(
        c,
        "Enamel station sign",
        (x + 1.65, 0, rail + 2.1),
        (0.60, 17.5, 2.55),
        teal,
        0.36,
    )
    lettering(c, "P E N K E N B A H N", (x + 1.98, 0, rail + 1.65), 1.35, cream)
    dial(c, (x + 1.68, 0, rail + 5.05), 1.45)
    if upper:
        # Pair of snow-covered lodge roof slopes on the public concourse.
        for sign in (-1, 1):
            a = math.radians(15) * (-sign)
            for name, z, mat, length, thickness in [
                ("Terracotta roof", 0, red, 17.3, 1.1),
                ("Fresh snow", 0.65, snow, 17.6, 0.62),
            ]:
                ob = rounded(
                    c,
                    name,
                    (0, -31 + sign * 8.2, rail + 8.6 + z),
                    (45.5, length, thickness),
                    mat,
                    0.48,
                )
                # Rotate the panel around its own centre.
                center = Vector((0, -31 + sign * 8.2, rail + 8.6 + z))
                ob.data.transform(
                    Matrix.Translation(center)
                    @ Matrix.Rotation(a, 4, "X")
                    @ Matrix.Translation(-center)
                )
        # Timber infill closes the gable above the glazed concourse.
        g = [
            (22.1, -47, rail + 6.0),
            (22.1, -15, rail + 6.0),
            (22.1, -31, rail + 10.45),
        ]
        mesh(c, "Lodge gable", g, [(0, 1, 2)], wood)
        for y in range(-45, -16, 2):
            h = rail + 10.35 - abs(y + 31) * 0.265
            tube(
                c,
                "Vertical larch boards",
                [(22.14, y, rail + 6.11), (22.14, y, h)],
                0.035,
                cream,
            )
        lettering(c, "B E R G S T A T I O N", (33.70, -30, rail + 0.1), 1.06, cream)
        for y in (-39, -23):
            rounded(
                c, "Alpine bench", (33.2, y, deck + 0.80), (1.0, 4.6, 0.34), wood, 0.12
            )
            rounded(
                c, "Bench back", (32.8, y, deck + 1.34), (0.25, 4.6, 0.64), wood, 0.10
            )
            for off in (-1.6, 1.6):
                rounded(
                    c,
                    "Bench feet",
                    (33.2, y + off, deck + 0.4),
                    (0.65, 0.32, 0.65),
                    teal,
                    0.09,
                )
        for y in (-44, -36, -28, -20):
            rounded(
                c,
                "Lantern brass",
                (32.45, y, rail - 0.66),
                (0.44, 0.46, 0.70),
                gold,
                0.12,
            )
            rounded(
                c,
                "Lantern glass",
                (32.71, y, rail - 0.69),
                (0.20, 0.33, 0.48),
                cream,
                0.08,
            )
    else:
        rounded(c, "Ticket office awning", (1, 32, 8.15), (29, 15, 1), red, 0.45)
        rounded(c, "Awning snow", (1, 32, 8.75), (28.8, 14.9, 0.45), snow, 0.20)
        lettering(c, "T A L S T A T I O N", (23.65, 4, 7.2), 1.0, cream)


def oval(c, name, center, radii, mat):
    x, y, z = center
    a, b, h = radii
    loops = []
    for lat in range(13):
        phi = -math.pi / 2 + 0.001 + lat * (math.pi - 0.002) / 12
        loops.append(
            [
                (
                    x + a * math.cos(phi) * math.cos(j * math.tau / 24),
                    y + b * math.cos(phi) * math.sin(j * math.tau / 24),
                    z + h * math.sin(phi),
                )
                for j in range(24)
            ]
        )
    return rings(c, name, loops, mat)


def riders(c):
    blush = paint("Coral blush", (0.82, 0.26, 0.17), 0.69)
    skin = paint("Rose cheeks", (0.87, 0.48, 0.28), 0.57)
    brown = paint("Chestnut", (0.33, 0.135, 0.072), 0.55)
    violet = paint("Plum knit", (0.38, 0.063, 0.235), 0.72)
    for y, z, skin_mat, hat, jacket in [
        (-0.63, -3.81, skin, red, teal),
        (0.52, -3.93, brown, gold, violet),
    ]:
        x = -1.03
        oval(c, "Parka", (x, y, z - 0.67), (0.41, 0.49, 0.60), jacket)
        oval(c, "Scarf", (x - 0.03, y, z - 0.33), (0.36, 0.41, 0.15), hat)
        oval(c, "Passenger", (x, y, z), (0.34, 0.34, 0.38), skin_mat)
        oval(c, "Nose", (x - 0.33, y, z - 0.055), (0.105, 0.093, 0.097), skin_mat)
        oval(c, "Wool cap", (x + 0.025, y, z + 0.22), (0.365, 0.37, 0.21), hat)
        oval(c, "Folded brim", (x - 0.005, y, z + 0.14), (0.38, 0.38, 0.082), hat)
        oval(c, "Pom-pom", (x + 0.035, y, z + 0.44), (0.115, 0.115, 0.11), cream)
        for off in (-0.132, 0.132):
            oval(
                c,
                "Eye white",
                (x - 0.302, y + off, z + 0.041),
                (0.049, 0.065, 0.078),
                cream,
            )
            oval(
                c,
                "Iris",
                (x - 0.345, y + off - 0.008, z + 0.037),
                (0.024, 0.041, 0.058),
                ink,
            )
            oval(
                c,
                "Catchlight",
                (x - 0.366, y + off + 0.005, z + 0.058),
                (0.010, 0.015, 0.018),
                snow,
            )
            oval(
                c,
                "Blushing cheek",
                (x - 0.253, y + off * 1.53, z - 0.065),
                (0.033, 0.073, 0.038),
                blush,
            )
        tube(
            c,
            "Smile",
            [
                (x - 0.306, y - 0.094, z - 0.14),
                (x - 0.321, y - 0.05, z - 0.163),
                (x - 0.327, y + 0.013, z - 0.168),
                (x - 0.312, y + 0.074, z - 0.153),
            ],
            0.012,
            wood,
        )
        for j in range(18):
            a = math.tau * j / 18
            tube(
                c,
                "Ribbed hat brim",
                [
                    (x + 0.36 * math.cos(a), y + 0.368 * math.sin(a), z + 0.12),
                    (x + 0.36 * math.cos(a), y + 0.368 * math.sin(a), z + 0.17),
                ],
                0.009,
                hat,
            )
        for dz in (-0.56, -0.74):
            oval(
                c, "Coat buttons", (x - 0.408, y, z + dz), (0.023, 0.036, 0.036), cream
            )
    # A mitten lifted at the window as the gondola approaches the platform.
    tube(
        c,
        "Raised sleeve",
        [(-1.03, -0.90, -4.29), (-1.1, -1.04, -4.06), (-1.13, -1.13, -3.94)],
        0.12,
        teal,
    )
    oval(c, "Mitten", (-1.13, -1.15, -3.84), (0.12, 0.11, 0.16), red)


def cabin_art(old):
    c = bpy.data.collections.new("Penkenbahn · enamel gondola")
    # Reuse the carriage and hanger attachment from the lift test.
    for ob in old.objects:
        if ob.type != "MESH":
            continue
        high = [
            f
            for f in ob.data.polygons
            if all(ob.data.vertices[i].co.z >= -2.71 for i in f.vertices)
        ]
        if not high:
            continue
        verts = []
        faces = []
        for f in high:
            start = len(verts)
            verts.extend([tuple(ob.data.vertices[i].co) for i in f.vertices])
            faces.append(tuple(range(start, len(verts))))
        mesh(c, "Carriage", verts, faces, ink)
    n = 64

    def ring(z, a, b):
        def ease(x):
            return math.copysign(abs(x) ** 0.63, x)

        return [
            (
                a * ease(math.cos(t * math.tau / n)),
                b * ease(math.sin(t * math.tau / n)),
                z,
            )
            for t in range(n)
        ]

    levels = [
        (-5.65, 0.98, 0.77),
        (-5.59, 1.56, 1.12),
        (-5.43, 1.85, 1.34),
        (-5.16, 2.02, 1.49),
        (-4.63, 2.08, 1.53),
        (-4.48, 2.08, 1.54),
        (-4.42, 2.065, 1.53),
        (-4.15, 2.11, 1.56),
        (-3.67, 2.09, 1.54),
        (-3.30, 1.99, 1.48),
        (-3.21, 1.93, 1.44),
        (-3.13, 2.035, 1.52),
        (-2.96, 2.01, 1.50),
        (-2.79, 1.78, 1.30),
        (-2.74, 1.36, 0.98),
    ]
    pane = glass.copy()
    pane.name = "Panoramic blue windscreen"
    pane.node_tree.nodes.get("Principled BSDF").inputs["Alpha"].default_value = 0.20
    surf = [
        red,
        red,
        red,
        red,
        cream,
        teal,
        pane,
        pane,
        pane,
        ink,
        gold,
        gold,
        gold,
        gold,
    ]
    hull = rings(c, "Lacquered cabin", [ring(*s) for s in levels], red)
    for mat in (cream, teal, pane, ink, gold):
        hull.data.materials.append(mat)
    for j, mat in enumerate(surf):
        for face in list(hull.data.polygons)[1 + j * n : 1 + (j + 1) * n]:
            face.material_index = hull.data.materials.find(mat.name)
    hull.data.polygons[-1].material_index = hull.data.materials.find(gold.name)
    for side in (-1, 1):
        for k in (8, 23):
            tube(
                c,
                "Wraparound window seal",
                [ring(*s)[(side * k) % n] for s in levels[6:11]],
                0.047,
                ink,
            )
        # Reflections are painted onto the curved windows and remain visible in motion.
        for start, scale in [(12, 0.74)]:
            pts = [
                ring(z, a + 0.018, b + 0.018)[(side * (start + j)) % n]
                for j, (z, a, b) in enumerate(
                    [
                        (-3.55, 2.07, 1.53),
                        (-3.55 - 0.17 * scale, 2.09, 1.54),
                        (-3.55 - 0.32 * scale, 2.10, 1.55),
                    ]
                )
            ]
            tube(c, "Sky reflection", pts, 0.019, pale)
        tube(c, "Door seam", [(0, side * s[2], s[0]) for s in levels[2:11]], 0.035, ink)
    for end in (-1, 1):
        tube(
            c,
            "Alpine crest",
            [
                (end * 2.075, -0.45, -4.77),
                (end * 2.09, -0.13, -4.51),
                (end * 2.075, 0.02, -4.65),
                (end * 2.09, 0.20, -4.5),
                (end * 2.075, 0.48, -4.77),
            ],
            0.047,
            cream,
        )
    riders(c)
    return c


def spruce():
    c = bpy.data.collections.new("Snow-laden spruce")
    rounded(c, "Trunk", (0, 0, 1.15), (0.47, 0.45, 2.4), wood, 0.12)
    n = 40
    # Interlocking bell-shaped boughs, each with a scalloped ridge of fresh snow.
    for j, (base, width, h) in enumerate(
        [(1.0, 2.08, 3.55), (2.55, 1.68, 3.13), (4.0, 1.21, 2.65), (5.15, 0.79, 2.15)]
    ):

        def bough(profile, j=j, base=base, width=width, h=h):
            loops = []
            for frac, radius, wave in profile:
                row = []
                for i in range(n):
                    t = i * math.tau / n
                    lobe = math.cos(t * 5 + j * 0.94) + 0.28 * math.cos(3 * t)
                    r = width * radius * (1 + 0.065 * lobe)
                    row.append(
                        (
                            r * math.cos(t) + 0.08 * j,
                            r * math.sin(t),
                            base + h * frac + wave * lobe,
                        )
                    )
                loops.append(row)
            return loops

        rings(
            c,
            "Fir bough",
            bough(
                [
                    (0, 0.73, 0.14),
                    (0.035, 0.97, 0.14),
                    (0.11, 1, 0.12),
                    (0.33, 0.74, 0.05),
                    (0.93, 0.03, 0),
                ]
            ),
            pine,
        )
        rings(
            c,
            "Snow on needles",
            bough(
                [
                    (0.13, 0.94, 0.18),
                    (0.17, 0.99, 0.17),
                    (0.26, 0.89, 0.12),
                    (0.53, 0.52, 0.045),
                    (0.90, 0.14, 0),
                    (1, 0.022, 0),
                ]
            ),
            snow,
        )
    return c


def plant_trees(scene, stations):
    tree = spruce()
    grove = bpy.data.collections.new("Winter firs · art placement")
    scene.collection.children.link(grove)
    ground = bpy.data.objects["Penken · bare earth"]
    bvh = BVHTree.FromObject(ground, bpy.context.evaluated_depsgraph_get())
    for ob in stations:
        for i in range(360):
            x, y = rng.uniform(-165, 155), rng.uniform(-168, 158)
            if -43 < x < 52 and -66 < y < 52 or x > -35 and abs(y) < 18:
                continue
            if i % 5 and math.sin(x * 0.075) + math.cos(y * 0.085) < 0.12:
                continue
            world = ob.matrix_world @ Vector((x, y, 0))
            hit = bvh.ray_cast((world.x, world.y, 2200), (0, 0, -1))[0]
            if hit is None:
                continue
            obj = bpy.data.objects.new("Alpine fir", None)
            grove.objects.link(obj)
            obj.instance_type = "COLLECTION"
            obj.instance_collection = tree
            obj.location = hit
            obj.rotation_euler.z = rng.random() * math.tau
            obj.scale = (rng.uniform(0.64, 1.55),) * 3
            obj.empty_display_size = 0.12


def stylize():
    global red, teal, ink, cream, gold, snow, glass, wood, pine, pale
    bpy.ops.wm.open_mainfile(filepath=str(ROOT.parent / "Penkenbahn.blend"))
    scene = bpy.context.scene
    red = paint("Persimmon lacquer", (0.72, 0.105, 0.045), 0.28)
    teal = paint("Petrol enamel", (0.025, 0.25, 0.28), 0.29)
    ink = paint("Midnight blue", (0.023, 0.058, 0.089), 0.32)
    cream = paint("Ivory enamel", (1, 0.82, 0.53), 0.36)
    gold = paint("Apricot yellow", (0.98, 0.49, 0.055), 0.28)
    snow = paint("Powder snow", (0.85, 0.955, 1), 0.77)
    glass = paint("Lagoon windows", (0.035, 0.27, 0.40), 0.17, 0.34)
    wood = paint("Cinnamon wood", (0.40, 0.16, 0.072), 0.55)
    pine = paint("Blue spruce", (0.023, 0.19, 0.17), 0.76)
    pale = paint("Glacier reflections", (0.40, 0.78, 0.85), 0.28)
    palette = {
        "Chalk aluminium": teal,
        "Concrete": wood,
        "Glazing": glass,
        "Anthracite": ink,
        "Steel": teal,
        "Larch": gold,
        "Solar glass": ink,
        "Snow": snow,
    }
    stations = list(scene.collection.children["01 · Stations"].objects)
    for obj in stations:
        old = obj.instance_collection
        with bpy.data.libraries.load(
            bpy.path.abspath(old.library.filepath), link=False
        ) as (_, dest):
            dest.collections = [old.name]
        coll = dest.collections[0]
        obj.instance_collection = coll
        for part in coll.objects:
            for slot in part.material_slots:
                key = slot.material.name.split(".")[0]
                if key in palette:
                    slot.material = palette[key]
        station_art(coll, "upper" in obj.name)
    fleet = list(scene.collection.children["04 · Cabins"].objects)
    cabin = cabin_art(fleet[0].instance_collection)
    for ob in fleet:
        ob.instance_collection = cabin
    for support in scene.collection.children["02 · Towers"].objects:
        for part in support.instance_collection.objects:
            for slot in part.material_slots:
                slot.material = teal if "Steel" in part.name else ink
    for rope in scene.collection.children["03 · Ropes"].objects:
        rope.data.materials[0] = ink
        rope.data.bevel_depth *= 1.55
    ground = bpy.data.objects["Penken · bare earth"]
    ground.data.materials.clear()
    ground.data.materials.append(snow)
    # Cool shadows in the snow separate the near piste from the ridge behind it.
    plant_trees(scene, stations)
    sun = next(o for o in scene.objects if o.type == "LIGHT" and o.data.type == "SUN")
    upper = next(o for o in stations if "upper" in o.name)
    # Low winter sunlight from camera left against a blue alpine sky.
    rot = upper.matrix_world.to_quaternion()
    sun.rotation_euler = (
        (rot @ Vector((-0.48, -0.78, -0.85))).to_track_quat("-Z", "Y").to_euler()
    )
    sun.data.energy = 3.5
    sun.data.color = (1, 0.79, 0.57)
    sun.data.angle = math.radians(10)
    world = scene.world.node_tree
    bg = world.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.40, 0.68, 1, 1)
    bg.inputs["Strength"].default_value = 0.67
    # Give the horizon and high sky different colors while keeping soft blue fill on the set.
    tex = world.nodes.new("ShaderNodeTexCoord")
    separate = world.nodes.new("ShaderNodeSeparateXYZ")
    world.links.new(tex.outputs["Generated"], separate.inputs[0])
    ramp = world.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (0.38, 0.76, 0.91, 1)
    ramp.color_ramp.elements[1].position = 0.38
    ramp.color_ramp.elements[1].color = (0.059, 0.35, 0.72, 1)
    world.links.new(separate.outputs["Z"], ramp.inputs[0])
    sky = world.nodes.new("ShaderNodeBackground")
    world.links.new(ramp.outputs["Color"], sky.inputs["Color"])
    sky.inputs["Strength"].default_value = 0.94
    light_path = world.nodes.new("ShaderNodeLightPath")
    mix = world.nodes.new("ShaderNodeMixShader")
    world.links.new(light_path.outputs["Is Camera Ray"], mix.inputs[0])
    world.links.new(bg.outputs[0], mix.inputs[1])
    world.links.new(sky.outputs[0], mix.inputs[2])
    world.links.new(mix.outputs[0], world.nodes.get("World Output").inputs["Surface"])
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    cam = scene.camera.copy()
    cam.data = cam.data.copy()
    scene.collection.objects.link(cam)
    scene.camera = cam
    eye = upper.matrix_world @ Vector((64, -21, 13))
    target = upper.matrix_world @ Vector((33, 0, 10))
    cam.location = eye
    cam.rotation_euler = (target - eye).to_track_quat("-Z", "Y").to_euler()
    cam.data.type = "PERSP"
    cam.data.lens = 23
    cam.data.clip_start = 0.2
    cam.name = "Winter · Upper arrival"
    close = bpy.data.objects.new(
        "Winter · Gondola passengers", bpy.data.cameras.new("Cabin camera")
    )
    scene.collection.objects.link(close)
    close.parent = bpy.data.objects["Cabin 01"]
    close.location = (-8.5, 6.5, -2.9)
    close.rotation_euler = (
        (Vector((0.55, 0, -3.05)) - close.location).to_track_quat("-Z", "Y").to_euler()
    )
    close.data.lens = 32
    for frame, label, camera in [
        (1, "Upper station", cam),
        (65, "Passengers", close),
        (145, "Station approach", cam),
    ]:
        scene.timeline_markers.new(label, frame=frame).camera = camera
    scene.frame_set(1)
    for area in bpy.context.screen.areas:
        if area.type == "VIEW_3D":
            shading = area.spaces.active.shading
            shading.type = "MATERIAL"
            shading.use_scene_world = True
            shading.use_scene_lights = True
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720
    scene.render.resolution_percentage = 100
    scene.cycles.samples = 20
    scene.render.filepath = "//Penkenbahn-winter.png"
    bpy.data.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(
        filepath=str(ROOT / "Penkenbahn-winter.blend"),
        compress=True,
        relative_remap=False,
    )
    bpy.ops.render.render(write_still=True)


def render_clip():
    scene = bpy.context.scene
    scene.cycles.samples = 9
    scene.render.resolution_percentage = 75
    scene.render.use_persistent_data = True
    with tempfile.TemporaryDirectory() as tmp:
        for frame in range(1, 145):
            scene.frame_set(frame)
            scene.render.filepath = str(Path(tmp) / f"{frame:03}.png")
            bpy.ops.render.render(write_still=True)
        subprocess.run(
            [
                "ffmpeg",
                "-y",
                "-loglevel",
                "error",
                "-framerate",
                "24",
                "-start_number",
                "1",
                "-i",
                str(Path(tmp) / "%03d.png"),
                "-c:v",
                "libx264",
                "-crf",
                "19",
                "-pix_fmt",
                "yuv420p",
                "-movflags",
                "+faststart",
                str(ROOT / "Penkenbahn-winter.mp4"),
            ],
            check=True,
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--clip",
        action="store_true",
        help="Also render the six-second opening sequence",
    )
    options = parser.parse_args()
    stylize()
    if options.clip:
        render_clip()
