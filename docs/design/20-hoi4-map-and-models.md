# 20. HOI4 Map Visual Overhaul, Close-Up Detail & Monetizable 3D Kit

Status: **approved design & implementation spec** (2026-11-30, Tahsien). Ready for implementation in phased PRs.

## Vision & Commercial Goal
Make the game **instantly stand out from every strategy game on Roblox** (*Rise of Nations*, *Countryball Conquest*, *Iron Assault*) both in thumbnails/TikTok clips and in-match feel, while wiring in **high-converting, zero-pay-to-win cosmetic hooks** ([12-monetization.md](12-monetization.md)):
1. **Zoomed out (Strategic):** Unmistakable **Hearts of Iron IV** political map—rich inner border glow, Natural Earth terrain & mountain relief breathing through country washes, ocean bathymetry & coastal shelves, diagonal occupation stripes, and curved ink country typography.
2. **Zoomed in & Walking (Tactical / Ground View):** A jaw-dropping **living miniature war-table**—real 3D mountain elevation, European farmland patchwork & urban street grids painted under 3D pitched-roof towns, smoking factories, ports, bunkers, curved crosstie railways with chugging steam trains, battle craters, city lights, and tight 3-unit WW2 mini-dioramas trading tracer fire.
3. **Built to Monetize Day 1 (Cosmetic Only):**
   - **Publicly visible Unit & Landmark Skins** (`KitRegistry.get(kind, skinId)`): when a player owns a WW2 tank/infantry skin pack, **every player in the server** sees their custom low-poly tanks/uniforms on the frontline—turning every battle into organic showroom marketing.
   - **Swappable Map Themes** (`MapStyle` theme presets: *Default Gritty War-Room*, *Old Parchment & Brass*, *Night Operations / Situation Room*—supporting 1-click preview & Roblox Pass Free Trials).

---

## Decisions Locked In
1. **Map scope:** Keep the **full 1939 World Map** (`data/ww2/world`, `4096 × 1810` logical grid at `4` studs/map-pixel), upgrading the offline generator and client tile pipeline to HOI4 fidelity.
2. **Unit miniature style:** Replace wide multi-row primitive lines (`~20 studs` wide) with **tight mini-dioramas (`~5.5 × 4.5 studs`, max 3 meshes per stack)** anchored on dedicated land-verified garrison slots inside each province—never overlapping towns, crossing borders, or standing in water.
3. **3D model pipeline:** Build a **scripted Blender low-poly WW2 kit** (`tools/artgen/build_ww2_kit.py` using workspace Blender `../tools/blender/blender.exe`) outputting `.fbx` files into `assets/meshes/` **and** a compact Luau mesh table (`src/client/MapView/GeneratedKitData.luau`) loaded via `EditableMesh` -> `MeshPart` prototypes when `rbxassetid://` IDs are not yet set in `src/shared/Assets.luau`.

---

## Root Causes Being Fixed

### Map quality issues today
1. **4-stud stair-stepped pixels:** On `world`, `1` map pixel = `4 × 4` studs (`Config.ScenarioStudsPerPixel.world = 4`). Borders, coastlines, rivers, rails, and roads are painted as 1-pixel binary steps into `512 × 512` `EditableImage`s (`RendererTiles.luau`), producing blocky staircases up close and a soft half-res (`2048 × 905`) overview zoomed out.
2. **Flat province fills instead of HOI4's inner border gradient:** `MapStyle.fill` paints every pixel of a province with a uniform `55%` country wash, hiding terrain zoomed out and looking flat like MS Paint.
3. **Dead-flat ocean & pancake ground:** `MapStyle.SEA` uses a single `{46, 64, 80}` RGB for all water, and close-up detail tiles are completely flat slabs with no 3D mountains, farmland fields, or urban street sprawl.
4. **Blurry half-res relief & geometric Voronoi seams:** `make_world_relief.py` outputs half-res relief (`1 px = 8 × 8 studs`, `sigma = 2.0`), `make_world_map.py` builds straight Euclidean Voronoi honeycombs, and flat per-province terrain colors jump sharply along Voronoi edges.
5. **Missing map typography & occupation hatching:** Country names, city dots/labels, and diagonal occupation stripes are absent.

