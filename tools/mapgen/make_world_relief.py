#!/usr/bin/env python3
"""Build the world map's relief, landcover basemap, elevation, and 2-tier river rasters.

Sources, all Natural Earth (public domain, https://www.naturalearthdata.com/about/terms-of-use/):
  SR_50M.tif       1:50m shaded relief, 10800 x 5400, equirectangular
                   (https://naciscdn.org/naturalearth/50m/raster/SR_50M.zip)
  NE2_50M_SR_W.tif 1:50m Natural Earth II cross-blended hypsometric + water, 10800 x 5400
                   (https://naciscdn.org/naturalearth/50m/raster/NE2_50M_SR_W.zip)
  ne_10m_rivers_lake_centerlines.geojson
And NOAA ETOPO1 (public domain, https://www.ncei.noaa.gov/products/etopo-global-relief-model):
  ETOPO1_Ice_g_geotiff.tif  1 arc-minute elevation and bathymetry, metres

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
ETOPO_URL = (
    "https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO1/data/ice_surface/grid_registered/"
    "georeferenced_tiff/ETOPO1_Ice_g_geotiff.zip"
)
ETOPO_TIF = "ETOPO1_Ice_g_geotiff.tif"
HILL_EXAGGERATION = 14.0  # vertical exaggeration for the hillshade
SHADE_STRENGTH = 1.0
ELEV_TOP_M = 6500.0  # metres that reach elevation byte 255 (Config.Map.MaxReliefHeight studs)
ELEV_GAMMA = 0.62  # < 1 lifts hills so 300-1,000 m ground still shows in 3D
LAND_SATURATION = 1.05
LAND_GAMMA = 1.55
LAND_GAIN = 0.70
LAND_TINT = (0.97, 0.95, 0.78)
ROCK_RGB = (112, 104, 94)
SNOW_RGB = (226, 230, 236)
SEA_DEEP = (16, 26, 44)
SEA_SHELF = (34, 54, 80)
SEA_COAST = (40, 62, 86)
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
    _extract_tif(ETOPO_URL, cache / ETOPO_TIF, "ETOPO1")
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


def load_dem(cache: Path) -> np.ndarray:
    """ETOPO1 (metres, ice surface) as float32 on a 2-arc-minute cell grid, 10800 x 5400, rows from
    90N, columns from 180W: the same frame as the Natural Earth rasters."""
    Image.MAX_IMAGE_PIXELS = None
    raw = np.asarray(Image.open(cache / ETOPO_TIF), dtype=np.float32)  # 21601 x 10801, grid registered
    raw = raw[:10800, :21600]
    return raw.reshape(5400, 2, 10800, 2).mean(axis=(1, 3))


def hillshade(dem: np.ndarray, exaggeration: float = HILL_EXAGGERATION) -> np.ndarray:
    """Lambert hillshade, light from the north-west (azimuth 315, altitude 40), 1.0 = flat ground."""
    sh, sw = dem.shape
    cell = 2.0 / 60.0 * 111_320.0  # metres per 2 arc-minutes of latitude
    lat = 90.0 - (np.arange(sh) + 0.5) * 180.0 / sh
    cell_x = np.maximum(cell * np.cos(np.radians(lat)), cell * 0.05)[:, None]
    z = np.maximum(dem, 0.0) * exaggeration
    dzdx = (np.roll(z, -1, axis=1) - np.roll(z, 1, axis=1)) / (2.0 * cell_x)
    dzdy = (np.roll(z, 1, axis=0) - np.roll(z, -1, axis=0)) / (2.0 * cell)  # +y = north
    az, alt = np.radians(315.0), np.radians(40.0)
    lx, ly, lz = np.cos(alt) * np.sin(az), np.cos(alt) * np.cos(az), np.sin(alt)
    norm = np.sqrt(dzdx * dzdx + dzdy * dzdy + 1.0)
    shade = (-dzdx * lx - dzdy * ly + lz) / norm
    return (np.clip(shade, 0.0, 1.0) / lz).astype(np.float32)


def _sample(src: np.ndarray, w: int, h: int, scale: int, sigma: float) -> np.ndarray:
    sh, sw = src.shape
    gr, gc = _miller_grid(w, h, scale, sw, sh)
    smooth = ndimage.gaussian_filter(src, sigma=sigma) if sigma > 0 else src
    return ndimage.map_coordinates(smooth, [gr, gc], order=1, mode="wrap").astype(np.float32)


def _value_noise(h: int, w: int, cell: float, seed: int) -> np.ndarray:
    """Smooth deterministic value noise in [-1, 1] with features about `cell` pixels wide."""
    rng = np.random.default_rng(seed)
    gh, gw = int(h / cell) + 3, int(w / cell) + 3
    grid = rng.uniform(-1.0, 1.0, (gh, gw)).astype(np.float32)
    ys = np.arange(h, dtype=np.float32) / cell
    xs = np.arange(w, dtype=np.float32) / cell
    gy, gx = np.meshgrid(ys, xs, indexing="ij")
    return ndimage.map_coordinates(grid, [gy, gx], order=3, mode="nearest").astype(np.float32)


def build_shade_and_elevation(cache: Path, land_full: np.ndarray):
    """Return (shade_half u8, elevation_half u8, terrain dict for the basemap).

    Real elevation (ETOPO1) instead of guessing height from the shaded-relief image: mountains are
    where the ground is high, so the 3D relief mesh (MapRelief.heightAt) rises in the right places.
    """
    dem = load_dem(cache)
    shade_src = hillshade(dem)
    w_half = world.WIDTH // RELIEF_SCALE
    h_half = (world.HEIGHT + RELIEF_SCALE - 1) // RELIEF_SCALE

    shade_half_f = _sample(shade_src, w_half, h_half, RELIEF_SCALE, 1.6)
    shade_half = np.clip(np.round(128.0 * shade_half_f), 0, 255).astype(np.uint8)

    # Full resolution: crisp shade (about one DEM cell of smoothing; a map pixel is ~2.6 cells).
    shade_full = _sample(shade_src, world.WIDTH, world.HEIGHT, 1, 0.9)
    height_full = _sample(dem, world.WIDTH, world.HEIGHT, 1, 0.9)
    # Slope (degrees, unexaggerated) for bare rock on steep ground.
    gy, gx = np.gradient(ndimage.gaussian_filter(dem, 1.0))
    cell = 2.0 / 60.0 * 111_320.0
    lat_rows = 90.0 - (np.arange(dem.shape[0]) + 0.5) * 180.0 / dem.shape[0]
    slope_src = np.degrees(
        np.arctan(np.hypot(gx / np.maximum(cell * np.cos(np.radians(lat_rows)), cell * 0.05)[:, None], gy / cell))
    ).astype(np.float32)
    slope_full = _sample(slope_src, world.WIDTH, world.HEIGHT, 1, 0.6)

    # Elevation for the 3D relief mesh (half resolution).
    land_half = land_full[::RELIEF_SCALE, ::RELIEF_SCALE][:h_half, :w_half]
    h_half_m = _sample(dem, w_half, h_half, RELIEF_SCALE, 2.0)
    dist_sea = ndimage.distance_transform_edt(~land_half)
    sea_elev = np.clip(32.0 * (1.0 - dist_sea / 50.0), 0.0, 32.0)
    dist_inland = ndimage.distance_transform_edt(land_half)
    coast_ramp = np.clip(dist_inland / 3.0, 0.0, 1.0)
    norm_h = np.clip(np.maximum(h_half_m, 0.0) / ELEV_TOP_M, 0.0, 1.0) ** ELEV_GAMMA
    land_elev = 36.0 + 219.0 * norm_h * coast_ramp
    elev = np.where(land_half, land_elev, sea_elev)
    elevation_half = np.clip(np.round(elev), 0, 255).astype(np.uint8)
    terrain = {"shade": shade_full, "height": height_full, "slope": slope_full}
    return shade_half, elevation_half, terrain


def _snowline(lat: np.ndarray) -> np.ndarray:
    """Snow line in metres by latitude, set low for a wintry war-table look (about 4,300 m in the
    tropics, 1,800 m in the Alps, 900 m in Scandinavia)."""
    a = np.abs(lat)
    return np.clip(4300.0 - 3400.0 * (a / 60.0) ** 1.3, 300.0, 4300.0)


def build_basemap(cache: Path, land_full: np.ndarray, terrain: dict) -> Image.Image:
    """Build the 4096 x 1810 paletted basemap: dark, gritty land (HoI4-style war-table terrain) and a
    deep navy sea, quantized to 192 land + 64 sea colors.

    Land: Natural Earth II colours (vegetation, deserts, ice) graded darker and richer, lit by a
    strong north-west hillshade from real elevation, bare rock on steep slopes, snow above the
    snowline, and fine noise for grit. Sea: depth from ETOPO1, lighter shelf near coasts.
    """
    Image.MAX_IMAGE_PIXELS = None
    ne2 = np.asarray(Image.open(cache / "NE2_50M_SR_W.tif").convert("RGB"), dtype=np.float32)
    sh, sw, _ = ne2.shape
    gr, gc = _miller_grid(world.WIDTH, world.HEIGHT, 1, sw, sh)
    rgb = np.empty((world.HEIGHT, world.WIDTH, 3), dtype=np.float32)
    for c in range(3):
        rgb[:, :, c] = ndimage.map_coordinates(ne2[:, :, c], [gr, gc], order=1, mode="wrap")
    shade = terrain["shade"]
    height = terrain["height"]
    slope = terrain["slope"]
    hh, ww = world.HEIGHT, world.WIDTH
    m = world.Y_TOP - (np.arange(hh) + 0.5) / hh * (world.Y_TOP - world.Y_BOTTOM)
    lat = np.degrees((np.arctan(np.exp(m / 1.25)) - np.pi / 4.0) / 0.4)[:, None]

    # --- Land ---------------------------------------------------------------------------------
    # NE2 already carries shaded relief; flatten it out by normalising luminance locally, then
    # grade: darker, richer greens and browns.
    land = rgb / 255.0
    luma = land[:, :, 0] * 0.299 + land[:, :, 1] * 0.587 + land[:, :, 2] * 0.114
    luma_s = ndimage.gaussian_filter(luma, 6.0)
    land = land * (luma_s / np.maximum(luma, 0.05))[:, :, None]  # remove NE2's own hill shading
    grey = (land[:, :, 0] * 0.299 + land[:, :, 1] * 0.587 + land[:, :, 2] * 0.114)[:, :, None]
    land = grey + (land - grey) * LAND_SATURATION  # richer colour
    land = np.clip(land, 0.0, 1.0) ** LAND_GAMMA * LAND_GAIN  # darker
    land = land * np.array(LAND_TINT, dtype=np.float32)  # olive war-table cast

    # Bare rock on steep slopes and high ground.
    rock = np.array(ROCK_RGB, dtype=np.float32) / 255.0
    rock_t = np.clip((slope - 2.0) / 6.0, 0.0, 1.0) * np.clip((height - 600.0) / 1400.0, 0.0, 1.0)
    rock_t = np.maximum(rock_t, np.clip((height - 2200.0) / 1500.0, 0.0, 0.8))[:, :, None] * 0.75
    land = land * (1.0 - rock_t) + rock * rock_t

    # Hillshade from real elevation (strong, like HoI4's mountains).
    light = 1.0 + (shade - 1.0) * SHADE_STRENGTH
    light = np.clip(light, 0.3, 1.5)[:, :, None]
    land = land * light

    # Snow above the snowline (and NE2's own ice: Greenland, Antarctica), shaded but brighter.
    # Peaks only: high plateaus (Tibet, the Andes altiplano) stay bare.
    peak = np.clip((height - ndimage.gaussian_filter(height, 18.0)) / 450.0 + 0.15, 0.0, 1.0)
    snow_t = np.clip((height - _snowline(lat)) / 900.0, 0.0, 1.0) * peak * 0.95
    ice = np.clip((luma - 0.80) / 0.12, 0.0, 1.0) * np.clip((np.abs(lat) - 55.0) / 10.0, 0.0, 1.0)
    snow_t = np.maximum(snow_t, ice)[:, :, None]
    snow = np.array(SNOW_RGB, dtype=np.float32) / 255.0 * np.clip(0.55 + 0.45 * light, 0.5, 1.15)
    land = land * (1.0 - snow_t) + snow * snow_t

    # Grit: two octaves of value noise, mostly brightness, a little hue.
    n1 = _value_noise(hh, ww, 2.5, 1939)
    n2 = _value_noise(hh, ww, 9.0, 1940)
    grit = 1.0 + 0.05 * n1 + 0.06 * n2
    land = land * grit[:, :, None]
    land[:, :, 1] *= 1.0 + 0.025 * _value_noise(hh, ww, 14.0, 1941)
    land_rgb = np.clip(land * 255.0, 0, 255)

    # --- Sea ----------------------------------------------------------------------------------
    dist_coast = ndimage.distance_transform_edt(~land_full).astype(np.float32)
    depth = np.clip(-height, 0.0, 6000.0)
    deep_t = np.clip(depth / 4000.0, 0.0, 1.0) ** 0.6
    shelf = np.array(SEA_SHELF, dtype=np.float32)
    deep = np.array(SEA_DEEP, dtype=np.float32)
    sea_rgb = shelf * (1.0 - deep_t[:, :, None]) + deep * deep_t[:, :, None]
    near = np.clip(1.0 - dist_coast / 6.0, 0.0, 1.0) ** 1.5
    sea_rgb = sea_rgb * (1.0 - near[:, :, None] * 0.35) + np.array(SEA_COAST, dtype=np.float32) * (
        near[:, :, None] * 0.35
    )
    sea_rgb = sea_rgb * (1.0 + 0.035 * n2)[:, :, None]
    sea_rgb = np.clip(sea_rgb, 0, 255)

    land_img = Image.fromarray(land_rgb.astype(np.uint8), "RGB")
    sea_img = Image.fromarray(sea_rgb.astype(np.uint8), "RGB")
    land_q = land_img.quantize(colors=192, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    sea_q = sea_img.quantize(colors=64, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
    land_pal = land_q.getpalette()[: 192 * 3]
    land_pal += [0] * (192 * 3 - len(land_pal))
    sea_pal = sea_q.getpalette()[: 64 * 3]
    sea_pal += [0] * (64 * 3 - len(sea_pal))
    land_idx = np.asarray(land_q, dtype=np.uint8)
    sea_idx = (np.asarray(sea_q, dtype=np.uint8) + 192).astype(np.uint8)
    out = Image.fromarray(np.where(land_full, land_idx, sea_idx), mode="P")
    out.putpalette(land_pal + sea_pal)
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
    shade, elevation, terrain = build_shade_and_elevation(args.cache, land_full)
    Image.fromarray(shade, "L").save(args.out / "relief.png", optimize=True)
    Image.fromarray(elevation, "L").save(args.out / "elevation.png", optimize=True)

    basemap = build_basemap(args.cache, land_full, terrain)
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
