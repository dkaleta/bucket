"""Regression checks for the packaged Kaltenbach map. No GIS dependencies needed."""

import base64
import json
import subprocess
import sys
import unittest
from collections import defaultdict
from itertools import pairwise
from pathlib import Path
from tempfile import TemporaryDirectory

from overview import add_overview


class KaltenbachTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        path = Path(__file__).resolve().parents[2] / "Piste/Ceramic/KaltenbachSurface.json"
        cls.asset = json.loads(path.read_text())
        cls.fade = base64.b64decode(cls.asset["surfaceFade"])
        cls.size = cls.asset["resolution"]

    def sample(self, point):
        x, z = (round((v / self.asset["halfExtent"] + 1) * (self.size - 1) / 2) for v in point)
        self.assertTrue(0 <= x < self.size and 0 <= z < self.size)
        return z * self.size + x

    def test_every_directory_entry_has_a_guide(self):
        for kind, count in (("runs", 50), ("lifts", 35)):
            features = self.asset[kind]
            self.assertEqual(len(features), count)
            for feature in features:
                self.assertTrue(feature["lines"])
                self.assertTrue(feature["guide"]["paths"], feature["name"])
                if "labelAt" in feature["guide"]:
                    pin = feature["guide"]["labelAt"]
                    self.assertTrue(
                        0 < pin < len(feature["guide"]["paths"][0]) - 1, feature["name"]
                    )
                rank = feature["guide"]["rank"]
                if kind == "lifts":
                    self.assertIn(rank, {"main", "regular", "local", "twin"})
                    self.assertIn(feature["guide"]["liftType"], {"gondola", "chair", "surface"})
                    self.assertEqual(len(feature["guide"]["paths"]), 1)
                    self.assertEqual(len(feature["guide"]["paths"][0]), 2)
                elif feature["number"]:
                    self.assertIn(rank, {"main", "regular", "variant"})
                else:
                    self.assertIn(rank, {"regular", "local"})

        # Recreate the schematic from just the survey to catch a stale app asset.
        rebuilt = {
            kind: [{k: v for k, v in f.items() if k != "guide"} for f in self.asset[kind]]
            for kind in ("runs", "lifts")
        }
        add_overview(rebuilt)
        self.assertEqual(rebuilt, {k: self.asset[k] for k in rebuilt})

    @unittest.skipUnless(sys.platform == "darwin", "Requires SwiftUI and the macOS SDK")
    def test_badges_stay_anchored_during_camera_motion(self):
        project = Path(__file__).resolve().parents[2]
        with TemporaryDirectory() as tmp:
            check = Path(tmp) / "check-badges"
            subprocess.run(
                [
                    "xcrun",
                    "swiftc",
                    "-parse-as-library",
                    "-default-isolation",
                    "MainActor",
                    "Piste/LiftMap.swift",
                    "Piste/Ceramic/CeramicGeometry.swift",
                    "Piste/Ceramic/CeramicState.swift",
                    "Piste/Ceramic/KaltenbachGuide.swift",
                    "Piste/Ceramic/KaltenbachLifts.swift",
                    "Piste/Ceramic/KaltenbachHut.swift",
                    "Piste/Ceramic/Kristallhuette.swift",
                    "Diorama/Kaltenbach/check_badges.swift",
                    "-o",
                    check,
                ],
                cwd=project,
                check=True,
            )
            subprocess.run([check, "Piste/Ceramic/KaltenbachSurface.json"], cwd=project, check=True)

    @unittest.skipUnless(sys.platform == "darwin", "Requires Swift and the macOS SDK")
    def test_restaurant_calendar_and_menu(self):
        project = Path(__file__).resolve().parents[2]
        with TemporaryDirectory() as tmp:
            check = Path(tmp) / "check-hut"
            subprocess.run(
                [
                    "xcrun",
                    "swiftc",
                    "-parse-as-library",
                    "Piste/Ceramic/Kristallhuette.swift",
                    "Diorama/Kaltenbach/check_hut.swift",
                    "-o",
                    check,
                ],
                cwd=project,
                check=True,
            )
            subprocess.run([check], cwd=project, check=True)

    def test_shared_stations_and_downhill_paths(self):
        lifts = {f["name"]: f for f in self.asset["lifts"]}
        runs = {f["name"]: f for f in self.asset["runs"]}
        town = lifts["Hochzillertal III"]["lines"][0][0]
        self.assertEqual(town, lifts["Hochzillertal III"]["guide"]["paths"][0][0])
        self.assertEqual(town, runs["Stephan Eberharter Goldpiste"]["guide"]["paths"][0][-1])

        # Every piste should be reachable in the right direction from Kaltenbach
        # even without the short local lifts. A visual crossing is not a junction.
        graph = defaultdict(set)
        starts = []
        heights = self.asset["decimeters"]
        for kind, direction in (("runs", -1), ("lifts", 1)):
            for feature in self.asset[kind]:
                name = feature["name"]
                guide = feature["guide"]
                local_lift = kind == "lifts" and guide["rank"] in {"local", "twin"}
                for path in guide["paths"]:
                    points = list(map(tuple, path))
                    self.assertGreaterEqual(len(points), 2, name)
                    self.assertEqual(len(set(points)), len(points), name)
                    if not local_lift:
                        starts.append((name, points[0]))
                    for a, b in pairwise(points):
                        if not local_lift:
                            graph[a].add(b)
                        delta = heights[self.sample(b)] - heights[self.sample(a)]
                        self.assertGreater(direction * delta, 0, name)
        seen = set()
        todo = {tuple(town)}
        while todo:
            point = todo.pop()
            seen.add(point)
            todo.update(graph[point] - seen)
        for name, point in starts:
            self.assertIn(point, seen, name)

    def test_shared_section_in_hochfuegen(self):
        def segments(name):
            run = next(f for f in self.asset["runs"] if f["name"] == name)
            return set(pairwise(map(tuple, run["guide"]["paths"][0])))

        self.assertGreaterEqual(len(segments("Zillertal Shuttle") & segments("Holzalm")), 2)

    def test_relief_fades_without_flattening(self):
        self.assertEqual(len(self.fade), self.size**2)
        self.assertGreater(min(self.asset["decimeters"]), 0)
        self.assertTrue(any(0 < value < 255 for value in self.fade))
        for edge in (
            self.fade[: self.size],
            self.fade[-self.size :],
            self.fade[:: self.size],
            self.fade[self.size - 1 :: self.size],
        ):
            self.assertEqual(max(edge), 0)
        for feature in self.asset["runs"] + self.asset["lifts"]:
            for path in feature["guide"]["paths"]:
                for point in path:
                    self.assertEqual(self.fade[self.sample(point)], 255, feature["name"])
