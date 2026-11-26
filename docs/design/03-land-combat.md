# 03. Land units and combat

## Divisions
Divisions are built from a template of up to 5 brigades (HoI4 uses a 5x5 grid; 5 slots keeps it readable). Templates are preset per nation, with one custom template slot unlocked early.

## Brigade types (launch set)
Values are a starting guess for playtesting, not tuned numbers.

| Brigade | Role | Speed | Attack | Defense | Breakthrough | Cost (IP) | Notes |
|---|---|---|---|---|---|---|---|
| Infantry | Hold the line | 1.0 | Low | High | Low | 1 | Cheap, manpower heavy |
| Motorized | Exploit and pursue | 2.0 | Medium | Medium | Medium | 2 | Needs Fuel; strong at overruns and closing pockets |
| Mechanized (mid-war) | Assault plus mobility | 1.8 | Medium-High | High | High | 3.5 | Armored transport, less hit by enemy air |
| Armor | Break fronts | 1.6 | High | Medium | Very high | 4 | Effective from 1 brigade; soft attack bonus vs infantry |
| Artillery | Firepower | 0.8 (towed) | High vs soft | Low | Low | 1.5 | Self-propelled variant later |
| Anti-tank | Counter armor | 1.0 | Medium vs armor | Medium | Low | 1.5 | Pierces armor |
| Mountain / Marine / Paratrooper | Terrain specialists | 1.0 | Medium | Medium | Low | 2 | Mountain: hills bonus. Marine: amphibious bonus. Para: air drop |

## Combat model (simplified HoI4)
- Each round (every in-game hour) attackers deal **soft attack** vs non-armored targets and **hard attack** vs armored targets. Defense (defender) or Breakthrough (attacker) absorbs hits.
- **Armor vs piercing:** if attacker armor > defender piercing, the attacker takes reduced damage and deals bonus damage. This is what makes 1 to 2 tank brigades matter without mass numbers.
- **Organization** (morale) and **Strength** (HP). A battle ends when one side's organization breaks; it retreats.
- **Frontage:** each province allows a combat width set by terrain; overstacking wastes units.
- **Overrun:** if a fast unit enters a province held by a broken or retreating unit with much lower organization, the defender is destroyed or captured. This is the core reward for motorized and armor.
- **Encirclement:** units with no supply path lose 5% organization per hour and cannot retreat. Pockets show as a red outline.

## Balance targets
To validate in playtests.
- An all-infantry army holds for a while but loses ground steadily to a combined-arms army of equal IP cost.
- Motorized wins a race to close a pocket and beats infantry in open terrain at equal cost.
- One armor brigade plus four infantry breaks a pure-infantry defense on plains more often than not.
- Terrain matters: armor loses most of its edge in mountains, marsh and cities.

## Orders
- Front line (draw along border), Offensive arrow (draw target), Hold, Retreat, Garrison.
- Battle plans execute automatically, using the assigned general's traits ([06](06-generals.md)). Manual single-division orders are always possible but optional.
