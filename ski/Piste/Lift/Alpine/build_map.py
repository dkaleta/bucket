# /// script
# requires-python = "==3.11.*"
# dependencies = ["bpy==4.5.3", "Pillow>=11,<13"]
# ///
"""Build the single-scene Penken map and render its map and station views."""

import math
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
DIORAMA = ROOT.parents[1] / "Diorama"
sys.path.insert(0, str(DIORAMA))
from miniatures import Geometry

# Two 3.54 m miniature tracks fit the existing 11 m gauge by a uniform scale.
TERMINAL_SCALE = 11.0 / 3.54


def fit_terminal(anchor, reference, ground, connections, palette):
    rail = 9.0 if "upper" in anchor.name else 16.0
    original_mouth = 32.0 if "upper" in anchor.name else 27.0
    # The route turns at x=-11 with a 5.5 m radius. Centre the original short
    # platform over that turn; keep the mapped station anchor at the same point.
    mount = bpy.data.collections.new(anchor.name + " · mount")
    anchor.instance_collection = mount
    terminal = bpy.data.objects.new(anchor.name + " · village terminal", None)
    mount.objects.link(terminal)
    terminal.instance_type = "COLLECTION"
    terminal.instance_collection = reference
    terminal.scale = (TERMINAL_SCALE,) * 3
    terminal.rotation_euler.z = math.pi / 2
    terminal.location = (-8.25, 0, rail - 5.8 - 1.415 * TERMINAL_SCALE)
    terminal.empty_display_size = 0.3
    # Adapt only the supports below the reference piers to the terrain.
    supports = Geometry(anchor.name + " · footings", palette)
    for side in (-1, 1):
        y = side * 3.65 * TERMINAL_SCALE
        bottom = terminal.location.z - 0.625 * TERMINAL_SCALE
        corners = [
            (terminal.location.x + dx, y + dy)
            for dx in (-3.425 * TERMINAL_SCALE, 0, 3.425 * TERMINAL_SCALE)
            for dy in (-0.64 * TERMINAL_SCALE, 0.64 * TERMINAL_SCALE)
        ]
        ground_z = []
        for x, yy in corners:
            pt = anchor.matrix_world @ Vector((x, yy, 0))
            hit = ground.ray_cast((pt.x, pt.y, 2500), (0, 0, -1))[0]
            if hit is not None:
                ground_z.append(hit.z - anchor.location.z)
        floor = min(ground_z) - 0.25
        if floor < bottom:
            supports.box(
                "stone",
                (terminal.location.x, y, (bottom + floor) / 2),
                (6.84 * TERMINAL_SCALE, 1.27 * TERMINAL_SCALE, bottom - floor + 0.02),
            )
    if supports.parts:
        mount.children.link(supports.finish())

    # Bridge the shorter hall to the ends of the outdoor carrying ropes.
    # The central guide and the original carriage trajectories already span this interval.
    approach = Geometry(anchor.name + " · approach ropes", palette)
    roof_edge = terminal.location.x + 4.55 * TERMINAL_SCALE
    for lane in (-5.5, 5.5):
        for track in (-0.62, 0.62):
            approach.rod(
                "slate",
                (roof_edge, lane + track, rail),
                (original_mouth, lane + track, rail),
                0.045,
                8,
            )
    connector = bpy.data.objects.new(anchor.name + " · approach", None)
    connections.objects.link(connector)
    connector.matrix_world = anchor.matrix_world.copy()
    connector.instance_type = "COLLECTION"
    connector.instance_collection = approach.finish()
    connector.empty_display_size = 0.25
    return terminal


