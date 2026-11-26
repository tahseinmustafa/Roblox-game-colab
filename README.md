# Roblox-game-colab (working title)

A grand strategy game for Roblox inspired by Hearts of Iron IV: a gritty map with fronts, divisions, railways and naval control, without HOI4's learning curve.

## Team
- @tahseinmustafa
- @D2007jr

## Where things go
| Path | Purpose |
|---|---|
| `docs/design/` | Game design doc: the agreed plan |
| `docs/ideas/` | One file per idea; copy `_template.md` |
| `src/server`, `src/client`, `src/shared` | Luau code, synced into Roblox Studio with Rojo |
| `assets/` | Models, audio. Large binaries are git-ignored; see `assets/README.md` |
| Issues | Ideas, bugs, tasks (templates provided) |

## Setup (code)
1. Install [Rojo](https://rojo.space) (VS Code extension + Studio plugin).
2. `rojo serve` in the repo root, then connect from the Studio plugin.
3. Code in `src/server` goes to `ServerScriptService`, `src/client` to `StarterPlayerScripts`, `src/shared` to `ReplicatedStorage.Shared`.

## Workflow
- Open an issue for an idea or task before starting larger work.
- Work on a branch, open a pull request, the other person reviews.
