"""blender -b -P build.py [-- draft]. Metres, Z up, image origin top left."""

import json
import math
import sys
import tempfile
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

HERE = Path(__file__).resolve().parent
DRAFT = "draft" in sys.argv
TMP = Path(tempfile.gettempdir()) / "piste-cirque"
TMP.mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
try:
    prefs.compute_device_type = "METAL"
    prefs.refresh_devices()
    for device in prefs.devices:
        device.use = device.type == "METAL"
    if any(d.use for d in prefs.devices):
        scene.cycles.device = "GPU"
except (RuntimeError, TypeError):
    pass
if "cpu" in sys.argv:
    scene.cycles.device = "CPU"
scene.cycles.samples = 20 if DRAFT else 96
scene.cycles.adaptive_threshold = 0.04 if DRAFT else 0.012
scene.cycles.use_denoising = True
scene.cycles.denoising_input_passes = "RGB_ALBEDO_NORMAL"
scene.cycles.pixel_filter_type = "BLACKMAN_HARRIS"
scene.cycles.filter_width = 1.1
scene.cycles.max_bounces = 5
scene.cycles.diffuse_bounces = 3
scene.render.resolution_x = scene.render.resolution_y = 4096
scene.render.resolution_percentage = 20 if DRAFT else 100
scene.render.film_transparent = False
scene.unit_settings.system = "METRIC"
scene.view_settings.view_transform = "AgX"
scene.view_settings.exposure = 0.55
scene.view_settings.look = "AgX - Medium High Contrast"
scene.world = bpy.data.worlds.new("Blue skylight")
scene.world.use_nodes = True
world = scene.world.node_tree.nodes.get("Background")
world.inputs["Color"].default_value = (0.44, 0.63, 1, 1)
world.inputs["Strength"].default_value = 0.43

# Smooth alpine horns joined by swept aretes. Each horn has broad glaciated
# flanks and shorter, steeper lee faces. Everything tapers into a snowfield.
n = 661 if DRAFT else 1025
axis = np.linspace(-575, 575, n, dtype=np.float32)
x, y = np.meshgrid(axis, axis)


def noise(x, y, period, seed):
    u, v = x / period, y / period
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    u, v = u - i, v - j
    u = u * u * (3 - 2 * u)
    v = v * v * (3 - 2 * v)

    def h(i, j):
        a = np.sin(i * 127.1 + j * 311.7 + seed * 25.73) * 43758.5453
        return 2 * (a - np.floor(a)) - 1

    return (1 - v) * ((1 - u) * h(i, j) + u * h(i + 1, j)) + v * (
        (1 - u) * h(i, j + 1) + u * h(i + 1, j + 1)
    )


wx = x + 18 * noise(x, y, 129, 7) + 6 * noise(x, y, 48, 8)
wy = y + 20 * noise(x, y, 158, 9) + 5 * noise(x, y, 69, 10)


def horn(cx, cy, height, rx, ry, rot, phase):
    dx, dy = wx - cx, wy - cy
    a = (np.cos(rot) * dx + np.sin(rot) * dy) / rx
    b = (-np.sin(rot) * dx + np.cos(rot) * dy) / ry
    theta = np.arctan2(b, a)
    radial = (np.sqrt(a * a + b * b + 0.009) - 0.075) * (
        1 + 0.16 * np.cos(3 * theta + phase) + 0.07 * np.sin(5 * theta - phase)
    )
    return height * np.maximum(1 - radial, 0) ** 1.68


def join(a, b, k):
    return np.maximum(a, b) + np.maximum(k - abs(a - b), 0) ** 2 / (4 * k)


h = np.zeros_like(x)
for spec in [
    (-72, 127, 343, 361, 283, 0.48, 1.2),
    (-231, 69, 160, 224, 267, 0.59, 2.0),
    (74, 95, 208, 244, 267, -0.6, 0.4),
    (191, 155, 213, 232, 274, -0.52, 1.9),
    (280, 43, 132, 178, 230, -0.5, 2.3),
    (-257, -69, 111, 203, 239, -0.37, 1.1),
    (-95, -86, 94, 112, 235, 0.43, 1.7),
    (160, -123, 108, 153, 206, -0.62, 1.1),
    (34, -224, 38, 197, 123, 0.40, 3.3),
    (-340, 156, 74, 142, 161, 0.3, 1.3),
]:
    h = join(h, horn(*spec), 14)