### 3D model issues today
1. **`province.center` pile-up:** `MapProps` towns, `UnitCounters`, `UnitModels`, and `MapLinks` endpoints all sit on `province.center`. Tanks park inside buildings, trees grow on railways, and straight center-to-center rail/road lines cut across sea bays.
2. **Oversized squads spilling across borders & into water:** `UnitModels.luau` spawns multi-brigade lines `~20` studs wide and shifts stacked groups by `STACK_GAP = 24` studs along world `+X/-X` without checking province borders or sea pixels.
3. **Broken relative scale & primitive placeholders:** Soldiers (`3.15` studs) tower over town houses (`1.5–4` studs), trees are green `Ball` parts, and 60 squads create `~3,000+` `SmoothPlastic` parts.

---

## Architecture & Engine Constraints (Do Not Regress)

Preserve these hard constraints verified in Playtest #32:
- **`EditableImage` max size:** `1024 × 1024` pixels (`AssetService:CreateEditableImage`). Always `:Destroy()` evicted tile images/meshes to return device memory budget.
- **`BasePart` max size:** `2048` studs per axis.
- **Surface orientation (`RendererTiles.luau`, `MapSurface.luau`, `FlatOverlay.luau`):**
  - Top-face `SurfaceGui` runs X along `-Z` and Y along `+X` (transposed buffer `(h - 1 - j, i)`, `DecalRotation = 90`, `FlatOverlay` `Rotation = -90`). If switching close-up detail tiles to 3D `EditableMesh` terrain (`MeshPart.TextureContent = Content.fromObject(editableImage)`), assign UVs on the grid vertices to match the exact same buffer layout so **one `EditableImage` feeds both the 3D tile `MeshPart` and `FlatOverlay` with zero rotation mismatch!**
