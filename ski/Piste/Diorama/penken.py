"""Apply the village study's material and asset library to the georeferenced lift."""

from pathlib import Path

import bpy
from mathutils import Matrix, Vector


def geographic_scene(village, p, trees, cabin):
    root = Path(__file__).resolve().parent.parent / "Lift"
    with bpy.data.libraries.load(
        str(root / "Winter/Penkenbahn-winter.blend"), link=False
    ) as (src, dst):
        dst.scenes = [src.scenes[0]]
    scene = dst.scenes[0]
    scene.name = "Penkenbahn · geographic lift"
    scene["source"] = (
        "Elevation: Land Tirol, data.tirol.gv.at, CC BY 4.0. Lift geometry: © OpenStreetMap contributors."
    )
    scene["design"] = (
        "Survey-derived terrain and mapped lift alignment. Station dimensions, cable sag and tree placement are illustrative."
    )
    scene.world = village.world
    ground = next(o for o in scene.objects if o.name.startswith("Penken · bare earth"))
    ground.data.materials.clear()
    ground.data.materials.append(p["drifts"])
    replacements = {
        "Concrete": "stone",
        "Steel": "metal",
        "Glazing": "glass",
        "Larch": "timber",
        "Solar glass": "glass",
        "Chalk aluminium": "plaster",
        "Snow": "snow",
        "Anthracite": "slate",
    }
    sections = scene.collection.children
    stations = sections["01 · Stations"].objects
    for obj in stations:
        upper = "upper" in obj.name.lower()
        with bpy.data.libraries.load(
            str(root / "Assets" / ("Upper.blend" if upper else "Valley.blend")),
            link=False,
        ) as (src, dst):
            dst.collections = [
                next(
                    name
                    for name in src.collections
                    if ("upper station" if upper else "valley station") in name.lower()
                )
            ]
        asset = dst.collections[0]
        obj.instance_collection = asset
        for part in asset.objects:
            for slot in part.material_slots:
                key = slot.material.name.split(".")[0]
                if key in replacements:
                    slot.material = p[replacements[key]]
            if part.type == "MESH":
                bevel = part.modifiers.new("Rounded metal and timber edges", "BEVEL")
                bevel.width = 0.085
                bevel.segments = 2
                part.modifiers.new("Panel normals", "WEIGHTED_NORMAL")
    for ob in sections["04 · Cabins"].objects:
        ob.instance_collection = cabin
        # Body bottom at 5.65 m below the carriage, as in the terrain clearance test.
        ob.scale = (2.68, 2.68, 2.68)
    for tower in sections["02 · Towers"].objects:
        for part in tower.instance_collection.objects:
            for slot in part.material_slots:
                slot.material = p[
                    "metal"
                    if part.name.startswith("Steel")
                    else "stone"
                    if part.name.startswith("Concrete")
                    else "slate"
                ]
    for rope in sections["03 · Ropes"].objects:
        rope.data.materials[0] = p["slate"]
    for j, tree in enumerate(
        next(c for c in sections if "firs" in c.name.lower()).objects
    ):
        tree.instance_collection = trees[j % len(trees)]
    # A single camera remains interactive throughout playback.
    scene.timeline_markers.clear()
    scene.frame_set(1)
    cam = next(
        o for o in scene.objects if o.type == "CAMERA" and "Upper arrival" in o.name
    )
    upper = next(o for o in stations if "upper" in o.name.lower())
    cam.parent = None
    transform = Matrix.LocRotScale(upper.location, upper.rotation_euler, upper.scale)
    cam.location = transform @ Vector((135, -95, 56))
    target = transform @ Vector((3, -13, 7))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 120
    cam.name = "Penken · upper station overlook"
    scene.camera = cam
    scene.render.filepath = "//Penken-station.png"
    scene.render.resolution_x, scene.render.resolution_y = 1280, 800
    scene.cycles.samples = 24
    return scene
