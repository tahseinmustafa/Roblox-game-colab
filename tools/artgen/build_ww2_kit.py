#!/usr/bin/env python3
"""Build the cohesive low-poly WW2 3D miniature & living-map prop kit in headless Blender.

Run from roblox-game-colab/:
    ..\\tools\\blender\\blender.exe -b --python tools/artgen/build_ww2_kit.py

Outputs:
  1. assets/meshes/<id>.fbx               (16 hard-edge low-poly meshes for optional Creator Hub upload)
  2. src/client/MapView/GeneratedKitData.luau  (compact quantized mesh table loaded via EditableMesh
                                                so Studio Play F5 renders the full Blender kit immediately)

Conventions (docs/design/20-hoi4-map-and-models.md#22):
  - Roblox Y-up coordinates, grounded at y = 0 (except unit_tank_turret centered at its turret pivot),
    facing -Z.
  - Per-vertex shading baked into vertex colors: white (255, 255, 255) on tintable uniform/hull/roof
    faces so MeshPart.Color tints them cleanly; charcoal/steel/wood (72..120) on boots, rifles, tracks,
    wheels, windows, chimneys, and tree trunks.
"""

from __future__ import annotations

import math
from pathlib import Path

import bpy
import bmesh
from mathutils import Matrix, Vector

REPO_ROOT = Path(__file__).resolve().parents[2]
FBX_DIR = REPO_ROOT / "assets" / "meshes"
LUAU_OUT = REPO_ROOT / "src" / "client" / "MapView" / "GeneratedKitData.luau"

# Vertex color shades (0..255). White = receives full MeshPart.Color tint.
TINT_MAIN = (255, 255, 255)
TINT_HI = (238, 238, 238)
TINT_MID = (196, 196, 196)
TINT_ROOF = (165, 112, 96)
TINT_DARK = (76, 76, 78)
TINT_STEEL = (98, 102, 108)
TINT_WOOD = (112, 90, 72)
TINT_SKIN = (228, 196, 172)
TINT_WINDOW = (64, 72, 84)


