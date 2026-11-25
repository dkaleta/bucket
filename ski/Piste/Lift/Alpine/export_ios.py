# /// script
# requires-python = "==3.11.*"
# dependencies = ["bpy==4.5.3", "Pillow>=11,<13"]
# ///
"""Bundle the Penken map and its timed cable circuit for the offline iOS view."""

import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory

import bpy
import numpy as np
from mathutils import Matrix, Vector
from PIL import Image

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[1] / "Piste" / "MapAssets"


def mobile_point(v):
    return [round(float(a), 5) for a in (v[0], v[2], -v[1])]


def write_route(scene):
    fleet = sorted(
        scene.collection.children["04 · Cabins"].objects, key=lambda o: o.name
    )
    strips = [o.animation_data.nla_tracks[0].strips[0] for o in fleet]
    curves = strips[0].action.fcurves
    fps = scene.render.fps / scene.render.fps_base
    points = []
    for x, y, z, yaw in zip(*(curve.keyframe_points for curve in curves)):
        points.append(
            [
                round((x.co.x - 1) / fps, 6),
                *mobile_point([x.co.y, y.co.y, z.co.y]),
                round(yaw.co.y, 7),
            ]
        )
    stations = {}
    for o in scene.collection.children["01 · Stations"].objects:
        upper = "upper" in o.name
        cam = scene.objects[
            "Penken · upper station overlook" if upper else "Inspect · Valley station"
        ]
        direction = cam.rotation_euler.to_quaternion() @ Vector((0, 0, 1))
        target = cam.location - direction * 130
        stations["upper" if upper else "valley"] = {
            "target": mobile_point(target),
            "direction": mobile_point(direction),
        }
    data = {
        "points": points,
        "offsets": [(1 - s.frame_start) / fps for s in strips],
        "stations": stations,
    }
    (OUT / "LiftRoute.json").write_text(json.dumps(data, separators=(",", ":")))


def emit(name, mesh, world):
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.matrix_world = world
    return obj


def flatten(group, world, deps):
    result = []
    for obj in group.objects:
        matrix = world @ obj.matrix_local
        if obj.instance_collection:
            result.extend(flatten(obj.instance_collection, matrix, deps))
        elif obj.type in ("MESH", "CURVE"):
            mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(deps))
            # The village canopy is drawn as two-sided sheets in Cycles.
            # Point their normals outwards for mobile back-face culling.
            if obj.name.startswith("Glazed lift terminal") and mesh.materials[
                0
            ].name in ("Wind-packed snow", "Alpine glass"):
                for face in mesh.polygons:
                    if len(face.vertices) > 4:
                        inward = face.normal.y * face.center.y < 0
                    else:
                        inward = face.normal.z < 0
                    if inward:
                        face.flip()
                mesh.update()
            result.append(emit(obj.name + "_mobile", mesh, matrix))
    for child in group.children:
        result.extend(flatten(child, world, deps))
    return result


def snow_firs(trees):
    # Each evergreen keeps its planted position, height and rotation. A small
    # folded mesh per whorl replaces the thousands of individual needle tips.
    verts, faces, materials = [], [], []
    for j, tree in enumerate(trees):
        for tier in range(8):
            height = 0.78 + tier * 0.71
            width = 1.65 * (1 - tier / 8) ** 0.8
            start = len(verts)
            ring = []
            for k in range(14):
                angle = k * math.tau / 14 + tier * 1.87 + j
                r = width * (1 if k % 2 else 0.60)
                ring.append(
                    (
                        r * math.cos(angle),
                        r * math.sin(angle),
                        height - (0.23 if k % 2 else 0),
                    )
                )
            local = [(0, 0, height + 1.14), *ring, (0, 0, height - 0.36)]
            verts.extend(tuple(tree.matrix_world @ Vector(v)) for v in local)
            for k in range(14):
                a, b = start + 1 + k, start + 1 + (k + 1) % 14
                faces.extend([(start, a, b), (start + 15, b, a)])
                materials.extend([int((k + tier + j) % 9 == 0), 1])
    mesh = bpy.data.meshes.new("Snow laden firs")
    mesh.from_pydata(verts, [], faces)
    for name in ("Wind-packed snow", "Fir needles"):
        mesh.materials.append(bpy.data.materials[name])
    mesh.polygons.foreach_set("material_index", np.asarray(materials, dtype=np.int32))
    return emit("Winter_firs", mesh, Matrix.Identity(4))


