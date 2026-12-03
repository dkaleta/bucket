# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "rasterio", "scipy", "pyproj", "shapely"]
# ///
"""Bake the two connected Zillertal Arena sectors into a single offline surface."""

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "MayrhofenResort"))
from surface_asset import bake_geographic_catalogue

asset = bake_geographic_catalogue(
    HERE / "centerlines.json", sys.argv[1], [125500, 235000], 9300, 550, sys.argv[2]
)
dest = HERE.parents[1] / "Piste/Ceramic/ZellGerlosSurface.json"
dest.write_text(json.dumps(asset, ensure_ascii=False, separators=(",", ":")))
print(f"{len(asset['runs'])} piste groups, {len(asset['lifts'])} lift groups")