class MeshBuilder:
    """Builds a hard-edge low-poly mesh in Roblox Y-up space (-Z forward, y=0 ground)."""

    def __init__(self, name: str):
        self.name = name
        self.parts: list[tuple[list[tuple[float, float, float]], list[tuple[int, int, int]], tuple[int, int, int]]] = []

    def add_box(
        self,
        cx: float,
        cy: float,
        cz: float,
        sx: float,
        sy: float,
        sz: float,
        color: tuple[int, int, int] = TINT_MAIN,
        rot_x: float = 0.0,
        rot_y: float = 0.0,
        rot_z: float = 0.0,
        taper_top: float = 1.0,
        bevel: float = 0.0,
    ):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        for v in bm.verts:
            x, y, z = v.co.x * sx, v.co.y * sy, v.co.z * sz
            if y > 0 and taper_top != 1.0:
                x *= taper_top
                z *= taper_top
            v.co = Vector((x, y, z))
        if bevel > 0.0:
            bmesh.ops.bevel(
                bm,
                geom=list(bm.edges),
                offset=bevel,
                segments=1,
                affect="EDGES",
                clamp_overlap=True,
            )
        mat = (
            Matrix.Translation((cx, cy, cz))
            @ Matrix.Rotation(rot_y, 4, "Y")
            @ Matrix.Rotation(rot_x, 4, "X")
            @ Matrix.Rotation(rot_z, 4, "Z")
        )
        bmesh.ops.transform(bm, matrix=mat, verts=bm.verts)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        self._commit_bm(bm, color)

    def add_cylinder(
        self,
        cx: float,
        cy: float,
        cz: float,
        r_bottom: float,
        r_top: float,
        height: float,
        segments: int = 8,
        color: tuple[int, int, int] = TINT_DARK,
        axis: str = "Y",
    ):
        bm = bmesh.new()
        # bmesh create_cone creates along Z axis; we rotate to requested Roblox axis.
        bmesh.ops.create_cone(
            bm,
            cap_ends=True,
            cap_tris=False,
            segments=segments,
            radius1=r_bottom,
            radius2=r_top,
            depth=height,
        )
        if axis == "Y":
            rot = Matrix.Rotation(-math.pi / 2, 4, "X")
        elif axis == "X":
            rot = Matrix.Rotation(math.pi / 2, 4, "Y")
        else:  # Z
            rot = Matrix.Identity(4)
        mat = Matrix.Translation((cx, cy, cz)) @ rot
        bmesh.ops.transform(bm, matrix=mat, verts=bm.verts)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        self._commit_bm(bm, color)

    def add_icosphere(
        self,
        cx: float,
        cy: float,
        cz: float,
        rx: float,
        ry: float,
        rz: float,
        subdivisions: int = 1,
        color: tuple[int, int, int] = TINT_MAIN,
    ):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=subdivisions, radius=1.0)
        for v in bm.verts:
            v.co = Vector((v.co.x * rx + cx, v.co.y * ry + cy, v.co.z * rz + cz))
        bmesh.ops.triangulate(bm, faces=bm.faces)
        self._commit_bm(bm, color)

    def add_gable_roof(
        self,
        cx: float,
        base_y: float,
        cz: float,
        sx: float,
        sy: float,
        sz: float,
        color: tuple[int, int, int] = TINT_ROOF,
    ):
        hx, hz = sx * 0.5, sz * 0.5
        verts = [
            (cx - hx, base_y, cz - hz),  # 0
            (cx + hx, base_y, cz - hz),  # 1
            (cx + hx, base_y, cz + hz),  # 2
            (cx - hx, base_y, cz + hz),  # 3
            (cx, base_y + sy, cz - hz),  # 4 ridge front
            (cx, base_y + sy, cz + hz),  # 5 ridge back
        ]
        tris = [
            (0, 4, 5), (0, 5, 3),  # left slope
            (1, 2, 5), (1, 5, 4),  # right slope
            (0, 1, 4),  # front gable
            (2, 3, 5),  # back gable
            (0, 3, 2), (0, 2, 1),  # bottom
        ]
        self.parts.append((verts, tris, color))

    def _commit_bm(self, bm: bmesh.types.BMesh, color: tuple[int, int, int]):
        bm.verts.ensure_lookup_table()
        verts = [(v.co.x, v.co.y, v.co.z) for v in bm.verts]
        tris = []
        for f in bm.faces:
            if len(f.verts) == 3:
                tris.append((f.verts[0].index, f.verts[1].index, f.verts[2].index))
        bm.free()
        self.parts.append((verts, tris, color))

    def finalize(self) -> tuple[list[tuple[float, float, float]], list[tuple[int, int, int]], list[tuple[int, int, int]]]:
        """Return (verts, colors, tris) with subtle vertical AO baked into vertex colors."""
        all_verts: list[tuple[float, float, float]] = []
        all_colors: list[tuple[int, int, int]] = []
        all_tris: list[tuple[int, int, int]] = []

        ys = [v[1] for verts, _, _ in self.parts for v in verts]
        min_y = min(ys) if ys else 0.0
        max_y = max(ys) if ys else 1.0
        span_y = max(max_y - min_y, 0.01)

        for verts, tris, col in self.parts:
            base_idx = len(all_verts)
            for vx, vy, vz in verts:
                all_verts.append((vx, vy, vz))
                # Subtle bottom-to-top AO (0.82 at ground -> 1.0 at top) for miniature readability.
                ao = 0.82 + 0.18 * ((vy - min_y) / span_y)
                all_colors.append(
                    (
                        max(0, min(255, int(round(col[0] * ao)))),
                        max(0, min(255, int(round(col[1] * ao)))),
                        max(0, min(255, int(round(col[2] * ao)))),
                    )
                )
            for a, b, c in tris:
                all_tris.append((base_idx + a, base_idx + b, base_idx + c))
        return all_verts, all_colors, all_tris


