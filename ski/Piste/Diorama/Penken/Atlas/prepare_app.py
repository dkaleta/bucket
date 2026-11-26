# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "scipy", "OpenEXR"]
# ///
"""Register the Atlas SPZ to the piste map and pack its Gaussians for Metal.

Run with the Viewfinder session ZIP as the only argument. It contains the
estimated cameras and their corresponding axial depths. The known Blender
cameras describe the same pixels in map coordinates.
"""

import gzip
import json
import struct
import sys
import tempfile
import zipfile
from pathlib import Path

import numpy as np
import OpenEXR
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation

HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[2] / "Piste/MapAssets"


def register(archive):
    src = json.loads((HERE / "cameras.json").read_text())
    dst = json.loads(archive.read("cameras.json"))
    traces = json.loads((ASSETS / "PanoramaLines.json").read_text())
    landmarks = np.vstack(
        [line for run in traces["runs"].values() for line in run]
        + list(traces["lifts"].values())
    )
    observations = []
    for original, atlas in zip(src, dst, strict=True):
        assert Path(original["file"]).stem.lower() in atlas["imageAsset"]["url"].lower()
        camera = original["camera"]
        pose = camera["extrinsics"]
        local = (landmarks - pose["position"]) @ Rotation.from_quat(
            pose["quaternion"]
        ).as_matrix()
        k = camera["intrinsics"]
        pixels = local[:, :2] / -local[:, 2:] * [k["fx"], -k["fy"]] + [k["cx"], k["cy"]]
        with tempfile.TemporaryDirectory() as tmp:
            depth = next(
                iter(
                    OpenEXR.File(
                        archive.extract(atlas["depth"]["depthAsset"]["url"], tmp)
                    )
                    .channels()
                    .values()
                )
            ).pixels
        if depth.ndim == 3:
            depth = depth[:, :, 0]
        k = atlas["camera"]["intrinsics"]
        ij = (pixels * depth.shape[::-1] / np.array([k["width"], k["height"]])).astype(
            int
        )
        ix, iy = ij.T
        distance = depth[iy.clip(0, depth.shape[0] - 1), ix.clip(0, depth.shape[1] - 1)]
        rays = np.column_stack(
            (
                (pixels[:, 0] - k["cx"]) / k["fx"],
                (k["cy"] - pixels[:, 1]) / k["fy"],
                -np.ones(len(pixels)),
            )
        )
        pose = atlas["camera"]["extrinsics"]
        world = (
            Rotation.from_quat(pose["quaternion"]).apply(rays) * distance[:, None]
            + pose["position"]
        )
        world[((ij < 0) | (ij >= depth.shape[::-1])).any(1)] = np.nan
        observations.append(world)
    points = np.nanmedian(observations, axis=0)
    model = np.column_stack((landmarks, np.ones(len(landmarks))))
    good = np.isfinite(points).all(1)
    for _ in range(5):
        fit = np.linalg.lstsq(model[good], points[good], rcond=None)[0]
        error = np.linalg.norm(model @ fit - points, axis=1)
        good = error < np.nanpercentile(error, 85)
    return np.linalg.inv(fit[:3]), fit[3]


def restore_snow(centers, rgb):
    """Replace photographed piste ink with nearby snow before the app draws its live routes."""
    traces = json.loads((ASSETS / "PanoramaLines.json").read_text())["runs"]
    grades = json.loads((ASSETS / "PenkenTrails.json").read_text())["runs"]
    r, g, b = rgb.astype(np.float32).T
    colors = {
        "easy": (b - r > 27) & (b - g > 12),
        "intermediate": (r - g > 13) & (r - b > 10),
        "advanced": (np.maximum.reduce([r, g, b]) < 155),
    }
    ink = np.zeros(len(rgb), dtype=bool)
    for grade, mask in colors.items():
        lines = [
            line
            for run in grades
            if run["grade"] == grade
            for line in traces[run["id"]]
        ]
        distance, _ = cKDTree(np.vstack(lines)).query(
            centers[mask], distance_upper_bound=5.5
        )
        ink[mask] |= np.isfinite(distance)
    snow = (np.minimum.reduce([r, g, b]) > 156) & (
        np.maximum.reduce([r, g, b]) - np.minimum.reduce([r, g, b]) < 25
    )
    neighbors = cKDTree(centers[snow]).query(centers[ink], k=8)[1]
    rgb[ink] = np.median(rgb[snow][neighbors], axis=1)
    return rgb


