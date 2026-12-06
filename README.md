# Roblox-game-colab (working title)

A grand strategy game for Roblox inspired by Hearts of Iron IV: a gritty map with fronts, divisions, railways and naval control, without HOI4's learning curve.

## Team
- @tahseinmustafa
- @D2007jr

## Where things go
| Path | Purpose |
|---|---|
| `docs/design/` | Game design doc: the agreed plan |
| `docs/tech/` | How the code works ([map prototype](docs/tech/map-prototype.md), [land sim](docs/tech/land-sim.md)) |
| `docs/ideas/` | One file per idea; copy `_template.md` |
| `src/server`, `src/client`, `src/shared` | Luau code, synced into Roblox Studio with Rojo |
| `data/<era>/` | Era packs (scenarios, nations, generated map data) |
| `mapsrc/<era>/<map>/` | Map sources (province PNG and CSV) for `tools/mapgen` |
| `tests/` | Luau unit tests, run with Lune |
| `assets/` | Models, audio. Large binaries are git-ignored; see `assets/README.md` |
| Issues | Ideas, bugs, tasks (templates provided) |

## Testing
**Play the test build:** download [builds/ww2-test-build.zip](builds/ww2-test-build.zip), extract it, open `ww2-test-build.rbxlx` in Roblox Studio and press Play. How to play: [builds/README.md](builds/README.md). It is a normal 1939 match: pick a nation, the AI plays the rest.

**Playtesting in Studio:** follow [TESTING.md](TESTING.md) and tick the boxes in the open `needs-testing` issue ([#32](https://github.com/tahseinmustafa/Roblox-game-colab/issues/32)).

## Setup (code)
1. Install [Rokit](https://github.com/rojo-rbx/rokit), then run `rokit install` in the repo root. This installs the pinned Rojo, Wally, StyLua, Selene, Lune and luau-lsp.
2. Install the Rojo Studio plugin (`rojo plugin install`), run `rojo serve`, and connect from Studio.
3. Code in `src/server` goes to `ServerScriptService.Server`, `src/client` to `StarterPlayerScripts.Client`, `src/shared` to `ReplicatedStorage.Shared`, `data` to `ReplicatedStorage.Data`.
4. Checks: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Workflow
- Open an issue for an idea or task before starting larger work.
- Work on a branch, open a pull request, the other person reviews.