# ---------------------------------------------------------------------------------------------
# 16 WW2 Unit & Living-Map Prop Builders (Scale Table: docs/design/20-hoi4-map-and-models.md#22)

def build_unit_infantry() -> MeshBuilder:
    # 0.9 x 0.9, height 2.2, origin at boots y=0, faces -Z, muzzle (0.28, 1.55, -0.95)
    m = MeshBuilder("unit_infantry")
    # Boots & legs
    m.add_box(-0.18, 0.15, 0.0, 0.22, 0.30, 0.34, TINT_DARK)
    m.add_box(0.18, 0.15, 0.0, 0.22, 0.30, 0.34, TINT_DARK)
    m.add_box(-0.17, 0.56, 0.0, 0.22, 0.54, 0.24, TINT_MID)
    m.add_box(0.17, 0.56, 0.0, 0.22, 0.54, 0.24, TINT_MID)
    # Greatcoat / tunic torso + backpack
    m.add_box(0.0, 1.24, 0.0, 0.66, 0.82, 0.40, TINT_MAIN, bevel=0.04)
    m.add_box(0.0, 1.28, 0.26, 0.44, 0.54, 0.20, TINT_WOOD)
    # Head + steel helmet
    m.add_icosphere(0.0, 1.84, -0.02, 0.19, 0.20, 0.19, 1, TINT_SKIN)
    m.add_cylinder(0.0, 2.04, -0.02, 0.29, 0.16, 0.24, 8, TINT_MAIN, axis="Y")
    # Rifle held forward toward -Z (muzzle at ~0.28, 1.55, -0.95)
    m.add_box(0.28, 1.48, -0.25, 0.11, 0.12, 0.72, TINT_WOOD)
    m.add_cylinder(0.28, 1.54, -0.68, 0.035, 0.035, 0.58, 6, TINT_DARK, axis="Z")
    return m


def build_unit_tank_hull() -> MeshBuilder:
    # 2.0 x 3.5, height 1.05, grounded y=0, -Z forward
    m = MeshBuilder("unit_tank_hull")
    # Left & right armored treads
    m.add_box(-0.82, 0.36, 0.0, 0.38, 0.72, 3.35, TINT_DARK, bevel=0.06)
    m.add_box(0.82, 0.36, 0.0, 0.38, 0.72, 3.35, TINT_DARK, bevel=0.06)
    # Main sloped hull + glacis plate + engine deck
    m.add_box(0.0, 0.68, 0.05, 1.48, 0.62, 3.15, TINT_MAIN, taper_top=0.88, bevel=0.05)
    m.add_box(0.0, 0.56, -1.48, 1.38, 0.44, 0.52, TINT_MAIN, rot_x=0.45)
    m.add_box(0.0, 0.98, 0.85, 1.10, 0.12, 1.05, TINT_MID)
    return m


def build_unit_tank_turret() -> MeshBuilder:
    # Pivots at (0, 1.05, 0.15) on hull -> local origin at turret ring (y = 0)
    m = MeshBuilder("unit_tank_turret")
    # Faceted turret housing + commander cupola
    m.add_box(0.0, 0.26, 0.0, 1.18, 0.52, 1.32, TINT_MAIN, taper_top=0.82, bevel=0.05)
    m.add_cylinder(-0.22, 0.56, 0.22, 0.22, 0.20, 0.14, 8, TINT_MID, axis="Y")
    # Mantlet + main cannon barrel extending along -Z
    m.add_box(0.0, 0.28, -0.68, 0.48, 0.30, 0.26, TINT_STEEL)
    m.add_cylinder(0.0, 0.28, -1.55, 0.085, 0.065, 1.65, 8, TINT_DARK, axis="Z")
    m.add_cylinder(0.0, 0.28, -2.38, 0.105, 0.105, 0.16, 8, TINT_DARK, axis="Z")  # muzzle brake
    return m


