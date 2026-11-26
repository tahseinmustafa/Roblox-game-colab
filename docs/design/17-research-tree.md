# 17. Research tree (shared by all nations)

Status: draft proposal (2026-11-26). Expands the branch list in [07](07-research.md). All numbers are starting guesses.

## Rules
- **Same tree for every nation.** Nations differ through focuses ([15](15-national-focus.md), [16](16-focus-trees-majors.md)), not through tech.
- **Costs time only**, not IP or money. Research does not compete with building units.
- **3 slots** for everyone. +1 from the democratic party column, +1 from each major's flavor tree, so the maximum is 5 ([07](07-research.md)).
- **Year gates:** each tech has a year. Researching it before that year adds +50% time per year early (guess).
- **Base time** 3 min for 1936 to 1938 techs, 4 min for 1939 to 1941, 5 min for 1942 and later (guess; [07](07-research.md) gives 3 to 6 min).
- **Each tech does one thing:** unlocks a unit or building, upgrades a unit generation, or changes one rule. Tooltips show the before and after numbers.
- **No infantry defense techs.** Infantry techs raise attack, piercing and support; this keeps infantry as the cheap line holder, not the best unit ([03](03-land-combat.md#balance-targets)).
- **Armor works from the first tech** ([03](03-land-combat.md)). Later armor techs add reliability and specialization, not basic viability.

## Branches
33 techs in 5 branches. A player researching nonstop with 3 slots finishes roughly 20 to 25 in a 75-minute match (guess), so a full tree is not possible and branch choice matters.

### Infantry and support
| Tech | Year | Needs | Effect |
|---|---|---|---|
| Infantry Kit I | 1936 | - | Starting infantry equipment (known by all) |
| Anti-Tank Guns I | 1936 | - | Unlocks AT brigades |
| Support Weapons | 1938 | Infantry Kit I | Infantry soft attack +15% |
| Anti-Tank Guns II | 1939 | Anti-Tank Guns I | AT piercing +25% |
| Infantry Kit II | 1940 | Support Weapons | Infantry soft attack +15%; infantry IP cost +10% |
| Specialist Infantry | 1940 | Support Weapons | Unlocks marine and paratrooper brigades (mountain is available from start for non-aligned nations, see [15](15-national-focus.md)) |
| Infantry Kit III | 1943 | Infantry Kit II | Infantry soft attack +15%, hard attack +10% |

### Armor and motor
| Tech | Year | Needs | Effect |
|---|---|---|---|
| Light Armor | 1936 | - | Unlocks armor brigades (known by all majors) |
| Motor Transport | 1936 | - | Unlocks motorized brigades (known by all) |
| Field Maintenance | 1938 | Light Armor | Armor reliability +15% (fewer breakdowns on long moves) |
| Medium Armor | 1939 | Light Armor | Armor generation 2: armor and hard attack +30% |
| Fuel-Efficient Engines | 1939 | Motor Transport | Motorized and armor use 20% less fuel; Low Fuel status penalty halved for them |
| Mechanized Carriers | 1940 | Motor Transport | Unlocks mechanized brigades |
| Heavy Armor | 1942 | Medium Armor | Unlocks heavy armor brigade: slow, very high armor |
| Tank Hunters | 1942 | Medium Armor | Unlocks a self-propelled AT variant |

### Industry and logistics
| Tech | Year | Needs | Effect |
|---|---|---|---|
| Production Methods | 1936 | - | Production efficiency cap +10% |
| Rail Engineering | 1937 | - | Rails build and repair 50% faster |
| Machine Tools | 1939 | Production Methods | +10% IP per factory |
| Synthetic Fuel Chemistry | 1940 | Production Methods | Any nation may build synthetic fuel plants (one free plant comes from the shared focus Coal-to-Oil Plant) |
| Dispersed Industry | 1941 | Machine Tools | Strategic bombing damage to factories -30% |
| Flow Production | 1943 | Machine Tools | +10% IP per factory |

### Naval
| Tech | Year | Needs | Effect |
|---|---|---|---|
| Fleet Base | 1936 | - | Destroyers, cruisers, battleships and submarines available (known by all) |
| Landing Craft | 1937 | Fleet Base | Invasion size 4 → 6 divisions ([04](04-navy.md#invasion-flow-one-order)) |
| Naval Radar | 1939 | Fleet Base | Ships spot 25% better, so they count more toward supremacy |
| Carrier Operations | 1939 | Fleet Base | Unlocks carriers |
| Amphibious Assault Tactics | 1941 | Landing Craft | Invasion size 6 → 10; preparation -25% |
| Anti-Submarine Warfare | 1941 | Naval Radar | Convoy Escort fleets sink submarines 50% more often |

### Air
| Tech | Year | Needs | Effect |
|---|---|---|---|
| Air Wing Base | 1936 | - | Fighters and tactical bombers available (known by all) |
| Air Defense Radar | 1938 | Air Wing Base | +20% air superiority in your own air regions |
| Close Air Support | 1939 | Air Wing Base | Unlocks the dive bomber; Ground Support +20% |
| Heavy Bombers | 1941 | Air Defense Radar | Unlocks strategic bombers |
| Fighter Generation II | 1942 | Air Defense Radar | Fighter attack and speed +25% |

## What stays in [07](07-research.md)
Land, naval and air doctrines (one choice each) stay as written in 07. Doctrines are picked, not researched.

## Open questions
- Should there be a late tier (1944 to 1945: jets, assault rifles, rockets) for long Custom games? Grand Campaign matches may not reach it.
- Does the year gate use the in-game date? That depends on fixing the game clock note in [15](15-national-focus.md#timing).
