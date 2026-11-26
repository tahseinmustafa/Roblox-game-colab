# 09. Multiplayer, lobbies and diplomacy

- **Server size:** 8 to 16 players per match (guess; set by server performance tests). Every nation no player picks is played by the AI ([18](18-ai.md)).
- **Lobby place:** a separate Roblox place with a war-room hub, match browser and nation picker. Matches run in reserved servers created via TeleportService ([13](13-tech-architecture.md#data-and-places)).
- **Modes:** Grand Campaign (1939, Europe, open-ended, won on victory points), Blitz (1941, smaller theater, same win rules), Custom (host sets start year, speed, AI, house rules).
- **Factions:** Allies, Axis, Comintern, plus the option to form a custom faction. Joining needs the leader's approval.
- **Diplomacy (light):** justify war goal (timer), guarantee independence, non-aggression pact, military access, lend-lease, peace offer. No complex peace conference at launch; winners pick provinces in turn order by contribution score.
- **Game speed:** host-controlled, with a pause vote (majority, max 2 minutes, limited per player).
- **Reconnect:** a player who drops keeps their nation under AI for 5 minutes and rejoins in place. After that the AI keeps playing it and any player may take it over ([18](18-ai.md)).
- **Ranked (later):** Elo on Blitz mode only, where matches are short and fair.

> **Open question:** max players per server: 8, 12 or 16?
