# /// script
# requires-python = "==3.11.*"
# dependencies = ["bpy==4.5.3"]
# ///
"""Render overlapping perspective inputs and calibrated Y-up camera poses for Atlas."""

import json
import math
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
bpy.ops.wm.open_mainfile(filepath=str(ROOT / "Penken-panorama.blend"))
scene = bpy.context.scene
scene.frame_set(1)
cam = scene.camera
cam.data.type = "PERSP"
cam.data.sensor_fit = "HORIZONTAL"
cam.data.sensor_width, cam.data.lens = 36, 36
cam.data.clip_end = 1500
w, h = 1280, 720
scene.render.resolution_x, scene.render.resolution_y = w, h
scene.render.resolution_percentage = 100
scene.render.image_settings.file_format = "JPEG"
scene.render.image_settings.quality = 95
scene.cycles.samples = 12

# Extend the one-sided studio backdrop around the relief for the orbit.
next(
    o for o in scene.objects if o.name.startswith("Distant alpine skyline")
).hide_render = True
band = bpy.data.images.load(str(ROOT.parents[1] / "Piste/MapAssets/PenkenSky.jpg"))
mat = bpy.data.materials.new("Distant peaks")
mat.use_nodes = True
nodes, links = mat.node_tree.nodes, mat.node_tree.links
tex = nodes.new("ShaderNodeTexImage")
tex.image = band
em = nodes.new("ShaderNodeEmission")
links.new(tex.outputs["Color"], em.inputs["Color"])
links.new(em.outputs[0], nodes.get("Material Output").inputs["Surface"])
verts, faces, uvs = [], [], []
for i in range(129):
    a = 2 * math.pi * i / 128
    for z, v in [(-590, 0.005), (-200, 0.005), (0, 0.995), (590, 0.995)]:
        verts.append((280 * math.sin(a), 280 * math.cos(a), z))
        uvs.append((0.60 + 4 * i / 128, v))
    if i:
        for j in range(3):
            k = i * 4 + j
            faces.append((k - 4, k, k + 1, k - 3))
mesh = bpy.data.meshes.new("Alpine horizon")
mesh.from_pydata(verts, [], faces)
mesh.materials.append(mat)
uv = mesh.uv_layers.new(name="st")
for loop in mesh.loops:
    uv.data[loop.index].uv = uvs[loop.vertex_index]
horizon = bpy.data.objects.new("Alpine horizon", mesh)
scene.collection.objects.link(horizon)
for kind in ["shadow", "diffuse", "glossy", "transmission"]:
    setattr(horizon, "visible_" + kind, False)

out = HERE / "Views"
out.mkdir(exist_ok=True)
frames = []
world_to_y_up = Quaternion((1, 0, 0), -math.pi / 2)
target = Vector((-8, -6, 11))
for i in range(16):
    a = 2 * math.pi * i / 16
    pitch = math.radians(33 + 5 * (1 - math.cos(a)))
    radius = 176
    direction = Vector(
        (math.sin(a) * math.cos(pitch), -math.cos(a) * math.cos(pitch), math.sin(pitch))
    )
    cam.location = target + direction * radius
    rotation = (-direction).to_track_quat("-Z", "Y")
    cam.rotation_euler = rotation.to_euler()
    q = world_to_y_up @ rotation
    name = f"Penken-{i + 1:02}.jpg"
    scene.render.filepath = str(out / name)
    bpy.ops.render.render(write_still=True)
    frames.append(
        {
            "file": "Views/" + name,
            "camera": {
                "intrinsics": {
                    "fx": w,
                    "fy": w,
                    "cx": w / 2,
                    "cy": h / 2,
                    "width": w,
                    "height": h,
                },
                "extrinsics": {
                    "position": list(world_to_y_up @ cam.location),
                    "quaternion": [q.x, q.y, q.z, q.w],
                    "coordinateSystem": "rub",
                },
            },
        }
    )
(HERE / "cameras.json").write_text(json.dumps(frames, indent=2) + "\n")
