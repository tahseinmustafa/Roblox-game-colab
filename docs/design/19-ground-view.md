# 19. Ground view: walking on the map

Status: prototype in the code (`Walk` button or V), not the default view yet. Decided by the user on 2026-11-26: players can walk on the map as their avatar and see their units from the ground, and zoom out to the strategic view whenever they want.

## Concept: the map is the floor
The strategic map is a giant war table that players stand on. The political map (colors, borders, front lines, arrows) is painted on the floor, units stand on it as miniatures, and the strategic view is the same world seen from high above. Nothing is rebuilt between views, so switching is instant and both views always agree.

## Scale
| Thing | Size now | Notes |
|---|---|---|
| Map | 1 stud per map pixel (`Config.Map.StudsPerPixel`) | Test map: 1024 x 768 studs. World map: 4096 x 1810 studs |
| Avatar | Standard Roblox avatar, about 5 studs tall | Walk speed 24 studs/s (`Config.Ground.WalkSpeed`) |
| Province | About 80 to 100 studs across on the test map | About 4 seconds to walk across one |
| Unit miniature | Soldiers 3 studs, tanks about 4 studs long | One squad per division: a fire team per brigade (2 riflemen, a tank, a truck team, a field gun), about 20 studs wide |

The world map (`data/ww2/world`) is drawn at 4 studs per map pixel (16,384 x 7,240 studs), so a European province is about 60 studs across like on the test map. Walking across Europe takes a few minutes, which is fine because nobody walks across the world: you walk around your own front and zoom out to travel. Very large worlds can show floating-point jitter far from the origin; check this in Studio (TESTING.md section H).

Two engine limits shape the world map: an editable image is at most 1024 x 1024 pixels, and a part at most 2048 studs per side (Roblox creator-docs, classes/EditableImage.yaml and classes/BasePart.yaml). So the world map uses the tiled renderer (`RendererTiles.luau`): a soft overview of the whole map in a few chunks, plus sharp 512 x 512 tiles streamed in near the camera (at most 12 at a time), and the walking floor is split into pieces.

## Cameras and switching
- **Ground view:** normal Roblox third-person camera on the avatar. Zoom between 6 and 90 studs.
- **Map view:** the strategic camera from Phase 1 (pan, zoom, strategic / operational / tactical levels).
- **Switching:** scroll (or pinch) out past the ground camera's 90-stud limit and the map camera takes over above your avatar. Scroll in at the map camera's lowest height and you are back on the ground. V or the `Walk` / `Map view` button switches directly.
- In map view the avatar stays where it is (other players still see it standing there) and its movement keys are off, so WASD pans the map.

## Orders in each view
Orders are the same in both views, so nobody has to learn two control schemes:
- Tap a counter to select, tap a province (the floor) to move there, drag a counter onto a province, Hold front and Attack buttons. Picking reads the province under the pointer from the map raster, which works from any camera angle.
- In ground view the counters float above the miniatures so they stay clickable and readable.
- Walking somewhere gives no extra power: there is no fog of war yet, and when it comes, the avatar must not reveal anything the map view does not.

## Battles up close
Decided 2026-11-26 (user): battles show small soldiers and tanks fighting, not one model per unit.
- Each division is a squad built from its template: a fire team per brigade (infantry: 2 riflemen; armor: a tank; motorized: a truck and riflemen; artillery: a field gun and crew; anti-tank: a long gun). Two divisions in one counter show as two rows.
- In battle, squads face the enemy and fire: muzzle flashes and tracers for riflemen, blasts and smoke for tanks and guns, shell bursts on the other side, drifting smoke over the fight. Purely cosmetic: the result comes from the server's combat, not from the animation.
- Shown in the ground view and at the map's tactical zoom. Zoomed out, each battle shows crossed swords with a pulsing ring instead (`BattleMarkers.luau`).
- Cost: squads only near the camera (at most 60), effects from a reused pool (at most 160 at once), nothing animated when zoomed out. All client-side.

## Performance with 20+ players
- **Avatars:** replicated by Roblox as usual, like any multiplayer place. Avatars do not collide with each other (collision group `Avatars`), so crowds on a front do not block anyone.
- **Unit miniatures:** built on each client from the replicated unit state, never as server instances, so they add no network traffic. Only units within 260 studs of the camera get models (`Config.Ground.ModelRadius`); everything else is a counter. Models are anchored, non-colliding, non-queryable parts.
- **Map floor:** one invisible collision slab plus edge walls. The painted map is the same renderer as the map view.
- **Server:** avatars never affect the simulation. The server only spawns them on request and keeps them on the map.

## Not done yet
- Real unit models (the prototype uses simple part figures built in code). Paid unit skins would apply to these (see [12](12-monetization.md)), cosmetic only.
- Height and texture on the ground (hills, forests, rivers as 3D). Today the floor is flat paint.
- Starting in ground view by default, once tested.
- Counter grouping when zoomed out on the world map (about 1,600 divisions crowd the screen).
