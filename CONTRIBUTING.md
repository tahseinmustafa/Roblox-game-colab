# Contributing

Short rules so two developers can work in parallel without stepping on each other. Change them by PR.

## Setup
1. Install [Rokit](https://github.com/rojo-rbx/rokit), then run `rokit install` in the repo root. It installs the pinned Rojo, Wally, StyLua, Selene, Lune and luau-lsp from `rokit.toml`.
2. Install the Rojo plugin in Studio, run `rojo serve`, and connect.
3. Map tools need Python 3.10+: `pip install -r tools/mapgen/requirements.txt`.

## Before you open a PR
```sh
stylua src data tests          # format
selene src data                # lint
lune run tests/run.luau        # Luau unit tests
python -m unittest discover -s tools/mapgen   # map pipeline tests
```
CI runs the same checks plus a strict type check with luau-lsp and a Rojo build.

## Code rules
- **`--!strict` at the top of every Luau file** except generated data (`--!nocheck`).
- **The server decides, clients ask.** Clients send intents through `src/shared/Net/Remotes.luau`. The server validates type, ownership, cost, cooldown and rate before acting. A client never writes game state.
- **Simulation is pure data.** Provinces, units and fleets are tables keyed by integer id. Simulation modules avoid Roblox APIs where they can, so `tests/` can run them in Lune.
- **Era-agnostic engine.** Nothing in `src/` names a WW2 country, unit or date. Those live in `data/<era>/` (see `src/shared/Schema.luau`).
- **One module, one job.** Return a table of functions; put types next to the code that owns them and export them.
- **Names:** `PascalCase` for modules and types, `camelCase` for functions and locals, `UPPER_SNAKE` for constants.
- **Tunable numbers go in `src/shared/Config.luau`** or in era data, not inline.

## Layout
| Path | What |
|---|---|
| `src/shared` | Code both sides use (ReplicatedStorage.Shared) |
| `src/server` | Server only (ServerScriptService.Server) |
| `src/client` | Client only (StarterPlayerScripts.Client) |
| `data/<era>/` | Era packs: scenarios, nations, generated maps (ReplicatedStorage.Data) |
| `mapsrc/<era>/<map>/` | Map sources: province PNG and CSV. Edit these, not the generated Luau |
| `tools/mapgen/` | Map pipeline (PNG and CSV to Luau) |
| `tests/` | Lune unit tests (`tests/specs/*.luau`) |

## Map data
Edit the files in `mapsrc/<era>/<map>/`, then regenerate:
```sh
python tools/mapgen/mapgen.py mapsrc/ww2/test data/ww2/test --preview preview.png
```
Never hand-edit `Map.luau` or `Nations.luau`. CI fails if they are out of date with their source.

## Branches, commits, PRs
- Branch from `main`: `feature/<short-name>`, `fix/<short-name>`.
- Small PRs that close one issue where possible. Put `Closes #N` in the description.
- Commit messages: imperative and short (`Add province info panel`), details in the body.
- The other developer reviews. Merge with squash once CI is green.
