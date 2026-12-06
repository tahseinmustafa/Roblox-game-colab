# Playable test build

**Download:** [ww2-test-build.zip](ww2-test-build.zip), then click **Download raw file** (the download button at the top right of the file view). Built from commit 9739272 (PR #36). Code changes after that commit are not in this file until it is rebuilt.

## How to play
1. Download the zip above. Right-click it > **Extract All**, and you get `ww2-test-build.rbxlx`.
2. Open **Roblox Studio** > **File > Open from File** > pick the file. It is about 28 MB, so the first open takes a moment.
3. Press **Play** (F5) and give the world map up to 20 seconds to load.
4. **Pick a nation** on the "Choose your nation" panel. The AI plays every nation nobody picks.
5. You start as your avatar at your capital on 1 September 1939. Walk with **WASD** and look around with right-drag.
6. **Scroll out** (or press **V**) for the map view. Drag to pan, scroll to zoom, then scroll all the way in (or press V) to walk again.
7. **Command your army:** click one of your division counters, then click a province to move there. Shift+click selects several; **Hold front** + enemy land makes a front line; **Attack** + an enemy province makes an attack arrow. Until your first order, the AI commands your army for you.
8. **F** opens your national focus tree. **F3** shows FPS.
9. You win with the most victory points (list at the top left). There is no fixed match length, and the game runs at one fixed speed.

**Two players:** in Studio, go to the **Test** tab > **Clients and Servers**, set players to 2, then **Start**.

**If the map stays grey:** publish the place once to a private place (**File > Publish to Roblox**). Then go to **Home > Game Settings > Security**, turn on **Allow Mesh / Image APIs**, save, and press Play again.

Full playtest steps and what to report: [TESTING.md](https://github.com/tahseinmustafa/Roblox-game-colab/blob/claude/project-thread-nnz75g/TESTING.md). Post results on issue #32.

## Rebuilding (developers)
`rojo build default.project.json -o ww2-test-build.rbxlx`, zip it as `builds/ww2-test-build.zip`, and update the commit above. CI also uploads a fresh build on every run (Actions > the run > Artifacts > `ww2-test-build`).