def cabin_shell(old, p):
    # Retain the reference cabin's curved enamel/glass shell. Fit it under the
    # full-size 3S carriage at the original model's roof and floor elevations.
    g = Geometry("Penkenbahn · enamel cabin", p)

    def copy_faces(source, predicate, transform, key):
        for part in source.objects:
            if part.type != "MESH":
                continue
            material = key(part)
            if not material:
                continue
            verts = [v.co for v in part.data.vertices]
            for face in part.data.polygons:
                points = [verts[i] for i in face.vertices]
                if predicate(points):
                    g.surface(
                        material,
                        [transform(v) for v in points],
                        [tuple(range(len(points)))],
                        face.use_smooth,
                    )

    keymap = {p[k].name: k for k in ("red", "glass", "slate", "metal")}
    height_scale = (5.65 - 2.68) / (2.10 - 0.79)
    copy_faces(
        old,
        lambda pts: max(v.z for v in pts) <= -0.79 + 1e-5,
        lambda v: (v.y * 2.69, -v.x * 1.96, (v.z + 0.79) * height_scale - 2.68),
        lambda o: keymap.get(o.data.materials[0].name),
    )
    with bpy.data.libraries.load(
        str(ROOT.parent / "Assets/Cabin.blend"), link=False
    ) as (_, out):
        out.collections = ["Penkenbahn cabin"]
    copy_faces(
        out.collections[0],
        lambda pts: min(v.z for v in pts) >= -2.70 - 1e-5,
        lambda v: v,
        lambda o: (
            "metal"
            if o.name.startswith("Steel")
            else "slate"
            if o.name.startswith("Anthracite")
            else None
        ),
    )
    for side in (-1, 1):
        for x in (-0.54, 0.54):
            g.rod("slate", (x, side * 1.51, -4.61), (x, side * 1.47, -3.08), 0.032)
        g.box("metal", (0, side * 1.52, -4.47), (0.36, 0.07, 0.055))
    return g.finish()


def render_image(scene, output):
    scene.render.filepath = str(output)
    bpy.ops.render.render(write_still=True, scene=scene.name)
    with Image.open(output) as image:
        return image.convert("RGB")


