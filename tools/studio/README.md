# Studio scripts

Scripts to paste into Roblox Studio's Command Bar (View > Command Bar). They change the open place only.

| Script | What it does |
|---|---|
| `import_infantry.luau` | Inserts the free WW2 soldier rigs from the Creator Store, strips all scripts, and saves static `Full` and `Lite` copies to `ReplicatedStorage.UnitArt.Infantry`. Catalog and rules are at the top of the file. |

If an asset prints `FAILED`, insert it by ID from the Toolbox (Creator Store search accepts the ID), delete its scripts, and put it in the same folder.

Battle miniatures (`src/client/MapView/UnitModels.luau` on the map branch) are still built from plain parts. They can switch to the `Lite` models once these are checked in Studio.
