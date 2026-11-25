# /// script
# requires-python = "==3.11.*"
# dependencies = ["bpy==4.5.3", "Pillow", "scipy"]
# ///
"""Build the compact Penken art scene, portable mobile mesh and calibrated panorama."""

import json
import math
import random
import sys
import tempfile
from collections import defaultdict
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from PIL import Image
from scipy.spatial import cKDTree

HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "Piste/MapAssets"
sys.path.insert(0, str(HERE.parent))
import itertools

from miniatures import Geometry, chalet, chapel, fir, gondola, palette, station

rng = random.Random(506)
data = json.loads((ASSETS / "PenkenTrails.json").read_text())
relief = np.load(HERE / "Relief.npz")
xs, ys, h = relief["x"], relief["y"], relief["z"]


def height(x, y):
    u = np.clip((x - xs[0]) * 2, 0, len(xs) - 1.001)
    v = np.clip((y - ys[0]) * 2, 0, len(ys) - 1.001)
    i = u.astype(int)
    j = v.astype(int)
    return (h[j, i] * (1 - u + i) + h[j, i + 1] * (u - i)) * (1 - v + j) + (
        h[j + 1, i] * (1 - u + i) + h[j + 1, i + 1] * (u - i)
    ) * (v - j)


def dense(points, step=0.30):
    out = []
    for a, b in itertools.pairwise(points):
        count = max(1, math.ceil(math.dist(a, b) / step))
        out.extend(np.linspace(a, b, count, endpoint=False))
    return np.asarray([*out, points[-1]])


def geom(name):
    return Geometry(name, p)


def finish(g):
    c = g.finish()
    for o in list(c.objects):
        scene.collection.objects.link(o)
    return list(c.objects)


def instance(name, col, x, y, z, rot, scale):
    o = bpy.data.objects.new(name, None)
    scene.collection.objects.link(o)
    o.instance_type = "COLLECTION"
    o.instance_collection = col
    o.location = (x, y, z)
    o.rotation_euler.z = rot
    o.scale = (scale,) * 3
    return o


def portable(mat):
    shader = mat.node_tree.nodes.get("Principled BSDF")
    base = shader.inputs["Base Color"]
    if base.links and base.links[0].from_node.type == "VALTORGB":
        base.default_value = base.links[0].from_node.color_ramp.evaluate(0.5)
    for k in ("Base Color", "Normal"):
        for link in list(shader.inputs[k].links):
            mat.node_tree.links.remove(link)


def flat(name, color):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*color, 1)
    m.use_nodes = True
    sh = m.node_tree.nodes["Principled BSDF"]
    sh.inputs["Base Color"].default_value = (*color, 1)
    sh.inputs["Roughness"].default_value = 0.82
    return m


bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.name = "Mayrhofen • Penken piste panorama"
p = palette()
for key, col in {
    "easy": (0.006, 0.19, 0.83),
    "intermediate": (0.83, 0.032, 0.029),
    "advanced": (0.03, 0.029, 0.045),
    "groomed": (0.91, 0.95, 0.99),
    "cable": (0.042, 0.052, 0.067),
    "liftsteel": (0.34, 0.36, 0.36),
    "roadbed": (0.32, 0.36, 0.42),
}.items():
    p[key] = flat(key, col)