def preview(scene, shots, stations, reference_image):
    with TemporaryDirectory() as tmp:
        frames = []
        for i, (frame, cam) in enumerate(shots):
            scene.frame_set(frame)
            scene.camera = cam
            frames.append(render_image(scene, Path(tmp) / f"{i}.png"))
    # Compare the exact source object and its fitted instance from the same angle.
    board = Image.new("RGB", (1440, 1016), (248, 248, 245))
    draw = ImageDraw.Draw(board)
    try:
        font = ImageFont.truetype("Arial.ttf", 22)
        small = ImageFont.truetype("Arial.ttf", 15)
    except OSError:
        font = ImageFont.load_default(size=22)
        small = ImageFont.load_default(size=15)
    for index, (view, label) in enumerate(
        [
            (reference_image, "Image 1  ·  village station"),
            (frames[2], "Penken  ·  upper station"),
            (frames[0], "Penken and Mayrhofen  ·  6 × 4 km"),
            (frames[1], "Mayrhofen  ·  valley station"),
        ]
    ):
        x = 16 + (index % 2) * 716
        y = 12 + (index // 2) * 502
        view.thumbnail((692, 453), Image.Resampling.LANCZOS)
        draw.text((x, y), label, font=font, fill=(35, 44, 44))
        board.paste(view, (x, y + 33))
        if index == 2:
            for station in stations:
                ndc = world_to_camera_view(scene, shots[0][1], station.location)
                px = x + ndc.x * view.width
                py = y + 33 + (1 - ndc.y) * view.height
                title = "Upper station" if "upper" in station.name else "Valley station"
                dy = -21 if "upper" in station.name else 21
                draw.ellipse((px - 3, py - 3, px + 3, py + 3), fill="#913522")
                draw.line((px, py, px - 18, py + dy), fill="#633729", width=2)
                draw.text(
                    (px - 20, py + dy),
                    title,
                    anchor="rm",
                    font=small,
                    fill="#472c23",
                    stroke_fill="white",
                    stroke_width=2,
                )
    board.save(ROOT / "Penkenbahn-Alpine-preview.jpg", quality=95)


def main():
    bpy.ops.wm.open_mainfile(filepath=str(DIORAMA / "Alpine-village.blend"))
    village = bpy.context.scene
    source_station = village.objects["Valley station"]
    reference = source_station.instance_collection
    # This rotation is measured from the camera used for Image 1, in asset space.
    reference_rotation = (
        source_station.matrix_world.to_quaternion().inverted()
        @ village.camera.matrix_world.to_quaternion()
    )
    target = Vector((0, -0.60, 3))
    source_sun = next(
        o for o in village.objects if o.type == "LIGHT" and o.data.type == "SUN"
    )
    local_sun = (
        source_station.matrix_world.to_quaternion().inverted()
        @ source_sun.matrix_world.to_quaternion()
    )
    solar_color, solar_energy, solar_angle = (
        tuple(source_sun.data.color),
        source_sun.data.energy,
        source_sun.data.angle,
    )
    direction = village.camera.matrix_world.to_quaternion() @ Vector((0, 0, 1))
    village.camera.location = source_station.matrix_world @ target + direction * 80
    village.camera.data.ortho_scale = 25
    village.render.resolution_x, village.render.resolution_y = 1280, 840
    village.cycles.samples = 16
    with TemporaryDirectory() as tmp:
        reference_image = render_image(village, Path(tmp) / "village.png")
    scene = bpy.data.scenes["Penkenbahn · geographic lift"]
    bpy.context.window.scene = scene
    scene.name = "Penkenbahn · full-scale alpine map"
    for other in list(bpy.data.scenes):
        if other != scene:
            bpy.data.scenes.remove(other)
    bpy.context.evaluated_depsgraph_get()
    scene.frame_set(1)
    bpy.context.view_layer.update()
    materials = {
        "timber": "Honey larch",
        "boards": "Weathered spruce",
        "oak": "Window joinery",
        "stone": "Gneiss masonry",
        "glass": "Alpine glass",
        "metal": "Brushed zinc",
        "snow": "Wind-packed snow",
        "red": "Vermilion enamel",
        "slate": "Graphite slate",
    }
    p = {k: bpy.data.materials[name] for k, name in materials.items()}
    stations = list(scene.collection.children["01 · Stations"].objects)
    ground_obj = scene.objects["Penken · bare earth"]
    ground = BVHTree.FromObject(ground_obj, bpy.context.evaluated_depsgraph_get())
    connections = bpy.data.collections.new("Terminal approach fittings")
    scene.collection.children.link(connections)
    fitted = {
        st: fit_terminal(st, reference, ground, connections, p) for st in stations
    }
    fleet = scene.collection.children["04 · Cabins"].objects
    cabin = cabin_shell(fleet[0].instance_collection, p)
    for ob in fleet:
        ob.instance_collection = cabin
        ob.scale = (1, 1, 1)
    overview = scene.objects["Overview from the southeast"]
    valley_cam = scene.objects["Inspect · Valley station"]
    upper_cam = scene.objects["Penken · upper station overlook"]
    for st, terminal in fitted.items():
        cam = upper_cam if "upper" in st.name else valley_cam
        mount = st.matrix_world @ Matrix.LocRotScale(
            terminal.location, terminal.rotation_euler, terminal.scale
        )
        orientation = mount.to_quaternion() @ reference_rotation
        cam.location = mount @ target + (orientation @ Vector((0, 0, 1))) * 130
        cam.rotation_euler = orientation.to_euler()
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = 25 * TERMINAL_SCALE
    sun = next(o for o in scene.objects if o.type == "LIGHT" and o.data.type == "SUN")
    upper = next(st for st in stations if "upper" in st.name)
    asset_rotation = (
        upper.matrix_world.to_quaternion()
        @ fitted[upper].rotation_euler.to_quaternion()
    )
    sun.rotation_euler = (asset_rotation @ local_sun).to_euler()
    sun.data.color, sun.data.energy, sun.data.angle = (
        solar_color,
        solar_energy,
        solar_angle,
    )
    scene.render.resolution_x, scene.render.resolution_y = 1280, 840
    scene.render.resolution_percentage = 100
    scene.cycles.samples = 20
    scene.timeline_markers.clear()
    shots = [(1, overview), (49, valley_cam), (109, upper_cam)]
    for frame, cam in [*shots, (193, overview)]:
        scene.timeline_markers.new(cam.name, frame=frame).camera = cam
    scene.frame_set(1)
    scene.camera = overview
    for a in bpy.context.screen.areas:
        if a.type == "VIEW_3D":
            view = a.spaces.active
            view.use_local_camera = False
            view.region_3d.view_location = (0, 0, 850)
            view.region_3d.view_distance = 8000
            view.region_3d.view_rotation = overview.rotation_euler.to_quaternion()
            view.region_3d.view_perspective = "CAMERA"
            view.clip_end = 30000
            view.shading.type = "MATERIAL"
            view.shading.use_scene_lights = True
            view.shading.use_scene_world = True
    scene["design"] = (
        "Full-size Penken terrain and lift. Both stops instance the original village Glazed lift terminal at a uniform scale for the 11 m track spacing."
    )
    scene.render.filepath = "//Penkenbahn-Alpine-render.png"
    bpy.data.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(
        filepath=str(ROOT / "Penkenbahn-Alpine.blend"), compress=True
    )
    preview(scene, shots, stations, reference_image)


if __name__ == "__main__":
    main()
