# Land simulation (Phase 2)

Server-only, pure Luau in `src/server/Sim/`. One `World.step` is one in-game hour. It does not use
Roblox APIs, so it runs headless in Lune for tests and balance reports.

| Module | Job | Issue |
|---|---|---|
| `Divisions` | Division stats from a template of up to 5 brigades | #23 |
| `Pathing` | Hours to move between provinces (distance, speed, terrain, infrastructure, rivers) and cheapest paths | #24 |
| `Combat` | One hour of one battle | #25 |
| `Supply` | Supplied / strained / cut per province, from hubs over controlled land | #26 |
| `World` | Orders, battles, retreat, movement, capture, overrun, recovery, encirclement, capitulation | #24 to #27 |
| `SimpleAI` | Stand-in army AI: attack the weakest neighbor, otherwise move to the front | #28, until #30 |

Unit stats and rules are era data: `data/ww2/Units.luau` and `data/ww2/Rules.luau`.

## Each hour
1. Divisions whose next path step is a defended enemy province attack it. All attackers of one province form one battle.
2. `Combat.resolveHour`: each side's most organized divisions fill the terrain's combat width; both sides fire at once. Attacks covered by the target's Defense (or Breakthrough, for attackers) hit 10% of the time, the rest 40%. Hits cost strength and organization. Armor that beats the enemy's piercing halves damage taken and adds 25% damage. Terrain, rivers and strained supply lower attacks.
3. Broken defenders retreat to a neighboring province their nation holds, or die if none exists or they are cut off. Broken attackers stop.
4. Others move. Entering an undefended enemy province captures it (controller changes; owner does not). Fast units (speed 1.5 and up) destroy broken or retreating enemies they catch (overrun).
5. Units out of battle recover organization and, in supply, strength. Cut-off units lose 5% organization per hour.
6. A nation whose enemies hold 80% of its starting victory points capitulates.

The combat uses expected values, not dice, so results are repeatable. Randomness can be added later.

## Balance report
`lune run tests/balance.luau` (also run in CI) prints duels at equal cost, march times, the
design's balance targets, and a 30-day AI war on the test theater. All numbers are starting guesses.

## Open points
- **Time scale.** `docs/design/01-overview-and-eras.md` says 1 real second is about 1 in-game hour, and also that a 1939 to 1945 match lasts 60 to 90 minutes. Those cannot both hold (6 years is about 52,000 hours). The simulation counts in-game hours; how many run per real second is a design decision.
- **Motorized at equal cost.** The target "motorized beats infantry in open terrain at equal cost" is not met: a motorized brigade costs twice an infantry brigade, so infantry fields twice the divisions and rotates fresh ones into the line. Options: cheaper motorized, much stronger motorized, or judging by manpower instead of IP.
- Not wired into the match server yet, so the map prototype in PR #21 is unchanged. Unit replication and counters are #29, fronts and arrows are #30.
