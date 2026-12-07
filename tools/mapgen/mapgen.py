#!/usr/bin/env python3
"""Map data pipeline: color-coded province image -> Luau data for the game.

Input folder (e.g. mapsrc/ww2/test/):
  map.json        {"id": "test", "name": "Test theater"}
  provinces.png   one unique RGB color per province
  provinces.csv   id,r,g,b,kind,name,terrain,owner,vp,infra,rail,factory,fort,port,airbase
  nations.json    [{"tag": "RED", "name": "...", "color": [r, g, b], "capital": 12, "major": false?}, ...]
  rivers.csv      a,b   (optional) province pairs whose shared border is a river
  relief.png      (optional) 8-bit grey shaded relief, 128 = flat, at 1/N of the map's size
  riverlines.png  (optional) 1-bit river lines at the map's size (both from make_world_relief.py)

Output folder (e.g. data/ww2/test/):
  Map.luau        provinces, adjacencies, border polylines, triangles, ID raster
  Nations.luau    nation list
  Relief.luau     (with relief.png) shading and river rasters, base64, for the map painters

Usage:
  python tools/mapgen/mapgen.py mapsrc/ww2/test data/ww2/test [--preview out.png] [--check]

--check regenerates in memory and fails if the output files differ (used by CI).
Exit code 1 on validation errors. Warnings are printed but do not fail.
"""

from __future__ import annotations

import argparse
import base64
import csv
import json
import sys
from collections import defaultdict, deque
from pathlib import Path

import numpy as np
from PIL import Image

TERRAINS = ("plains", "forest", "hills", "mountain", "marsh", "urban", "desert")
KINDS = ("land", "sea")
SIMPLIFY_EPSILON = 1.0  # pixels, Douglas-Peucker tolerance for border polylines


class MapError(Exception):
    pass


# ---------------------------------------------------------------------------
# Input