# Curved secondary arêtes descend into the bowl and shelter softer snow below.
for cx, cy, length, halfwidth, direction, amplitude in [
    (-70, 121, 259, 72, -2.04, 267),
    (-60, 125, 223, 60, -0.78, 255),
    (185, 145, 199, 54, -1.23, 187),
    (-219, 70, 152, 44, -1.09, 145),
]:
    along = (wx - cx) * np.cos(direction) + (wy - cy) * np.sin(direction)
    side = -(wx - cx) * np.sin(direction) + (wy - cy) * np.cos(direction)
    t = np.clip(along / length, 0, 1)
    spine = 18 * np.sin(t * 4 + 0.2) * t + 9 * noise(x, y, 90, 18)
    width = halfwidth * (1 - 0.34 * t)
    rib = amplitude * (1 - t) ** 1.15 * np.exp(-(((side - spine) / width) ** 2))
    rib *= np.exp(-((np.minimum(along, 0) / 55) ** 2))
    h = join(h, rib, 14)
edge = np.clip(1 - (np.maximum(abs(x), abs(y)) - 425) / 110, 0, 1)
edge = edge**2 * (3 - 2 * edge)
bulk = np.clip(h / 80, 0, 1)
warp = noise(x, y, 47, 38)
strata = np.sin(0.113 * y - 0.091 * x + 0.12 * h + 2.3 * warp) + 0.42 * np.sin(
    0.26 * y - 0.18 * x + 0.21 * h + warp
)
h = (
    h
    + 12 * np.exp(-(((x - 40) / 330) ** 2) - ((y + 55) / 340) ** 2)
    + (5.2 * noise(x, y, 50, 3) + 1.8 * noise(x, y, 21, 12) + 0.54 * noise(x, y, 8, 24))
    * bulk
    + 0.39 * strata * bulk
    + 1.9 * noise(x, y, 95, 23)
) * edge
h -= 2.5 * edge
h = np.maximum(h, 0)
# Broken ribs of bedrock interrupt the snow apron. Each has a wind-rounded
# uphill shoulder and a short steep face; dimensions and placement follow the massif.
base = h.copy()
rng = np.random.default_rng(826)
for groupx, groupy, number in [
    (-89, 54, 25),
    (-179, 30, 13),
    (171, 111, 18),
    (47, 44, 9),
    (-246, -85, 9),
    (144, -143, 8),
]:
    for _ in range(number):
        px = groupx + rng.normal(0, 35)
        py = groupy + rng.normal(0, 22)
        ang = rng.uniform(-0.9, -0.25)
        lx = (x - px) * np.cos(ang) + (y - py) * np.sin(ang)
        ly = -(x - px) * np.sin(ang) + (y - py) * np.cos(ang)
        rr = (lx / rng.uniform(12, 37)) ** 2 + (ly / rng.uniform(8, 19)) ** 2
        knob = rng.uniform(5, 17) * np.clip(1 - rr, 0, 1) ** 1.45
        h = np.maximum(h, base + knob * bulk)
# Wind-drifted snowbanks taper away through the foreground valley.
for px, py, rx, ry, amp in [
    (-158, -182, 122, 31, 15),
    (82, -220, 132, 40, 19),
    (198, -147, 92, 30, 12),
    (-13, -288, 115, 28, 9),
]:
    drift = (wx - px + 0.7 * (wy - py)) / rx
    cross = (wy - py - 12 * np.sin(drift * 2.1)) / ry
    h += amp * np.exp(-(drift**2) - cross**2)
