"""Extract open ski centerlines from the resort's OSM /api/0.6/map XML tiles."""

import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

HERE = Path(__file__).resolve().parent
LIFTS = {
    "cable_car",
    "chair_lift",
    "mixed_lift",
    "gondola",
    "platter",
    "t-bar",
    "j-bar",
    "rope_tow",
    "magic_carpet",
    "drag_lift",
}
features = {}
for source in sorted(Path(sys.argv[1]).glob("*.osm")):
    root = ET.parse(source).getroot()
    nodes = {
        n.get("id"): [float(n.get("lon")), float(n.get("lat"))]
        for n in root.findall("node")
    }
    for w in root.findall("way"):
        wid = int(w.get("id"))
        tags = {v.get("k"): v.get("v") for v in w.findall("tag")}
        lift = tags.get("aerialway", "")
        piste = tags.get("piste:type")
        ski_line = piste in ("downhill", "playground") or (
            piste == "connection" and "highway" not in tags
        )
        if lift not in LIFTS and not ski_line:
            continue
        coords = [nodes[n.get("ref")] for n in w.findall("nd")]
        if len(coords) < 2 or coords[0] == coords[-1] or tags.get("area") == "yes":
            continue
        # The envelope stops before the neighboring Hochzillertal and Gerlosstein networks.
        lon, lat = coords[len(coords) // 2]
        if not (11.68 < lon < 11.883 and 47.123 < lat < 47.214):
            continue
        features[wid] = {
            "osm": wid,
            "lift": lift,
            "number": tags.get("piste:ref", tags.get("ref", "")),
            "name": tags.get("piste:name", tags.get("name", "")),
            "grade": tags.get("piste:difficulty", ""),
            "geo": coords,
        }
(HERE / "centerlines.json").write_text(
    json.dumps(
        [features[k] for k in sorted(features)],
        ensure_ascii=False,
        separators=(",", ":"),
    )
)