def read_inputs(src: Path):
    errors: list[str] = []
    meta = json.loads((src / "map.json").read_text(encoding="utf-8"))
    img = Image.open(src / "provinces.png").convert("RGB")
    rgb = np.asarray(img, dtype=np.uint32)
    height, width = rgb.shape[0], rgb.shape[1]
    packed = (rgb[:, :, 0] << 16) | (rgb[:, :, 1] << 8) | rgb[:, :, 2]

    provinces: list[dict] = []
    color_to_id: dict[int, int] = {}
    with open(src / "provinces.csv", newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            pid = int(row["id"])
            color = (int(row["r"]) << 16) | (int(row["g"]) << 8) | int(row["b"])
            if color in color_to_id:
                errors.append(f"province {pid}: color {row['r']},{row['g']},{row['b']} already used by {color_to_id[color]}")
            color_to_id[color] = pid
            kind = row["kind"].strip()
            terrain = (row.get("terrain") or "plains").strip() or "plains"
            if kind not in KINDS:
                errors.append(f"province {pid}: unknown kind {kind!r}")
            if terrain not in TERRAINS:
                errors.append(f"province {pid}: unknown terrain {terrain!r}")
            provinces.append(
                {
                    "id": pid,
                    "name": row["name"].strip(),
                    "kind": kind,
                    "terrain": terrain,
                    "owner": (row.get("owner") or "").strip() or None,
                    "victoryPoints": int(row.get("vp") or 0),
                    "infrastructure": int(row.get("infra") or 0),
                    "rail": int(row.get("rail") or 0),
                    "slots": {
                        "factory": int(row.get("factory") or 0),
                        "fort": int(row.get("fort") or 0),
                        "port": int(row.get("port") or 0),
                        "airBase": int(row.get("airbase") or 0),
                    },
                }
            )
    provinces.sort(key=lambda p: p["id"])
    for i, p in enumerate(provinces):
        if p["id"] != i + 1:
            errors.append(f"province ids must be 1..N without gaps; found {p['id']} at position {i + 1}")
            break
        if not 0 <= p["infrastructure"] <= 5:
            errors.append(f"province {p['id']}: infrastructure must be 0 to 5")
        if not 0 <= p["rail"] <= 3:
            errors.append(f"province {p['id']}: rail must be 0 to 3")
        if p["kind"] == "sea" and p["owner"]:
            errors.append(f"province {p['id']}: sea zones cannot have an owner")

    nations = json.loads((src / "nations.json").read_text(encoding="utf-8"))
    tags = set()
    for n in nations:
        if n["tag"] in tags:
            errors.append(f"nation {n['tag']}: duplicate tag")
        tags.add(n["tag"])
        if not (1 <= n["capital"] <= len(provinces)):
            errors.append(f"nation {n['tag']}: capital {n['capital']} is not a province id")
    for p in provinces:
        if p["owner"] and p["owner"] not in tags:
            errors.append(f"province {p['id']}: owner {p['owner']} is not in nations.json")
    for n in nations:
        if 1 <= n["capital"] <= len(provinces) and provinces[n["capital"] - 1]["owner"] != n["tag"]:
            errors.append(f"nation {n['tag']}: capital {n['capital']} is not owned by it")

    # Label image: province id per pixel.
    labels = np.zeros((height, width), dtype=np.int32)
    unique = np.unique(packed)
    for color in unique.tolist():
        pid = color_to_id.get(color)
        mask = packed == color
        if pid is None:
            ys, xs = np.nonzero(mask)
            errors.append(
                f"color {(color >> 16) & 255},{(color >> 8) & 255},{color & 255} at pixel ({xs[0]},{ys[0]}) "
                f"is not in provinces.csv ({len(xs)} pixels)"
            )
            continue
        labels[mask] = pid
    present = set(np.unique(labels).tolist())
    for p in provinces:
        if p["id"] not in present:
            errors.append(f"province {p['id']} ({p['name']}) has no pixels in provinces.png")

    rivers: set[tuple[int, int]] = set()
    rivers_path = src / "rivers.csv"
    if rivers_path.exists():
        with open(rivers_path, newline="", encoding="utf-8") as f:
            for row in csv.DictReader(f):
                a, b = int(row["a"]), int(row["b"])
                rivers.add((min(a, b), max(a, b)))

    if errors:
        raise MapError("\n".join(errors))
    return meta, labels, provinces, nations, rivers


# ---------------------------------------------------------------------------
# Geometry helpers


def components(labels: np.ndarray, pid: int, bounds) -> int:
    x0, y0, x1, y1 = bounds
    sub = labels[y0:y1, x0:x1] == pid
    seen = np.zeros_like(sub)
    count = 0
    h, w = sub.shape
    for sy, sx in zip(*np.nonzero(sub)):
        if seen[sy, sx]:
            continue
        count += 1
        q = deque([(sy, sx)])
        seen[sy, sx] = True
        while q:
            y, x = q.popleft()
            for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                if 0 <= ny < h and 0 <= nx < w and sub[ny, nx] and not seen[ny, nx]:
                    seen[ny, nx] = True
                    q.append((ny, nx))
    return count


def dp_simplify(points: list[tuple[int, int]], eps: float) -> list[tuple[float, float]]:
    """Douglas-Peucker on an open polyline; endpoints are kept."""
    if len(points) <= 2:
        return list(points)
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        i, j = stack.pop()
        ax, ay = points[i]
        bx, by = points[j]
        dx, dy = bx - ax, by - ay
        norm = (dx * dx + dy * dy) ** 0.5
        best, best_k = -1.0, -1
        for k in range(i + 1, j):
            px, py = points[k]
            if norm == 0:
                d = ((px - ax) ** 2 + (py - ay) ** 2) ** 0.5
            else:
                d = abs(dy * px - dx * py + bx * ay - by * ax) / norm
            if d > best:
                best, best_k = d, k
        if best > eps:
            keep[best_k] = True
            stack.append((i, best_k))
            stack.append((best_k, j))
    return [p for p, k in zip(points, keep) if k]


def signed_area(loop) -> float:
    s = 0.0
    n = len(loop)
    for i in range(n):
        x1, y1 = loop[i]
        x2, y2 = loop[(i + 1) % n]
        s += x1 * y2 - x2 * y1
    return s / 2.0


def _cross(o, a, b) -> float:
    return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])


def _in_triangle(p, a, b, c) -> bool:
    # Inclusive test for a CCW triangle.
    return _cross(a, b, p) >= 0 and _cross(b, c, p) >= 0 and _cross(c, a, p) >= 0