dy, dx = np.gradient(h, axis[1] - axis[0])
slope = np.hypot(dx, dy)
# Leeward faces retain deep snow. Strata and local grade break up emerging rock.
exposure = (
    slope
    + 0.39 * dx
    + 0.17 * dy
    + 0.45 * noise(x, y, 32, 31)
    + 0.11 * strata
    - 0.55 * np.clip((h - 231) / 64, 0, 1)
)
rock = np.clip((exposure - 1.34) / 0.26, 0, 1) * np.clip((h - 30) / 49, 0, 1)
rock = rock * rock * (3 - 2 * rock)
# Deposit a continuous snow mantle over bedrock. Soften the exposure field
# at the scale of a few metres before it drives both thickness and material.
for _ in range(5):
    rock = (
        4 * rock
        + np.roll(rock, 1, 0)
        + np.roll(rock, -1, 0)
        + np.roll(rock, 1, 1)
        + np.roll(rock, -1, 1)
    ) / 8
fault = noise(x + 0.24 * y, y - 0.28 * x, 14, 13) + 0.5 * noise(x, y, 6, 19)
h += rock * (2.2 * fault + 0.45 * np.sin(0.27 * y - 0.12 * x + 0.23 * h))
h += (1 - rock) ** 2 * (1.55 + 1.35 * noise(x, y, 39, 27)) * bulk
h += 0.30 * (1 - rock) * noise(x, y, 15, 16) * bulk
# Inclined beds weather into shelves. Two offset sets of joints break the beds
# into distinct faces; their sheltered recesses collect ribbons of snow.
bed_coordinate = 0.13 * h + 0.107 * y - 0.058 * x + 2.2 * noise(x, y, 58, 20)
bed_face = np.tanh(2.4 * np.sin(bed_coordinate))
joint_coordinate = 0.19 * x + 0.081 * y + 1.9 * noise(x, y, 34, 46)
joint = np.exp(-((np.sin(joint_coordinate) / 0.21) ** 2))
crag = np.clip((exposure - 0.82) / 0.8, 0, 1) * bulk
h += crag * (4.2 * bed_face - 2.6 * joint + 2.1 * noise(0.8 * x + 0.4 * y, y, 6, 37))
# Branching runnels converge downhill; their edges alternate with convex snow ribs.
drain = (
    0.066 * x
    - 0.032 * y
    + 0.004 * h
    + 2.0 * noise(x, y, 71, 28)
    + 0.55 * noise(x, y, 23, 94)
)
h -= (
    4.4
    * bulk
    * np.clip(slope, 0.1, 1.2)
    * (1 - rock * 0.7)
    * np.exp(-((np.sin(drain) / 0.28) ** 2))
)

recess = np.clip(0.51 + 0.62 * bed_face - 0.18 * joint, 0, 1)
rock = np.clip(rock * (0.68 + 0.38 * recess) + crag * (0.44 * recess - 0.19), 0, 1)
# Low, asymmetric wind lips follow the valley with a variable wavelength.
wind = 0.11 * x + 0.22 * y + 3.8 * noise(x, y, 47, 61) + 1.3 * noise(x, y, 18, 52)
drift_field = (
    np.clip(0.23 + 0.88 * noise(x, y, 77, 34), 0, 1)
    * (1 - rock)
    * np.clip(h / 35, 0, 1)
)
h += drift_field * (0.55 * np.maximum(np.cos(wind), 0) ** 3 + 0.25 * noise(x, y, 7, 77))
# Three authored chalet collections form a small hamlet on the lower snow shelf.
# The scale exaggeration keeps balconies and eaves legible in the overview.
# Each entry has a radiused, locally level foundation that blends into the drift.
huts = (
    [
        (
            "Balcony chalet",
            "Hut/Winter-chalet.blend",
            "Chalet • building",
            -91,
            -257,
            -0.50,
            3.65,
            4.2,
            3.6,
        ),
        (
            "Upper alm",
            "Alpine-village.blend",
            "Chalet 03",
            -153,
            -202,
            -0.28,
            2.65,
            4.7,
            3.8,
        ),
        (
            "East alm",
            "Alpine-village.blend",
            "Chalet 04",
            -22,
            -206,
            0.40,
            2.95,
            4.4,
            3.5,
        ),
    ]
    if "bare" not in sys.argv
    else []
)
placements = []
for name, library, collection, px, py, angle, scale, half_w, half_d in huts:
    ground = float(h[np.abs(axis - py).argmin(), np.abs(axis - px).argmin()])
    local_x = (x - px) * math.cos(angle) + (y - py) * math.sin(angle)
    local_y = -(x - px) * math.sin(angle) + (y - py) * math.cos(angle)
    outside = np.hypot(
        np.maximum(abs(local_x) - half_w * scale, 0),
        np.maximum(abs(local_y) - half_d * scale, 0),
    )
    t = np.clip(outside / (3.8 * scale), 0, 1)
    h = ground + (h - ground) * (t * t * (3 - 2 * t))
    placements.append(
        (name, library, collection, (px, py, ground - 0.16), angle, scale)
    )
