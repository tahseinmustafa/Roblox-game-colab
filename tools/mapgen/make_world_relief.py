#!/usr/bin/env python3
"""Build the world map's relief, landcover basemap, elevation, and 2-tier river rasters.

Sources, all Natural Earth (public domain, https://www.naturalearthdata.com/about/terms-of-use/):
  SR_50M.tif       1:50m shaded relief, 10800 x 5400, equirectangular
                   (https://naciscdn.org/naturalearth/50m/raster/SR_50M.zip)
  NE2_50M_SR_W.tif 1:50m Natural Earth II cross-blended hypsometric + water, 10800 x 5400
                   (https://naciscdn.org/naturalearth/50m/raster/NE2_50M_SR_W.zip)
  ne_10m_rivers_lake_centerlines.geojson

Outputs, in the world map's frame (Miller projection, make_world_map.project):
  relief.png       8-bit grey at half resolution (2048 x 905); 128 = flat, crisp sigma=0.75 shade.
  basemap.png      8-bit paletted PNG at full resolution (4096 x 1810); 192 land + 64 sea colors
                   with Natural Earth II landcover, hillshade, bathymetry & coastal shelf glow.
  elevation.png    8-bit grey at half resolution (2048 x 905); 0=deep sea, 32=shore, 36=plains,
                   37..255=hills & mountains up to Alpine/Himalayan peaks.
  riverlines.png   8-bit grey at full resolution (4096 x 1810); 0=none, 128=tributary (rank 4-6),
                   255=major river (rank 1-3).

Usage:
  python tools/mapgen/make_world_relief.py --fetch CACHE_DIR
  python tools/mapgen/make_world_relief.py CACHE_DIR mapsrc/ww2/world
then: python tools/mapgen/mapgen.py mapsrc/ww2/world data/ww2/world
"""

from __future__ import annotations

import argparse
import csv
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
NE2_URL = "https://naciscdn.org/naturalearth/50m/raster/NE2_50M_SR_W.zip"
RIVERS = "ne_10m_rivers_lake_centerlines"
RELIEF_SCALE = 2  # map pixels per relief/elevation pixel
MAX_RIVER_RANK = 6
MAJOR_RIVER_RANK = 3


def _extract_tif(url: str, target: Path, label: str):
    if target.exists():
        return
    print(f"downloading {label}")
    with urllib.request.urlopen(url) as r:
        data = r.read()
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        tif_names = [n for n in z.namelist() if n.lower().endswith(".tif")]
        if not tif_names:
            raise RuntimeError(f"no .tif found in {url}")
        target.write_bytes(z.read(tif_names[0]))


def fetch(cache: Path):
    cache.mkdir(parents=True, exist_ok=True)
    _extract_tif(SR_URL, cache / "SR_50M.tif", "SR_50M")
    _extract_tif(NE2_URL, cache / "NE2_50M_SR_W.tif", "NE2_50M_SR_W")
    rivers = cache / f"{RIVERS}.geojson"
    if not rivers.exists():
        print(f"downloading {RIVERS}")
        urllib.request.urlretrieve(world.NE_BASE + RIVERS + ".geojson", rivers)


def _miller_grid(w: int, h: int, scale: int, sw: int, sh: int) -> tuple[np.ndarray, np.ndarray]:
    xs = (np.arange(w) + 0.5) * scale
    ys = (np.arange(h) + 0.5) * scale
    lon = xs / world.WIDTH * 360.0 + world.LON_WEST
    lon = np.where(lon >= 180.0, lon - 360.0, lon)
    m = world.Y_TOP - ys / world.HEIGHT * (world.Y_TOP - world.Y_BOTTOM)
    lat = np.degrees((np.arctan(np.exp(m / 1.25)) - np.pi / 4.0) / 0.4)
    cols = (lon + 180.0) / 360.0 * sw - 0.5
    rows = (90.0 - lat) / 180.0 * sh - 0.5
    return np.meshgrid(rows, cols, indexing="ij")


