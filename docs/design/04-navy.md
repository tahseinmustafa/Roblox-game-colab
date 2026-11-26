# 04. Navy and naval invasions

Naval invasions require naval supremacy and are planned with one order. This is the biggest fix over existing Roblox WW2 games.

## Ships and fleets
- **Ships:** Destroyer, Light cruiser, Heavy cruiser, Battleship, Carrier, Submarine. Transports are abstract, not built individually.
- Ships are grouped into **fleets** with one mission each.
- **Fleet missions:** Patrol (find enemies), Strike Force (engage), Convoy Raid (subs), Convoy Escort, Invasion Support.

## Naval supremacy
- Each sea zone shows a supremacy bar per side, 0 to 100%, from ship weight on mission, air superiority over the zone ([05](05-air.md)), and spotting.
- Invasions need at least **60%** supremacy in every sea zone on the route (tunable).
- Dropping below the threshold during the crossing triggers interception: troops take losses and may be sunk.

## Invasion flow (one order)
1. Select up to N divisions in a friendly port (N grows with research; starts at 4).
2. Click the target coastal province. The route and required sea zones highlight.
3. The plan panel shows supremacy per zone (green/red), preparation timer (shorter for marines), and predicted landing penalty.
4. When prep finishes and supremacy holds, the invasion launches automatically. Landed units get a beachhead order to capture the nearest port.
5. Ports supply the landed force. Without a captured port, supply is Strained after 3 in-game days.

## Naval combat
Automatic when hostile fleets meet. Screens (destroyers, cruisers) protect capital ships; carriers strike from range; subs ambush convoys. The player chooses missions and where, not targeting.

## Shore bombardment
Battleships and cruisers on Invasion Support give a defense penalty to coastal defenders.

## Lend-lease link
Lend-lease is routed through a port and fails if the sea route is not controlled ([08](08-economy.md#lend-lease)).
