# 09. Multiplayer, lobbies and diplomacy

- **Server size:** 8 to 16 players per match (guess; set by server performance tests). Unclaimed nations run on a simple AI that holds fronts and builds from a preset list.
- **Lobby place:** a separate Roblox place with a war-room hub, match browser and nation picker. Matches run in reserved servers created via TeleportService ([13](13-tech-architecture.md#data-and-places)).
- **Modes:** Grand Campaign (1939, Europe), Blitz (1941, 30 min), Custom (host sets start year, AI, house rules).
- **Factions:** Allies, Axis, Comintern, plus the option to form a custom faction. Joining needs the leader's approval.
- **Diplomacy (light):** justify war goal (timer), guarantee independence, non-aggression pact, military access, lend-lease, peace offer. No complex peace conference at launch; winners pick provinces in turn order by contribution score.
- **Game speed:** one fixed speed for every match. No pausing, no speed changes and no pause votes in live matches: with 20 or more players on a server, any time control is unfair to someone. Disconnects are handled by the AI taking over the nation.
- **Studio testing:** Pause and Speed buttons exist only in Studio (`Config.Dev.ClockControls`); live servers ignore them.
- **Reconnect:** a player who drops keeps their nation under AI for 5 minutes and rejoins in place.
- **Ranked (later):** Elo on Blitz mode only, where matches are short and fair.

> **Open question:** max players per server: 8, 12 or 16?
