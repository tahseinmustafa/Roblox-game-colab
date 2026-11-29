# AI-generated unit models (pilot, issue #33)

Made in Tripo Studio (smart low-poly, textured, auto-rigged), then posed and baked to a static mesh with
`tools/models/pose_ai_rifleman.py`. The rigged T-pose original (Mixamo skeleton) is kept in project files
as `ai-pilot/models/rifleman_ai_rigged.glb` for later animation work.

| File | Triangles | Texture | Use |
|---|---|---|---|
| `AIRifleman_Full.glb` | 5,960 | 1024 JPEG | default: mini soldiers and close-ups |
| `AIRifleman_Lite.glb` | 2,000 | 1024 JPEG | fallback if FPS drops with many squads on screen |

## Try it in Studio

1. File > Import 3D (also on the Home tab), pick `AIRifleman_Full.glb`, keep the defaults, Import.
2. In the Explorer, create `ReplicatedStorage > UnitArt` (a Folder) if it is missing, move the imported
   model into it and rename it `AIRifleman`.
3. Play. `src/client/MapView/UnitModels.luau` uses any instance named `AIRifleman` under
   `ReplicatedStorage.UnitArt` for every rifleman in the squads (scaled to 3.2 studs, feet on the ground).
   Delete or rename the model (for example `AIRifleman_off`) to go back to the plain-part soldiers. Only a
   direct child of `UnitArt` counts, so the MeshPart inside the model can keep its name.

Known limits of the pilot: one uniform colour for every nation (no team tint mask yet), and the rifle is
slung on the back, so the muzzle flashes come from in front of an empty hand. The imported mesh faces +Z
in Studio; UnitModels turns it round (round 9).
