# 14. Roadmap for two developers

Assumes two part-time developers at about 15 hours per week each (guess). Each phase ends on a gate: do not start the next until the gate passes. Phases map to GitHub milestones.

| Phase | Duration (guess) | Scope | Gate |
|---|---|---|---|
| 0. Setup | 1 to 2 weeks | Repo, Rojo, Team Create, map data pipeline, coding conventions | Both devs can sync code and run a test place |
| 1. Map prototype | 3 to 5 weeks | Render 100-province test map, province selection, ownership colors, zoom | 60 FPS on a mid-range phone with the test map |
| 2. Land core | 6 to 8 weeks | Divisions, movement, combat, fronts and arrows, supply-lite, encirclement | A 1v1 land war is fun in playtests |
| 3. Economy and research | 4 to 6 weeks | IP, manpower, fuel status, production lines, 3 research branches, doctrines | A full 2-player match runs start to finish |
| 4. Navy and air | 6 to 8 weeks | Fleets, supremacy, invasion planner, air regions and missions | Invasion flow understood by new players without explanation |
| 5. Multiplayer and lobby | 4 to 6 weeks | Lobby place, matchmaking, 8 to 16 player servers, AI for empty nations, reconnect | 12-player match runs with no desync |
| 6. Content and polish | 6 to 10 weeks | Full Europe map, nations, generals, focus trees, tutorial, art, voice lines | Closed beta with 30 to 50 testers |
| 7. Launch (WW2) | 2 weeks | Cosmetic shop, analytics, bug fixing | Public release |
| 8. Era updates | Ongoing | Modern era pack, then WW1, Pacific theater, ranked Blitz | Per update |

Total to launch: roughly 8 to 12 months at that pace. This is an estimate, not a commitment.

## Suggested split
- **Developer A, simulation:** combat, supply, production, AI, networking.
- **Developer B, client:** map rendering, UI, art pipeline, audio, lobby.
- **Both:** weekly design review, playtest every second week.

> **Open question:** who takes A and who takes B.

## Phase 0 and 1 tasks
Tracked as GitHub issues under the milestones "Phase 0: Setup" and "Phase 1: Map prototype".