def build_unit_truck() -> MeshBuilder:
    # 1.5 x 3.1, height 1.65, grounded y=0, -Z forward
    m = MeshBuilder("unit_truck")
    # Chassis
    m.add_box(0.0, 0.46, 0.0, 1.24, 0.22, 2.95, TINT_DARK)
    # Hood & cab
    m.add_box(0.0, 0.78, -1.12, 1.14, 0.52, 0.78, TINT_MAIN)
    m.add_box(0.0, 1.06, -0.52, 1.32, 0.82, 0.72, TINT_MAIN, bevel=0.04)
    m.add_box(0.0, 1.18, -0.88, 1.10, 0.32, 0.06, TINT_WINDOW)
    # Arched canvas cargo bed
    m.add_box(0.0, 1.08, 0.66, 1.38, 1.08, 1.66, TINT_HI, taper_top=0.86, bevel=0.05)
    # 4 wheels
    for wz in (-0.98, 0.88):
        for wx in (-0.68, 0.68):
            m.add_cylinder(wx, 0.32, wz, 0.32, 0.32, 0.24, 8, TINT_DARK, axis="X")
    return m


def build_unit_halftrack() -> MeshBuilder:
    # 1.5 x 3.1, height 1.65, grounded y=0, -Z forward
    m = MeshBuilder("unit_halftrack")
    # Rear tracks
    m.add_box(-0.62, 0.32, 0.55, 0.30, 0.64, 1.65, TINT_DARK, bevel=0.04)
    m.add_box(0.62, 0.32, 0.55, 0.30, 0.64, 1.65, TINT_DARK, bevel=0.04)
    # Front wheels
    for wx in (-0.64, 0.64):
        m.add_cylinder(wx, 0.32, -1.05, 0.32, 0.32, 0.24, 8, TINT_DARK, axis="X")
    # Armored angled body & troop compartment
    m.add_box(0.0, 0.82, -0.88, 1.12, 0.62, 1.10, TINT_MAIN, taper_top=0.82)
    m.add_box(0.0, 0.96, 0.45, 1.36, 0.84, 1.85, TINT_MAIN, taper_top=0.90, bevel=0.04)
    m.add_box(0.0, 1.44, -0.15, 1.18, 0.28, 0.14, TINT_STEEL)  # armored windshield
    return m


def build_unit_field_gun() -> MeshBuilder:
    # 1.5 x 2.6, height 1.15, grounded y=0, muzzle (0, 0.85, -1.55)
    m = MeshBuilder("unit_field_gun")
    # Wheels & axle
    m.add_cylinder(0.0, 0.40, 0.0, 0.08, 0.08, 1.42, 6, TINT_DARK, axis="X")
    for wx in (-0.68, 0.68):
        m.add_cylinder(wx, 0.42, 0.0, 0.42, 0.42, 0.16, 10, TINT_DARK, axis="X")
    # Split trail legs
    m.add_box(-0.34, 0.24, 0.72, 0.14, 0.14, 1.48, TINT_MAIN, rot_y=0.22, rot_x=-0.16)
    m.add_box(0.34, 0.24, 0.72, 0.14, 0.14, 1.48, TINT_MAIN, rot_y=-0.22, rot_x=-0.16)
    # Gun shield & barrel
    m.add_box(0.0, 0.78, -0.08, 1.16, 0.72, 0.10, TINT_MAIN, rot_x=-0.22)
    m.add_box(0.0, 0.74, 0.12, 0.26, 0.24, 0.62, TINT_STEEL)
    m.add_cylinder(0.0, 0.84, -0.78, 0.08, 0.06, 1.55, 8, TINT_DARK, axis="Z")
    return m


