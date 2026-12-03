# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "rasterio", "scipy", "pyproj", "shapely"]
# ///
"""Bake the offline Mayrhofen terrain and linework from geographic sources."""

import json
import re
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np
from pyproj import Transformer
from surface_asset import bake_surface

HERE = Path(__file__).resolve().parent
APP = HERE.parents[1] / "Piste/Ceramic"
ORIGIN = [110400, 226500]
HALF = 8250
N = 513
DATUM = 590
SECTORS = ["Ahorn", "Penken–Horberg", "Finkenberg", "Rastkogel", "Eggalm"]
project = Transformer.from_crs(4326, 31254, always_xy=True)
inventory = json.loads((HERE / "inventory.json").read_text())
features = json.loads((HERE / "centerlines.json").read_text())
# Official lift groups can contain several separate conveyors or cable sections.
lift_ways = {
    70439: [30978865],
    70440: [156215470],
    70441: [1547790150, 655440326],
    70442: [26158261],
    70443: [26158184],
    70444: [29160840],
    70445: [29160841],
    70446: [29160842],
    70447: [29160843],
    70448: [29160837],
    70449: [26158183],
    70450: [97725127],
    70451: [156220204],
    70452: [343558827],
    70453: [29160839],
    70454: [32076202, 208720781, 564726491],
    70455: [32076222],
    70456: [1040656054, 1040656055, 1040656056],
    70457: [1057114985],
    70458: [],
    70459: [31892248],
    70460: [51781543],
    70461: [31892240],
    70462: [51781540],
    70463: [31892241],
    70464: [31892242],
    70465: [475122533, 598626246],
    70527: [29160845],
    70528: [51781539],
    70529: [26158182],
    70530: [331853331],
    70531: [130580355],
    70532: [208444895, 208444896, 777532865],
    70540: [29160846],
    70620: [29159902],
    70621: [26158267],
    70622: [25842657],
    70623: [25842594],
    70624: [68262826],
    70625: [1257898107],
    70626: [209254360],
    70638: [25842760],
    70649: [47511946],
    70650: [29164678],
    70651: [93738823],
    70652: [51110759],
    70653: [47511949],
}
# Two alignments digitized from the Land Tirol 2025 orthophoto at the Mösl upper station.
# Coordinates are MGI / Austria GK West, in metres.
mosl = [
    [[112029.3, 229307.6], [112050.8, 229318.6]],
    [[111998.8, 229308.1], [112070.3, 229365.1]],
]


def local(east, north):
    return np.column_stack((ORIGIN[0] - east, north - ORIGIN[1])).round(2).tolist()


def local_geo(geo):
    return local(*project.transform(*np.asarray(geo).T))


def official_id(item):
    return int(item["id"][2:])


def sector_lift(i):
    if i < 70459:
        return SECTORS[1]
    if i < 70500:
        return SECTORS[0]
    if i < 70620:
        return SECTORS[2]
    return SECTORS[3] if i < 70649 else SECTORS[4]


lines = {f["osm"]: f for f in features}
lifts = []
by_sector = defaultdict(list)
for item in inventory["lifts"]:
    i = official_id(item)
    paths = [local_geo(lines[w]["geo"]) for w in lift_ways[i]]
    if i == 70458:
        paths = [local(*np.array(p).T) for p in mosl]
    assert paths
    lifts.append(
        {
            "name": item["title"],
            "sector": sector_lift(i),
            "lines": paths,
            "source": item["id"],
        }
    )
    by_sector[sector_lift(i)].extend(p for line in paths for p in line)
assert {f["osm"] for f in features if f["lift"]} == {
    w for ways in lift_ways.values() for w in ways
}

# The operator identifies these beginner facilities at the Eggalmbahn and
# Lämmerbichl practice areas. Individual belt endpoints are not published.
for name, sector, coordinate in [
    ("Übungsland Eggalm · conveyors", SECTORS[4], [11.71254, 47.16266]),
    ("Übungsland Lämmerbichl · conveyors", SECTORS[3], [11.7476, 47.1826]),
]:
    lifts.append(
        {
            "name": name,
            "sector": sector,
            "location": local_geo([coordinate])[0],
            "lines": [],
        }
    )

catalog = {official_id(d): d["title"] for d in inventory["slopes"]}
refs = defaultdict(list)
for i, n in catalog.items():
    ref = n.split(" ")[0]
    if ref[0].isdigit():
        refs[ref].append(i)
refs["1a"] = [70487]
refs["3a"] = [70490]


