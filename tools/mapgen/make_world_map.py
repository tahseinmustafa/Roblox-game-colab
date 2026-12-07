#!/usr/bin/env python3
"""Build the WW2 world map source (mapsrc/ww2/world) from Natural Earth data.

Natural Earth is public domain ("You may use the maps in any manner ... for personal,
educational, and commercial purposes", https://www.naturalearthdata.com/about/terms-of-use/).
Its borders are modern, so 1939 nations are assigned here by rules: country to nation, plus
region overrides where 1939 borders differ (NATIONS_1939 and REGION_OVERRIDES below). The result
is an approximation for a game, not a historical atlas.

Provinces are not Natural Earth regions (those vary from 16 in Germany to 230 in Britain).
Instead, seeds are spread evenly over each nation's land (denser in Europe), and every land
pixel joins the nearest seed of its own nation. Sea zones are made the same way over water.

Usage:
  python tools/mapgen/make_world_map.py --fetch CACHE_DIR      # download Natural Earth GeoJSON
  python tools/mapgen/make_world_map.py CACHE_DIR mapsrc/ww2/world [--preview out.png]
then the normal pipeline:
  python tools/mapgen/mapgen.py mapsrc/ww2/world data/ww2/world
"""

from __future__ import annotations

import argparse
import colorsys
import csv
import hashlib
import json
import math
import sys
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
from scipy.spatial import cKDTree

NE_BASE = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/"
NE_FILES = [
    "ne_10m_admin_1_states_provinces",
    "ne_10m_geography_regions_polys",
    "ne_10m_geography_marine_polys",
    "ne_10m_populated_places_simple",
    "ne_10m_lakes",
    "ne_10m_rivers_lake_centerlines",
]

# Minimum lake area in map pixels (keeps Geneva, Constance, Balaton, Ladoga, Onega).
MIN_LAKE_PIXELS = 12
# Domain-warped Voronoi parameters (organic HOI4-style provinces instead of straight honeycombs).
WARP_AMP_EUROPE = 5.5
WARP_AMP_WORLD = 9.0
WARP_WAVELENGTH_1 = 28.0
WARP_WAVELENGTH_2 = 12.0

# Map frame: Miller cylindrical projection, longitudes shifted so Chukotka stays whole.
WIDTH = 4096
LON_WEST = -169.0
LAT_NORTH, LAT_SOUTH = 76.0, -56.0
SEED = 1939

# Seed spacing in map pixels: smaller = more, smaller provinces.
SPACING_EUROPE = 15
SPACING_NEAR = 24  # Middle East, North Africa, European Russia beyond the core
SPACING_WORLD = 36
SPACING_SEA_NEAR = 55
SPACING_SEA = 110
MIN_PROVINCE_PIXELS = 25  # smaller fragments merge into a neighbor (or vanish if isolated and tiny)


def miller_y(lat: float) -> float:
    phi = math.radians(lat)
    return 1.25 * math.log(math.tan(math.pi / 4 + 0.4 * phi))


Y_TOP, Y_BOTTOM = miller_y(LAT_NORTH), miller_y(LAT_SOUTH)
HEIGHT = int(round(WIDTH * (Y_TOP - Y_BOTTOM) / (2 * math.pi)))


def project(lon: float, lat: float) -> tuple[float, float]:
    if lon < LON_WEST:
        lon += 360.0
    x = (lon - LON_WEST) / 360.0 * WIDTH
    lat = max(min(lat, 89.0), -89.0)
    y = (Y_TOP - miller_y(lat)) / (Y_TOP - Y_BOTTOM) * HEIGHT
    return x, y


def unproject(x: float, y: float) -> tuple[float, float]:
    lon = x / WIDTH * 360.0 + LON_WEST
    if lon >= 180:
        lon -= 360
    m = Y_TOP - y / HEIGHT * (Y_TOP - Y_BOTTOM)
    lat = math.degrees((math.atan(math.exp(m / 1.25)) - math.pi / 4) / 0.4)
    return lon, lat


# ---------------------------------------------------------------------------------------------
# 1939 nations (1 September 1939). Tag -> (name, color, major, capital city name).
# Colors are this project's own palette.
NATIONS = {
    "GER": ("German Reich", (98, 100, 96), True, "Berlin"),
    "ENG": ("United Kingdom", (172, 62, 58), True, "London"),
    "FRA": ("France", (62, 94, 172), True, "Paris"),
    "ITA": ("Italy", (74, 140, 84), True, "Rome"),
    "SOV": ("Soviet Union", (122, 34, 40), True, "Moscow"),
    "JAP": ("Japan", (226, 206, 160), True, "Tokyo"),
    "USA": ("United States", (72, 122, 150), True, "Washington, D.C."),
    "CHI": ("China", (84, 140, 132), True, "Chongqing"),  # teal: apart from Japan, Manchukuo, Mongolia
    "POL": ("Poland", (196, 96, 120), False, "Warsaw"),
    "RAJ": ("British Raj", (204, 120, 84), False, "New Delhi"),
    "CAN": ("Canada", (186, 90, 70), False, "Ottawa"),
    "AST": ("Australia", (176, 104, 70), False, "Canberra"),
    "NZL": ("New Zealand", (160, 96, 80), False, "Wellington"),
    "SAF": ("South Africa", (150, 110, 74), False, "Pretoria"),
    "MAN": ("Manchukuo", (200, 182, 120), False, "Changchun"),
    "SLO": ("Slovakia", (120, 128, 150), False, "Bratislava"),
}