def build_prop_house_a() -> MeshBuilder:
    # 2.4 x 2.6, height 3.0
    m = MeshBuilder("prop_house_a")
    m.add_box(0.0, 1.0, 0.0, 2.2, 2.0, 2.4, TINT_MAIN)
    m.add_gable_roof(0.0, 2.0, 0.0, 2.4, 1.0, 2.6, TINT_ROOF)
    m.add_box(0.55, 2.65, 0.45, 0.36, 0.70, 0.36, TINT_DARK)  # chimney
    # Dark recessed windows
    for wx in (-0.55, 0.55):
        m.add_box(wx, 1.25, -1.21, 0.38, 0.48, 0.06, TINT_WINDOW)
        m.add_box(wx, 1.25, 1.21, 0.38, 0.48, 0.06, TINT_WINDOW)
    return m


def build_prop_house_b() -> MeshBuilder:
    # 2.8 x 3.0, height 3.6
    m = MeshBuilder("prop_house_b")
    m.add_box(0.0, 1.3, 0.0, 2.6, 2.6, 2.8, TINT_MAIN)
    m.add_box(0.0, 3.1, 0.0, 2.8, 1.0, 3.0, TINT_ROOF, taper_top=0.32)
    m.add_box(-0.65, 3.35, -0.45, 0.38, 0.75, 0.38, TINT_DARK)
    for wy in (0.95, 1.95):
        for wx in (-0.68, 0.0, 0.68):
            m.add_box(wx, wy, -1.41, 0.34, 0.46, 0.06, TINT_WINDOW)
    return m


def build_prop_factory() -> MeshBuilder:
    # 3.6 x 4.2, height 4.6 (sawtooth roof + twin chimneys)
    m = MeshBuilder("prop_factory")
    m.add_box(0.0, 1.15, 0.0, 3.4, 2.3, 4.0, TINT_MAIN)
    # Sawtooth roof bays
    for rz in (-1.0, 0.95):
        m.add_gable_roof(0.0, 2.3, rz, 3.5, 0.75, 1.95, TINT_STEEL)
    # Twin tall smokestacks
    m.add_cylinder(-1.15, 3.15, 1.35, 0.28, 0.18, 2.9, 8, TINT_DARK, axis="Y")
    m.add_cylinder(-0.45, 2.95, 1.35, 0.26, 0.17, 2.5, 8, TINT_DARK, axis="Y")
    return m


def build_prop_capitol() -> MeshBuilder:
    # 4.2 x 4.2, height 6.2 (plinth + colonnade + iconic dome & spire)
    m = MeshBuilder("prop_capitol")
    m.add_box(0.0, 0.35, 0.0, 4.2, 0.70, 4.2, TINT_MID)
    m.add_box(0.0, 1.65, 0.0, 3.6, 1.90, 3.6, TINT_MAIN)
    m.add_cylinder(0.0, 3.15, 0.0, 1.35, 1.25, 1.15, 10, TINT_HI, axis="Y")
    m.add_icosphere(0.0, 4.15, 0.0, 1.26, 1.10, 1.26, 1, TINT_ROOF)
    m.add_cylinder(0.0, 5.55, 0.0, 0.14, 0.04, 1.30, 6, TINT_STEEL, axis="Y")
    return m


def build_prop_port() -> MeshBuilder:
    # 2.4 x 3.6, height 2.2 (harbor pier + warehouse + cargo crane)
    m = MeshBuilder("prop_port")
    # Pier deck & pilings
    m.add_box(0.0, 0.42, 0.0, 2.2, 0.24, 3.5, TINT_WOOD)
    for pz in (-1.4, 0.0, 1.4):
        for px in (-0.85, 0.85):
            m.add_cylinder(px, 0.20, pz, 0.12, 0.12, 0.42, 6, TINT_DARK, axis="Y")
    # Dockside warehouse
    m.add_box(-0.35, 1.05, 0.75, 1.35, 1.05, 1.55, TINT_MAIN)
    m.add_gable_roof(-0.35, 1.58, 0.75, 1.45, 0.45, 1.65, TINT_ROOF)
    # Harbor crane
    m.add_box(0.58, 1.15, -0.85, 0.32, 1.35, 0.32, TINT_STEEL)
    m.add_box(0.58, 1.85, -1.25, 0.20, 0.20, 1.35, TINT_STEEL, rot_x=0.35)
    return m


