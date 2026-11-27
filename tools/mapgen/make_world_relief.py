#!/usr/bin/env python3
"""Build the world map's relief and river rasters (mapsrc/ww2/world/relief.png, riverlines.png).

Sources, both Natural Earth (public domain, https://www.naturalearthdata.com/about/terms-of-use/):
  SR_50M.tif  1:50m shaded relief, 10800 x 5400, equirectangular
              (https://naciscdn.org/naturalearth/50m/raster/SR_50M.zip)
  ne_50m_rivers_lake_centerlines.geojson  (fetched like make_world_map.py's other layers)

Outputs, in the world map's frame (Miller projection, make_world_map.project):
  relief.png      8-bit grey at half the map's resolution; 128 = flat, darker = shaded slope,
                  lighter = lit slope. Painted into the map images to show mountains.
  riverlines.png  1-bit at full map resolution; set pixels are river.

Usage:
  python tools/mapgen/make_world_relief.py --fetch CACHE_DIR
  python tools/mapgen/make_world_relief.py CACHE_DIR mapsrc/ww2/world
then: python tools/mapgen/mapgen.py mapsrc/ww2/world data/ww2/world
"""

from __future__ import annotations

import argparse
import io
import json
import sys
import urllib.request
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_world_map as world  # noqa: E402  (frame and projection)

SR_URL = "https://naciscdn.org/naturalearth/50m/raster/SR_50M.zip"
RIVERS = "ne_50m_rivers_lake_centerlines"
RELIEF_SCALE = 2  # map pixels per relief pixel
# Rivers drawn: scalerank 1 (largest) to this. 6 adds many small rivers.
MAX_RIVER_RANK = 5


def fetch(cache: Path):
    cache.mkdir(parents=True, exist_ok=True)
    tif = cache / "SR_50M.tif"
    if not tif.exists():
        print("downloading SR_50M")
        with urllib.request.urlopen(SR_URL) as r:
            data = r.read()
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            tif.write_bytes(z.read("SR_50M.tif"))
    rivers = cache / f"{RIVERS}.geojson"
    if not rivers.exists():
        print(f"downloading {RIVERS}")
        urllib.request.urlretrieve(world.NE_BASE + RIVERS + ".geojson", rivers)


def relief(cache: Path) -> np.ndarray:
    Image.MAX_IMAGE_PIXELS = None
    src = np.asarray(Image.open(cache / "SR_50M.tif"), dtype=np.float64)
    sh, sw = src.shape
    values, counts = np.unique(src.astype(np.uint8), return_counts=True)
    flat = float(values[counts.argmax()])  # the sea and plains: the most common value
    w = world.WIDTH // RELIEF_SCALE
    h = (world.HEIGHT + RELIEF_SCALE - 1) // RELIEF_SCALE
    xs = (np.arange(w) + 0.5) * RELIEF_SCALE
    ys = (np.arange(h) + 0.5) * RELIEF_SCALE
    lon = xs / world.WIDTH * 360.0 + world.LON_WEST
    lon = np.where(lon >= 180, lon - 360, lon)
    m = world.Y_TOP - ys / world.HEIGHT * (world.Y_TOP - world.Y_BOTTOM)
    lat = np.degrees((np.arctan(np.exp(m / 1.25)) - np.pi / 4) / 0.4)
    cols = (lon + 180.0) / 360.0 * sw - 0.5
    rows = (90.0 - lat) / 180.0 * sh - 0.5
    grid_r, grid_c = np.meshgrid(rows, cols, indexing="ij")
    # Smooth the source over about a relief pixel first (it is 5x finer), so mountains shade
    # instead of speckling.
    smooth = ndimage.gaussian_filter(src, sigma=2.0)
    sampled = ndimage.map_coordinates(smooth, [grid_r, grid_c], order=1, mode="wrap")
    return np.clip(np.round(128.0 * sampled / flat), 0, 255).astype(np.uint8)


def riverlines(cache: Path) -> np.ndarray:
    features = json.loads((cache / f"{RIVERS}.geojson").read_text(encoding="utf-8"))["features"]
    img = Image.new("1", (world.WIDTH, world.HEIGHT), 0)
    draw = ImageDraw.Draw(img)
    for f in features:
        rank = f["properties"].get("scalerank") or 9
        if rank > MAX_RIVER_RANK:
            continue
        geom = f["geometry"]
        if geom is None:
            continue
        lines = [geom["coordinates"]] if geom["type"] == "LineString" else geom["coordinates"]
        for line in lines:
            pts = [world.project(lon, lat) for lon, lat in line]
            # Split where a line crosses the frame's seam.
            run = [pts[0]]
            for a, b in zip(pts, pts[1:]):
                if abs(b[0] - a[0]) > world.WIDTH / 2:
                    if len(run) > 1:
                        draw.line(run, fill=1, width=1)
                    run = []
                run.append(b)
            if len(run) > 1:
                draw.line(run, fill=1, width=1)
    return np.asarray(img, dtype=bool)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--fetch", type=Path, metavar="CACHE_DIR")
    ap.add_argument("cache", type=Path, nargs="?")
    ap.add_argument("out", type=Path, nargs="?")
    args = ap.parse_args(argv)
    if args.fetch:
        fetch(args.fetch)
        return 0
    if not args.cache or not args.out:
        ap.error("CACHE_DIR and OUT are required")
    shade = relief(args.cache)
    Image.fromarray(shade, "L").save(args.out / "relief.png", optimize=True)
    rivers = riverlines(args.cache)
    Image.fromarray(rivers).convert("1").save(args.out / "riverlines.png", optimize=True)
    print(f"relief {shade.shape[1]}x{shade.shape[0]}, river pixels {int(rivers.sum())}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