# Country (Natural Earth adm0_a3) -> 1939 nation tag. Unlisted countries become their own
# nation named after the country (most of Latin America, Iran, Siam, ...).
COUNTRY = {
    # Axis and annexations
    "DEU": "GER", "AUT": "GER", "CZE": "GER", "SVK": "SLO",
    "ITA": "ITA", "ALB": "ITA", "LBY": "ITA", "ERI": "ITA", "ETH": "ITA", "SOM": "ITA",
    "SMR": "ITA", "VAT": "ITA",
    "JPN": "JAP", "KOR": "JAP", "PRK": "JAP", "TWN": "JAP",
    # Soviet Union
    "RUS": "SOV", "UKR": "SOV", "BLR": "SOV", "GEO": "SOV", "ARM": "SOV", "AZE": "SOV",
    "KAZ": "SOV", "UZB": "SOV", "TKM": "SOV", "KGZ": "SOV", "TJK": "SOV",
    # British Empire (colonies and mandates)
    "GBR": "ENG", "EGY": "ENG", "SDN": "ENG", "SSD": "ENG", "ISR": "ENG", "PSX": "ENG",
    "JOR": "ENG", "KWT": "ENG", "QAT": "ENG", "BHR": "ENG", "ARE": "ENG", "OMN": "ENG",
    "CYP": "ENG", "CYN": "ENG", "MLT": "ENG", "KEN": "ENG", "UGA": "ENG", "TZA": "ENG",
    "ZMB": "ENG", "ZWE": "ENG", "MWI": "ENG", "BWA": "ENG", "LSO": "ENG", "SWZ": "ENG",
    "NGA": "ENG", "GHA": "ENG", "SLE": "ENG", "GMB": "ENG", "SOL": "ENG", "MMR": "ENG",
    "MYS": "ENG", "SGP": "ENG", "BRN": "ENG", "LKA": "ENG", "HKG": "ENG", "BLZ": "ENG",
    "GUY": "ENG", "JAM": "ENG", "TTO": "ENG", "BHS": "ENG", "FLK": "ENG", "BTN": "ENG",
    "PNG": "AST", "SLB": "ENG", "FJI": "ENG", "GIB": "ENG",
    "IND": "RAJ", "PAK": "RAJ", "BGD": "RAJ",
    "CAN": "CAN", "AUS": "AST", "NZL": "NZL", "ZAF": "SAF", "NAM": "SAF",
    # French Empire
    "FRA": "FRA", "DZA": "FRA", "TUN": "FRA", "MAR": "FRA", "SYR": "FRA", "LBN": "FRA",
    "MRT": "FRA", "SEN": "FRA", "MLI": "FRA", "GIN": "FRA", "CIV": "FRA", "BFA": "FRA",
    "NER": "FRA", "BEN": "FRA", "TCD": "FRA", "CAF": "FRA", "COG": "FRA", "GAB": "FRA",
    "CMR": "FRA", "TGO": "FRA", "MDG": "FRA", "DJI": "FRA", "VNM": "FRA", "LAO": "FRA",
    "KHM": "FRA", "NCL": "FRA", "MCO": "FRA",
    # Other empires
    "NLD": "HOL", "IDN": "HOL", "SUR": "HOL", "TLS": "POR",
    "BEL": "BEL", "COD": "BEL", "RWA": "BEL", "BDI": "BEL",
    "PRT": "POR", "AGO": "POR", "MOZ": "POR", "GNB": "POR", "CPV": "POR",
    "ESP": "SPR", "ESH": "SPR", "GNQ": "SPR", "AND": "SPR",
    "DNK": "DEN", "GRL": "DEN", "FRO": "DEN",
    "USA": "USA", "PHL": "USA", "PRI": "USA",
    "CHN": "CHI", "MNG": "MON", "MAC": "POR",
    # Europe
    "POL": "POL", "LTU": "LIT", "LVA": "LAT", "EST": "EST", "FIN": "FIN", "SWE": "SWE",
    "NOR": "NOR", "ISL": "ICE", "IRL": "IRE", "LUX": "LUX", "CHE": "SWI", "LIE": "SWI",
    "HUN": "HUN", "ROU": "ROM", "MDA": "ROM", "BGR": "BUL", "GRC": "GRE", "TUR": "TUR",
    "SVN": "YUG", "HRV": "YUG", "BIH": "YUG", "SRB": "YUG", "MNE": "YUG", "MKD": "YUG",
    "KOS": "YUG",
}

# Names and colors for nations not in NATIONS (country name from Natural Earth otherwise).
NAMES = {
    "HOL": "Netherlands", "BEL": "Belgium", "POR": "Portugal", "SPR": "Spain", "DEN": "Denmark",
    "MON": "Mongolia", "LIT": "Lithuania", "LAT": "Latvia", "EST": "Estonia", "FIN": "Finland",
    "SWE": "Sweden", "NOR": "Norway", "ICE": "Iceland", "IRE": "Ireland", "LUX": "Luxembourg",
    "SWI": "Switzerland", "HUN": "Hungary", "ROM": "Romania", "BUL": "Bulgaria", "GRE": "Greece",
    "TUR": "Turkey", "YUG": "Yugoslavia",
}
# Distinct colors for the European minors (others get hashed pastels).
COLORS = {
    "HUN": (206, 146, 84),
    "ROM": (196, 176, 72),
    "YUG": (138, 104, 150),
    "BUL": (104, 140, 98),
    "GRE": (108, 156, 200),
    "TUR": (164, 124, 104),
    "SPR": (204, 184, 124),
    "POR": (80, 134, 104),
    "SWE": (84, 118, 186),
    "NOR": (182, 118, 104),
    "FIN": (214, 214, 206),
    "DEN": (180, 96, 88),
    "HOL": (226, 140, 58),
    "BEL": (212, 190, 84),
    "SWI": (166, 84, 132),
    "LIT": (196, 200, 118),
    "LAT": (132, 84, 92),
    "EST": (88, 138, 168),
    "IRE": (92, 166, 108),
    "ICE": (128, 158, 178),
    "LUX": (118, 156, 200),
}
CAPITALS = {
    "HOL": "Amsterdam", "BEL": "Brussels", "POR": "Lisbon", "SPR": "Madrid", "DEN": "Copenhagen",
    "MON": "Ulaanbaatar", "LIT": "Kaunas", "LAT": "Riga", "EST": "Tallinn", "FIN": "Helsinki",
    "SWE": "Stockholm", "NOR": "Oslo", "ICE": "Reykjavík", "IRE": "Dublin", "LUX": "Luxembourg",
    "SWI": "Bern", "HUN": "Budapest", "ROM": "Bucharest", "BUL": "Sofia", "GRE": "Athens",
    "TUR": "Ankara", "YUG": "Belgrade",
}

