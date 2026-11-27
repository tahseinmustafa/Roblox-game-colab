# Model pipeline (WW2 units)

Scripts that turn the free model packs into Roblox-ready meshes with shared paint schemes. Tracking issue: #33. Sources and credits: [assets/LICENSES.md](../../assets/LICENSES.md).

Requires Python 3 with `bpy` (Blender as a module, `pip install bpy`), `numpy` and `Pillow`.

## Inputs

Download the packs (not committed; they are large) into one folder:

```
packs/
  tank/Generic_Tank_Line/                    winyunq Generic Tank Pack
  vehicle/Battlefield_Vehicles/              winyunq Battlefield Vehicle Pack
  naval/WW2_RTS_SLG_Naval_Fleet_Pack/        winyunq Naval Fleet Pack
  buildings/Production_Buildingss/           winyunq Production Buildings Pack
  air/WW2FighterPlane/, air/WW2Bomber/       Coynese (itch.io)
  air/Spitfire.fbx, air/Gladiator.fbx + pngs MesEnes Low Poly Aircrafts Pack (itch.io)
```

## Scripts

| Script | What it does |
|---|---|
| `build_roblox_models.py <packs> <out>` | Pack units: re-orient, centre, scale, repaint to 4 schemes, export FBX + GLB + PBR maps, write `manifest.json`. `ONLY=unit1,unit2` builds a subset. |
| `make_gapfill_models.py <out>` | Original low-poly trains (locomotive, boxcar, flatcar, tank wagon) and infantry (3 riflemen, MG, officer). Writes `manifest_gapfill.json`. |
| `render_lineup.py out.png cols label=path ...` | Preview render of several models in a grid (Cycles). |
| `inspect_models.py -- files...` | Prints objects, triangle counts, materials and images. |

## Output per unit (`<out>/<category>/<unit>/`)

- `<unit>.fbx`: mesh in metres, nose toward Roblox -Z (LookVector), up +Y.
- `<unit>.glb`: same mesh with olive paint embedded, for previews.
- `<unit>_Color_<scheme>.png`: schemes `olive`, `grey`, `sand`, `winter` (tanks, vehicles, trains, infantry); naval, buildings and aircraft have `olive` only. Alpha channel = faction tint mask.
- `<unit>_Normal.png`, `<unit>_Roughness.png`, `<unit>_Metalness.png`.

## Studio setup

1. Import `<unit>.fbx` with the 3D Importer as a MeshPart.
2. Add a `SurfaceAppearance`: ColorMap = a `_Color_<scheme>` image, NormalMap, RoughnessMap, MetalnessMap.
3. Set `AlphaMode = TintMask` and `Color` = the faction colour. The alpha mask covers only the pack's team markings (stripes and panels), so the faction colour lands there and the camo stays. Not yet checked in Studio: confirm that opaque alpha is the tinted part; if it is reversed, invert the alpha in `write_maps`.
4. Before the first upload, follow the upload rules in [docs/design/asset-sourcing.md](../../docs/design/asset-sourcing.md#roblox-upload-rules) (Asset Privacy).

## Notes

- All units stay under the 20,000-triangle mesh limit (see `manifest.json`).
- The packs ship without flags or national insignia. The MesEnes interceptor texture has RAF-style roundels; repaint if a neutral version is needed.
