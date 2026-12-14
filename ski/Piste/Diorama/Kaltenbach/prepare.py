# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "rasterio", "scipy", "pyproj", "shapely"]
# ///
"""Bake the Kaltenbach and Hochfügen sectors into a single offline surface."""

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "MayrhofenResort"))
from overview import add_overview
from surface_asset import bake_geographic_catalogue

asset = bake_geographic_catalogue(
    HERE / "centerlines.json", sys.argv[1], [112300, 237700], 7800, 500, fade_edges=True
)
add_overview(asset)
dest = HERE.parents[1] / "Piste/Ceramic/KaltenbachSurface.json"
dest.write_text(json.dumps(asset, ensure_ascii=False, separators=(",", ":")))
print(f"{len(asset['runs'])} piste groups, {len(asset['lifts'])} lift groups")
