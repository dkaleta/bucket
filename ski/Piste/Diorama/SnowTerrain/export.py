# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy","OpenEXR","pillow"]
# ///
"""Extract aligned data passes and build the spatially sampled iOS depth asset."""

import json
import shutil
import tempfile
from pathlib import Path

import numpy as np
import OpenEXR
from PIL import Image

here = Path(__file__).resolve().parent
tmp = Path(tempfile.gettempdir()) / "piste-cirque"
app = here.parents[1] / "Piste/DepthAssets"
report = json.loads((tmp / "calibration.json").read_text())
cfg = report["camera"]
layers = OpenEXR.File(str(tmp / "passes.exr"), separate_channels=True)
channels = {name: c for part in layers.parts for name, c in part.channels.items()}


def channel(suffix):
    return next(c.pixels for key, c in channels.items() if key.endswith(suffix))


raw = channel(".Depth.Z")
normal = {axis: channel(".Normal." + axis) for axis in "XYZ"}
assert raw.shape == (4096, 4096) == Image.open(here / "terrain.png").size
assert raw.dtype == np.float32 and all(
    c.shape == raw.shape and c.dtype == raw.dtype for c in normal.values()
)
# Compare registered first-surface hits against exact Blender scene raycasts.
ray = np.array(report["rays"])
observed = raw[ray[:, 1].astype(int), ray[:, 0].astype(int)]
errors = np.median(abs(observed[:, None] - ray[:, 2:]), axis=0)
radial = errors[0] < errors[1]
assert errors.min() < 2.0, (errors, observed, ray)
cfg["depthConvention"] = (
    "metric distance along unit eye ray"
    if radial
    else "positive axial distance along camera -Z"
)
cfg["invalidDepth"] = "non-finite, <= 0, or beyond farMeters"
cfg["depthChannel"] = "Z"
cfg["normalChannels"] = ["X", "Y", "Z"]
cfg["runtimeDepthConvention"] = (
    "positive axial metres in little-endian float32, row-major top to bottom"
)
grid = 513
cfg["sampleGrid"] = grid
cfg["sampleRule"] = "source pixel index = round(i * (dimension - 1) / (sampleGrid - 1))"
header = {"compression": OpenEXR.ZIP_COMPRESSION, "type": OpenEXR.scanlineimage}
OpenEXR.File(header, {"Z": raw}).write(str(here / "depth.exr"))
OpenEXR.File(header, normal).write(str(here / "normals.exr"))
ids = np.rint(np.linspace(0, 4095, grid)).astype(int)
depth = raw[np.ix_(ids, ids)].copy()
if radial:
    xs = (ids + 0.5 - cfg["cx"]) / cfg["fx"]
    ys = (ids + 0.5 - cfg["cy"]) / cfg["fy"]
    depth /= np.sqrt(1 + xs[None, :] ** 2 + ys[:, None] ** 2)
depth[(depth <= 0) | (depth > cfg["farMeters"]) | ~np.isfinite(depth)] = 0
cfg["depthRangeMeters"] = np.percentile(depth[depth > 0], [1, 99]).tolist()
cfg["calibrationMedianErrorMeters"] = float(errors.min())
(here / "camera.json").write_text(json.dumps(cfg, indent=2) + "\n")
app.mkdir(exist_ok=True)
for name in ("camera.json", "terrain.png"):
    shutil.copyfile(here / name, app / name)
depth.astype("<f4").tofile(app / "terrain-depth.f32")
print(
    f"Verified {len(ray)} scene rays. Depth convention: {cfg['depthConvention']}. Errors (range, axial) {errors}."
)