def assignment(f):
    ref, name, grade = f["number"], f["name"], f["grade"]
    lon, lat = f["geo"][0]
    if not ref and name.isdigit():
        ref = name
    if ref == "7a":
        ref = ""  # short connectors with an obsolete piste reference
    if "Bärenroute" in name:
        return [(SECTORS[4], "", "Eggalm Bärenroute")]
    if ref == "20" and "Baby Tour" in name:
        ref = "29"
    if lon < 11.745 and ref in ("1", "5"):
        ref = ""
    if ref == "15" and "Nordhang" in name:
        ref = "55"
    if ref == "10" and lat < 47.181 and lon < 11.801:
        ref = ""
    if ref == "67;66":
        return [70633, 70635]
    if ref == "25":
        return [70475 if grade == "easy" else 70474]
    if ref == "33":
        return [70483 if grade == "advanced" else 70482]
    if ref == "78" and "Bärenroute" not in name:
        if "Talabfahrt" in name:
            return [70656]
        return [74991 if grade == "intermediate" else 70654]
    if ref == "77":
        if "Wald" in name:
            return [70718]
        if grade == "intermediate":
            return [70716]
        return [70717]  # joined valley descent to Vorderlanersbach
    if ref == "75":
        return [70661]
    if ref == "63":
        return [70631]
    if ref in refs and "Bärenroute" not in name:
        return [refs[ref][0]]
    sec = (
        SECTORS[0]
        if lon > 11.84 and lat < 47.161
        else SECTORS[4]
        if lon < 11.733
        else SECTORS[3]
        if lon < 11.784
        else SECTORS[2]
        if lat < 47.172 and lon < 11.811
        else SECTORS[1]
    )
    if ref or name and not name.isdigit():
        return [(sec, ref, name or f"Piste {ref}")]
    return [(sec, "", "Connecting pistes")]


official_grades = {official_id(d): d.get("difficulty") for d in inventory["slopes"]}
osm_grades = {
    "novice": "easy",
    "easy": "easy",
    "intermediate": "medium",
    "advanced": "difficult",
    "expert": "difficult",
}
group_grades = defaultdict(set)
groups = defaultdict(list)
for f in features:
    if not f["lift"]:
        for key in assignment(f):
            groups[key].append(local_geo(f["geo"]))
            group_grades[key].add(osm_grades.get(f["grade"]))


def sector_run(i):
    if i < 70486:
        return SECTORS[1]
    if i < 70500:
        return SECTORS[0]
    if i < 70620 or i == 70709:
        return SECTORS[2]
    return SECTORS[3] if i < 70654 else SECTORS[4]


runs = []
for k, paths in groups.items():
    if isinstance(k, int):
        title = catalog[k]
        match = re.match(r"^(\d+[a-z]?)\b\s*(.*)$", title)
        ref, name = match.groups() if match else ("1a" if k == 70487 else "3a", title)
        name = name or f"Piste {ref}"
        if k in [70482, 70483]:
            name += " · " + ("black" if k == 70483 else "red")
        if k == 74991:
            name += " · red"
        sec = sector_run(k)
        source = [k] + {70631: [70632], 70661: [70659], 70717: [70657]}.get(k, [])
    else:
        sec, ref, name = k
        source = []
    runs.append(
        {"number": ref, "name": name, "sector": sec, "lines": paths, "source": source}
    )
    if isinstance(k, int):
        grade = official_grades[k]
    else:
        grades = group_grades[k]
        grade = (
            next(iter(grades))
            if len(grades) == 1 and name != "Connecting pistes"
            else None
        )
    if grade:
        runs[-1]["difficulty"] = grade
    by_sector[sec].extend(p for line in paths for p in line)
# The operator publishes a race-course entry without a surveyed line. Locate
# the entry at its named lift; the client displays an area marker for this item.
sun = next(l for l in lifts if l["source"] == "L_70448")
runs.append(
    {
        "number": "",
        "name": catalog[70473],
        "sector": SECTORS[1],
        "lines": [],
        "location": sun["lines"][0][-1],
        "source": [70473],
        "difficulty": official_grades[70473],
    }
)
assert {i for r in runs for i in r["source"]} == set(catalog)
runs.sort(
    key=lambda r: (
        SECTORS.index(r["sector"]),
        int(re.match(r"\d+", r["number"])[0]) if re.match(r"\d+", r["number"]) else 99,
        r["number"],
        r["name"],
    )
)

asset = bake_surface(
    runs, lifts, by_sector.values(), sys.argv[1], ORIGIN, HALF, DATUM, N
)
assert {i for r in runs for i in r["source"]} == set(catalog)
(APP / "MayrhofenSurface.json").write_text(
    json.dumps(asset, ensure_ascii=False, separators=(",", ":"))
)
print(
    f"{len(catalog)} operator piste entries, {len(lift_ways)} operator lift groups, {sum(len(l['lines']) for l in lifts)} lift alignments, {len(runs)} selectable piste groups"
)