def ear_clip(loop) -> list[tuple] | None:
    """Triangulate a simple polygon. Returns None if it is not simple enough."""
    pts = list(loop)
    if signed_area(pts) < 0:
        pts.reverse()
    # Drop duplicate and collinear vertices.
    changed = True
    while changed and len(pts) > 3:
        changed = False
        for i in range(len(pts)):
            a, b, c = pts[i - 1], pts[i], pts[(i + 1) % len(pts)]
            if b == a or abs(_cross(a, b, c)) < 1e-9:
                pts.pop(i)
                changed = True
                break
    tris = []
    idx = list(range(len(pts)))
    guard = 0
    while len(idx) > 3:
        guard += 1
        if guard > 10 * len(pts) * len(pts) + 100:
            return None
        found = False
        n = len(idx)
        for i in range(n):
            ia, ib, ic = idx[i - 1], idx[i], idx[(i + 1) % n]
            a, b, c = pts[ia], pts[ib], pts[ic]
            cr = _cross(a, b, c)
            if cr <= 1e-9:
                if abs(cr) <= 1e-9:
                    # Degenerate (collinear) vertex: remove without a triangle.
                    idx.pop(i)
                    found = True
                    break
                continue
            ok = True
            for j in idx:
                if j in (ia, ib, ic):
                    continue
                p = pts[j]
                if p in (a, b, c):
                    continue
                if _in_triangle(p, a, b, c):
                    ok = False
                    break
            if ok:
                tris.append((a, b, c))
                idx.pop(i)
                found = True
                break
        if not found:
            return None
    if len(idx) == 3:
        a, b, c = (pts[i] for i in idx)
        if abs(_cross(a, b, c)) > 1e-9:
            tris.append((a, b, c))
    return tris


def rect_triangles(labels: np.ndarray, pid: int, bounds) -> list[tuple]:
    """Exact fallback: row runs merged vertically into rectangles, 2 triangles each."""
    x0, y0, x1, y1 = bounds
    open_rects: dict[tuple[int, int], int] = {}  # (xs, xe) -> start row
    rects = []
    for y in range(y0, y1 + 1):
        runs = set()
        if y < y1:
            row = labels[y, x0:x1] == pid
            x = 0
            while x < len(row):
                if row[x]:
                    s = x
                    while x < len(row) and row[x]:
                        x += 1
                    runs.add((x0 + s, x0 + x))
                else:
                    x += 1
        for key in list(open_rects):
            if key not in runs:
                rects.append((key[0], open_rects.pop(key), key[1], y))
        for key in runs:
            open_rects.setdefault(key, y)
    tris = []
    for xs, ys, xe, ye in rects:
        a, b, c, d = (xs, ys), (xe, ys), (xe, ye), (xs, ye)
        tris.append((a, b, c))
        tris.append((a, c, d))
    return tris


# ---------------------------------------------------------------------------
# Borders