- **Matte War-Room Lighting (fixes Playtest #32 H19 sun glare):** Set `Lighting.EnvironmentSpecularScale = 0`, `EnvironmentDiffuseScale = 0.35`, soft angled warm sunlight + neutral `Ambient`/`OutdoorAmbient` so 3D terrain and miniatures get crisp directional shadows with **zero white plastic glare**.
- **Low-graphics distance culling (`Config.Camera.FlatAbove = 260`):** Above `260` studs camera height, `FlatOverlay` draws the map via `ScreenGui` `ImageLabel`s because Roblox Graphics Quality 1–2 culls 3D parts past ~450 studs. Keep `FlatOverlay` working seamlessly.
- **Pure shared modules:** Everything under `src/shared/` must remain pure Luau (no `Instance.new`, `workspace`, or `AssetService`) so `lune run tests/run.luau` runs headless in CI.

---

## Part 1: HOI4 Strategic & Close-Up Map Pipeline

### 1.1 Organic Provinces & 10m Hydrography (`tools/mapgen/make_world_map.py`)
- **Noise-warped Voronoi seeds:** Replace pure Euclidean seed assignment (`cKDTree.query` on raw `(x, y)`) with **domain-warped coordinates**:
  - Add 2-octave deterministic value/simplex noise (`amplitude = 5.5` px in Europe, `9.0` px elsewhere; wavelengths `28` px and `12` px, `SEED = 1939`) to pixel `(x, y)` before nearest-seed lookup, while keeping nation masks strict (a pixel never crosses an actual Natural Earth `10m` country/region boundary).
  - Bias borders to snap onto major rivers where adjacent seeds straddle a river pixel, eliminating geometric honeycombs.
- **Upgrade lakes & rivers from 50m to 10m:**
  - Switch to `ne_10m_lakes` (keep lakes >= `12` map px so Geneva, Constance, Balaton, Ladoga, Onega show crisply) and `ne_10m_rivers_lake_centerlines` (`scalerank <= 6`).

### 1.2 Full-Res Landcover, Bathymetry & 3D Elevation (`tools/mapgen/make_world_relief.py` & `src/shared/Map/MapRelief.luau`)
Bake three compact, high-impact rasters into `data/ww2/world/Relief.luau`:
1. **`palette` (256 × 3 RGB bytes) + `basemap` (`4096 × 1810` u8 = `7.4 MB` decoded buffer):**
   - Built from Natural Earth `NE2` cross-blended hypsometric/landcover + crisp `sigma = 0.75` hillshade + ocean bathymetry + shallow coastal shelf glow (`<= 10` px from coast) + subtle 2-px dark coastline water shadow, quantized into 256 muted war-room colors (192 land + 64 sea).
   - Eliminates blocky Voronoi terrain jumps across province borders and gives oceans Paradox-grade depth.
   - Backward compatible: small maps without `basemap` (`data/ww2/test`) fall back to `MapStyle.TERRAIN` + `MapStyle.SEA`.
2. **`elevation` (`2048 × 905` u8 = `1.85 MB` decoded buffer):**
   - `0` = deep sea, `32` = sea surface / shoreline (`y = -0.35` studs), `36` = coastal plains (`y = 0` studs), `37..255` = hills & mountains rising non-linearly up to `14` studs at Alpine/Himalayan peaks (`Config.Map.MaxReliefHeight = 14`).
   - Expose `MapRelief.heightAt(relief, mapX, mapY): number` (bilinearly interpolated in studs; returns `0` when `relief.elevation == nil` or in flat view).
3. **`rivers` (`4096 × 1810`, 2 bits per pixel = `1.85 MB` buffer):**
   - `0` = none, `1` = tributary (`scalerank` 4–6, thin stroke), `2` = major river (`scalerank` 1–3: Rhine, Danube, Elbe, Vistula, Dnieper, Volga, Nile, Yangtze—wider darker stroke).

### 1.3 Dynamic HOI4 Inner Border Glow, Occupation Stripes & Map Themes (`src/shared/Map/BorderField.luau` + `MapStyle.luau`)
1. **National Border Distance Field (`BorderField.luau`, `--!strict --!native`, pure Luau):**
   - Stores `dist: buffer` (`u8` per map pixel, `7.4 MB` on `world`), holding Chamfer `(3, 4)` distance (clamped to `10` map pixels) to the nearest pixel with a different **effective controller** or **coast**.
   - `BorderField.build(...)` runs a 2-pass scan once at load (`~25 ms` native).
   - `BorderField.update(..., dirtyBounds)` updates only `[x0 - 12, x1 + 12] × [y0 - 12, y1 + 12]` when a province changes hands (`< 0.1 ms` per capture!).
2. **HOI4 Color Formula (`MapStyle.luau`):**
   - Near national borders (`distPx <= 1.8`): bold saturated country color (`wash = 0.78`) darkened by `16%` (burnt-ink border lip).
   - Inland falloff `s = (1 - clamp(distPx / 9.0, 0, 1))^2.2`: wash eases smoothly from `0.74` at the border down to `0.22` in the country's interior (`0.50 -> 0.06` in close-up 3D view!).
   - **Result:** Country silhouettes pop with rich HOI4 border ribbons while mountains, forests, deserts, and rivers remain crisp inside every nation at **every** zoom level—and when fronts move, the border glow moves dynamically with them!
3. **Occupied Territory Diagonal Hatching:**
   - When `controller ~= 0 and controller ~= owner`, paint the controller's inner-border-glow wash as base + anti-aliased **45° diagonal stripes** (`period = 8` map px, `width = 2.2` map px) of the original owner's color (`45%` alpha).
4. **Monetizable Map Themes (`MapStyle.THEMES`):**
   - Parameterize ink colors, ocean tint, wash curve, and paper grain into a `Theme` table (`"default"`, `"parchment_brass"`, `"night_ops"`). `RendererTiles` can re-tint from the active theme so cosmetic Map Theme Passes ([12-monetization.md](12-monetization.md)) work out of the box!

### 1.4 Zoomed-In Micro-Detail, Supersampled Tiles & 3D Relief Mesh (`src/client/MapView/RendererTiles.luau`)
Make the map look **rich and detailed right down to avatar eye-level**:
1. **Single-Image `1024 × 1024` Supersampled Detail Tiles (`SUB = 2` default, tunable to `4`):**
   - Remove the duplicate `tile.close` `EditableImage` (halving image count per tile) and spend those pixels on **2× spatial supersampling (`Config.Map.DetailSubpixels = 2`)**:
     - `TILE_MAP = 508` map px (`1016` image px) + `PAD_MAP = 2` map px (`4` image px per side) = **`1024 × 1024` `EditableImage` exact** and **`2048 × 2048` studs exact**!
   - Slice painting across `4` `Heartbeat` frames (`256` rows/frame, `~2.5 ms`/frame) so panning stays locked at 60 FPS. Cap `MAX_DETAIL_TILES = 9`.
2. **HOI4 Close-Up Procedural Micro-Textures (painted at sub-pixel resolution on detail tiles):**
   - **Plains Farmland Patchwork:** subtle rotated grid/parcel tonal variation (`±4%` warm wheat/olive modulation) in `plains` provinces with `infrastructure >= 2`, evoking HOI4's European countryside fields!
   - **Urban Street Sprawl:** within `1.4 * townRadius` of VP/urban centers, blend a fine dark grey cobblestone/street-block micro-pattern + subtle warm amber dot highlights so cities look like real sprawling metropolises under their 3D buildings!
   - **Alpine Rock & Snowcaps:** where `elevation` or slope is steep in `mountain` provinces, sharpen rocky ridge contrast and blend crisp white snowcaps on high peaks.
   - **Coastal Contour Rings:** in sea sub-pixels within `2` px and `5` px of land, draw faint vintage chart contour lines + lighter turquoise-slate shoals.
   - **Bilinear Label-Field Anti-Aliasing:** evaluate `2×2` bilinear ID weights at sub-pixel `(u, v)` so every coastline, national border, river, and crosstie railway renders as a **smooth anti-aliased curve** instead of 4-stud stairs!
3. **3D Topographic Detail Mesh (`EditableMesh` per Detail Tile, `Config.Map.Relief3D = true`):**
   - Below `Config.Camera.FlatAbove` (`260` studs), back each detail tile with a cached `64 × 64` grid `EditableMesh` -> `MeshPart` (`MeshPart.TextureContent = Content.fromObject(tile.image)`) displaced vertically by `MapRelief.heightAt(x, z)` (with ocean stepped `-0.35` studs below coastlines so every shore has a crisp physical table-top lip!).
   - Avatars (`GroundView`), `MapProps`, and `UnitModels` query `ctx:groundY(worldX, worldZ)` (`MapRelief.heightAt`) so soldiers, tanks, towns, trees, and walking players stand flush on hills and mountain passes!

### 1.5 On-Map Country Names & City Labels (`src/client/MapView/MapLabels.luau`)
- **Country Typography (Strategic & Operational zoom, fading out below `340` studs):**
  - Compute each nation's largest contiguous owned landmass centroid, principal axis angle `theta` (2×2 covariance eigenvector clamped to `[-55°, +55°]`), and span `L`.
  - Render spaced uppercase ink text (`G E R M A N   R E I C H`, `S O V I E T   U N I O N`) angled along `theta`, updating automatically (debounced `0.5 s`) as war borders shift.
- **City Dots & Names (Operational & Tactical zoom, below `550` studs):**
  - `★` Capital badge + bold label (`Berlin`, `London`, `Paris`, `Moscow`) and `•` dot + label for `victoryPoints >= 5` cities, offset cleanly below city centers so unit counters above never overlap text.

---

## Part 2: Coordinated Province Layout, Living War Details & Blender WW2 Kit

### 2.1 Shared Province Layout Contract (`src/client/MapView/ProvinceLayout.luau`)
One deterministic spatial authority shared by `MapProps`, `UnitCounters`, `UnitModels`, and `MapLinks`:

```luau
export type Layout = {
	anchor: Vector3, -- pole of inaccessibility (deepest land point inside province)
	maxClearance: number, -- studs from anchor to nearest foreign/sea pixel
	townCenter: Vector3?, -- nil if province has no town (VP == 0 and terrain ~= "urban")
	townRadius: number, -- studs, capped to <= 0.42 * maxClearance and <= 14 studs
	portSpot: Vector3?, -- coastal land pixel + water facing angle if slots.port > 0
	fortSpots: { CFrame }, -- 1..2 border-facing bunker CFrames if slots.fort > 0
	unitSlots: { Vector3 }, -- 1..3 land-verified garrison positions outside townRadius + 6.5 studs
}
```

Invariants enforced by `ProvinceLayout.get(ctx, provinceId)`:
1. **Pole of Inaccessibility (`anchor`):** Deepest interior pixel of `provinceId` (maximum Manhattan distance from any `id ~= provinceId` pixel), preventing coastal/crescent provinces from placing towns or units on water!
2. **Separated Town vs. Unit Slots:** `unitSlots` sit outside `townRadius + 6.5` studs, with all 4 corners of a `6 × 6` stud footprint verified inside `provinceId` (`MapRaster.idAt == provinceId`) and `>= 8.5` studs apart.
3. **Land-Safe Bezier Rails & Roads (`MapLinks.luau`):**
   - Route every link between neighbors `a` and `b` as a **3-point quadratic Bezier**: `anchor(a) -> midpoint of longest shared Adjacency(a, b).border polyline -> anchor(b)`.
   - Because neighboring land provinces touch along `Adjacency.border`, rails, roads, trains, and trucks **never cut across sea bays or third countries**, and vehicles run from `townRadius(a)` to `townRadius(b)` instead of driving through houses!
4. **Forest Exclusion:** Trees reject points within `townRadius + 3` studs of towns, `5.5` studs of `unitSlots`, or `2.5` studs of rail/road curves.

### 2.2 Harmonious Tabletop Scale Table (Studs on `world`, `spp = 4`)

| Asset | Footprint (`X × Z` studs) | Height (`Y` studs) | Notes |
|---|---|---|---|
| `unit_infantry` | `0.9 × 0.9` | **`2.2`** | Origin at boots (`y = 0`), faces `-Z`, muzzle `(0.28, 1.55, -0.95)` |
| `unit_tank` (hull + turret) | `2.0 × 3.5` | **`1.55`** | Separate turret pivots at `(0, 1.05, 0.15)` to aim at enemy in battle |
| `unit_truck` / `unit_halftrack` | `1.5 × 3.1` | **`1.65`** | Origin at wheel/track bottom (`y = 0`), faces `-Z` |
| `unit_field_gun` | `1.5 × 2.6` | **`1.15`** | Split-trail carriage + shield + barrel, muzzle `(0, 0.85, -1.55)` |
| **Full Unit Mini-Diorama** | **`<= 5.5 × 4.5`** | `<= 2.2` | Max **3 meshes** per stack; fits smallest European provinces cleanly |
| `prop_house_a` / `prop_house_b` | `2.2–3.0 × 2.2–3.2` | **`2.8–3.8`** | Taller than `2.2`-stud infantry; `4–12` buildings max per town |
| `prop_factory` | `3.6 × 4.2` | **`4.6`** | Sawtooth roof + twin chimneys (gentle white smoke wisp!) |
| `prop_capitol` | `4.2 × 4.2` | **`6.2`** | Iconic dome/spire placed once at `townCenter` of every `nation.capital` |
| `prop_port` / `prop_bunker` | `2.4 × 3.6` / `2.0 × 2.0` | **`2.2` / `1.2`** | Harbor pier + crane on `port > 0` coasts; pillbox on `fort > 0` borders |
| `prop_tree_pine` / `prop_tree_oak` | `2.0–2.8` canopy | **`3.2–4.8`** | Conifers for `lat > 48°` / `hills` / `mountain`, oaks for temperate woods |
| `prop_locomotive` / `prop_wagon` | `1.0 × 2.2` / `0.95 × 1.9` | **`1.45` / `1.2`** | 1 steam locomotive (tiny puff!) + 2 boxcars per active rail link |

### 2.3 Tight Mini-Dioramas & Living Battlefield Details (`UnitModels.luau` + `MapProps.luau`)
1. **3-Mesh Mini-Diorama Presets (`UnitModels.luau`):**
   - `infantry` / `mountain`: 3 soldiers in a tight V-wedge (`(0, -0.8)`, `(-1.35, 0.65)`, `(1.35, 0.55)`).
   - `armor` / `combined`: 1 centerpiece medium tank at `(0, -0.25)` + 2 escort riflemen at `(-1.85, 0.95)` and `(1.85, 0.85)`.
   - `motorized` / `mechanized`: 1 canvas truck or halftrack (`(-0.95, 0.65)`) + 2 riflemen (`(1.05, -0.55)`, `(1.65, 0.75)`).
   - `artillery` / `antiTank`: 1 field gun (`(0, -0.3)`) + 2 crewmen (`(-1.35, 0.85)`, `(1.25, 0.85)`).
   - **Instance win:** Drops visible squad parts from `~3,000+` `SmoothPlastic` primitives down to **`<= 180` instanced `MeshPart`s**!
2. **Zoomed-In "HOI4 Living Map" Polish:**
   - **Active Battle Scars:** Provinces currently `inBattle` show dark shell-crater decals/rings between opposing dioramas, flickering orange fire glow on nearby town roofs, and slow rising war smoke.
   - **Ports, Bunkers & Factory Smoke:** `MapProps` places `prop_port` jetties on coastal port provinces, `prop_bunker` pillboxes facing hostile borders on fort provinces, and slow rising chimney puffs on urban factories.
   - **Cosmetic Skin Hook:** `UnitModels` queries `KitRegistry.get(unitKind, nationSkinId)` so future Robux Unit Skin Packs swap a player's tanks/soldiers/capitals for everyone watching the map!

### 2.4 Scripted Blender Low-Poly WW2 Kit (`tools/artgen/build_ww2_kit.py` + `KitRegistry.luau`)
- Run headless via workspace Blender:
  ```powershell
  ..\tools\blender\blender.exe -b --python tools/artgen/build_ww2_kit.py
  ```
- Builds all 15 cohesive, hard-edge beveled WW2 meshes (`60–240` tris each, grounded at `y = 0`, `-Z` forward):
  - Units: `unit_infantry`, `unit_tank_hull`, `unit_tank_turret`, `unit_truck`, `unit_halftrack`, `unit_field_gun`
  - Props: `prop_house_a`, `prop_house_b`, `prop_factory`, `prop_capitol`, `prop_port`, `prop_bunker`, `prop_tree_pine`, `prop_tree_oak`, `prop_locomotive`, `prop_wagon`
- **Per-vertex AO & two-tone shading:** Bakes neutral white (`1.0`) vertex colors on uniform/hull/roof faces (so `MeshPart.Color` tints them cleanly to any nation or house color) and dark charcoal/steel/wood (`0.30–0.45`) on boots, rifle barrels, tank tracks, wheels, windows, chimneys, and tree trunks—giving **multi-color detail on a single `MeshPart` with zero extra parts and zero texture uploads**!
- **Dual output (zero Studio upload friction):**
  1. Exports `assets/meshes/<id>.fbx` for optional bulk Creator Hub upload into `src/shared/Assets.luau`.
  2. Writes `src/client/MapView/GeneratedKitData.luau` (`~45 KB` quantized mesh table). When `Assets.Meshes[id]` is empty, `KitRegistry.luau` builds one shared `EditableMesh` -> `AssetService:CreateMeshPartAsync` template per mesh at client startup and `:Clone()`s it everywhere—so pressing **Play (F5)** in Studio immediately renders the entire Blender kit!

---

## Phased Implementation Plan (Recommended PR Sequence for Neon)

### PR 1: HOI4 Base Map, Landcover/Bathymetry/Elevation & Dynamic Inner Border Glow
- Edit `tools/mapgen/make_world_map.py` (domain-warped organic Voronoi + `10m` lakes/rivers).
- Edit `tools/mapgen/make_world_relief.py` & `tools/mapgen/mapgen.py` (256-color full-res `basemap`, `elevation` heightmap, 2-tier `rivers`) and regenerate `data/ww2/world/`.
- Add `src/shared/Map/BorderField.luau` (2-pass Chamfer distance transform + `< 0.1 ms` dirty-box capture updates).
- Update `src/shared/Map/MapRelief.luau` and `src/shared/Map/MapStyle.luau` (HOI4 inner border gradient, diagonal occupation hatching, `MapStyle.THEMES` preset table).
- Add `tests/specs/borderglow.luau`.

### PR 2: Supersampled Close-Up Micro-Textures, 3D Relief Tiles & Map Typography
- Edit `src/shared/Config.luau` (`DetailSubpixels = 2`, `Relief3D = true`, matte lighting config).
- Edit `src/client/MapView/RendererTiles.luau` (`1024 × 1024` single-image `SUB = 2` detail tiles, 4-slice frame-budgeted painting, bilinear anti-aliased borders/coasts/rivers, farmland patchwork + urban street-grid + alpine snow + coastal contour micro-textures, and `64 × 64` `EditableMesh` 3D relief tiles below `260` studs).
- Update `src/client/GroundView.luau` / `MapContext.luau` (`ctx:groundY(x, z)`) so walking avatars follow 3D elevation.
- Add `src/client/MapView/MapLabels.luau` (angled ink country names + `★` Capital / `•` VP city labels).

### PR 3: Province Spatial Layout & Bezier Land-Safe Links
- Add `src/client/MapView/ProvinceLayout.luau` (pole-of-inaccessibility `anchor`, separated `townCenter`, `portSpot`, `fortSpots`, and land-verified `unitSlots`).
- Edit `src/client/MapView/MapLinks.luau` (3-point quadratic Bezier through shared `Adjacency.border` midpoints + crosstie railway rasterization).
- Wire `MapProps.luau`, `UnitCounters.luau`, and `UnitModels.luau` to `ProvinceLayout` + `ctx:groundY`.
- Add `tests/specs/provincelayout.luau` verifying across all `world` provinces: zero sea pixels in any town/unit slot, zero town/unit overlaps, and zero rail/road midpoints in water.

### PR 4: Blender Low-Poly WW2 Kit, Mini-Dioramas & Living Battlefield Props
- Add `tools/artgen/build_ww2_kit.py` and run `..\tools\blender\blender.exe -b --python tools/artgen/build_ww2_kit.py` -> `assets/meshes/*.fbx` + `src/client/MapView/GeneratedKitData.luau`.
- Add `src/shared/Assets.luau` and `src/client/MapView/KitRegistry.luau` (skin-aware `KitRegistry.get(id, skinId)`).
- Upgrade `src/client/MapView/UnitModels.luau` (3-mesh `5.5 × 4.5` stud mini-dioramas, rotating tank turrets, battle craters) and `src/client/MapView/MapProps.luau` (houses, smoking factories, capital domes, harbor piers, border bunkers, pine/oak forests, steam trains).
- Add `tests/specs/kitdata.luau` and update `TESTING.md`.