def pack(transform, offset):
    raw = gzip.decompress((HERE / "Mayrhofen-Penken.spz").read_bytes())
    magic, version, count, degree, fractional, _, _ = struct.unpack_from(
        "<4sIIBBBB", raw
    )
    assert (magic, version, degree) == (b"NGSP", 2, 0) and len(raw) == 16 + 19 * count
    raw = np.frombuffer(raw, dtype=np.uint8, offset=16)
    coords = raw[: 9 * count].reshape(-1, 3, 3).astype(np.int32) @ np.array(
        [1, 256, 65536], np.int32
    )
    centers = (
        ((coords ^ 0x800000) - 0x800000) / (1 << fractional) - offset
    ) @ transform
    alpha = raw[9 * count : 10 * count]
    colors = raw[10 * count : 13 * count].reshape(-1, 3)
    scales = np.exp(raw[13 * count : 16 * count].reshape(-1, 3) / 16 - 10)
    xyz = raw[16 * count :].reshape(-1, 3) / 127.5 - 1
    quats = np.column_stack((xyz, np.sqrt(np.maximum(0, 1 - (xyz * xyz).sum(1)))))
    # The photographic sky was wrapped on a distant cylinder at capture time.
    # Keep the reconstructed ski area; the app draws its continuous panorama.
    relief = np.load(HERE.parent / "Relief.npz")
    x, y, z = centers.T
    xs, ys, heights = relief["x"], relief["y"], relief["z"]
    alt = heights[
        np.rint((-z - ys[0]) * 2).astype(int).clip(0, len(ys) - 1),
        np.rint((x - xs[0]) * 2).astype(int).clip(0, len(xs) - 1),
    ]
    keep = (
        (x >= xs[0])
        & (x <= xs[-1])
        & (-z >= ys[0])
        & (-z <= ys[-1])
        & (y > alt - 12)
        & (y < alt + 17)
        & (alpha > 2)
    )
    centers, colors, alpha = centers[keep], colors[keep], alpha[keep]
    axes = (transform.T @ Rotation.from_quat(quats[keep]).as_matrix()) * scales[
        keep, None, :
    ]
    cov = axes @ axes.transpose(0, 2, 1)
    output = np.zeros(
        len(centers), dtype=[("center", "<f2", 4), ("cov", "<f2", 6), ("rgba", "u1", 4)]
    )
    output["center"][:, :3] = centers
    output["cov"] = cov[:, [0, 0, 0, 1, 1, 2], [0, 1, 2, 1, 2, 2]]
    rgb = np.rint(
        np.clip((colors / 255 - 0.5) * (0.2820947918 / 0.15) + 0.5, 0, 1) * 255
    )
    output["rgba"][:, :3] = restore_snow(centers, rgb.astype(np.uint8))
    output["rgba"][:, 3] = alpha
    assert np.isfinite(output["cov"]).all()
    # A small depth-only relief grid lets peaks occlude moving 3D cabins.
    step = 4
    grid = np.ascontiguousarray(heights[::step, ::step], dtype="<f4")
    with (ASSETS / "PenkenAtlas.splats").open("wb") as f:
        f.write(
            struct.pack(
                "<4sIIIfffI",
                b"PAS1",
                len(output),
                *grid.shape,
                float(xs[0]),
                float(ys[0]),
                float(xs[step] - xs[0]),
                0,
            )
        )
        grid.tofile(f)
        output.tofile(f)
    print(f"Packed {len(output):,} ski-area splats from {count:,} source splats.")


if __name__ == "__main__":
    with zipfile.ZipFile(sys.argv[1]) as archive:
        pack(*register(archive))