def extract_borders(labels: np.ndarray):
    """Return {(u, v): [polyline, ...]} with u < v (0 = outside the map), polylines as
    lists of integer lattice points, split at junctions so neighbors share vertices."""
    h, w = labels.shape
    padded = np.zeros((h + 2, w + 2), dtype=np.int32)
    padded[1:-1, 1:-1] = labels

    # Lattice point (x, y) sits between pixels (x-1..x, y-1..y) -> padded (x..x+1, y..y+1).
    tl = padded[0 : h + 1, 0 : w + 1]
    tr = padded[0 : h + 1, 1 : w + 2]
    bl = padded[1 : h + 2, 0 : w + 1]
    br = padded[1 : h + 2, 1 : w + 2]
    stacked = np.stack([tl, tr, bl, br], axis=-1)
    distinct = np.ones((h + 1, w + 1), dtype=np.int32)
    s = np.sort(stacked, axis=-1)
    for k in range(1, 4):
        distinct += (s[..., k] != s[..., k - 1]).astype(np.int32)
    checker = (tl == br) & (tr == bl) & (tl != tr)
    junction = (distinct >= 3) | checker

    edges: dict[tuple[int, int], list[tuple[tuple[int, int], tuple[int, int]]]] = defaultdict(list)
    # Horizontal edges at lattice row y between pixel rows y-1 and y.
    up = padded[0 : h + 1, 1 : w + 1]
    down = padded[1 : h + 2, 1 : w + 1]
    ys, xs = np.nonzero(up != down)
    for y, x in zip(ys.tolist(), xs.tolist()):
        u, v = int(up[y, x]), int(down[y, x])
        edges[(min(u, v), max(u, v))].append(((x, y), (x + 1, y)))
    # Vertical edges at lattice column x between pixel columns x-1 and x.
    left = padded[1 : h + 1, 0 : w + 1]
    right = padded[1 : h + 1, 1 : w + 2]
    ys, xs = np.nonzero(left != right)
    for y, x in zip(ys.tolist(), xs.tolist()):
        u, v = int(left[y, x]), int(right[y, x])
        edges[(min(u, v), max(u, v))].append(((x, y), (x, y + 1)))

    result: dict[tuple[int, int], list[list[tuple[int, int]]]] = {}
    for pair, elist in edges.items():
        if pair == (0, 0):
            continue
        adj: dict[tuple[int, int], list[tuple[int, int]]] = defaultdict(list)
        for a, b in elist:
            adj[a].append(b)
            adj[b].append(a)
        used: set[frozenset] = set()

        def is_node(p):
            return len(adj[p]) != 2 or bool(junction[p[1], p[0]])

        lines = []
        starts = [p for p in adj if is_node(p)]
        for start in starts:
            for nxt in adj[start]:
                e = frozenset((start, nxt))
                if e in used:
                    continue
                line = [start]
                prev, cur = start, nxt
                used.add(e)
                while True:
                    line.append(cur)
                    if is_node(cur):
                        break
                    cand = [q for q in adj[cur] if frozenset((cur, q)) not in used]
                    if not cand:
                        break
                    prev, cur = cur, cand[0]
                    used.add(frozenset((prev, cur)))
                lines.append(line)
        # Remaining closed loops with no junction (an island inside one other province).
        for a, b in elist:
            e = frozenset((a, b))
            if e in used:
                continue
            line = [a]
            prev, cur = a, b
            used.add(e)
            while cur != a:
                line.append(cur)
                cand = [q for q in adj[cur] if frozenset((cur, q)) not in used]
                if not cand:
                    break
                prev, cur = cur, cand[0]
                used.add(frozenset((prev, cur)))
            line.append(a)
            lines.append(line)
        result[pair] = lines
    return result


def simplify_line(line):
    if line[0] == line[-1] and len(line) > 3:
        # Closed loop: split at the farthest point so both halves keep their endpoints.
        a = line[0]
        far = max(range(len(line)), key=lambda i: (line[i][0] - a[0]) ** 2 + (line[i][1] - a[1]) ** 2)
        first = dp_simplify(line[: far + 1], SIMPLIFY_EPSILON)
        second = dp_simplify(line[far:], SIMPLIFY_EPSILON)
        return first + second[1:]
    return dp_simplify(line, SIMPLIFY_EPSILON)


def flatten(points) -> list:
    return [c for pt in points for c in pt]


def assemble_loops(lines):
    """Join a province's border polylines end to end into closed loops."""
    pending = [list(l) for l in lines]
    loops = []
    while pending:
        cur = pending.pop()
        if cur[0] == cur[-1] and len(cur) > 2:
            loops.append(cur[:-1])
            continue
        progressed = True
        while cur[0] != cur[-1] and progressed:
            progressed = False
            end = cur[-1]
            for i, l in enumerate(pending):
                if l[0] == end:
                    cur.extend(l[1:])
                elif l[-1] == end:
                    cur.extend(list(reversed(l))[1:])
                else:
                    continue
                pending.pop(i)
                progressed = True
                break
        if cur[0] != cur[-1]:
            return None
        loops.append(cur[:-1])
    return loops


# ---------------------------------------------------------------------------
# Build


