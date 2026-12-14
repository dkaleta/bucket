import base64
import json

import numpy as np
import rasterio
from cartography import (
    place_numbers,
    remove_small_return_loops,
    simplify_practice_areas,
    simplify_terminal_hooks,
    style_runs,
)
from pyproj import Transformer
from rasterio.warp import Resampling, reproject
from scipy.ndimage import (
    distance_transform_edt,
    gaussian_filter,
    map_coordinates,
)
from scipy.spatial import ConvexHull
from shapely import contains_xy
from shapely.geometry import Polygon


def bake_surface(
    runs,
    lifts,
    footprints,
    raster_path,
    origin,
    half_extent,
    datum,
    resolution,
    border_raster=None,
    fade_edges=False,
):
    axis = np.linspace(-half_extent, half_extent, resolution)
    x, z = np.meshgrid(axis, axis)
    with rasterio.open(raster_path) as raster:
        assert raster.crs.to_epsg() == 31254 or raster.crs.to_wkt().endswith(
            'AUTHORITY["EPSG","31254"]]'
        )
        col, row = (~raster.transform) * (origin[0] - x, origin[1] + z)
        assert (
            col.min() >= 0
            and col.max() <= raster.width
            and row.min() >= 0
            and row.max() <= raster.height
        )
        source = raster.read(1, masked=True)
        # The Tirol service uses zero outside the state, including the ridge at Falschbach.
        missing = np.ma.getmaskarray(source) | (source.data <= 0)
        if np.any(missing):
            if not border_raster:
                raise ValueError("The survey crop requires a border elevation raster.")
            with rasterio.open(border_raster) as border:
                fill = np.zeros(source.shape, dtype=np.float32)
                reproject(
                    rasterio.band(border, 1),
                    fill,
                    dst_transform=raster.transform,
                    dst_crs=raster.crs,
                    resampling=Resampling.bilinear,
                )
            assert np.all(fill[missing] > 0)
            source = np.where(missing, fill, source.data)
        elevations = map_coordinates(
            gaussian_filter(np.asarray(source), 0.8),
            [row - 0.5, col - 0.5],
            order=1,
            mode="nearest",
        )
    inside = np.zeros(x.shape, bool)
    for pts in footprints:
        a = np.array(pts)
        inside |= contains_xy(Polygon(a[ConvexHull(a).vertices]), x, z)
    dist = distance_transform_edt(~inside) * 2 * half_extent / (resolution - 1)
    height = np.maximum(0, elevations - datum)
    if fade_edges:
        # Keep the surrounding ridges at surveyed height. Fade their shading
        # into the paper, reaching zero before the edge of the source crop.
        margin = half_extent - np.maximum(np.abs(x), np.abs(z))
        blend = np.clip(np.minimum((3300 - dist) / 3000, margin / 1450), 0, 1)
        fade = np.rint(255 * blend**2 * (3 - 2 * blend)).astype(np.uint8)
        mask = {"surfaceFade": base64.b64encode(fade).decode()}
    else:
        blend = np.clip((1250 - dist) / 900, 0, 1)
        height = height * blend * blend * (3 - 2 * blend)
        assert height[[0, -1]].max() == 0 and height[:, [0, -1]].max() == 0
        mask = {
            "surveyMask": base64.b64encode(
                np.packbits(blend.ravel() == 1, bitorder="little")
            ).decode()
        }

    # Work in the same metre-based relief as the displayed terrain.
    def elevation(point):
        grid = (np.asarray(point) + half_extent) * (resolution - 1) / (2 * half_extent)
        return map_coordinates(height, [[grid[1]], [grid[0]]], order=1, mode="nearest")[
            0
        ]

    style_runs(runs, lifts, elevation)
    simplify_practice_areas(runs, elevation)
    remove_small_return_loops(runs)
    simplify_terminal_hooks(runs, lifts, elevation)
    place_numbers(runs, lifts)
    assert all(r["lines"] or "location" in r for r in runs)
    return {
        "halfExtent": half_extent,
        "resolution": resolution,
        "datumMeters": datum,
        **mask,
        "originEPSG31254": origin,
        "decimeters": np.rint(height * 10).astype(int).ravel().tolist(),
        "runs": runs,
        "lifts": lifts,
    }


def bake_geographic_catalogue(
    catalogue,
    raster,
    origin,
    half_extent,
    datum,
    border_raster=None,
    *,
    fade_edges=False,
):
    """Project grouped OSM ways into the same metre coordinates as the terrain."""
    project = Transformer.from_crs(4326, 31254, always_xy=True)
    runs, lifts = [], []
    footprint = []
    for item in json.loads(catalogue.read_text()):
        paths = []
        for geographic in item["ways"].values():
            east, north = project.transform(*np.asarray(geographic).T)
            paths.append(
                np.column_stack((origin[0] - east, north - origin[1])).round(2).tolist()
            )
        feature = {key: item[key] for key in ("name", "sector", "number")}
        feature["lines"] = paths
        if "difficulty" in item:
            feature["difficulty"] = item["difficulty"]
        if item.get("practiceArea"):
            feature["practiceArea"] = True
        (runs if item["kind"] == "run" else lifts).append(feature)
        footprint.extend(p for path in paths for p in path)

    return bake_surface(
        runs,
        lifts,
        [footprint],
        raster,
        origin,
        half_extent,
        datum,
        513,
        border_raster,
        fade_edges,
    )
