# 01. Overview and eras

## Vision
A 30 to 90 minute multiplayer WW2 grand-strategy match on Roblox that feels like Hearts of Iron IV (gritty map, fronts, rails, doctrine) but can be learned in one match.

Pillars are listed in the [design README](README.md#pillars).

## What we fix compared with existing Roblox WW2 games
Based on the team's experience with Countryball Conquest WW2 (description from Tahsien, not independently verified).

| Gripe | This design |
|---|---|
| Naval invasions ignore sea control and need micro | Invasions require a supremacy threshold in the sea zone and run as a one-click planned operation ([04](04-navy.md)) |
| Useful generals are 3-star and bought | Generals are free, assigned per army, and level up through combat; traits are unlocked by play ([06](06-generals.md)) |
| Infantry too strong, motorized weak | Infantry is the cheap defensive backbone; motorized gets real attack plus speed; overrun and breakthrough reward mobile units ([03](03-land-combat.md)) |
| Tanks need mass and max research | A single armor brigade attached to a division is effective from tech level 1; research adds reliability and specialization, not basic viability ([03](03-land-combat.md)) |

## Core loop
The match runs on a game clock (pausable by vote). At normal speed 1 in-game day takes about 3 real seconds (guess), so one year takes about 18 minutes and 1939 to 1945 about 2 hours. The host can set 0.5x to 3x.

**There is no fixed match length** (decided 2026-11-26, Tahsien). A match lasts as long as the players take and is won on victory points (see End below). The calendar still matters: research year gates use the in-game date ([17](17-research-tree.md)). A "Blitz" mode starts in 1941 on a smaller theater, so it ends sooner under the same rules.

> **Open question:** combat in [03](03-land-combat.md#combat-model-simplified-hoi4) resolves one round per in-game hour. At this clock that is 8 rounds per real second, so the server may need to resolve several hours per round ([13](13-tech-architecture.md)).

Moment-to-moment loop:
1. Read the map: fronts, supply, enemy intel.
2. Decide: where to push, what to build, what to research.
3. Commit: draw a front line, an offensive arrow, or a naval/air mission.
4. Watch it play out; react to breakthroughs and encirclements.

## Match phases
- **Setup (2 min):** pick nation and party (default: the historical one). The party sets the national focus tree ([15](15-national-focus.md)).
- **Buildup (until war):** factories, research, early army. Short for majors, so nobody idles.
- **War:** fronts form, alliances fight.
- **End (decided 2026-11-26, Tahsien):** no end date. Each nation scores the victory points (VP) of cities it owns and of its puppets at 100%, plus VP held by its faction allies at a partial share (about 50%, tunable). The match ends when one nation reaches the win threshold (guess: a score of 50% of all VP on the map), when all enemy majors capitulate, or when the host or a majority vote ends it. The highest score wins.

**Capitulation** uses a surrender meter driven by the % of victory-point cities held by the enemy, as in HoI4 but shown as one clear bar. A capitulated player can keep playing as a government-in-exile (controls remaining overseas units) or switch to an AI-free puppet slot, so friends are not out of the match.

## Era scope and release order
**Decided (2026-11-26, Tahsien):** launch with WW2. Modern and WW1 stay planned as later updates.

The plan: launch with WW2 only, build the engine era-agnostic, then add Modern and WW1 as later updates. Shipping all three at once roughly triples content work (units, tech trees, maps, balance) for two developers and delays the first playable release.

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| WW2 first, others later | Matches the HoI4 feel (fronts, rails, naval invasions); one balance pass | MD assets (modern) not usable at launch | Chosen |
| Modern first | Can use MD-permitted assets early | Needs missiles, drones, nukes, air-dominant combat; further from the HoI4 experience | Second update |
| All three at once | Big launch pitch | 3x content and balancing; high risk of never shipping | Avoid |

**Order after launch (suggestion):** WW2 (launch), then Modern (uses the MD assets, adds new mechanics), then WW1 (cheapest to add: trenches, slow fronts, few planes and tanks). WW1 could also come second for a quick content update.

> **Open question:** WW1 or Modern as the second era?

**Keeping the engine era-agnostic:** units, techs, nations, maps and start dates live in data files per era ("era packs"). The simulation reads stats and rules from data, so adding an era is mostly content, not new code. Rules that differ (trench warfare, missiles) are planned as optional modules.

## Name ideas
> **Open question:** final name. Working name is "Roblox Game".

Because more eras are planned, these candidates avoid a fixed year. None has been checked for availability on Roblox, Steam or as a trademark; search each before choosing.

| Name | Why it fits |
|---|---|
| Iron Fronts | Fronts are the core mechanic; works for any era |
| Steel and Rail | Points to the rails and logistics look |
| War Room | The lobby theme and the commander's point of view |
| Grand Front | Grand strategy plus front lines |
| Lines of Command | Fronts plus generals |
| Ages of Iron | Signals multiple eras |

## Assumptions
- Target platform includes mobile, so touch controls are required.
- Europe-only map at launch; Pacific later.
- Balance numbers in these docs are starting guesses for playtesting.
