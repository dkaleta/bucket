# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "rasterio", "pyproj"]
# ///
"""Extract the ODbL ski network and warp the Tirol elevation raster into the panorama."""

import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np
import rasterio
from pyproj import Transformer

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[1] / "Piste/MapAssets"
LIFTS = {
    "30978865": "Penkenbahn",
    "97725127": "Kombibahn",
    "26158184": "Penken Express",
    "29160843": "Lärchwald",
    "26158183": "Knorren",
    "29160837": "Sun-Jet",
}
NAMES = {
    "14": "Tappenalm",
    "26": "Penken Standard",
    "27": "Penken Mittlere",
    "28": "Familienabfahrt",
    "29": "Horberg Baby Tour",
    "31": "Lärchwald",
    "32": "Knorren",
    "33": "Knorren",
    "34": "Harakiri",
}


def layout(lon, lat):
    # Spread the upper slopes. Compress and bend the long eastern access corridor
    # into the foreground, preserving shared coordinates at every mapped junction.
    east = max(0, lon - 11.833)
    x = (11.815 - lon) * 2470 + east * 2060
    y = (47.178 - lat) * 4200 + (11.817 - lon) * 340 - east * 2650
    return x, y


def main(osm, tif):
    root = ET.parse(osm).getroot()
    nodes = {
        n.get("id"): (float(n.get("lon")), float(n.get("lat")))
        for n in root.findall("node")
    }
    from rasterio.transform import rowcol

    # Grid margin supplies scenery beyond the initial camera and while panning.
    x = np.arange(-124, 125, 0.5)
    y = np.arange(-145, 77, 0.5)
    xx, yy = np.meshgrid(x, y)
    cut = (11.815 - 11.833) * 2470
    lon = np.where(xx >= cut, 11.815 - xx / 2470, 11.833 + (cut - xx) / 410)
    lat = (
        47.178 - (yy - (11.817 - lon) * 340 + np.maximum(0, lon - 11.833) * 2650) / 4200
    )
    tx, ty = Transformer.from_crs(4326, 31254, always_xy=True).transform(lon, lat)
    with rasterio.open(tif) as src:
        a = src.read(1)
        row, col = rowcol(src.transform, tx.ravel(), ty.ravel())
        h = a[np.clip(row, 0, a.shape[0] - 1), np.clip(col, 0, a.shape[1] - 1)].reshape(
            xx.shape
        )
    h = np.maximum(h, 620)
    # Preserve the arrangement of ridges but give close upper branches more area.
    z = (
        np.maximum(0, np.minimum(h - 620, 1150)) * 0.010
        + np.maximum(h - 1770, 0) * 0.043
    )
    # The village is on a small foreground shelf; blend its surrounding slopes.
    village = layout(11.8606363, 47.1634171)
    shelf = np.clip(
        (np.hypot((xx - village[0]) * 0.80, yy - village[1]) - 8) / 14, 0, 1
    )
    z = z * shelf + 0.5 * (1 - shelf)
    # The access corridor is foreshortened dramatically. Give it a smooth
    # valley flank instead of compressing every fold into a vertical cliff.
    eastblend = np.clip((cut - xx) / 10, 0, 1)
    valleyflank = np.clip(0.40 * (yy + 28), 0.5, 15) + 0.5 * np.sin(
        xx * 0.17 + yy * 0.1
    )
    z = z * (1 - eastblend) + valleyflank * eastblend
    # The illustrated skyline sits behind all indexed lifts and trails.
    ridge = np.zeros_like(xx)
    for cx, cy, rx, ry, alt in [
        (-90, 48, 31, 20, 34),
        (-71, 55, 31, 24, 43),
        (-57, 52, 23, 20, 36),
        (-41, 57, 34, 25, 46),
        (-20, 53, 29, 23, 39),
        (-3, 59, 39, 27, 51),
        (12, 55, 30, 23, 43),
        (32, 52, 27, 21, 41),
        (53, 56, 38, 25, 47),
        (76, 50, 31, 21, 39),
        (94, 58, 32, 22, 46),
    ]:
        ridge = np.maximum(
            ridge,
            (alt - 12)
            * np.maximum(0, 1 - np.hypot((xx - cx) / rx, (yy - cy) / ry)) ** 0.91,
        )
    detail = (
        np.sin(xx * 0.57 + yy * 0.33)
        + 0.42 * np.sin(xx * 1.17 - yy * 0.71)
        + 0.17 * np.cos(2.38 * xx + 1.71 * yy)
    )
    far = (
        9
        + ridge * 0.34
        + np.clip(ridge / 9, 0, 1) * detail * 0.52
        - np.logaddexp(0, (yy - 56) / 4) * 0.95
    )
    blend = np.clip((yy - 34) / 12, 0, 1)
    blend = blend * blend * (3 - 2 * blend)
    z = z * (1 - blend) + far * blend
    np.savez_compressed(
        HERE / "Relief.npz", x=x.astype("f"), y=y.astype("f"), z=z.astype("f")
    )

    def at(lon, lat):
        u, v = layout(lon, lat)
        a, b = (u - x[0]) * 2, (v - y[0]) * 2
        i, j = int(a), int(b)
        f, g = a - i, b - j
        height = (z[j, i] * (1 - f) + z[j, i + 1] * f) * (1 - g) + (
            z[j + 1, i] * (1 - f) + z[j + 1, i + 1] * f
        ) * g
        return [round(u, 4), round(float(height), 4), round(-v, 4)]

    runs, lifts = {}, []
    for way in root.findall("way"):
        t = {v.get("k"): v.get("v") for v in way.findall("tag")}
        wid = way.get("id")
        ref = t.get("piste:ref", t.get("ref", ""))
        islift = wid in LIFTS
        if not islift and (
            t.get("piste:type") != "downhill"
            or t.get("area") == "yes"
            or ref not in {*NAMES, "25"}
        ):
            continue
        ll = [nodes[k.get("ref")] for k in way.findall("nd")]
        line = {
            "osm": int(wid),
            "geo": [[lat, lon] for lon, lat in ll],
            "map": [at(*p) for p in ll],
        }
        if islift:
            lifts.append(
                {"id": wid, "name": LIFTS[wid], "kind": t["aerialway"], **line}
            )
        else:
            grade = "advanced" if ref == "34" else t["piste:difficulty"]
            name = NAMES.get(
                ref, "Penken Gschößalm" if grade == "easy" else "Albert’s Penken Tour"
            )
            key = ref + "-" + grade
            runs.setdefault(
                key,
                {"id": key, "number": ref, "name": name, "grade": grade, "lines": []},
            )["lines"].append(line)
    assert len(lifts) == 6 and len(runs) == 12
    (OUT / "PenkenTrails.json").write_text(
        json.dumps(
            {
                "lifts": sorted(lifts, key=lambda l: list(LIFTS).index(l["id"])),
                "runs": sorted(
                    runs.values(), key=lambda r: (int(r["number"]), r["grade"])
                ),
            },
            separators=(",", ":"),
            ensure_ascii=False,
        )
    )


if __name__ == "__main__":
    main(*sys.argv[1:])
