"""Tests for the map pipeline. Run: python -m unittest discover -s tools/mapgen"""

import csv
import json
import shutil
import tempfile
import unittest
from pathlib import Path

from PIL import Image

import mapgen

ROOT = Path(__file__).resolve().parents[2]
SAMPLE = ROOT / "mapsrc" / "ww2" / "sample"


class MapgenTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.src = self.tmp / "src"
        shutil.copytree(SAMPLE, self.src)

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def test_sample_builds(self):
        map_def, nations, labels, warnings = mapgen.build(self.src)
        self.assertEqual(len(map_def["provinces"]), 5)
        pairs = {(a["a"], a["b"]) for a in map_def["adjacencies"]}
        self.assertEqual(pairs, {(1, 2), (1, 3), (2, 3), (2, 4), (2, 5), (3, 4), (4, 5)})
        self.assertTrue(next(a for a in map_def["adjacencies"] if (a["a"], a["b"]) == (1, 3))["river"])
        self.assertEqual(sum(p["area"] for p in map_def["provinces"]), 48 * 32)
        self.assertEqual(warnings, [])

    def test_triangles_cover_provinces(self):
        map_def, *_ = mapgen.build(self.src)
        for p in map_def["provinces"]:
            t = p["triangles"]
            area = sum(
                abs((t[i + 2] - t[i]) * (t[i + 5] - t[i + 1]) - (t[i + 3] - t[i + 1]) * (t[i + 4] - t[i])) / 2
                for i in range(0, len(t), 6)
            )
            self.assertAlmostEqual(area, p["area"], delta=0.15 * p["area"])

    def test_unknown_color_is_an_error(self):
        img = Image.open(self.src / "provinces.png")
        img.putpixel((0, 0), (1, 2, 3))
        img.save(self.src / "provinces.png")
        with self.assertRaises(mapgen.MapError) as ctx:
            mapgen.build(self.src)
        self.assertIn("1,2,3", str(ctx.exception))

    def test_bad_owner_is_an_error(self):
        rows = list(csv.DictReader(open(self.src / "provinces.csv")))
        rows[0]["owner"] = "ZZZ"
        with open(self.src / "provinces.csv", "w", newline="") as f:
            w = csv.DictWriter(f, fieldnames=list(rows[0].keys()), lineterminator="\n")
            w.writeheader()
            w.writerows(rows)
        with self.assertRaises(mapgen.MapError) as ctx:
            mapgen.build(self.src)
        self.assertIn("ZZZ", str(ctx.exception))

    def test_split_land_province_is_an_error(self):
        img = Image.open(self.src / "provinces.png")
        for x in range(0, 16):  # cut North Hill in two with a strip of East Wood's color
            img.putpixel((x, 8), (40, 200, 40))
        img.save(self.src / "provinces.png")
        with self.assertRaises(mapgen.MapError) as ctx:
            mapgen.build(self.src)
        self.assertIn("separate parts", str(ctx.exception))

    def test_check_detects_stale_output(self):
        out = self.tmp / "out"
        self.assertEqual(mapgen.main([str(self.src), str(out)]), 0)
        self.assertEqual(mapgen.main([str(self.src), str(out), "--check"]), 0)
        nations = json.loads((self.src / "nations.json").read_text())
        nations[0]["name"] = "Renamed"
        (self.src / "nations.json").write_text(json.dumps(nations))
        self.assertEqual(mapgen.main([str(self.src), str(out), "--check"]), 1)


if __name__ == "__main__":
    unittest.main()