# Region overrides where 1939 borders differ from today: (adm0_a3, region name) -> tag.
REGION_OVERRIDES = {
    # German Reich: East Prussia, Pomerania, Silesia, Memel
    ("RUS", "Kaliningrad"): "GER",
    ("POL", "West Pomeranian"): "GER", ("POL", "Lubusz"): "GER", ("POL", "Lower Silesian"): "GER",
    ("POL", "Opole"): "GER", ("POL", "Warmian-Masurian"): "GER",
    ("LTU", "Klaipedos"): "GER",
    # Eastern Poland (today Ukraine, Belarus, Lithuania)
    ("UKR", "L'viv"): "POL", ("UKR", "Volyn"): "POL", ("UKR", "Rivne"): "POL",
    ("UKR", "Ternopil'"): "POL", ("UKR", "Ivano-Frankivs'k"): "POL",
    ("BLR", "Brest"): "POL", ("BLR", "Grodno"): "POL", ("LTU", "Vilniaus"): "POL",
    # Hungary took Carpathian Ruthenia in March 1939; Romania held Bukovina and Southern Dobruja
    ("UKR", "Transcarpathia"): "HUN", ("UKR", "Chernivtsi"): "ROM",
    ("BGR", "Dobrich"): "ROM", ("BGR", "Silistra"): "ROM",
    # East Asia: Manchukuo and the Japanese-held north and coast (simplified)
    ("CHN", "Heilongjiang"): "MAN", ("CHN", "Jilin"): "MAN", ("CHN", "Liaoning"): "MAN",
    ("CHN", "Beijing"): "JAP", ("CHN", "Tianjin"): "JAP", ("CHN", "Hebei"): "JAP",
    ("CHN", "Shandong"): "JAP", ("CHN", "Jiangsu"): "JAP", ("CHN", "Shanghai"): "JAP",
    # Spanish Morocco (north)
    ("MAR", "Tanger - Tétouan"): "SPR", ("MAR", "Taza - Al Hoceima - Taounate"): "SPR",
}

# Denser provinces in and near Europe.
def spacing_at(lon: float, lat: float, sea: bool) -> float:
    europe = -12 <= lon <= 45 and 34 <= lat <= 72
    near = -20 <= lon <= 70 and 10 <= lat <= 72
    if sea:
        return SPACING_SEA_NEAR if near else SPACING_SEA
    if europe:
        return SPACING_EUROPE
    if near:
        return SPACING_NEAR
    return SPACING_WORLD


# ---------------------------------------------------------------------------------------------

def fetch(cache: Path):
    cache.mkdir(parents=True, exist_ok=True)
    for name in NE_FILES:
        target = cache / f"{name}.geojson"
        if target.exists():
            continue
        print(f"downloading {name}")
        urllib.request.urlretrieve(NE_BASE + name + ".geojson", target)


def load(cache: Path, name: str) -> list[dict]:
    return json.loads((cache / f"{name}.geojson").read_text(encoding="utf-8"))["features"]


def rings(geometry: dict) -> list[list[list[float]]]:
    """Exterior rings of a Polygon or MultiPolygon (holes are other features or water)."""
    if geometry is None:
        return []
    if geometry["type"] == "Polygon":
        return [geometry["coordinates"][0]]
    if geometry["type"] == "MultiPolygon":
        return [poly[0] for poly in geometry["coordinates"]]
    return []


def ring_pixels(ring: list[list[float]]) -> list[tuple[float, float]]:
    pts = [project(lon, lat) for lon, lat in ring]
    # Rings crossing the frame's seam (lon -169) would smear across the map: split them.
    xs = [p[0] for p in pts]
    if max(xs) - min(xs) > WIDTH / 2:
        mid = WIDTH / 2
        pts = [(x - WIDTH, y) if x > mid and min(xs) < mid / 4 else (x, y) for x, y in pts]
    return pts


def rasterize(features: list[dict], value_of, size=(WIDTH, HEIGHT), order_key=None) -> np.ndarray:
    img = Image.new("I", size, 0)
    draw = ImageDraw.Draw(img)
    items = list(features)
    if order_key:
        items.sort(key=order_key)
    for f in items:
        v = value_of(f)
        if v is None:
            continue
        for ring in rings(f["geometry"]):
            pts = ring_pixels(ring)
            if len(pts) >= 3:
                draw.polygon(pts, fill=int(v))
    return np.array(img, dtype=np.int32)


def nation_color(tag: str) -> tuple[int, int, int]:
    if tag in NATIONS:
        return NATIONS[tag][1]
    if tag in COLORS:
        return COLORS[tag]
    h = int(hashlib.sha1(tag.encode()).hexdigest()[:8], 16)
    hue = (h % 360) / 360.0
    sat = 0.28 + (h >> 9) % 20 / 100.0
    val = 0.55 + (h >> 17) % 20 / 100.0
    r, g, b = colorsys.hsv_to_rgb(hue, sat, val)
    return int(r * 255), int(g * 255), int(b * 255)