def terrain(ground, folder):
    mesh = ground.data.copy()
    verts = np.empty(len(mesh.vertices) * 3, np.float32)
    mesh.vertices.foreach_get("co", verts)
    xyz = verts.reshape(401, 601, 3)
    h = xyz[:, :, 2]
    # A matching elevation grid keeps the explorer camera above the slopes.
    (np.round(h[::2, ::2] * 10).astype("<i2")).tofile(OUT / "PenkenHeights.bin")
    dz, dx = np.gradient(h, 10)
    normal_y = 1 / np.sqrt(1 + dx * dx + dz * dz)
    snow = np.clip((normal_y - 0.51) / 0.30, 0, 1)
    lit = np.clip((0.8 - 0.35 * dx - 0.49 * dz) * normal_y, 0, 1)
    rock = np.array([146, 143, 141])
    ice = np.array([236, 242, 250])
    rgb = (rock + (ice - rock) * snow[..., None]) * (0.75 + 0.25 * lit[..., None])
    texture = folder / "PenkenSnow.jpg"
    Image.fromarray(rgb.astype(np.uint8)).save(texture, quality=95)
    mat = bpy.data.materials.new("Spring snow and exposed rock")
    mat.use_nodes = True
    shader = mat.node_tree.nodes["Principled BSDF"]
    shader.inputs["Roughness"].default_value = 0.93
    image = mat.node_tree.nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(str(texture))
    mat.node_tree.links.new(image.outputs["Color"], shader.inputs["Base Color"])
    mesh.materials.clear()
    mesh.materials.append(mat)
    uv = mesh.uv_layers.new(name="st")
    indices = np.empty(len(mesh.loops), np.int32)
    mesh.loops.foreach_get("vertex_index", indices)
    coords = np.stack(((xyz[:, :, 0] + 3000) / 6000, (xyz[:, :, 1] + 2000) / 4000), -1)
    uv.data.foreach_set("uv", coords.reshape(-1, 2)[indices].ravel())
    return emit("Penken_terrain", mesh, ground.matrix_world)


def export(name, objs):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objs:
        ob.select_set(True)
    bpy.ops.wm.usd_export(
        filepath=str(OUT / (name + ".usdz")),
        selected_objects_only=True,
        export_animation=False,
        export_lights=False,
        export_cameras=False,
        export_custom_properties=False,
        convert_world_material=False,
        generate_materialx_network=False,
        convert_orientation=True,
        export_global_up_selection="Y",
        export_global_forward_selection="NEGATIVE_Z",
        triangulate_meshes=True,
    )


def main():
    OUT.mkdir(exist_ok=True)
    bpy.ops.wm.open_mainfile(filepath=str(HERE / "Penkenbahn-Alpine.blend"))
    scene = bpy.context.scene
    write_route(scene)
    # Keep the source palette's diffuse, metallic and roughness values in USD's
    # portable preview shader. Blender procedural noise is offline-renderer specific.
    for mat in bpy.data.materials:
        shader = mat.node_tree.nodes.get("Principled BSDF") if mat.use_nodes else None
        if shader:
            base = shader.inputs["Base Color"]
            if base.links and base.links[0].from_node.type == "VALTORGB":
                base.default_value = base.links[0].from_node.color_ramp.evaluate(0.5)
            for socket in ("Base Color", "Normal"):
                for link in list(shader.inputs[socket].links):
                    mat.node_tree.links.remove(link)
    deps = bpy.context.evaluated_depsgraph_get()
    groups = scene.collection.children
    cabin = groups["04 · Cabins"].objects[0].instance_collection
    export("PenkenCabin", flatten(cabin, Matrix.Identity(4), deps))
    with TemporaryDirectory() as tmp:
        parts = [terrain(scene.objects["Penken · bare earth"], Path(tmp))]
        for name in (
            "01 · Stations",
            "02 · Towers",
            "03 · Ropes",
            "Terminal approach fittings",
        ):
            parts.extend(flatten(groups[name], Matrix.Identity(4), deps))
        parts.append(snow_firs(groups["Winter firs · art placement"].objects))
        export("PenkenMap", parts)


if __name__ == "__main__":
    main()