def build_prop_bunker() -> MeshBuilder:
    # 2.0 x 2.0, height 1.2 (concrete pillbox with dark firing slit)
    m = MeshBuilder("prop_bunker")
    m.add_box(0.0, 0.55, 0.0, 2.0, 1.10, 2.0, TINT_MAIN, taper_top=0.84, bevel=0.08)
    m.add_box(0.0, 1.14, 0.0, 1.86, 0.16, 1.86, TINT_MID)
    m.add_box(0.0, 0.72, -0.92, 1.15, 0.22, 0.14, TINT_DARK)  # embrasure slit
    return m


def build_prop_tree_pine() -> MeshBuilder:
    # 2.0 canopy, height 3.8
    m = MeshBuilder("prop_tree_pine")
    m.add_cylinder(0.0, 0.55, 0.0, 0.20, 0.14, 1.10, 6, TINT_WOOD, axis="Y")
    m.add_cylinder(0.0, 1.55, 0.0, 1.05, 0.24, 1.40, 7, TINT_MAIN, axis="Y")
    m.add_cylinder(0.0, 2.45, 0.0, 0.82, 0.18, 1.25, 7, TINT_MAIN, axis="Y")
    m.add_cylinder(0.0, 3.28, 0.0, 0.56, 0.04, 1.08, 7, TINT_HI, axis="Y")
    return m


def build_prop_tree_oak() -> MeshBuilder:
    # 2.6 canopy, height 4.2
    m = MeshBuilder("prop_tree_oak")
    m.add_cylinder(0.0, 0.85, 0.0, 0.26, 0.18, 1.70, 6, TINT_WOOD, axis="Y")
    m.add_icosphere(0.0, 2.75, 0.0, 1.28, 1.18, 1.22, 1, TINT_MAIN)
    m.add_icosphere(0.52, 2.55, 0.38, 0.78, 0.74, 0.78, 1, TINT_MID)
    m.add_icosphere(-0.48, 2.95, -0.32, 0.72, 0.72, 0.72, 1, TINT_HI)
    return m


def build_prop_locomotive() -> MeshBuilder:
    # 1.0 x 2.2, height 1.45, -Z forward, grounded at y = 0
    m = MeshBuilder("prop_locomotive")
    m.add_box(0.0, 0.18, 0.0, 0.92, 0.36, 2.10, TINT_DARK)  # undercarriage & wheels at y = 0
    m.add_cylinder(0.0, 0.66, -0.35, 0.38, 0.38, 1.32, 8, TINT_MAIN, axis="Z")  # boiler
    m.add_cylinder(0.0, 1.14, -0.78, 0.12, 0.16, 0.42, 6, TINT_DARK, axis="Y")  # smokestack
    m.add_box(0.0, 0.84, 0.64, 0.96, 0.90, 0.74, TINT_MAIN)  # cab
    m.add_box(0.0, 1.32, 0.64, 1.02, 0.08, 0.82, TINT_ROOF)
    return m


def build_prop_wagon() -> MeshBuilder:
    # 0.95 x 1.9, height 1.2, grounded at y = 0
    m = MeshBuilder("prop_wagon")
    m.add_box(0.0, 0.12, 0.0, 0.86, 0.24, 1.82, TINT_DARK)
    m.add_box(0.0, 0.62, 0.0, 0.94, 0.76, 1.86, TINT_MAIN)
    m.add_gable_roof(0.0, 1.00, 0.0, 0.98, 0.14, 1.90, TINT_DARK)
    return m


