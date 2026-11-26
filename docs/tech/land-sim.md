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

## Clock and match end
- `Config.Clock.HoursPerSecond = 8`: about 3 real seconds per in-game day, so 1939 to 1945 takes about 2 hours (docs/design/01, PR #19). The server runs that many `World.step` calls per second. The balance report measures the cost: about 1.5 ms of server time per real second on the test theater with about 50 divisions (measured in Lune, not on Roblox servers), so one combat round per in-game hour looks affordable.
- No end date. `World.score` counts the VP a nation holds, its puppets' VP in full and its allies' VP at `allyScoreShare` (0.5). `World.matchResult` ends the match at `winScoreShare` (50%) of all VP, or when every enemy major has capitulated. "Holds" means controls, so captures count during the war.

## Tuning notes
- **Motorized** was too weak at equal cost (infantry fields twice the divisions per IP and rotates fresh ones in). Its soft attack is now 16 per brigade, so it holds against infantry at equal cost and attacks at least as well as infantry does. It keeps its 2x speed. Tunable in `data/ww2/Units.luau`.
- At current numbers, Defense and Breakthrough above about 50 rarely matter: incoming attacks are usually below them, so every attack hits at the low rate. Attack, organization and the number of divisions decide most fights. Worth revisiting once tech and doctrines add attack.

## In the match server (#29)
- `init.server.luau` builds the World at start: wars from `Config.Match.StartWars` (until diplomacy exists), one division per two land provinces from the era's `startingArmy`, capital and border provinces first (`Sim/Setup.luau`). The clock runs only while a player is connected and stops when `World.matchResult` returns a winner.
- Seats: each joining player takes the first free major nation (then minors) and gets a `Nation` attribute; leaving frees it. `SimpleAI` runs every unseated nation every 6 in-game hours.
- Replication: `Sim/UnitReplicator.luau` sends a full snapshot to each client after `ClientReady`, then one batched delta per server tick holding only divisions whose wire state changed, plus removed ids. Records are 16 bytes (`Shared/Net/UnitCodec.luau`); strength, organization and progress are sent as bytes, so tiny changes are not re-sent.
- Orders: the client fires `OrderMove(ids, province)`; `Sim/Orders.luau` drops wrong types, other nations' divisions, duplicates, sea or unknown targets and lists over 64. Target 0 (or the division's own province) means hold. Rate limited to one intent per 0.15 s per player.
- Client: `UnitClient` mirrors divisions; `MapView/UnitCounters` draws NATO-style counters (symbol per template, count, strength and organization bars, red pulsing border in battle, faded when retreating) in screen space over the map, so they work with both renderers. Divisions of one nation and template in one province moving the same way share a counter. `ArmyControl`: tap a counter to select it (Shift adds), tap a province to move, or drag a counter onto a province; Escape or tapping the selection again clears it. Selected divisions show a line to their target.
- Headless test: `tests/specs/units.luau` runs 5 AI days with two mirrored clients (one joining on day 2) and checks both match the server exactly.

## Not done yet
- Needs a Studio check: counter placement over both renderers, tap and drag on touch, and two clients side by side (#29's "done when").
- Fronts and offensive arrows are #30.
