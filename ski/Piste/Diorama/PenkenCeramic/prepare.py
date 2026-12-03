# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pyproj", "rasterio", "scipy"]
# ///
"""Prepare the Penken ceramic study from the project's original DTM and OSM lines."""

import json
from pathlib import Path

import numpy as np
import rasterio
from pyproj import Transformer
from scipy.ndimage import gaussian_filter, gaussian_filter1d, map_coordinates

ROOT = Path(__file__).resolve().parents[2]
ORIGIN = np.array([112030, 227420])  # EPSG:31254, metres
HALF = 1500
DATUM = 1530
N = 257
transform = Transformer.from_crs(4326, 31254, always_xy=True)
ways = {29: [97725123], 31: [31839907], 34: [29191263, 1577823350]}
network = json.loads((ROOT / "Piste/MapAssets/PenkenTrails.json").read_text())
axis = np.linspace(-HALF, HALF, N)
x, z = np.meshgrid(axis, axis)


def pixel_samples(raster, affine, east, north):
    col, row = (~affine) * (east, north)
    assert np.all((row >= 0.5) & (row <= raster.shape[0] - 0.5))
    assert np.all((col >= 0.5) & (col <= raster.shape[1] - 0.5))
    return map_coordinates(raster, [row - 0.5, col - 0.5], order=1)


# Model +X west, +Z north, +Y up. Only the outer skirt blends into the studio floor.
def skirt(x, z):
    distance = ((x / 1495) ** 2 + (z / 1200) ** 2) ** 0.5
    t = np.clip((1 - distance) / 0.24, 0, 1)
    return t * t * (3 - 2 * t)


with rasterio.open(ROOT / "Terrain/Penken-5m.tif") as src:
    assert src.crs.to_epsg() == 31254
    dem = src.read(1, masked=True)
    assert not np.any(dem.mask)
    source = np.asarray(dem)
    smooth = gaussian_filter(source, 2.8)  # 14 m standard deviation at native spacing
    ground = pixel_samples(smooth, src.transform, ORIGIN[0] - x, ORIGIN[1] + z)
    heights = np.maximum(ground - DATUM, 0) * skirt(x, z)
    runs = []
    for number, ids in ways.items():
        run = next(r for r in network["runs"] if r["number"] == str(number))
        by_id = {line["osm"]: line["geo"] for line in run["lines"]}
        geo = list(by_id[ids[0]])
        for other in ids[1:]:
            assert geo[-1] == by_id[other][0], "Disconnected OSM ways"
            geo.extend(by_id[other][1:])
        lat, lon = np.asarray(geo).T
        east, north = transform.transform(lon, lat)
        points = np.column_stack((ORIGIN[0] - east, north - ORIGIN[1]))
        lengths = np.r_[0, np.linalg.norm(np.diff(points, axis=0), axis=1).cumsum()]
        assert np.all(np.diff(lengths) > 0)
        dist = np.linspace(0, lengths[-1], int(np.ceil(lengths[-1] / 4)) + 1)
        raw = np.column_stack([np.interp(dist, lengths, col) for col in points.T])
        path = gaussian_filter1d(raw, 1.75, axis=0, mode="nearest")
        path[[0, -1]] = points[[0, -1]]
        assert np.linalg.norm(path - raw, axis=1).max() < 5
        px, pz = path.T
        assert skirt(px, pz).min() == 1, (
            "The piste must remain wholly on surveyed relief"
        )
        alt = pixel_samples(source, src.transform, ORIGIN[0] - px, ORIGIN[1] + pz)
        assert alt[0] > alt[-1]
        reconstructed = (
            map_coordinates(
                heights,
                [
                    (pz + HALF) * (N - 1) / (2 * HALF),
                    (px + HALF) * (N - 1) / (2 * HALF),
                ],
                order=1,
            )
            + DATUM
        )
        assert np.max(np.abs(alt - reconstructed)) < 8
        print(
            f"{number} {run['name']}: {lengths[-1]:.0f} m plan length, {alt[0]:.0f} to {alt[-1]:.0f} m. Max elevation simplification {abs(alt - reconstructed).max():.1f} m."
        )
        runs.append(
            {
                "number": number,
                "name": run["name"],
                "osmWays": ids,
                "points": path.round(2).tolist(),
            }
        )

# Access lifts for this sector. Use their mapped alignments, including
# intermediate OSM nodes, independently of the downhill centerlines.
lifts = []
for osm in [97725127, 29160843, 26158183]:
    lift = next(item for item in network["lifts"] if item["osm"] == osm)
    lat, lon = np.asarray(lift["geo"]).T
    east, north = transform.transform(lon, lat)
    points = np.column_stack((ORIGIN[0] - east, north - ORIGIN[1]))
    assert np.abs(points).max() < HALF
    lifts.append({"osm": osm, "name": lift["name"], "points": points.round(2).tolist()})

asset = {
    "halfExtent": HALF,
    "resolution": N,
    "originEPSG31254": ORIGIN.tolist(),
    "datumMeters": DATUM,
    "decimeters": np.rint(heights * 10).astype(int).ravel().tolist(),
    "runs": runs,
    "lifts": lifts,
}
(ROOT / "Piste/Ceramic/PenkenSurface.json").write_text(
    json.dumps(asset, separators=(",", ":"), ensure_ascii=False)
)