def poisson_seeds(mask: np.ndarray, spacing_fn, rng: np.random.Generator, step: int = 4) -> list[tuple[int, int]]:
    """Dart throwing with a position-dependent spacing. Candidates are every `step`-th pixel of
    the mask (jittered), which is plenty for spacings of 15 pixels and up."""
    ys, xs = np.nonzero(mask[::step, ::step])
    ys = ys * step + rng.integers(0, step, len(ys))
    xs = xs * step + rng.integers(0, step, len(xs))
    inside = mask[np.minimum(ys, mask.shape[0] - 1), np.minimum(xs, mask.shape[1] - 1)]
    ys, xs = ys[inside], xs[inside]
    if len(xs) == 0:
        return []
    order = rng.permutation(len(xs))
    cell = 12
    grid: dict[tuple[int, int], list[tuple[int, int, float]]] = {}
    seeds = []
    for i in order:
        x, y = int(xs[i]), int(ys[i])
        lon, lat = unproject(x, y)
        s = spacing_fn(lon, lat)
        gx, gy = x // cell, y // cell
        r = int(math.ceil(s / cell)) + 1
        ok = True
        for dx in range(-r, r + 1):
            for dy in range(-r, r + 1):
                for (sx, sy, ss) in grid.get((gx + dx, gy + dy), ()):
                    if (sx - x) ** 2 + (sy - y) ** 2 < min(s, ss) ** 2:
                        ok = False
                        break
                if not ok:
                    break
            if not ok:
                break
        if ok:
            seeds.append((x, y))
            grid.setdefault((gx, gy), []).append((x, y, s))
    return seeds


def _value_noise_2d(width: int, height: int, wavelength: float, rng: np.random.Generator) -> np.ndarray:
    """Deterministic smooth 2D value noise in [-1, 1] via bicubic-like bilinear interpolation."""
    gw = int(math.ceil(width / wavelength)) + 3
    gh = int(math.ceil(height / wavelength)) + 3
    grid = rng.uniform(-1.0, 1.0, size=(gh, gw)).astype(np.float32)
    xs = np.arange(width, dtype=np.float32) / float(wavelength)
    ys = np.arange(height, dtype=np.float32) / float(wavelength)
    x0 = np.floor(xs).astype(np.int32)
    y0 = np.floor(ys).astype(np.int32)
    fx = xs - x0
    fy = ys - y0
    # Smoothstep (3t^2 - 2t^3) for organic curves without grid creases.
    ux = fx * fx * (3.0 - 2.0 * fx)
    uy = fy * fy * (3.0 - 2.0 * fy)
    g00 = grid[y0[:, None], x0[None, :]]
    g10 = grid[y0[:, None], (x0 + 1)[None, :]]
    g01 = grid[(y0 + 1)[:, None], x0[None, :]]
    g11 = grid[(y0 + 1)[:, None], (x0 + 1)[None, :]]
    top = g00 + (g10 - g00) * ux[None, :]
    bot = g01 + (g11 - g01) * ux[None, :]
    return top + (bot - top) * uy[:, None]


def build_domain_warp(width: int, height: int, seed: int = SEED) -> tuple[np.ndarray, np.ndarray]:
    """2-octave deterministic coordinate warp (dx, dy) in map pixels.
    Amplitude is 5.5 px in Europe and 9.0 px elsewhere; wavelengths 28 px and 12 px."""
    rng = np.random.default_rng(seed)
    dx = (
        0.7 * _value_noise_2d(width, height, WARP_WAVELENGTH_1, rng)
        + 0.3 * _value_noise_2d(width, height, WARP_WAVELENGTH_2, rng)
    )
    dy = (
        0.7 * _value_noise_2d(width, height, WARP_WAVELENGTH_1, rng)
        + 0.3 * _value_noise_2d(width, height, WARP_WAVELENGTH_2, rng)
    )
    # Europe mask for gentler amplitude where provinces are denser.
    xs = np.arange(width, dtype=np.float32)
    ys = np.arange(height, dtype=np.float32)
    lon = xs / width * 360.0 + LON_WEST
    lon = np.where(lon >= 180.0, lon - 360.0, lon)
    m = Y_TOP - ys / height * (Y_TOP - Y_BOTTOM)
    lat = np.degrees((np.arctan(np.exp(m / 1.25)) - np.pi / 4.0) / 0.4)
    in_eu = ((lon >= -12.0) & (lon <= 45.0))[None, :] & ((lat >= 34.0) & (lat <= 72.0))[:, None]
    amp = np.where(in_eu, WARP_AMP_EUROPE, WARP_AMP_WORLD).astype(np.float32)
    # Smooth the Europe transition slightly so there is no step seam.
    amp = ndimage.gaussian_filter(amp, sigma=8.0)
    return dx * amp, dy * amp


def rasterize_river_mask(rivers: list[dict], max_rank: int, line_width: int = 2) -> np.ndarray:
    """Rasterize Natural Earth river centerlines up to max_rank into a boolean mask."""
    img = Image.new("L", (WIDTH, HEIGHT), 0)
    rd = ImageDraw.Draw(img)
    for f in rivers:
        rank = f["properties"].get("scalerank")
        if rank is None:
            rank = 9
        if rank > max_rank:
            continue
        fcla = (f["properties"].get("featurecla") or "").lower()
        if "river" not in fcla:
            continue
        geom = f["geometry"]
        if geom is None:
            continue
        lines = [geom["coordinates"]] if geom["type"] == "LineString" else geom["coordinates"]
        for line in lines:
            pts = [project(lon, lat) for lon, lat in line]
            for a, b in zip(pts, pts[1:]):
                if abs(a[0] - b[0]) < WIDTH / 2:
                    rd.line([a, b], fill=1, width=line_width)
    return np.asarray(img, dtype=bool)