z = h.astype("f")
x[:, 0], x[:, -1] = -9000, 9000
y[0, :], y[-1, :] = -9000, 9000
verts = np.stack((x, y, z), axis=-1).reshape(-1, 3)
ii = np.arange(n * n, dtype=np.int32).reshape(n, n)[:-1, :-1].ravel()
faces = np.column_stack((ii, ii + 1, ii + n + 1, ii + n)).astype("i")
mesh = bpy.data.meshes.new("Wind-carved cirque")
mesh.vertices.add(len(verts))
mesh.vertices.foreach_set("co", verts.ravel())
mesh.loops.add(faces.size)
mesh.loops.foreach_set("vertex_index", faces.ravel())
mesh.polygons.add(len(faces))
mesh.polygons.foreach_set("loop_start", np.arange(0, faces.size, 4, dtype="i"))
mesh.polygons.foreach_set("use_smooth", np.ones(len(faces), dtype=bool))
mesh.update(calc_edges=True)
obj = bpy.data.objects.new("Aiguille basin · snow and schist", mesh)
scene.collection.objects.link(obj)
sub = obj.modifiers.new("Rounded snow surface", "SUBSURF")
sub.levels = 1
sub.render_levels = 1
attr = mesh.attributes.new("rock exposure", "FLOAT", "POINT")
attr.data.foreach_set("value", rock.astype("f").ravel())

mat = bpy.data.materials.new("Windpack / banded schist")
mat.use_nodes = True
nodes = mat.node_tree.nodes
link = mat.node_tree.links.new


def node(t):
    return nodes.new(t)


def ramp(sock, entries):
    r = node("ShaderNodeValToRGB")
    for k, (at, c) in enumerate(entries):
        e = r.color_ramp.elements[k] if k < 2 else r.color_ramp.elements.new(at)
        e.position = at
        e.color = (*c, 1)
    link(sock, r.inputs[0])
    return r.outputs[0]


tc = node("ShaderNodeTexCoord").outputs["Object"]


def tex(scale, detail, rough):
    t = node("ShaderNodeTexNoise")
    link(tc, t.inputs["Vector"])
    t.inputs["Scale"].default_value = scale
    t.inputs["Detail"].default_value = detail
    t.inputs["Roughness"].default_value = rough
    return t.outputs["Fac"]


def bump(value, strength, distance):
    b = node("ShaderNodeBump")
    b.inputs["Strength"].default_value = strength
    b.inputs["Distance"].default_value = distance
    link(value, b.inputs["Height"])
    return b.outputs[0]


snow = nodes.get("Principled BSDF")
snow.inputs["Roughness"].default_value = 0.79
snow.inputs["Subsurface Weight"].default_value = 0.055
snow.inputs["Subsurface Scale"].default_value = 0.15
link(
    ramp(tex(0.016, 2, 0.48), [(0.17, (0.75, 0.84, 0.94)), (0.85, (0.97, 0.985, 1))]),
    snow.inputs["Base Color"],
)


# Metric material coordinates give the close view independent detail below
# the offline mesh spacing. A distorted planar field defines schist bedding.
def math_node(operation, a, b):
    m = node("ShaderNodeMath")
    m.operation = operation
    for socket, value in zip(m.inputs, (a, b)):
        if isinstance(value, (float, int)):
            socket.default_value = value
        else:
            link(value, socket)
    return m.outputs[0]