# Create a georeferenced relief texture, mixing exposed stone into steep snow.
dy, dx = np.gradient(h, 0.5)
slope = np.hypot(dx, dy)
xx, yy = np.meshgrid(xs, ys)
ripple = (
    np.sin(xx * 1.33 + yy * 0.71)
    + 0.55 * np.sin(-xx * 2.34 + yy * 3.11)
    + 0.4 * np.cos(xx * 4.3 - yy * 2.1)
)
rock = np.clip((slope - 0.86 + 0.16 * ripple) * 1.65, 0, 1) * np.clip(
    (yy - 32) / 12, 0, 1
)
shade = np.clip((0.82 - 0.31 * dx - 0.25 * dy) / np.sqrt(1 + slope * slope), 0, 1)
rgb = (
    np.array([232, 238, 249]) * (1 - rock[..., None])
    + np.array([141, 134, 129]) * rock[..., None]
) * (0.80 + 0.20 * shade[..., None])
texture = HERE / "Relief.jpg"
Image.fromarray(np.flipud(np.clip(rgb, 0, 255).astype(np.uint8))).resize(
    (996, 836), Image.Resampling.BICUBIC
).save(texture, quality=94)
groundmat = flat("Snowfields and rock", (0.8, 0.85, 0.94))
nt = groundmat.node_tree
tex = nt.nodes.new("ShaderNodeTexImage")
tex.image = bpy.data.images.load(str(texture))
tex.image.pack()
nt.links.new(tex.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
texture.unlink()


# One unit is an illustration unit throughout; USD and trails share the same transform.
def terrain():
    points = np.stack((xx, yy, h), axis=-1)
    ids = np.arange(h.size).reshape(h.shape)
    faces = np.stack((ids[:-1, :-1], ids[:-1, 1:], ids[1:, 1:], ids[1:, :-1]), axis=-1)
    mesh = bpy.data.meshes.new("Penken relief")
    mesh.from_pydata(
        points.reshape(-1, 3).tolist(),
        [],
        faces.reshape(-1, 4).tolist(),
        shade_flat=False,
    )
    uv = mesh.uv_layers.new(name="st")
    loop = np.empty(len(mesh.loops), np.int32)
    mesh.loops.foreach_get("vertex_index", loop)
    coords = np.stack(
        ((xx - xs[0]) / (xs[-1] - xs[0]), (yy - ys[0]) / (ys[-1] - ys[0])), axis=-1
    ).reshape(-1, 2)
    uv.data.foreach_set("uv", coords[loop].astype("f").ravel())
    mesh.materials.append(groundmat)
    obj = bpy.data.objects.new("Snow relief", mesh)
    scene.collection.objects.link(obj)
    return obj


static = [terrain()]


def ribbon(g, key, pts, width, offset):
    tangent = np.gradient(pts, axis=0)
    lens = np.linalg.norm(tangent, axis=1)
    norm = np.stack((-tangent[:, 1], tangent[:, 0]), axis=-1) / np.maximum(
        lens[:, None], 1e-8
    )
    xy = np.stack((pts + norm * width / 2, pts - norm * width / 2), axis=1).reshape(
        -1, 2
    )
    verts = np.column_stack((xy, height(xy[:, 0], xy[:, 1]) + offset))
    g.surface(
        key,
        verts,
        [(i, i + 1, i + 3, i + 2) for i in range(0, len(verts) - 2, 2)],
        True,
    )


def bpoint(row):
    return np.asarray([row[0], -row[2], row[1]])


def mobile(row):
    return [round(float(row[0]), 4), round(float(row[2]), 4), round(-float(row[1]), 4)]


routes = []
display = {"lifts": {}, "runs": {}}
for r in data["runs"]:
    g = geom("Piste " + r["id"])
    parts = []
    for line in r["lines"]:
        pts = dense([bpoint(q)[:2] for q in line["map"]])
        routes.extend(pts)
        ribbon(g, "groomed", pts, 1.24, 0.085)
        ribbon(g, r["grade"], pts, 0.38, 0.22)
        parts.append([mobile([x, y, height(x, y) + 0.17]) for x, y in pts[::3]])
        parts[-1].append(mobile([*pts[-1], height(*pts[-1]) + 0.17]))
    display["runs"][r["id"]] = parts
    static += finish(g)
fircols = [fir(p, i + 810) for i in range(2)]
with bpy.data.libraries.load(
    str(HERE.parent / "Hut/Winter-chalet.blend"), link=False
) as (_, imported):
    imported.collections = ["Chalet • building"]
village_hut = imported.collections[0]
hutcols = [
    chalet(p, "Mountain chalet " + str(i), 8 + i, 6.4, 2, 37 + i).finish()
    for i in range(2)
]
church = chapel(p)
terminal = station(p, "Snow vault terminal")
cab = gondola(p)
# Correct the outward winding of the single-sheet vault for real-time rendering.
for o in terminal.objects:
    if o.data.materials[0] in (p["snow"], p["glass"]):
        for f in o.data.polygons:
            if f.normal.z < 0 if len(f.vertices) == 4 else f.center.y * f.normal.y < 0:
                f.flip()
        o.data.update()
hero = []
cabins = []
clear = list(routes)
liftGeometry = geom("Lift cables and support towers")
seat_mesh = geom("Open chair")
seat_mesh.rod("liftsteel", (0, 0, 0), (0, 0, -0.59), 0.043)
seat_mesh.box("cable", (0, 0, -0.70), (0.76, 0.36, 0.12))
seat_mesh.box("cable", (0, 0.14, -0.55), (0.76, 0.07, 0.30))
seat = seat_mesh.finish()
scene.render.fps = 24
scene.frame_end = 84 * scene.render.fps
for l in data["lifts"]:
    points = np.array([bpoint(q) for q in l["map"]])
    xy = dense(points[:, :2], 0.4)
    clear.extend(xy)
    d = xy[-1] - xy[0]
    d /= np.linalg.norm(d)
    side = np.array([-d[1], d[0]])
    gond = l["kind"] in ("gondola", "mixed_lift")
    sc = 0.44 if l["name"] == "Penkenbahn" else 0.28
    angle = math.atan2(-d[0], d[1])
    for j, q in enumerate([xy[0], xy[-1]]):
        hero.append(
            instance(
                l["name"] + " terminal",
                terminal,
                *q,
                height(*q),
                angle + j * math.pi,
                sc,
            )
        )
    idx = np.unique(
        np.linspace(0, len(xy) - 1, max(3, round(len(xy) / 17))).astype(int)
    )
    z = height(xy[:, 0], xy[:, 1])
    rail = z[idx] + (2.8 if gond else 2.15)
    rail[0] = z[0] + sc * 4.5
    rail[-1] = z[-1] + sc * 4.5
    for j, i in enumerate(idx[1:-1], 1):
        q = xy[i]
        foot = (*q, z[i] - 0.14)
        top = (*q, rail[j])
        liftGeometry.rod("liftsteel", foot, top, 0.097, 8)
        liftGeometry.rod(
            "cable",
            (*list(q - side * 0.64), rail[j]),
            (*list(q + side * 0.64), rail[j]),
            0.084,
            6,
        )
    full = []
    for j, (a, b) in enumerate(itertools.pairwise(idx)):
        t = np.arange(b - a) / (b - a)
        zz = rail[j] * (1 - t) + rail[j + 1] * t - 0.14 * 4 * t * (1 - t)
        full.extend(np.column_stack((xy[a:b], np.maximum(zz, z[a:b] + 0.9))))
    full = np.array([*full, [*xy[-1], rail[-1]]])
    for sign in (-1, 1):
        lane = full.copy()
        lane[:, :2] += sign * side * 0.48
        for a, b in itertools.pairwise(lane):
            liftGeometry.rod("cable", a, b, 0.050, 6)
    display["lifts"][l["id"]] = [mobile(q) for q in full]
    # Keep the editable scene playable too. Each vehicle uses its own phase of
    # the same loop; both lane transfers take place beneath the terminal vault.
    offset = np.array([*side, 0]) * 0.48
    circuit = np.vstack((full + offset, full[::-1] - offset, full[0] + offset))
    period = (84 if l["name"] == "Penkenbahn" else 64) * scene.render.fps
    times = np.linspace(0, period, len(circuit))
    count = 5 if gond else 4
    for j in range(count):
        vehicle = instance(
            l["name"] + " carrier",
            cab if gond else seat,
            *circuit[0],
            angle,
            0.50 if gond else 1,
        )
        cabins.append(vehicle)
        action = bpy.data.actions.new(vehicle.name + " • circuit")
        vehicle.animation_data_create().action = action
        for axis in range(3):
            curve = action.fcurves.new("location", index=axis)
            curve.keyframe_points.add(len(circuit))
            keys = np.column_stack(
                (1 + times - j * period / count, circuit[:, axis])
            ).astype("f")
            curve.keyframe_points.foreach_set("co", keys.ravel())
            for k in curve.keyframe_points:
                k.interpolation = "LINEAR"
            curve.modifiers.new("CYCLES")
            curve.update()
static += finish(liftGeometry)
scene.frame_set(1)
# Foreground village and the huts at the interchange are artistic landmarks.
village = [
    (-62, -34),
    (-58, -38),
    (-52, -40),
    (-47, -36),
    (-62, -23),
    (-67, -29),
    (-49, -25),
    (-45, -30),
    (-55, -20),
]
for i, (x, y) in enumerate(
    village + [(-32, 10), (-37, 4), (-4, 14), (35, -1), (14, -24)]
):
    asset = (
        church if i == 2 else village_hut if i in (0, 3, 5, 6, 8, 9) else hutcols[i % 2]
    )
    factor = 0.67 if i < len(village) else 0.37
    hero.append(
        instance(
            "Alpine chalet" if asset != church else "Village chapel",
            asset,
            x,
            y,
            height(x, y) - 0.10,
            rng.uniform(-0.55, 0.3),
            factor,
        )
    )
    clear.extend([(x + u, y + v) for u in (-2.4, 0, 2.4) for v in (-1.8, 0, 1.8)])
road = geom("Mayrhofen village lane")
roadpts = dense(
    [
        (-80, -41),
        (-69, -37),
        (-64, -33),
        (-56, -33),
        (-51, -35),
        (-44, -33),
        (-40, -29),
    ],
    0.35,
)
ribbon(road, "roadbed", roadpts, 1.05, 0.08)
static += finish(road)
clear.extend(roadpts)
obstacles = cKDTree(clear)
trees = []
for _ in range(5200):
    x, y = rng.uniform(-96, 94), rng.uniform(-60, 68)
    mask = (
        math.sin(x * 0.26 + y * 0.21)
        + 0.75 * math.sin(x * 0.15 - y * 0.29)
        + 0.60 * math.sin(y * 0.44)
    )
    if mask < 0.22 or rng.random() < 0.25 or (y > 35 and height(x, y) > 29):
        continue
    sc = rng.uniform(0.40, 0.75)
    if obstacles.query((x, y))[0] < 1.55 + sc:
        continue
    trees.append((x, y, float(height(x, y)) - 0.09, sc, rng.uniform(0, 6.28)))
    if len(trees) >= 1600:
        break
treeobjs = [
    instance("Snow fir", fircols[i % 2], x, y, z, rot, sc)
    for i, (x, y, z, sc, rot) in enumerate(trees)
]


def mapped_material(name, path, alpha=False):
    mat = flat(name, (1, 1, 1))
    nodes = mat.node_tree.nodes
    texture = nodes.new("ShaderNodeTexImage")
    texture.image = bpy.data.images.load(str(path))
    texture.image.pack()
    shader = nodes["Principled BSDF"]
    mat.node_tree.links.new(texture.outputs["Color"], shader.inputs["Base Color"])
    if alpha:
        mat.node_tree.links.new(texture.outputs["Alpha"], shader.inputs["Alpha"])
    return mat


def bake_mobile_materials(directory, markings):
    # An overhead render gives the relief a view-independent UV lightmap.
    # Hidden architecture and branches still cast their original Cycles shadows.
    ground = static[0]
    backdrop.hide_render = True
    visible = {ground, *markings}
    for ob in bpy.data.objects:
        if ob.type in {"MESH", "EMPTY"} and ob not in visible:
            ob.visible_camera = False
    cam.location = ((xs[-1] + xs[0]) / 2, (ys[-1] + ys[0]) / 2, 200)
    cam.rotation_euler = (0, 0, 0)
    cam.data.ortho_scale = float(xs[-1] - xs[0])
    scene.render.resolution_x = 3072
    scene.render.resolution_y = round(3072 * (ys[-1] - ys[0]) / cam.data.ortho_scale)
    scene.render.filepath = str(directory / "PenkenSnow.jpg")
    scene.cycles.samples = 14
    bpy.ops.render.render(write_still=True)
    ground.data.materials[0] = mapped_material(
        "Baked winter light", scene.render.filepath
    )

    # Photograph one tier of the detailed Blender fir. The mobile trees wrap
    # its individual needles and snow pads around overlapping 3D crowns.
    cluster = fir(p, 810, tiers=[2])
    for ob in scene.objects:
        if ob.type in {"MESH", "EMPTY"}:
            ob.hide_render = True
    for ob in cluster.objects:
        if ob.data.materials[0] != p["boards"]:
            scene.collection.objects.link(ob)
    cam.location = (0, 0, 5)
    cam.data.ortho_scale = 3.5
    scene.render.resolution_x = scene.render.resolution_y = 256
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = str(directory / "FirBoughs.png")
    scene.cycles.samples = 32
    bpy.ops.render.render(write_still=True)
    return mapped_material("Snow and needles", scene.render.filepath, alpha=True)


def mobile_trees(material):
    sides = 12
    angles = np.arange(sides) * 2 * math.pi / sides
    verts, faces, uv = [], [], []
    for x, y, z, scale, rotation in trees:
        for tier in range(9):
            radius = (1 - tier / 9) ** 0.79 * 1.70 * scale
            level = z + (0.78 + tier * 0.65) * scale
            phase = rotation + tier * 1.87
            c, s = np.cos(angles + phase), np.sin(angles + phase)
            start = len(verts)
            verts.append((x, y, level + 0.68 * scale))
            uv.append((0.5, 0.5))
            for fraction in (0.62, 1.0):
                for i in range(sides):
                    verts.append(
                        (
                            x + radius * fraction * c[i],
                            y + radius * fraction * s[i],
                            level + (0.68 - 0.91 * fraction) * scale,
                        )
                    )
                    uv.append(
                        (
                            0.5 + fraction * math.cos(angles[i]) / 2,
                            0.5 + fraction * math.sin(angles[i]) / 2,
                        )
                    )
            for i in range(sides):
                a = start + 1 + i
                b = start + 1 + (i + 1) % sides
                faces.extend([(start, a, b), (a, a + sides, b + sides, b)])
    mesh = bpy.data.meshes.new("Fir crowns")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(material)
    coords = mesh.uv_layers.new(name="st")
    vi = np.empty(len(mesh.loops), np.int32)
    mesh.loops.foreach_get("vertex_index", vi)
    coords.data.foreach_set("uv", np.asarray(uv, dtype=np.float32)[vi].ravel())
    ob = bpy.data.objects.new("Snow-covered firs", mesh)
    scene.collection.objects.link(ob)
    return ob


world = bpy.data.worlds.new("Glacier sky")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.49, 0.65, 0.93, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.74
bpy.ops.object.light_add(type="SUN")
sun = bpy.context.object
sun.rotation_euler = Vector((0.75, 0.62, -1.05)).to_track_quat("-Z", "Y").to_euler()
sun.data.color = (1, 0.82, 0.62)
sun.data.energy = 3.65
sun.data.angle = 0.085
bpy.ops.object.camera_add()
cam = bpy.context.object
target = Vector((0, 4, 17.5))
cam.location = target + Vector((0, -164, 103))
cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
cam.data.type = "ORTHO"
cam.data.ortho_scale = 155
cam.data.clip_end = 700
scene.camera = cam
# A distant illustrated skyline backs the compressed, mapped terrain in the
# opening composition. The packed plate is a studio backdrop, never a GPS surface.
viewrot = cam.rotation_euler.to_quaternion()
center = target + viewrot @ Vector((0, 27, -170))
mesh = bpy.data.meshes.new("Scenic backdrop")
mesh.from_pydata(
    [
        tuple(center + viewrot @ Vector((x, y, 0)))
        for x, y in [(-89, -29.67), (89, -29.67), (89, 29.67), (-89, 29.67)]
    ],
    [],
    [(0, 1, 2, 3)],
)
uv = mesh.uv_layers.new(name="st")
for v, coord in zip(uv.data, [(0, 0), (1, 0), (1, 1), (0, 1)]):
    v.uv = coord
m = bpy.data.materials.new("Illustrated distant summits")
m.use_nodes = True
nt = m.node_tree
im = nt.nodes.new("ShaderNodeTexImage")
im.image = bpy.data.images.load(str(HERE / "Alpine-skyline.jpg"))
im.image.pack()
em = nt.nodes.new("ShaderNodeEmission")
nt.links.new(im.outputs["Color"], em.inputs["Color"])
nt.links.new(em.outputs[0], nt.nodes["Material Output"].inputs["Surface"])
mesh.materials.append(m)
backdrop = bpy.data.objects.new("Distant alpine skyline • illustration", mesh)
scene.collection.objects.link(backdrop)
backdrop.visible_shadow = False
backdrop.visible_diffuse = False
backdrop.visible_glossy = False
scene.render.engine = "CYCLES"
scene.cycles.samples = 23
scene.cycles.use_denoising = True
scene.view_settings.exposure = 0.23
scene.view_settings.view_transform = "AgX"
scene.view_settings.look = "AgX - Medium High Contrast"
scene.render.resolution_x, scene.render.resolution_y = 1980, 1380
scene.render.resolution_percentage = 100
scene.render.filepath = "//Penken-winter.jpg"
scene.render.image_settings.file_format = "JPEG"
scene.render.image_settings.quality = 94
for a in bpy.context.screen.areas:
    if a.type == "VIEW_3D":
        s = a.spaces.active
        s.region_3d.view_perspective = "CAMERA"
        s.region_3d.view_location = target
        s.region_3d.view_distance = 158
        s.overlay.show_overlays = False
        s.shading.color_type = "MATERIAL"
bpy.context.preferences.filepaths.save_version = 0
scene["attribution"] = (
    "Lift and piste traces © OpenStreetMap contributors (ODbL); modified elevation data Land Tirol, CC BY 4.0. Layout and landmarks are illustrative."
)
if "--mobile" not in sys.argv:
    bpy.ops.wm.save_as_mainfile(
        filepath=str(HERE / "Penken-panorama.blend"), compress=True
    )
bpy.context.view_layer.update()
display["camera"] = {
    "target": mobile(target),
    "width": 155,
    "pitch": math.atan2(103, 164),
    "aspect": 1980 / 1380,
}
(ASSETS / "PanoramaLines.json").write_text(json.dumps(display, separators=(",", ":")))
# Render the illustrated overview while the original detailed assets are active.
for o in cabins:
    o.hide_render = True
if "--mobile" not in sys.argv:
    bpy.ops.render.render(write_still=True)
# Paint the groomed lanes directly onto the relief to avoid depth flicker.
markings = {
    ob for ob in static if ob.name.startswith(("Piste ", "Mayrhofen village lane"))
}
with tempfile.TemporaryDirectory() as directory:
    foliage = bake_mobile_materials(Path(directory), markings)
static = [ob for ob in static if ob not in markings]
# A continuous band of distant scenery can wrap through a full turn.
image = Image.open(HERE / "Alpine-skyline.jpg").convert("RGB")
image.thumbnail((2048, 1024))
# At shallow camera pitches the sky extends above the artwork. Fade the
# border to one sky colour so a clamped sampler never stretches cloud streaks.
pixels = np.asarray(image, dtype=float).copy()
for edge, count in [(0, 0.16), (-1, 0.09)]:
    span = round(count * image.height)
    color = pixels[edge].mean(axis=0) if edge == 0 else np.array([211, 215, 222])
    for i in range(span):
        row = i if edge == 0 else -1 - i
        t = i / span
        pixels[row] = pixels[row] * t + color * (1 - t)
# Overlap the two ends instead of reflecting a mountain at the seam.
overlap = image.width // 6
t = np.linspace(0, 1, overlap)[None, :, None]
t = t * t * (3 - 2 * t)
join = pixels[:, -overlap:] * (1 - t) + pixels[:, :overlap] * t
band = np.concatenate((join, pixels[:, overlap:-overlap]), axis=1)
Image.fromarray(band.astype(np.uint8)).save(ASSETS / "PenkenSky.jpg", quality=92)
for m in bpy.data.materials:
    if (
        m.use_nodes
        and m not in (static[0].data.materials[0], foliage)
        and m.node_tree.nodes.get("Principled BSDF")
    ):
        portable(m)
deps = bpy.context.evaluated_depsgraph_get()
bpy.context.view_layer.update()
# Combine architectural instances by material to bound the number of draw calls.
batches = defaultdict(list)
for obj in hero:
    for part in obj.instance_collection.all_objects:
        if part.type != "MESH":
            continue
        mesh = part.data
        mat = mesh.materials[0]
        worldmat = obj.matrix_world @ part.matrix_local
        batches[mat].append((mesh, worldmat))
for mat, entries in batches.items():
    verts = []
    faces = []
    for mesh, matrix in entries:
        offset = len(verts)
        verts.extend([tuple(matrix @ v.co) for v in mesh.vertices])
        faces.extend(
            [tuple(offset + i for i in poly.vertices) for poly in mesh.polygons]
        )
    mesh = bpy.data.meshes.new(mat.name)
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    ob = bpy.data.objects.new("Architecture " + mat.name, mesh)
    scene.collection.objects.link(ob)
    static.append(ob)
static.append(mobile_trees(foliage))
bpy.ops.object.select_all(action="DESELECT")
for o in static:
    o.hide_render = False
    o.visible_camera = True
    o.select_set(True)
bpy.ops.wm.usd_export(
    filepath=str(ASSETS / "PenkenPanorama.usdz"),
    selected_objects_only=True,
    export_lights=False,
    export_cameras=False,
    export_animation=False,
    export_custom_properties=False,
    convert_world_material=False,
    generate_materialx_network=False,
    convert_orientation=True,
    export_global_up_selection="Y",
    export_global_forward_selection="NEGATIVE_Z",
    triangulate_meshes=True,
)