BUILDERS = [
    build_unit_infantry,
    build_unit_tank_hull,
    build_unit_tank_turret,
    build_unit_truck,
    build_unit_halftrack,
    build_unit_field_gun,
    build_prop_house_a,
    build_prop_house_b,
    build_prop_factory,
    build_prop_capitol,
    build_prop_port,
    build_prop_bunker,
    build_prop_tree_pine,
    build_prop_tree_oak,
    build_prop_locomotive,
    build_prop_wagon,
]


def export_fbx(name: str, verts, colors, tris, out_path: Path):
    """Create a temporary Blender object (Z-up) with vertex colors and export to .fbx."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    # Convert Roblox Y-up (x, y, z) -> Blender Z-up (x, -z, y)
    bl_verts = [(x, -z, y) for (x, y, z) in verts]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(bl_verts, [], tris)
    mesh.update()

    # Attach vertex color attribute for FBX consumers.
    vcol = mesh.color_attributes.new(name="Color", type="BYTE_COLOR", domain="CORNER")
    for poly in mesh.polygons:
        for loop_idx in poly.loop_indices:
            vi = mesh.loops[loop_idx].vertex_index
            r, g, b = colors[vi]
            vcol.data[loop_idx].color = (r / 255.0, g / 255.0, b / 255.0, 1.0)

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.fbx(
        filepath=str(out_path),
        use_selection=True,
        global_scale=1.0,
        axis_forward="-Z",
        axis_up="Y",
        mesh_smooth_type="FACE",
        colors_type="SRGB",
    )


def format_int_list(nums: list[int], per_line: int = 30) -> str:
    chunks = [", ".join(str(n) for n in nums[i : i + per_line]) for i in range(0, len(nums), per_line)]
    if len(chunks) <= 1:
        return "{ " + (chunks[0] if chunks else "") + " }"
    return "{\n\t\t\t" + ",\n\t\t\t".join(chunks) + ",\n\t\t}"


def main():
    FBX_DIR.mkdir(parents=True, exist_ok=True)
    luau_entries: list[str] = []

    for fn in BUILDERS:
        builder = fn()
        verts, colors, tris = builder.finalize()
        fbx_path = FBX_DIR / f"{builder.name}.fbx"
        export_fbx(builder.name, verts, colors, tris, fbx_path)

        # Quantize positions to millimeters (scale = 0.001 studs) for compact Luau table.
        q_verts: list[int] = []
        for x, y, z in verts:
            q_verts.extend((int(round(x * 1000)), int(round(y * 1000)), int(round(z * 1000))))
        q_cols: list[int] = []
        for r, g, b in colors:
            q_cols.extend((r, g, b))
        q_tris: list[int] = []
        for a, b, c in tris:
            # 1-based vertex indices for Luau.
            q_tris.extend((a + 1, b + 1, c + 1))

        entry = (
            f"\t{builder.name} = {{\n"
            f"\t\tscale = 0.001,\n"
            f"\t\tverts = {format_int_list(q_verts)},\n"
            f"\t\tcolors = {format_int_list(q_cols)},\n"
            f"\t\ttris = {format_int_list(q_tris)},\n"
            f"\t}},"
        )
        luau_entries.append(entry)
        print(f"built {builder.name}: {len(verts)} verts, {len(tris)} tris -> {fbx_path.name}")

    luau_src = (
        "-- GENERATED by tools/artgen/build_ww2_kit.py via Blender. Do not edit by hand.\n"
        "-- Quantized low-poly WW2 unit & prop meshes (millimeter vertices, RGB vertex shading, 1-based tris).\n"
        "--!nocheck\n\n"
        "return {\n"
        + "\n".join(luau_entries)
        + "\n}\n"
    )
    LUAU_OUT.parent.mkdir(parents=True, exist_ok=True)
    LUAU_OUT.write_text(luau_src, encoding="utf-8")
    print(f"wrote {LUAU_OUT} ({len(luau_src) // 1024} KB)")


if __name__ == "__main__":
    main()
