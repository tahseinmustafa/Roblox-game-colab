#!/usr/bin/env python3
"""Generate the Phase 1 test theater as pipeline input (mapsrc/ww2/test/).

This is a fictional, procedurally generated map used only to test rendering, selection,
replication and performance. It is seeded, so re-running gives the same files.

  python tools/mapgen/make_test_map.py mapsrc/ww2/test

Then run the pipeline:
  python tools/mapgen/mapgen.py mapsrc/ww2/test data/ww2/test
"""

from __future__ import annotations

import csv
import json
import sys
from collections import defaultdict, deque
from pathlib import Path

import numpy as np
from PIL import Image

W, H = 1024, 768
LAND_SEEDS = 100
SEA_SEEDS = 8
SEED = 1939

NATIONS = [
    {"tag": "RED", "name": "Redmark", "color": [168, 72, 60], "anchor": (0.78, 0.18)},
    {"tag": "BLU", "name": "Bluehaven", "color": [62, 90, 170], "anchor": (0.40, 0.25)},
    {"tag": "GRN", "name": "Greenmoor", "color": [84, 128, 78], "anchor": (0.50, 0.75)},
    {"tag": "YEL", "name": "Goldfield", "color": [190, 160, 72], "anchor": (0.88, 0.80)},
]
SEA_NAMES = [
    "Grey Gulf",
    "Cold Strait",
    "Outer Banks",
    "Western Deep",
    "Iron Bay",
    "Southern Reach",
    "Mist Channel",
    "Long Sound",
    "Salt Basin",
    "Storm Shelf",
]
SYL_A = ["Al", "Bran", "Cor", "Dun", "El", "Fal", "Gar", "Hol", "Ist", "Kar", "Lor", "Mar", "Nor", "Ost", "Pel", "Ros", "Sar", "Tor", "Val", "Wen"]
SYL_B = ["a", "e", "i", "o", "u", "ar", "en", "is", "on", "ur"]
SYL_C = ["burg", "dal", "feld", "gard", "heim", "lin", "mont", "ova", "stad", "ton", "vik", "wick"]


def value_noise(rng, w, h, cell, octaves=4):
    """Smooth fractal noise in [0, 1] built from bilinearly upscaled random grids."""
    out = np.zeros((h, w), dtype=np.float64)
    amp, total = 1.0, 0.0
    for o in range(octaves):
        c = max(2, cell >> o)
        gw, gh = w // c + 2, h // c + 2
        grid = rng.random((gh, gw)).astype(np.float32)
        img = Image.fromarray(grid, mode="F").resize((gw * c, gh * c), Image.BILINEAR)
        out += amp * np.asarray(img, dtype=np.float64)[:h, :w]
        total += amp
        amp *= 0.5
    return out / total


