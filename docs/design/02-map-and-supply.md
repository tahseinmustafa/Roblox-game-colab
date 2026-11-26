# 02. Map, provinces, rails and supply

## Map scope
A stylized Europe plus North Africa and the Middle East at launch: about 600 to 900 land provinces and 60 to 80 sea zones. Pacific comes later; it doubles the naval workload.

## Province data
| Field | Values |
|---|---|
| Terrain | plains, forest, hills, mountain, marsh, urban, desert |
| River edges | per adjacency |
| Owner / controller | nation IDs (controller differs when occupied) |
| Victory points | integer, drives capitulation and match score |
| Infrastructure | 0 to 5 |
| Rail level | 0 to 3 |
| Building slots | factories, forts, ports, air bases |

Map data is authored outside Studio (see [13](13-tech-architecture.md#tooling-for-two-developers)).

## Gritty HoI4-style look
- Desaturated terrain texture with a paper and ink overlay; country color is a translucent wash, not a flat fill.
- Rails drawn as dark hatched lines between provinces; trains (simple animated meshes) run along active supply routes so players see logistics working.
- Rivers, coastlines and borders as crisp vector-style lines over the texture.
- Zoom levels: strategic (flags and counters), operational (unit counters with stacking), tactical close-up (3D unit models, smoke, fire on contested provinces).
- Weather and night shading on the map: cosmetic at first, gameplay later (mud, winter).

## Supply-lite
Replaces HoI4's supply micromanagement.
- Each country has supply hubs (capital, ports, cities). Supply flows along rails and roads.
- A province is **In Supply**, **Strained** or **Cut**.
  - Strained: -25% attack, slow reinforcement.
  - Cut: attrition and no reinforcement.
- Rails can be built to extend hubs, and bombed or sabotaged. Captured rails need a short repair time.
- Players never assign trucks or trains manually. The trains on the map are the visual of this system.