def directional_field(vector):
    dot = node("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    link(tc, dot.inputs[0])
    dot.inputs[1].default_value = vector
    return dot.outputs["Value"]


stripes = math_node(
    "ADD",
    directional_field((-0.17, 0.28, 0.34)),
    math_node("MULTIPLY", tex(0.055, 3, 0.52), 4.5),
)
beds = math_node("PINGPONG", stripes, 1.0)
joint_nodes = node("ShaderNodeTexVoronoi")
joint_nodes.feature = "DISTANCE_TO_EDGE"
joint_nodes.inputs["Scale"].default_value = 0.095
stretch = node("ShaderNodeVectorMath")
stretch.operation = "MULTIPLY"
link(tc, stretch.inputs[0])
stretch.inputs[1].default_value = (0.76, 1.17, 1.49)
link(stretch.outputs[0], joint_nodes.inputs["Vector"])
joints = ramp(joint_nodes.outputs["Distance"], [(0.009, (0, 0, 0)), (0.115, (1, 1, 1))])
grain = tex(0.40, 3, 0.63)
relief = math_node(
    "ADD", math_node("MULTIPLY", beds, 0.27), math_node("MULTIPLY", joints, 0.18)
)
relief = math_node("ADD", relief, math_node("MULTIPLY", grain, 0.55))
stone = node("ShaderNodeBsdfPrincipled")
stone.inputs["Roughness"].default_value = 0.84
link(
    ramp(
        relief,
        [
            (0.19, (0.07, 0.085, 0.10)),
            (0.82, (0.40, 0.36, 0.31)),
            (0.49, (0.15, 0.16, 0.165)),
        ],
    ),
    stone.inputs["Base Color"],
)
link(bump(relief, 0.41, 0.50), stone.inputs["Normal"])

# Wind-burnished streaks have continuous soft crests against the fine snow grain.
wind_phase = math_node(
    "ADD",
    directional_field((0.19, 0.51, 0.09)),
    math_node("MULTIPLY", tex(0.045, 3, 0.55), 5.6),
)
lips = math_node("POWER", math_node("PINGPONG", wind_phase, 1.0), 3)
snow_relief = math_node(
    "ADD",
    math_node("MULTIPLY", lips, 0.47),
    math_node("MULTIPLY", tex(0.77, 2, 0.5), 0.53),
)
link(bump(snow_relief, 0.34, 0.32), snow.inputs["Normal"])
expo = node("ShaderNodeAttribute")
expo.attribute_name = "rock exposure"
# A sharper snowline follows the rounded geometry, broken locally by stone grain.
grain = node("ShaderNodeMath")
grain.operation = "MULTIPLY_ADD"
link(tex(0.28, 3, 0.57), grain.inputs[0])
grain.inputs[1].default_value = 0.43
grain.inputs[2].default_value = -0.215
mask = node("ShaderNodeMath")
mask.operation = "ADD"
link(expo.outputs["Fac"], mask.inputs[0])
link(grain.outputs[0], mask.inputs[1])
mix = node("ShaderNodeMixShader")
link(ramp(mask.outputs[0], [(0.40, (0, 0, 0)), (0.49, (1, 1, 1))]), mix.inputs[0])
link(snow.outputs[0], mix.inputs[1])
link(stone.outputs[0], mix.inputs[2])
link(mix.outputs[0], nodes.get("Material Output").inputs["Surface"])
mesh.materials.append(mat)

if placements:
    hamlet = bpy.data.collections.new("Tyrolean huts")
    scene.collection.children.link(hamlet)
    for name, library, collection, position, angle, scale in placements:
        # Append only building geometry and materials, excluding the portrait studio.
        with bpy.data.libraries.load(str(HERE.parent / library), link=False) as (
            _,
            data,
        ):
            data.collections = [collection]
        hut = bpy.data.objects.new(name, None)
        hut.instance_type = "COLLECTION"
        hut.instance_collection = data.collections[0]
        hut.location = position
        hut.rotation_euler.z = angle
        hut.scale = (scale,) * 3
        hamlet.objects.link(hut)

# The outer snowfield is seamless, with no plinth or vertical cut faces.
sun = bpy.data.lights.new("Late winter sun", "SUN")
sun.energy = 3.6
sun.color = (1, 0.815, 0.645)
sun.angle = math.radians(3.2)
light = bpy.data.objects.new(sun.name, sun)
scene.collection.objects.link(light)
light.rotation_euler = Vector((1.0, -0.43, -0.78)).to_track_quat("-Z", "Y").to_euler()
cam = bpy.data.cameras.new("Plate calibration")
cam.lens = 77
cam.sensor_width = 36
cam.sensor_fit = "HORIZONTAL"
cam.clip_start = 1
cam.clip_end = 14000
eye = bpy.data.objects.new("Cirque camera", cam)
scene.collection.objects.link(eye)
scene.camera = eye
target = Vector((0.0, 14.0, 96.0))
distance = 2020
back = Vector((0.15, -0.985, 1)).normalized()
eye.location = target + distance * back
eye.rotation_euler = (-back).to_track_quat("-Z", "Y").to_euler()
scene.view_layers[0].use_pass_z = True
scene.view_layers[0].use_pass_normal = True
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGB"
scene.render.image_settings.color_depth = "8"
scene.render.filepath = str(HERE / "terrain.png")
bpy.context.view_layer.update()
if not DRAFT:
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(HERE / "Cirque.blend"), compress=True)
width = round(4096 * scene.render.resolution_percentage / 100)
if DRAFT:
    scene.render.filepath = str(
        TMP / ("draft-cpu.png" if "cpu" in sys.argv else "draft.png")
    )
    bpy.ops.render.render(write_still=True)