def poisson(rng, mask, count, min_dist, tries=20000):
    ys, xs = np.nonzero(mask)
    pts = []
    for _ in range(tries):
        if len(pts) >= count:
            break
        i = rng.integers(len(xs))
        p = (float(xs[i]), float(ys[i]))
        if all((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 >= min_dist**2 for q in pts):
            pts.append(p)
    return pts


def label_components(labels, pid, bounds):
    x0, y0, x1, y1 = bounds
    sub = labels[y0:y1, x0:x1] == pid
    comp = np.zeros(sub.shape, dtype=np.int32)
    n = 0
    h, w = sub.shape
    for sy, sx in zip(*np.nonzero(sub)):
        if comp[sy, sx]:
            continue
        n += 1
        q = deque([(sy, sx)])
        comp[sy, sx] = n
        while q:
            y, x = q.popleft()
            for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                if 0 <= ny < h and 0 <= nx < w and sub[ny, nx] and not comp[ny, nx]:
                    comp[ny, nx] = n
                    q.append((ny, nx))
    return comp, n


def fix_fragments(labels, kind_of):
    """Keep each province's largest part; give stray parts to a neighbor of the same kind."""
    for _ in range(10):
        changed = False
        for pid in np.unique(labels).tolist():
            ys, xs = np.nonzero(labels == pid)
            bounds = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
            comp, n = label_components(labels, pid, bounds)
            if n <= 1:
                continue
            sizes = np.bincount(comp.ravel())[1:]
            keep = int(np.argmax(sizes)) + 1
            x0, y0 = bounds[0], bounds[1]
            for c in range(1, n + 1):
                if c == keep:
                    continue
                cy, cx = np.nonzero(comp == c)
                votes = defaultdict(int)
                for y, x in zip((cy + y0).tolist(), (cx + x0).tolist()):
                    for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                        if 0 <= ny < H and 0 <= nx < W:
                            q = int(labels[ny, nx])
                            if q != pid:
                                # Prefer a neighbor of the same kind; a lone island or lake joins its surroundings.
                                votes[q] += 1000 if kind_of[q] == kind_of[pid] else 1
                if votes:
                    target = max(votes, key=lambda k: (votes[k], -k))
                    labels[cy + y0, cx + x0] = target
                    changed = True
        if not changed:
            return


def seg_intersect(p1, p2, p3, p4):
    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    d1, d2 = cross(p3, p4, p1), cross(p3, p4, p2)
    d3, d4 = cross(p1, p2, p3), cross(p1, p2, p4)
    return (d1 > 0) != (d2 > 0) and (d3 > 0) != (d4 > 0)


def main(out: Path) -> int:
    rng = np.random.default_rng(SEED)
    yy, xx = np.indices((H, W)).astype(np.float64)

    # Land: east and north are land, a coast runs down the west and across the south-west.
    n1 = value_noise(rng, W, H, 128)
    score = 0.95 * (xx / W) + 0.40 * (1 - yy / H) + 0.55 * n1 - 0.82
    island = ((xx - 0.13 * W) ** 2 + (yy - 0.22 * H) ** 2) < (48 + 30 * n1) ** 2
    land = (score > 0) | island

    # Domain warp for natural-looking borders.
    wx = (value_noise(rng, W, H, 64) - 0.5) * 36
    wy = (value_noise(rng, W, H, 64) - 0.5) * 36
    px, py = xx + wx, yy + wy

    land_area = int(land.sum())
    r_land = (land_area / LAND_SEEDS) ** 0.5 * 0.78
    land_seeds = poisson(rng, land & ~island, LAND_SEEDS - 2, r_land)
    land_seeds += poisson(rng, island, 2, 30)
    sea_seeds = poisson(rng, ~land, SEA_SEEDS, ((W * H - land_area) / SEA_SEEDS) ** 0.5 * 0.7)

    labels = np.zeros((H, W), dtype=np.int32)
    seeds = [("land", s) for s in land_seeds] + [("sea", s) for s in sea_seeds]
    best = np.full((H, W), np.inf)
    for i, (kind, (sx, sy)) in enumerate(seeds):
        d = (px - sx) ** 2 + (py - sy) ** 2
        ok = land if kind == "land" else ~land
        better = ok & (d < best)
        best[better] = d[better]
        labels[better] = i + 1
    kind_of = {i + 1: k for i, (k, _) in enumerate(seeds)}
    fix_fragments(labels, kind_of)

    # Renumber 1..N in reading order of their centers (land first, then sea).
    present = [p for p in np.unique(labels).tolist() if p]
    centers = {}
    for p in present:
        ys, xs = np.nonzero(labels == p)
        centers[p] = (float(xs.mean()), float(ys.mean()))
    order = sorted(present, key=lambda p: (kind_of[p] != "land", int(centers[p][1] // 96), centers[p][0]))
    remap = np.zeros(len(seeds) + 1, dtype=np.int32)
    for new, old in enumerate(order, start=1):
        remap[old] = new
    labels = remap[labels]
    kind = {int(remap[p]): kind_of[p] for p in present}
    center = {int(remap[p]): centers[p] for p in present}
    ids = sorted(kind)
    land_ids = [p for p in ids if kind[p] == "land"]

    # Adjacency from pixels.
    adj = defaultdict(set)
    for a, b in ((labels[:, 1:], labels[:, :-1]), (labels[1:, :], labels[:-1, :])):
        m = a != b
        for u, v in set(zip(a[m].tolist(), b[m].tolist())):
            adj[u].add(v)
            adj[v].add(u)

    # Nations: grow from capitals over land adjacency, one province per nation per round.
    def nearest(fx, fy):
        return min(land_ids, key=lambda p: (center[p][0] - fx * W) ** 2 + (center[p][1] - fy * H) ** 2)

    capitals = [nearest(*n["anchor"]) for n in NATIONS]
    owner = {c: n["tag"] for c, n in zip(capitals, NATIONS)}
    dist = {c: 0 for c in capitals}
    frontiers = [deque([c]) for c in capitals]
    while any(frontiers):
        for i, fr in enumerate(frontiers):
            while fr:
                cur = fr.popleft()
                grown = False
                for q in sorted(adj[cur], key=lambda q: (center[q][0] - center[cur][0]) ** 2 + (center[q][1] - center[cur][1]) ** 2):
                    if kind[q] == "land" and q not in owner:
                        owner[q] = NATIONS[i]["tag"]
                        dist[q] = dist[cur] + 1
                        fr.append(q)
                        fr.appendleft(cur)
                        grown = True
                        break
                if grown:
                    break
    for p in land_ids:  # islands not reachable over land
        if p not in owner:
            c = min(capitals, key=lambda c: (center[c][0] - center[p][0]) ** 2 + (center[c][1] - center[p][1]) ** 2)
            owner[p] = owner[c]
            dist[p] = 4

    # Terrain.
    forest_n = value_noise(rng, W, H, 96)
    marsh_n = value_noise(rng, W, H, 96)
    ridge_a, ridge_b = np.array([0.52 * W, 0.98 * H]), np.array([0.98 * W, 0.50 * H])

    def ridge_dist(x, y):
        p = np.array([x, y])
        ab = ridge_b - ridge_a
        t = np.clip(np.dot(p - ridge_a, ab) / np.dot(ab, ab), 0, 1)
        return float(np.linalg.norm(p - (ridge_a + t * ab)))

    coastal = {p: any(kind[q] == "sea" for q in adj[p] if q) for p in land_ids}
    terrain = {}
    for p in ids:
        if kind[p] == "sea":
            terrain[p] = "plains"
            continue
        x, y = center[p]
        rd = ridge_dist(x, y)
        ix, iy = int(min(W - 1, x)), int(min(H - 1, y))
        if rd < 45:
            terrain[p] = "mountain"
        elif rd < 95:
            terrain[p] = "hills"
        elif x > 0.80 * W and y > 0.82 * H:
            terrain[p] = "desert"
        elif coastal[p] and marsh_n[iy, ix] > 0.62:
            terrain[p] = "marsh"
        elif forest_n[iy, ix] > 0.58:
            terrain[p] = "forest"
        else:
            terrain[p] = "plains"

    # Cities: capitals plus the two most central provinces of each nation.
    vp = {p: 0 for p in ids}
    cities = set(capitals)
    for c, n in zip(capitals, NATIONS):
        mine = [p for p in land_ids if owner[p] == n["tag"] and p != c and terrain[p] != "mountain"]
        mine.sort(key=lambda p: (dist[p], p))
        for p in mine[1:6:3]:
            cities.add(p)
            vp[p] = 3
    for c in capitals:
        vp[c] = 10
    for p in cities:
        terrain[p] = "urban"
    for p in land_ids:
        if p not in cities and dist[p] <= 2 and p % 3 == 0:
            vp[p] = 1

    # Rivers: two curves from the mountains to the coast.
    rivers_lines = [
        [(0.70 * W, 0.70 * H), (0.55 * W, 0.55 * H), (0.42 * W, 0.50 * H), (0.25 * W, 0.62 * H)],
        [(0.86 * W, 0.62 * H), (0.80 * W, 0.40 * H), (0.62 * W, 0.30 * H), (0.50 * W, 0.08 * H)],
    ]
    rivers = set()
    for p in land_ids:
        for q in adj[p]:
            if q > p and kind.get(q) == "land":
                for line in rivers_lines:
                    if any(seg_intersect(center[p], center[q], line[i], line[i + 1]) for i in range(len(line) - 1)):
                        rivers.add((p, q))

    # Names.
    used = set()
    name = {}
    sea_i = 0
    for p in ids:
        if kind[p] == "sea":
            name[p] = SEA_NAMES[sea_i % len(SEA_NAMES)]
            sea_i += 1
            continue
        while True:
            s = SYL_A[rng.integers(len(SYL_A))] + SYL_B[rng.integers(len(SYL_B))] + SYL_C[rng.integers(len(SYL_C))]
            if s not in used:
                used.add(s)
                name[p] = s
                break

    def color(p):
        return (40 + (p * 67) % 180, 40 + (p * 131) % 180, p)

    out.mkdir(parents=True, exist_ok=True)
    lut = np.zeros((max(ids) + 1, 3), dtype=np.uint8)
    for p in ids:
        lut[p] = color(p)
    Image.fromarray(lut[labels], "RGB").save(out / "provinces.png", optimize=True)

    with open(out / "provinces.csv", "w", newline="") as f:
        wr = csv.writer(f, lineterminator="\n")
        wr.writerow(["id", "r", "g", "b", "kind", "name", "terrain", "owner", "vp", "infra", "rail", "factory", "fort", "port", "airbase"])
        for p in ids:
            r, g, b = color(p)
            if kind[p] == "sea":
                wr.writerow([p, r, g, b, "sea", name[p], "", "", 0, 0, 0, 0, 0, 0, 0])
                continue
            infra = max(1, 5 - dist[p]) if terrain[p] != "mountain" else 1
            rail = 3 if p in capitals else (2 if infra >= 4 else (1 if infra >= 3 else 0))
            factory = 3 if p in capitals else (2 if p in cities else (1 if infra >= 4 else 0))
            port = 1 if coastal[p] and terrain[p] != "marsh" else 0
            airbase = 1 if p in cities else 0
            wr.writerow([p, r, g, b, "land", name[p], terrain[p], owner[p], vp[p], infra, rail, factory, 0, port, airbase])

    with open(out / "rivers.csv", "w", newline="") as f:
        wr = csv.writer(f, lineterminator="\n")
        wr.writerow(["a", "b"])
        for a, b in sorted(rivers):
            wr.writerow([a, b])

    nations = [{"tag": n["tag"], "name": n["name"], "color": n["color"], "capital": c} for n, c in zip(NATIONS, capitals)]
    (out / "nations.json").write_text(json.dumps(nations, indent=2) + "\n")
    (out / "map.json").write_text(json.dumps({"id": "test", "name": "Test theater (fictional)"}, indent=2) + "\n")
    print(f"make_test_map: {len(land_ids)} land provinces, {len(ids) - len(land_ids)} sea zones, {len(rivers)} river borders")
    return 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1] if len(sys.argv) > 1 else "mapsrc/ww2/test")))