def voronoi(
    mask_ids: np.ndarray,
    group: np.ndarray,
    seeds_by_group: dict[int, list[tuple[int, int]]],
    first_id: int,
    warp: tuple[np.ndarray, np.ndarray] | None = None,
    river_barrier: np.ndarray | None = None,
) -> tuple[np.ndarray, int]:
    """Label each pixel with the nearest seed of its own group using domain-warped coordinates,
    biasing borders to snap onto major rivers when seeds straddle a river."""
    labels = np.zeros(group.shape, dtype=np.int32)
    next_id = first_id
    wx_field, wy_field = warp if warp is not None else (None, None)
    structure = ndimage.generate_binary_structure(2, 1)

    for g, seeds in seeds_by_group.items():
        if not seeds:
            continue
        gmask = group == g
        ys, xs = np.nonzero(gmask)
        if len(xs) == 0:
            continue
        seed_arr = np.array(seeds, dtype=np.float64)
        if wx_field is not None and wy_field is not None:
            qx = xs.astype(np.float64) + wx_field[ys, xs]
            qy = ys.astype(np.float64) + wy_field[ys, xs]
        else:
            qx = xs.astype(np.float64)
            qy = ys.astype(np.float64)

        full_tree = cKDTree(seed_arr)
        _, nearest = full_tree.query(np.column_stack([qx, qy]))
        labels[ys, xs] = nearest + next_id

        # Snap borders onto major rivers where adjacent seeds straddle a river barrier.
        if river_barrier is not None and len(seeds) > 1:
            ys_min, ys_max = int(ys.min()), int(ys.max()) + 1
            xs_min, xs_max = int(xs.min()), int(xs.max()) + 1
            sub_g = gmask[ys_min:ys_max, xs_min:xs_max]
            sub_r = river_barrier[ys_min:ys_max, xs_min:xs_max]
            if (sub_g & sub_r).any():
                comp, ncomp = ndimage.label(sub_g & ~sub_r, structure=structure)
                if ncomp > 1:
                    seeds_in_comp: dict[int, list[int]] = {}
                    for si, (sx, sy) in enumerate(seeds):
                        ry, rx = sy - ys_min, sx - xs_min
                        if 0 <= ry < comp.shape[0] and 0 <= rx < comp.shape[1]:
                            c = int(comp[ry, rx])
                            if c > 0:
                                seeds_in_comp.setdefault(c, []).append(si)
                    comp_objs = ndimage.find_objects(comp)
                    for c, s_indices in seeds_in_comp.items():
                        if len(s_indices) == len(seeds):
                            continue
                        csl = comp_objs[c - 1]
                        if csl is None:
                            continue
                        sub_cy, sub_cx = np.nonzero(comp[csl] == c)
                        gy = sub_cy + csl[0].start + ys_min
                        gx = sub_cx + csl[1].start + xs_min
                        if wx_field is not None and wy_field is not None:
                            cqx = gx.astype(np.float64) + wx_field[gy, gx]
                            cqy = gy.astype(np.float64) + wy_field[gy, gx]
                        else:
                            cqx = gx.astype(np.float64)
                            cqy = gy.astype(np.float64)
                        sub_tree = cKDTree(seed_arr[s_indices])
                        _, sub_near = sub_tree.query(np.column_stack([cqx, cqy]))
                        mapped = np.array(s_indices, dtype=np.int32)[sub_near]
                        labels[gy, gx] = mapped + next_id

        next_id += len(seeds)
    return labels, next_id


def fix_fragments(labels: np.ndarray, group: np.ndarray, next_id: int) -> tuple[np.ndarray, int]:
    """Each label must be one connected piece. Small extra pieces join a same-group neighbor;
    big ones become their own province; tiny isolated ones are dropped (label 0)."""
    # Pixels of a group with no seed at all get their own provinces first.
    structure = ndimage.generate_binary_structure(2, 1)  # 4-connected, like mapgen.py
    orphan = (labels == 0) & (group > 0)
    comp, n = ndimage.label(orphan, structure=structure)
    for c in range(1, n + 1):
        labels[comp == c] = next_id
        next_id += 1
    objects = ndimage.find_objects(labels)
    h_img, w_img = labels.shape
    for lab, sl in enumerate(objects, start=1):
        if sl is None:
            continue
        psl = (
            slice(max(sl[0].start - 1, 0), min(sl[0].stop + 1, h_img)),
            slice(max(sl[1].start - 1, 0), min(sl[1].stop + 1, w_img)),
        )
        sub_labels = labels[psl]
        sub_group = group[psl]
        sub = sub_labels == lab
        comp, n = ndimage.label(sub, structure=structure)
        if n <= 1:
            continue
        sizes = ndimage.sum(sub, comp, range(1, n + 1))
        keep = int(np.argmax(sizes)) + 1
        for c in range(1, n + 1):
            if c == keep:
                continue
            piece = comp == c
            size = int(sizes[c - 1])
            ring = ndimage.binary_dilation(piece, structure=structure) & ~piece
            neighbor_labels = sub_labels[ring]
            neighbor_groups = sub_group[ring]
            g = int(sub_group[piece][0])
            same = neighbor_labels[(neighbor_groups == g) & (neighbor_labels > 0) & (neighbor_labels != lab)]
            if size < MIN_PROVINCE_PIXELS and len(same) > 0:
                values, counts = np.unique(same, return_counts=True)
                sub_labels[piece] = int(values[np.argmax(counts)])
            elif size >= 6:
                sub_labels[piece] = next_id
                next_id += 1
            else:
                sub_labels[piece] = 0
    return labels, next_id