else:
    fx = 4096 * cam.lens / cam.sensor_width
    proj = eye.calc_matrix_camera(
        bpy.context.evaluated_depsgraph_get(), x=4096, y=4096, scale_x=1, scale_y=1
    )
    mat4 = lambda m: [list(row) for row in m]
    cfg = {
        "width": 4096,
        "height": 4096,
        "fx": fx,
        "fy": fx,
        "cx": 2048.0,
        "cy": 2048.0,
        "sceneMetersPerUnit": 1.0,
        "cameraToWorld": mat4(eye.matrix_world),
        "worldToCamera": mat4(eye.matrix_world.inverted()),
        "projectionOpenGL": mat4(proj),
        "matrixLayout": "row major",
        "coordinateSystem": "Blender world Z up; camera +X right, +Y up, -Z forward",
        "imageCoordinates": "origin upper left, pixel centers at (column + 0.5, row + 0.5)",
        "focalDistanceMeters": distance,
        "baseInclinationDegrees": math.degrees(math.asin(back.z)),
        "nearMeters": cam.clip_start,
        "farMeters": cam.clip_end,
        "normalsConvention": "Cycles world-space shading normal, signed XYZ",
    }
    refs = []
    for px, py in [
        (2048, 2048),
        (320, 512),
        (3780, 508),
        (700, 3500),
        (3910, 3744),
        (1600, 1380),
    ]:
        ray = eye.matrix_world.to_3x3() @ Vector(
            ((px + 0.5 - 2048) / fx, (2048 - py - 0.5) / fx, -1)
        )
        hit, loc, *_ = scene.ray_cast(
            bpy.context.evaluated_depsgraph_get(), eye.location, ray.normalized()
        )
        if hit:
            refs.append(
                [
                    px,
                    py,
                    (loc - eye.location).length,
                    -(eye.matrix_world.inverted() @ loc).z,
                ]
            )
    (TMP / "calibration.json").write_text(json.dumps({"camera": cfg, "rays": refs}))
    scene.render.image_settings.media_type = "MULTI_LAYER_IMAGE"
    scene.render.image_settings.file_format = "OPEN_EXR_MULTILAYER"
    scene.render.image_settings.color_depth = "32"
    scene.render.image_settings.exr_codec = "ZIP"
    scene.render.filepath = str(TMP / "passes.exr")
    bpy.ops.render.render(write_still=True)
    scene.render.image_settings.media_type = "IMAGE"
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.render.image_settings.color_depth = "8"
    bpy.data.images["Render Result"].save_render(str(HERE / "terrain.png"), scene=scene)