def build(src: Path):
    meta, labels, provinces, nations, rivers = read_inputs(src)
    h, w = labels.shape
    warnings: list[str] = []
    errors: list[str] = []
    n = len(provinces)

    # Per-province stats.
    ids = labels.ravel()
    area = np.bincount(ids, minlength=n + 1)
    yy, xx = np.indices(labels.shape)
    sx = np.bincount(ids, weights=xx.ravel(), minlength=n + 1)
    sy = np.bincount(ids, weights=yy.ravel(), minlength=n + 1)
    for p in provinces:
        pid = p["id"]
        ys, xs = np.nonzero(labels == pid)
        p["bounds"] = [int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1]
        p["area"] = int(area[pid])
        p["center"] = [round(sx[pid] / area[pid] + 0.5, 2), round(sy[pid] / area[pid] + 0.5, 2)]
        p["_components"] = components(labels, pid, p["bounds"])
        if p["_components"] > 1:
            msg = f"province {pid} ({p['name']}) has {p['_components']} separate parts"
            (errors if p["kind"] == "land" else warnings).append(msg)

    raw_borders = extract_borders(labels)
    borders = {pair: [simplify_line(l) for l in lines] for pair, lines in raw_borders.items()}

    adjacencies = []
    for (a, b), lines in sorted(borders.items()):
        if a == 0:
            continue
        length = sum(len(l) - 1 for l in raw_borders[(a, b)])
        adjacencies.append({"a": a, "b": b, "river": (a, b) in rivers, "length": length, "border": [flatten(l) for l in lines]})
    adj_pairs = {(x["a"], x["b"]) for x in adjacencies}
    for pair in sorted(rivers):
        if pair not in adj_pairs:
            errors.append(f"rivers.csv: provinces {pair[0]} and {pair[1]} are not adjacent")
    edge_borders = [flatten(l) for (a, b), lines in sorted(borders.items()) if a == 0 for l in lines]

    neighbors: dict[int, set[int]] = defaultdict(set)
    for x in adjacencies:
        neighbors[x["a"]].add(x["b"])
        neighbors[x["b"]].add(x["a"])
    for p in provinces:
        p["coastal"] = p["kind"] == "land" and any(provinces[q - 1]["kind"] == "sea" for q in neighbors[p["id"]])
        if not neighbors[p["id"]]:
            warnings.append(f"province {p['id']} ({p['name']}) has no neighbors")

    # Triangles from the shared simplified borders, so neighbors share exact vertices.
    lines_by_province: dict[int, list] = defaultdict(list)
    for (a, b), lines in borders.items():
        for l in lines:
            if a:
                lines_by_province[a].append(l)
            lines_by_province[b].append(l)
    fallback = 0
    for p in provinces:
        pid = p["id"]
        tris = None
        loops = assemble_loops(lines_by_province[pid])
        if loops is not None and len(loops) == p["_components"]:
            tris = []
            for loop in loops:
                t = ear_clip(loop)
                if t is None:
                    tris = None
                    break
                tris.extend(t)
            if tris is not None:
                tri_area = sum(abs(_cross(a, b, c)) / 2 for a, b, c in tris)
                if abs(tri_area - p["area"]) > max(0.15 * p["area"], 4):
                    tris = None
        if tris is None:
            fallback += 1
            tris = rect_triangles(labels, pid, p["bounds"])
        flat = []
        for tri in tris:
            for x, y in tri:
                flat.extend((x, y))
        p["triangles"] = flat
    if fallback:
        warnings.append(f"{fallback} provinces used the rectangle fallback for triangles (holes or complex shapes)")

    # Raster runs.
    runs: list[int] = []
    for y in range(h):
        row = labels[y]
        change = np.nonzero(np.diff(row))[0] + 1
        starts = np.concatenate(([0], change))
        ends = np.concatenate((change, [w]))
        for s_, e_ in zip(starts.tolist(), ends.tolist()):
            runs.extend((int(row[s_]), e_ - s_))

    if errors:
        raise MapError("\n".join(errors))
    for p in provinces:
        p.pop("_components", None)
    map_def = {
        "id": meta["id"],
        "name": meta["name"],
        "width": w,
        "height": h,
        "provinces": provinces,
        "adjacencies": adjacencies,
        "edgeBorders": edge_borders,
        "raster": {"width": w, "height": h, "runs": runs},
    }
    return map_def, nations, labels, warnings


# ---------------------------------------------------------------------------
# Luau output


def fmt_num(v) -> str:
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    f = round(float(v), 2)
    if f == int(f):
        return str(int(f))
    return repr(f)