def merge_stray_parts(labels: np.ndarray) -> np.ndarray:
    """Final pass: every province must be one 4-connected piece. A smaller extra piece (left by
    filling dropped islets) joins the province it touches most."""
    structure = ndimage.generate_binary_structure(2, 1)
    for _ in range(4):
        changed = False
        for lab, sl in enumerate(ndimage.find_objects(labels), start=1):
            if sl is None:
                continue
            sl = tuple(slice(max(a.start - 1, 0), a.stop + 1) for a in sl)
            sub = labels[sl] == lab
            comp, n = ndimage.label(sub, structure=structure)
            if n <= 1:
                continue
            sizes = ndimage.sum(sub, comp, range(1, n + 1))
            keep = int(np.argmax(sizes)) + 1
            view = labels[sl]
            for c in range(1, n + 1):
                if c == keep:
                    continue
                piece = comp == c
                ring = ndimage.binary_dilation(piece, structure=structure) & ~piece
                around = view[ring]
                around = around[(around != lab) & (around > 0)]
                if len(around):
                    values, counts = np.unique(around, return_counts=True)
                    view[piece] = int(values[np.argmax(counts)])
                    changed = True
        if not changed:
            break
    return labels


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cache", type=Path)
    ap.add_argument("out", type=Path, nargs="?")
    ap.add_argument("--fetch", action="store_true")
    ap.add_argument("--preview", type=Path)
    args = ap.parse_args()
    if args.fetch:
        fetch(args.cache)
        if not args.out:
            return
    rng = np.random.default_rng(SEED)

    admin1 = load(args.cache, "ne_10m_admin_1_states_provinces")
    regions = load(args.cache, "ne_10m_geography_regions_polys")
    marine = load(args.cache, "ne_10m_geography_marine_polys")
    places = load(args.cache, "ne_10m_populated_places_simple")
    lakes = load(args.cache, "ne_10m_lakes")
    rivers = load(args.cache, "ne_10m_rivers_lake_centerlines")

    # Nation tags.
    tags: list[str] = []
    tag_index: dict[str, int] = {}

    def tag_id(tag: str) -> int:
        if tag not in tag_index:
            tags.append(tag)
            tag_index[tag] = len(tags)
        return tag_index[tag]

    for tag in NATIONS:
        tag_id(tag)
    country_names: dict[str, str] = {}

    def nation_of(f: dict) -> int | None:
        p = f["properties"]
        a3 = p.get("adm0_a3")
        if not a3 or a3 == "ATA":
            return None
        tag = REGION_OVERRIDES.get((a3, p.get("name"))) or COUNTRY.get(a3) or a3
        country_names.setdefault(tag, p.get("admin") or tag)
        return tag_id(tag)

    print("rasterizing land")
    area = lambda f: -float(f["properties"].get("area_sqkm") or 0)  # noqa: E731 - big first
    land_nation = rasterize(admin1, nation_of, order_key=area)
    for i, f in enumerate(admin1):
        f["_i"] = i + 1
    admin_index = rasterize(admin1, lambda f: f["_i"], order_key=area)
    raw_lakes = rasterize(lakes, lambda f: 1) > 0
    lake_comp, n_lakes = ndimage.label(raw_lakes)
    if n_lakes > 0:
        lake_sizes = np.bincount(lake_comp.ravel())
        keep_lake = lake_sizes >= MIN_LAKE_PIXELS
        keep_lake[0] = False
        lake_mask = keep_lake[lake_comp]
    else:
        lake_mask = raw_lakes
    land_nation[lake_mask] = 0
    admin_index[lake_mask] = 0
    land = land_nation > 0

    print("building domain warp and river barriers")
    warp = build_domain_warp(WIDTH, HEIGHT, SEED)
    river_barrier = rasterize_river_mask(rivers, max_rank=4, line_width=2)

    print("seeding land provinces")
    seeds_by_nation: dict[int, list[tuple[int, int]]] = {}
    for n in range(1, len(tags) + 1):
        seeds_by_nation[n] = poisson_seeds(land_nation == n, lambda lo, la: spacing_at(lo, la, False), rng)
    labels, next_id = voronoi(None, land_nation, seeds_by_nation, 1, warp=warp, river_barrier=river_barrier)
    labels, next_id = fix_fragments(labels, land_nation, next_id)
    land_count = next_id - 1

    print("seeding sea zones")
    sea = ~land
    sea_group = sea.astype(np.int32)
    sea_seeds = {1: poisson_seeds(sea, lambda lo, la: spacing_at(lo, la, True), rng, step=8)}
    sea_labels, next_id = voronoi(None, sea_group, sea_seeds, next_id)
    sea_labels, next_id = fix_fragments(sea_labels, sea_group, next_id)
    labels = np.where(land, labels, sea_labels)

    # Renumber 1..N with land first, dropping empty ids.
    used = np.unique(labels)
    used = used[used > 0]
    remap = np.zeros(int(labels.max()) + 1, dtype=np.int32)
    land_ids = [int(u) for u in used if u <= land_count or (land[labels == u].any())]
    land_set = set(land_ids)
    sea_ids = [int(u) for u in used if int(u) not in land_set]
    for new, old in enumerate(land_ids + sea_ids, start=1):
        remap[old] = new
    labels = remap[labels]
    n_land, n_total = len(land_ids), len(land_ids) + len(sea_ids)
    print(f"{n_land} land provinces, {len(sea_ids)} sea zones")

    # Per-province facts.
    flat = labels.ravel()
    counts = np.bincount(flat, minlength=n_total + 1)
    nation_of_prov = np.zeros(n_total + 1, dtype=np.int32)
    # Majority nation per land province.
    land_px = flat > 0
    pairs = flat[land_px].astype(np.int64) * 1000 + land_nation.ravel()[land_px]
    uniq, cnt = np.unique(pairs, return_counts=True)
    best: dict[int, tuple[int, int]] = {}
    for u, c in zip(uniq, cnt):
        pid, nat = int(u // 1000), int(u % 1000)
        if nat and (pid not in best or c > best[pid][1]):
            best[pid] = (nat, int(c))
    for pid, (nat, _) in best.items():
        nation_of_prov[pid] = nat

    ys_all, xs_all = np.indices(labels.shape)
    sx = np.bincount(flat, weights=xs_all.ravel(), minlength=n_total + 1)
    sy = np.bincount(flat, weights=ys_all.ravel(), minlength=n_total + 1)
    cx = sx / np.maximum(counts, 1)
    cy = sy / np.maximum(counts, 1)

    # Terrain from Natural Earth physical regions.
    terrain_layer = {"Range/mtn": 3, "Plateau": 2, "Foothills": 2, "Desert": 4, "Wetlands": 5}
    terr = rasterize(regions, lambda f: terrain_layer.get(f["properties"]["FEATURECLA"]),
                     order_key=lambda f: -float(f["properties"].get("SCALERANK") or 0))
    terrain_names = {0: "plains", 2: "hills", 3: "mountain", 4: "desert", 5: "marsh"}

    # Cities: names, victory points, urban terrain, capitals.
    city_by_prov: dict[int, dict] = {}
    for f in places:
        p = f["properties"]
        x, y = project(p["longitude"], p["latitude"])
        xi, yi = int(x), int(y)
        if not (0 <= xi < WIDTH and 0 <= yi < HEIGHT):
            continue
        pid = int(labels[yi, xi])
        if 1 <= pid <= n_land:
            cur = city_by_prov.get(pid)
            if cur is None or (p.get("pop_max") or 0) > (cur.get("pop_max") or 0):
                city_by_prov[pid] = p

    def find_city(name: str) -> int | None:
        for pid, c in city_by_prov.items():
            if c.get("name") == name or c.get("nameascii") == name:
                return pid
        for f in places:
            p = f["properties"]
            if p.get("name") == name or p.get("nameascii") == name:
                x, y = project(p["longitude"], p["latitude"])
                pid = int(labels[int(y), int(x)])
                if 1 <= pid <= n_land:
                    return pid
        return None

    rows = []
    rng_colors = np.random.default_rng(7)
    used_colors = set()
    prov_colors = {}
    for pid in range(1, n_total + 1):
        while True:
            c = tuple(int(v) for v in rng_colors.integers(1, 256, 3))
            if c not in used_colors:
                used_colors.add(c)
                prov_colors[pid] = c
                break

    names_used: dict[str, int] = {}

    def unique(name: str) -> str:
        names_used[name] = names_used.get(name, 0) + 1
        return name if names_used[name] == 1 else f"{name} {names_used[name]}"

    region_name = {}
    adm_flat = admin_index.ravel()
    # Majority admin-1 region per land province, for names.
    pairs = flat[land_px].astype(np.int64) * 10000 + adm_flat[land_px]
    uniq, cnt = np.unique(pairs, return_counts=True)
    bestadm: dict[int, tuple[int, int]] = {}
    for u, c in zip(uniq, cnt):
        pid, a = int(u // 10000), int(u % 10000)
        if a and (pid not in bestadm or c > bestadm[pid][1]):
            bestadm[pid] = (a, int(c))
    for pid, (a, _) in bestadm.items():
        region_name[pid] = admin1[a - 1]["properties"].get("name") or "Province"

    terr_pairs = flat.astype(np.int64) * 10 + terr.ravel()
    uniq, cnt = np.unique(terr_pairs, return_counts=True)
    terr_best: dict[int, tuple[int, int]] = {}
    for u, c in zip(uniq, cnt):
        pid, t = int(u // 10), int(u % 10)
        if pid and (pid not in terr_best or c > terr_best[pid][1]):
            terr_best[pid] = (t, int(c))

    # Sea zone names from Natural Earth marine areas.
    for i, f in enumerate(marine):
        f["_i"] = i + 1
    marine_index = rasterize(marine, lambda f: f["_i"],
                             order_key=lambda f: -float(f["properties"].get("scalerank") or 0))
    sea_name = {}
    for pid in range(n_land + 1, n_total + 1):
        xi, yi = int(cx[pid]), int(cy[pid])
        m = int(marine_index[min(yi, HEIGHT - 1), min(xi, WIDTH - 1)])
        sea_name[pid] = (marine[m - 1]["properties"].get("name") if m else None) or "Open Sea"

    capitals: dict[str, int] = {}
    for tag in tags:
        cap = NATIONS[tag][3] if tag in NATIONS else CAPITALS.get(tag)
        pid = find_city(cap) if cap else None
        if pid is None or tags[nation_of_prov[pid] - 1] != tag:
            # Largest city in the nation.
            cands = [(c.get("pop_max") or 0, pid2) for pid2, c in city_by_prov.items()
                     if tags[nation_of_prov[pid2] - 1] == tag]
            pid = max(cands)[1] if cands else None
        if pid is None:
            provs = [p for p in range(1, n_land + 1) if tags[nation_of_prov[p] - 1] == tag]
            pid = max(provs, key=lambda p: counts[p]) if provs else None
        if pid is not None:
            capitals[tag] = pid

    capital_set = set(capitals.values())
    for pid in range(1, n_total + 1):
        if pid <= n_land:
            nat = tags[nation_of_prov[pid] - 1]
            city = city_by_prov.get(pid)
            name = unique(city["name"] if city else region_name.get(pid, "Province"))
            t = terr_best.get(pid, (0, 0))[0]
            terrain = terrain_names.get(t, "plains")
            lon, lat = unproject(cx[pid], cy[pid])
            if terrain == "plains" and ((lat > 56 and -10 < lon < 180) or (lat > 50 and -140 < lon < -55)):
                terrain = "forest"  # boreal forest belt
            if terrain == "plains" and abs(lat) < 8 and (-80 < lon < -45 or 8 < lon < 30 or 95 < lon < 150):
                terrain = "forest"  # rainforest
            pop = (city.get("pop_max") or 0) if city else 0
            vp = 0
            if pid in capital_set:
                vp = 20 if nat in NATIONS and NATIONS[nat][2] else 8
            elif pop >= 5_000_000:
                vp = 8
            elif pop >= 2_000_000:
                vp = 5
            elif pop >= 800_000:
                vp = 2
            elif pop >= 300_000:
                vp = 1
            if pop >= 3_000_000 or (pid in capital_set and pop >= 1_000_000):
                terrain = "urban"
            infra = 3 if lon > -12 and lon < 45 and lat > 35 else 2 if pop > 500_000 else 1
            rows.append([pid, *prov_colors[pid], "land", name, terrain, nat, vp, infra,
                         1 if infra >= 3 else 0, 1 if vp >= 2 else 0, 0, 0, 0])
        else:
            rows.append([pid, *prov_colors[pid], "sea", unique(sea_name[pid]), "plains", "", 0, 0, 0, 0, 0, 0, 0])

    # Coastal land provinces get a port slot.
    coastal = set()
    sea_mask = labels > n_land
    near_sea = ndimage.binary_dilation(sea_mask, structure=np.ones((3, 3), bool))
    for pid in np.unique(labels[near_sea & (labels > 0) & (labels <= n_land)]):
        coastal.add(int(pid))
    for r in rows:
        if r[4] == "land" and r[0] in coastal:
            r[13] = 1

    # Rivers: province pairs whose border a major river follows (10m centerlines, scalerank <= 6).
    river = rasterize_river_mask(rivers, max_rank=6, line_width=3)
    river_pairs: dict[tuple[int, int], int] = {}
    for dy, dx in ((0, 1), (1, 0)):
        a = labels[: HEIGHT - dy, : WIDTH - dx]
        b = labels[dy:, dx:]
        on = river[: HEIGHT - dy, : WIDTH - dx] & (a != b) & (a > 0) & (b > 0) & (a <= n_land) & (b <= n_land)
        for x, y in zip(a[on], b[on]):
            key = (min(int(x), int(y)), max(int(x), int(y)))
            river_pairs[key] = river_pairs.get(key, 0) + 1
    border_len: dict[tuple[int, int], int] = {}
    for dy, dx in ((0, 1), (1, 0)):
        a = labels[: HEIGHT - dy, : WIDTH - dx]
        b = labels[dy:, dx:]
        on = (a != b) & (a > 0) & (b > 0) & (a <= n_land) & (b <= n_land)
        for x, y in zip(a[on], b[on]):
            key = (min(int(x), int(y)), max(int(x), int(y)))
            border_len[key] = border_len.get(key, 0) + 1
    river_list = sorted(k for k, v in river_pairs.items() if v >= 0.4 * border_len.get(k, 1))

    # Write the map source.
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    palette = np.zeros((n_total + 1, 3), dtype=np.uint8)
    for pid, c in prov_colors.items():
        palette[pid] = c
    rgb = palette[labels]
    # Pixels with no province (tiny dropped islands) take the nearest province's color.
    missing = labels == 0
    if missing.any():
        _, (iy, ix) = ndimage.distance_transform_edt(missing, return_indices=True)
        labels = merge_stray_parts(labels[iy, ix])
        rgb = palette[labels]
    Image.fromarray(rgb, "RGB").save(out / "provinces.png", optimize=True)
    with open(out / "provinces.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["id", "r", "g", "b", "kind", "name", "terrain", "owner", "vp", "infra", "rail",
                    "factory", "fort", "port", "airbase"])
        w.writerows(rows)
    present = sorted({tags[nation_of_prov[p] - 1] for p in range(1, n_land + 1)})
    nations_out = []
    for tag in present:
        name = NATIONS[tag][0] if tag in NATIONS else NAMES.get(tag) or country_names.get(tag, tag)
        entry = {"tag": tag, "name": name, "color": list(nation_color(tag)), "capital": capitals[tag]}
        if not (tag in NATIONS and NATIONS[tag][2]):
            entry["major"] = False
        nations_out.append(entry)
    (out / "nations.json").write_text(json.dumps(nations_out, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    (out / "map.json").write_text(json.dumps({"id": "world", "name": "World, September 1939"}, indent=2) + "\n", encoding="utf-8")
    with open(out / "rivers.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["a", "b"])
        w.writerows(river_list)
    (out / "SOURCE.md").write_text(
        "Generated by tools/mapgen/make_world_map.py from Natural Earth (public domain, "
        "https://www.naturalearthdata.com/about/terms-of-use/). 1939 nations are assigned by rules "
        "in that script; borders are approximate.\n", encoding="utf-8")
    print(f"wrote {out}: {n_land} land, {len(sea_ids)} sea, {len(present)} nations, {len(river_list)} river borders")


if __name__ == "__main__":
    sys.exit(main())