def _load_land_mask(out_dir: Path) -> np.ndarray:
    """Read land vs sea boolean mask at full resolution from provinces.png + provinces.csv."""
    sea_colors: set[int] = set()
    with open(out_dir / "provinces.csv", newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            if row["kind"].strip() == "sea":
                sea_colors.add((int(row["r"]) << 16) | (int(row["g"]) << 8) | int(row["b"]))
    rgb = np.asarray(Image.open(out_dir / "provinces.png").convert("RGB"), dtype=np.uint32)
    packed = (rgb[:, :, 0] << 16) | (rgb[:, :, 1] << 8) | rgb[:, :, 2]
    is_sea = np.isin(packed, list(sea_colors))
    return ~is_sea


def build_shade_and_elevation(cache: Path, land_full: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Return (shade_half, elevation_half, shade_full_factor)."""
    Image.MAX_IMAGE_PIXELS = None
    src = np.asarray(Image.open(cache / "SR_50M.tif"), dtype=np.float64)
    sh, sw = src.shape
    values, counts = np.unique(src.astype(np.uint8), return_counts=True)
    flat = float(values[counts.argmax()])

    # Crisp sigma=0.75 hillshade (replacing blurry sigma=2.0).
    smooth = ndimage.gaussian_filter(src, sigma=0.75)

    w_half = world.WIDTH // RELIEF_SCALE
    h_half = (world.HEIGHT + RELIEF_SCALE - 1) // RELIEF_SCALE
    gr_h, gc_h = _miller_grid(w_half, h_half, RELIEF_SCALE, sw, sh)
    sampled_half = ndimage.map_coordinates(smooth, [gr_h, gc_h], order=1, mode="wrap")
    shade_half = np.clip(np.round(128.0 * sampled_half / flat), 0, 255).astype(np.uint8)

    # Full-res shade factor for basemap baking.
    gr_f, gc_f = _miller_grid(world.WIDTH, world.HEIGHT, 1, sw, sh)
    sampled_full = ndimage.map_coordinates(smooth, [gr_f, gc_f], order=1, mode="wrap")
    shade_full = np.clip(sampled_full / flat, 0.55, 1.35).astype(np.float32)

    # Elevation heightmap (2048 x 905 u8):
    # 0=deep sea, 32=shoreline, 36=coastal plains, 37..255=hills & mountains.
    land_half = land_full[::RELIEF_SCALE, ::RELIEF_SCALE][:h_half, :w_half]
    dist_sea = ndimage.distance_transform_edt(~land_half)
    # Sea: 32 at shoreline decaying to 0 at >= 50 half-res px offshore.
    sea_elev = np.clip(32.0 * (1.0 - dist_sea / 50.0), 0.0, 32.0)

    # Land relief energy from multi-scale |SR - flat| (captures Alpine/Himalayan/Andean massifs).
    deviation = np.abs(sampled_half - flat) / max(flat, 1.0)
    rough_fine = ndimage.gaussian_filter(deviation, sigma=1.6)
    rough_mid = ndimage.gaussian_filter(deviation, sigma=5.0)
    rough_broad = ndimage.gaussian_filter(deviation, sigma=14.0)
    raw_h = rough_fine * 0.45 + rough_mid * 0.35 + rough_broad * 0.20
    # Softly taper right at the coast so shorelines meet y=0 smoothly.
    dist_inland = ndimage.distance_transform_edt(land_half)
    coast_ramp = np.clip(dist_inland / 3.0, 0.0, 1.0)
    raw_h = raw_h * coast_ramp
    # Normalize against 99.7th percentile on land so Alps/Himalayas approach 255.
    land_vals = raw_h[land_half]
    p997 = float(np.percentile(land_vals, 99.7)) if len(land_vals) else 1.0
    norm_h = np.clip(raw_h / max(p997, 1e-4), 0.0, 1.0)
    # Non-linear curve: flat plains stay near 36, foothills lift gently, alpine peaks tower.
    land_elev = 36.0 + (255.0 - 36.0) * np.power(norm_h, 1.35)

    elev = np.where(land_half, land_elev, sea_elev)
    elevation_half = np.clip(np.round(elev), 0, 255).astype(np.uint8)
    return shade_half, elevation_half, shade_full


def build_basemap(cache: Path, land_full: np.ndarray, shade_full: np.ndarray) -> Image.Image:
    """Build 4096 x 1810 paletted basemap (192 muted war-room land colors + 64 ocean/bathymetry colors)."""
    Image.MAX_IMAGE_PIXELS = None
    ne2 = np.asarray(Image.open(cache / "NE2_50M_SR_W.tif").convert("RGB"), dtype=np.float32)
    sh, sw, _ = ne2.shape
    gr, gc = _miller_grid(world.WIDTH, world.HEIGHT, 1, sw, sh)
    rgb = np.empty((world.HEIGHT, world.WIDTH, 3), dtype=np.float32)
    for c in range(3):
        rgb[:, :, c] = ndimage.map_coordinates(ne2[:, :, c], [gr, gc], order=1, mode="wrap")

    # Apply crisp hillshade and muted HOI4 war-room desaturation on land.
    land_rgb = rgb.copy()
    # Slight desaturation (22%) + warm paper undertone so country washes read cleanly.
    grey = land_rgb[:, :, 0] * 0.299 + land_rgb[:, :, 1] * 0.587 + land_rgb[:, :, 2] * 0.114
    land_rgb = land_rgb * 0.78 + grey[:, :, None] * 0.22
    # Apply hillshade contrast (0.65 strength baked into basemap).
    shade_factor = 1.0 + (shade_full - 1.0) * 0.65
    land_rgb = np.clip(land_rgb * shade_factor[:, :, None] * 0.92, 0, 255)

    # Ocean bathymetry + coastal shelf glow (<= 10 px from coast) + 2-px dark coastline water shadow.
    dist_coast = ndimage.distance_transform_edt(~land_full).astype(np.float32)
    # Extract subtle bathymetry brightness from NE2 ocean (normalized around 0.5).
    ocean_luma = (rgb[:, :, 0] * 0.2 + rgb[:, :, 1] * 0.45 + rgb[:, :, 2] * 0.35) / 255.0
    bathy = np.clip((ocean_luma - 0.52) * 1.4, -0.25, 0.25)

    # Deep war-room slate blue -> coastal turquoise-slate shelf.
    deep_col = np.array([34.0, 50.0, 66.0], dtype=np.float32)
    mid_col = np.array([46.0, 66.0, 84.0], dtype=np.float32)
    shelf_col = np.array([72.0, 98.0, 114.0], dtype=np.float32)

    shelf_t = np.clip(1.0 - dist_coast / 10.0, 0.0, 1.0) ** 1.6
    deep_t = np.clip(dist_coast / 75.0, 0.0, 1.0)
    sea_rgb = mid_col * (1.0 - deep_t[:, :, None]) + deep_col * deep_t[:, :, None]
    sea_rgb = sea_rgb + bathy[:, :, None] * 26.0
    sea_rgb = sea_rgb * (1.0 - shelf_t[:, :, None] * 0.55) + shelf_col * (shelf_t[:, :, None] * 0.55)

    # Subtle 2-px dark coastline water shadow for crisp tabletop shoreline pop.
    shadow_t = np.clip(1.0 - dist_coast / 2.2, 0.0, 1.0)
    sea_rgb = sea_rgb * (1.0 - shadow_t[:, :, None] * 0.28)
    sea_rgb = np.clip(sea_rgb, 0, 255)

    # Quantize separately: 192 land colors (indices 0..191) and 64 sea colors (indices 192..255).
    land_img = Image.fromarray(land_rgb.astype(np.uint8), "RGB")
    sea_img = Image.fromarray(sea_rgb.astype(np.uint8), "RGB")
    # Sample representative strips for fast, accurate median-cut palettes.
    land_q = land_img.quantize(colors=192, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    sea_q = sea_img.quantize(colors=64, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)

    land_pal = land_q.getpalette()[: 192 * 3]
    land_pal += [0] * (192 * 3 - len(land_pal))
    sea_pal = sea_q.getpalette()[: 64 * 3]
    sea_pal += [0] * (64 * 3 - len(sea_pal))
    combined_pal = land_pal + sea_pal

    land_idx = np.asarray(land_q, dtype=np.uint8)
    sea_idx = (np.asarray(sea_q, dtype=np.uint8) + 192).astype(np.uint8)
    combined = np.where(land_full, land_idx, sea_idx)

    out = Image.fromarray(combined, mode="P")
    out.putpalette(combined_pal)
    return out


def riverlines(cache: Path) -> np.ndarray:
    """2-tier 10m rivers: 0=none, 128=tributary (rank 4-6), 255=major river (rank 1-3)."""
    features = json.loads((cache / f"{RIVERS}.geojson").read_text(encoding="utf-8"))["features"]
    img = Image.new("L", (world.WIDTH, world.HEIGHT), 0)
    draw = ImageDraw.Draw(img)

    # Draw tributaries first, then major rivers on top so major rivers always win.
    for tier, (min_r, max_r, val, width) in enumerate(
        [(MAJOR_RIVER_RANK + 1, MAX_RIVER_RANK, 128, 1), (0, MAJOR_RIVER_RANK, 255, 2)]
    ):
        for f in features:
            rank = f["properties"].get("scalerank")
            if rank is None:
                rank = 9
            if not (min_r <= rank <= max_r):
                continue
            geom = f["geometry"]
            if geom is None:
                continue
            lines = [geom["coordinates"]] if geom["type"] == "LineString" else geom["coordinates"]
            for line in lines:
                pts = [world.project(lon, lat) for lon, lat in line]
                run = [pts[0]]
                for a, b in zip(pts, pts[1:]):
                    if abs(b[0] - a[0]) > world.WIDTH / 2:
                        if len(run) > 1:
                            draw.line(run, fill=val, width=width)
                        run = []
                    run.append(b)
                if len(run) > 1:
                    draw.line(run, fill=val, width=width)
    return np.asarray(img, dtype=np.uint8)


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

    land_full = _load_land_mask(args.out)
    shade, elevation, shade_full = build_shade_and_elevation(args.cache, land_full)
    Image.fromarray(shade, "L").save(args.out / "relief.png", optimize=True)
    Image.fromarray(elevation, "L").save(args.out / "elevation.png", optimize=True)

    basemap = build_basemap(args.cache, land_full, shade_full)
    basemap.save(args.out / "basemap.png", optimize=True)

    rivers = riverlines(args.cache)
    Image.fromarray(rivers, "L").save(args.out / "riverlines.png", optimize=True)

    trib_px = int((rivers == 128).sum())
    major_px = int((rivers == 255).sum())
    print(
        f"relief {shade.shape[1]}x{shade.shape[0]}, elevation {elevation.shape[1]}x{elevation.shape[0]}, "
        f"basemap {basemap.size[0]}x{basemap.size[1]}, rivers major={major_px} trib={trib_px}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
