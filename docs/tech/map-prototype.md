# Map prototype (Phase 1)

How the Phase 1 map works, how to try it, and what to measure for the performance gate.

## Try it
1. `rokit install`, then `rojo serve` and connect from the Studio plugin into an empty Baseplate place (delete the Baseplate part).
2. Press Play. The client loads `Config.EraId` / `Config.ScenarioId` (`ww2` / `test`).
3. Controls:
   - Pan: drag with mouse (left or right button), one-finger drag, or WASD / arrows.
   - Zoom: mouse wheel, pinch, or Q / E. The output prints the zoom level when it changes (strategic, operational, tactical).
   - Select: click or tap a province. Tap it again or press × to clear.
   - `Stats` button or F3: FPS, slowest frame, memory, instance count, renderer build time.
   - `Renderer` button or F2: switch between prototype A (meshes) and B (image).
   - Studio only: `Dev: next owner` button or G gives the selected land province to the next nation. Every client recolors it.
4. Replication test (#16): Test tab, Clients and Servers, start a local server with 2 players. Change an owner in one client and check that both show it. The `tick` line in the Stats overlay shows the server tick each client last received. To run without clicking, set `Config.Dev.RandomOwnerChanges = true`.

## Data flow
```
mapsrc/ww2/test/ (PNG + CSV)  --tools/mapgen/mapgen.py-->  data/ww2/test/Map.luau
Server: Scenario.index -> ProvinceState (owners, controllers) -> per-tick delta buffer -> all clients
Client: ProvinceClient (mirror) -> renderer:refresh(ids) -> colors
```
- Province state lives only on the server (`src/server/ProvinceState.luau`). Clients get a snapshot after they send `ClientReady`, then one delta batch per tick with changes. Both are packed into `buffer`s (`src/shared/Net/ProvinceCodec.luau`).
- Picking uses the province-ID raster, not physics, so it works for both renderers.

## The two renderers (#11, #12)
| | A: meshes | B: image |
|---|---|---|
| How | 2 WedgeParts per triangle from the pipeline, border segments as thin parts | One `EditableImage` (map width x height) on a flat part via `SurfaceGui` |
| Test map cost | About 7,700 wedges + 4,000 border parts (the overlay shows the exact count) | 3 instances, about 3 MB of pixels (1024 x 768 x 4 bytes) |
| Recolor | Set `Color` on the province's parts and restyle nearby borders | Repaint the province's bounding box and upload that region |
| Look | Flat colors, vector edges | Paper grain, 1 to 2 px borders painted in |
| Risk | Instance count grows with map size | Depends on EditableImage support on each device |

If `AssetService:CreateEditableImage` fails or returns nil, the client warns and falls back to A.

## Checks to do in Studio
These could not be verified outside Studio, so check them on first run:
- B: the image lines up with the province borders and the selection outline. If it looks mirrored or rotated, the SurfaceGui face orientation needs a fix in `RendererImage.luau`.
- B: EditableImage works in a published place and on a phone (memory and permission limits are not documented on the API pages).
- A: triangles render with no gaps (check a few zoomed-in borders).

## Performance gate (#17)
Record for each renderer, on a mid-range phone and a low-end PC, at strategic zoom and while panning:
FPS, worst frame ms, memory MB, build ms. Post the numbers in #11 and #12, pick one renderer, then close #17 when 60 FPS holds on the phone.
