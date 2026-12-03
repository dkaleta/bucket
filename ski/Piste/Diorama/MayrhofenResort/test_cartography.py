"""Regression checks on the cartographic network shipped to the renderer."""

import json
import math
import unittest
from pathlib import Path


class TerminalGeometryTests(unittest.TestCase):
    def test_horberg_baby_tour_arrival(self):
        asset = (
            Path(__file__).resolve().parents[2] / "Piste/Ceramic/MayrhofenSurface.json"
        )
        runs = json.loads(asset.read_text())["runs"]
        arrival = next(r for r in runs if r["number"] == "29")["lines"][0]
        tip = arrival[-1]
        walked = previous_distance = 0
        approach = [tip]
        for p in reversed(arrival[:-1]):
            walked += math.dist(p, approach[-1])
            distance = math.dist(p, tip)
            self.assertGreater(
                distance, previous_distance, "Piste 29 doubles back at the station"
            )
            approach.append(p)
            previous_distance = distance
            if walked >= 100:
                break
        self.assertGreaterEqual(walked, 100)
        at_tip = {r["number"] for r in runs if any(tip in line for line in r["lines"])}
        self.assertTrue({"14", "31"} <= at_tip)
        gerent = next(r for r in runs if r["number"] == "10")
        self.assertTrue(any(p in line for p in approach for line in gerent["lines"]))