def to_luau(v, indent: int = 0) -> str:
    pad = "\t" * indent
    inner = "\t" * (indent + 1)
    if v is None:
        return "nil"
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)  # Luau has no \\uXXXX escapes; write UTF-8
    if isinstance(v, (bool, int, float, np.integer, np.floating)):
        return fmt_num(v.item() if hasattr(v, "item") else v)
    if isinstance(v, (list, tuple)):
        if all(isinstance(x, (int, float, np.integer, np.floating)) and not isinstance(x, bool) for x in v):
            nums = [fmt_num(x) for x in v]
            # Wrap long numeric arrays to keep lines readable.
            chunks = [", ".join(nums[i : i + 24]) for i in range(0, len(nums), 24)]
            if len(chunks) <= 1:
                return "{ " + (chunks[0] if chunks else "") + " }" if chunks else "{}"
            return "{\n" + ",\n".join(inner + c for c in chunks) + ",\n" + pad + "}"
        if not v:
            return "{}"
        return "{\n" + "".join(inner + to_luau(x, indent + 1) + ",\n" for x in v) + pad + "}"
    if isinstance(v, dict):
        items = [(k, x) for k, x in v.items() if x is not None]
        return "{\n" + "".join(f"{inner}{k} = {to_luau(x, indent + 1)},\n" for k, x in items) + pad + "}"
    raise TypeError(type(v))


HEADER = "-- GENERATED by tools/mapgen/mapgen.py from {src}. Do not edit by hand.\n-- Edit the source files there and re-run the pipeline.\n"


def render_outputs(src: Path, map_def, nations) -> dict[str, str]:
    rel = src.as_posix()
    nation_rows = []
    for n in nations:
        row = {"tag": n["tag"], "name": n["name"], "color": list(n["color"]), "capital": n["capital"]}
        if n.get("major") is False:
            row["major"] = False  # minor nation (NationDef.major); majors leave it out
        nation_rows.append(row)
    return {
        "Map.luau": HEADER.format(src=rel) + "--!nocheck\n\nreturn " + to_luau(map_def) + "\n",
        "Nations.luau": HEADER.format(src=rel) + "--!nocheck\n\nreturn " + to_luau(nation_rows) + "\n",
    }


