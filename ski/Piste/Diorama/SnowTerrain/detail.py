"""Bake the zoom texture from the saved, calibrated scene. Run in Blender."""

import subprocess
import tempfile
from pathlib import Path

import bpy

source = Path(bpy.data.filepath)
here = Path(__file__).resolve().parent
if source != here / "Cirque.blend":
    raise ValueError("Open the calibrated Cirque.blend before running detail.py")
scene = bpy.context.scene
scene.render.resolution_x = scene.render.resolution_y = 8192
scene.render.resolution_percentage = 100
# Render only beauty. The 4K depth/normal master uses the same normalized rays.
scene.view_layers[0].use_pass_z = False
scene.view_layers[0].use_pass_normal = False
scene.cycles.use_auto_tile = True
scene.cycles.tile_size = 4096
scene.cycles.samples = 64
prefs = bpy.context.preferences.addons["cycles"].preferences
if "METAL" in {d[0] for d in prefs.get_device_types(bpy.context)}:
    prefs.compute_device_type = "METAL"
    prefs.refresh_devices()
    for device in prefs.devices:
        device.use = device.type == "METAL"
    if any(device.use for device in prefs.devices):
        scene.cycles.device = "GPU"
print("Detail render device:", scene.cycles.device, flush=True)
with tempfile.TemporaryDirectory(prefix="cirque-zoom-") as scratch:
    beauty = Path(scratch) / "beauty.png"
    output = Path(scratch) / "terrain-detail.ktx"
    scene.render.filepath = str(beauty)
    bpy.ops.render.render(write_still=True)
    subprocess.run(
        [
            "xcrun",
            "TextureConverter",
            "--compression_format=ASTC6x6",
            "--compression_quality=Production",
            "--gamma_in=sRGB",
            "--gamma_out=sRGB",
            "--srgb_format",
            "--max_mipmaps=14",
            "--wrap_mode=Clamp",
            "--output=" + str(output),
            str(beauty),
        ],
        check=True,
    )
    output.replace(here.parents[1] / "Piste/DepthAssets/terrain-detail.ktx")
