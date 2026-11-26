# 13. Technical architecture on Roblox

The server is the only source of truth. Clients send intents ("draw front", "build tank") and render state; they never decide outcomes.

## Simulation
- Fixed tick on the server (e.g. 5 ticks per second at normal speed; 1 tick = 1 in-game hour scaled by speed).
- Pure Luau data, no physics: provinces, units and fleets as tables keyed by integer ID. Combat, supply and production are separate systems run each tick.
- Supply is a graph search from hubs, recomputed only when ownership or rails change, not every tick.
- Use `--!strict` type checking and keep simulation code in ModuleScripts that can be unit-tested outside Studio.

## Networking
- RemoteEvents for intents, validated on the server (ownership, cost, cooldown, rate limit).
- State sent as deltas per tick, batched into one remote call, packed with the `buffer` type to save bandwidth.
- Clients only receive detailed data for what they can see (fog of war), which also limits cheating.

## Rendering
- Map as a flat textured plane. Province fill by per-province meshes, or by painting a province-ID texture (EditableImage, if its limits fit). **Prototype both early: this is the biggest technical risk.**
- Unit counters as BillboardGuis or SurfaceGuis with pooling; 3D models only at close zoom.
- Trains, planes, ships: client-side visual tweens driven by server state, never physics.

## Data and places
- Lobby place and Match place, connected by TeleportService and reserved servers.
- DataStoreService for profiles (cosmetics, XP, ranked rating). Match state is in memory only.
- MemoryStoreService for the match browser.

## Era packs
Units, techs, nations, maps and start dates live in data files per era under `data/<era>/`. The simulation reads stats and rules from data ([01](01-overview-and-eras.md#era-scope-and-release-order)).

## Tooling for two developers
- Rojo to sync code from files to Studio, so all code lives in Git.
- Wally for packages, StyLua for formatting, Selene for linting.
- Map data (provinces, adjacencies, terrain) authored as JSON or Luau tables generated from a map image by a small script (Python or Lua), so the map can be edited outside Studio.
- Studio-side assets (models, UI) kept in a shared Team Create place; export key models to the repo as `.rbxm` files.