def render_relief(src: Path, width: int, height: int) -> str | None:
    """Relief.luau from relief.png, basemap.png, elevation.png, and riverlines.png."""
    relief_path = src / "relief.png"
    rivers_path = src / "riverlines.png"
    basemap_path = src / "basemap.png"
    elevation_path = src / "elevation.png"
    if not relief_path.exists():
        return None
    shade = np.asarray(Image.open(relief_path).convert("L"), dtype=np.uint8)
    rh, rw = shade.shape
    scale = width // rw
    if scale < 1 or rw * scale != width or (height + scale - 1) // scale != rh:
        raise MapError(f"relief.png is {rw}x{rh}; expected the map size ({width}x{height}) divided by a whole number")
    out: dict[str, object] = {
        "scale": scale,
        "width": rw,
        "height": rh,
        "shade": base64.b64encode(shade.tobytes()).decode("ascii"),
    }
    if basemap_path.exists():
        bm_img = Image.open(basemap_path)
        if bm_img.mode != "P":
            bm_img = bm_img.convert("P", palette=Image.Palette.ADAPTIVE, colors=256)
        bm = np.asarray(bm_img, dtype=np.uint8)
        if bm.shape != (height, width):
            raise MapError(f"basemap.png is {bm.shape[1]}x{bm.shape[0]}; expected {width}x{height}")
        pal = bm_img.getpalette() or []
        pal = (pal + [0] * (768 - len(pal)))[:768]
        out["palette"] = base64.b64encode(bytes(pal)).decode("ascii")
        out["basemap"] = base64.b64encode(bm.tobytes()).decode("ascii")
    if elevation_path.exists():
        elev = np.asarray(Image.open(elevation_path).convert("L"), dtype=np.uint8)
        if elev.shape != (rh, rw):
            raise MapError(f"elevation.png is {elev.shape[1]}x{elev.shape[0]}; expected {rw}x{rh}")
        out["elevation"] = base64.b64encode(elev.tobytes()).decode("ascii")
    if rivers_path.exists():
        r_img = Image.open(rivers_path)
        if r_img.mode == "1":
            rivers = np.asarray(r_img.convert("L"), dtype=np.uint8) > 0
            if rivers.shape != (height, width) or width % 8:
                raise MapError(f"riverlines.png must be {width}x{height} (width a multiple of 8)")
            packed = np.packbits(rivers, axis=1, bitorder="little")
            out["riverBits"] = 1
            out["rivers"] = base64.b64encode(packed.tobytes()).decode("ascii")
        else:
            raw_r = np.asarray(r_img.convert("L"), dtype=np.uint8)
            if raw_r.shape != (height, width) or width % 4:
                raise MapError(f"riverlines.png must be {width}x{height} (width a multiple of 4)")
            # 0 = none, 1 = tributary (1..191), 2 = major river (>= 192).
            tiers = np.zeros_like(raw_r, dtype=np.uint8)
            tiers[(raw_r > 0) & (raw_r < 192)] = 1
            tiers[raw_r >= 192] = 2
            # Pack 4 pixels (2 bits each) per byte, LSB-first.
            t4 = tiers.reshape(height, width // 4, 4)
            packed2 = t4[:, :, 0] | (t4[:, :, 1] << 2) | (t4[:, :, 2] << 4) | (t4[:, :, 3] << 6)
            out["riverBits"] = 2
            out["rivers"] = base64.b64encode(packed2.tobytes()).decode("ascii")
    fields = "".join(f"\t{k} = {json.dumps(v)},\n" for k, v in out.items())
    return (
        HEADER.format(src=src.as_posix())
        + "-- shade: one byte per relief pixel (128 = flat). palette+basemap: 256-color full-res landcover.\n"
        + "-- elevation: one byte per relief pixel (0=deep sea, 32=shore, 36=plains, 37..255=mountains).\n"
        + "-- rivers: 2 bits per map pixel (0=none, 1=tributary, 2=major), LSB-first.\n--!nocheck\n\nreturn {\n"
        + fields
        + "}\n"
    )


def write_preview(path: Path, map_def, nations, labels):
    """Political-map preview PNG for humans reviewing a map change."""
    colors = {n["tag"]: n["color"] for n in nations}
    lut = np.zeros((len(map_def["provinces"]) + 1, 3), dtype=np.uint8)
    terrain_tint = {
        "plains": (196, 188, 160),
        "forest": (140, 150, 112),
        "hills": (176, 160, 128),
        "mountain": (150, 140, 128),
        "marsh": (150, 160, 140),
        "urban": (170, 160, 150),
        "desert": (214, 196, 150),
    }
    for p in map_def["provinces"]:
        if p["kind"] == "sea":
            lut[p["id"]] = (92, 112, 124)
            continue
        base = np.array(terrain_tint[p["terrain"]], dtype=np.float64)
        if p.get("owner"):
            base = base * 0.5 + np.array(colors[p["owner"]], dtype=np.float64) * 0.5
        lut[p["id"]] = base.astype(np.uint8)
    img = lut[labels]
    edge = np.zeros(labels.shape, dtype=bool)
    edge[:, 1:] |= labels[:, 1:] != labels[:, :-1]
    edge[1:, :] |= labels[1:, :] != labels[:-1, :]
    img[edge] = (40, 36, 32)
    Image.fromarray(img, "RGB").save(path)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("src", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--preview", type=Path)
    ap.add_argument("--check", action="store_true", help="fail if outputs are out of date")
    args = ap.parse_args(argv)
    try:
        map_def, nations, labels, warnings = build(args.src)
    except MapError as e:
        print(f"mapgen: {args.src}: errors:\n{e}", file=sys.stderr)
        return 1
    for wmsg in warnings:
        print(f"mapgen: warning: {wmsg}", file=sys.stderr)
    outputs = render_outputs(args.src, map_def, nations)
    try:
        relief = render_relief(args.src, map_def["width"], map_def["height"])
    except MapError as e:
        print(f"mapgen: {args.src}: errors:\n{e}", file=sys.stderr)
        return 1
    if relief is not None:
        outputs["Relief.luau"] = relief
    if args.check:
        stale = [name for name, text in outputs.items() if not (args.out / name).exists() or (args.out / name).read_text(encoding="utf-8") != text]
        if stale:
            print(f"mapgen: {args.out}: out of date: {', '.join(stale)}. Re-run tools/mapgen/mapgen.py.", file=sys.stderr)
            return 1
        print(f"mapgen: {args.out}: up to date")
        return 0
    args.out.mkdir(parents=True, exist_ok=True)
    for name, text in outputs.items():
        (args.out / name).write_text(text, encoding="utf-8")
    if args.preview:
        write_preview(args.preview, map_def, nations, labels)
    tri_count = sum(len(p["triangles"]) // 6 for p in map_def["provinces"])
    print(
        f"mapgen: {args.out}: {len(map_def['provinces'])} provinces, {len(map_def['adjacencies'])} adjacencies, "
        f"{tri_count} triangles, {len(map_def['raster']['runs']) // 2} raster runs"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
