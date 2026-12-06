# Playtesting guide

How to load the game, what to try, and what to report. Detailed checklists for single features are in the appendices at the end.

## 1. Open the test build (no setup needed)

The test build is one Roblox place file, `ww2-test-build.rbxlx`. It is a normal match: you pick a nation, you start as your avatar at your capital on the 1939 world map, the AI plays every other nation, and the game runs at the fixed match speed. Nothing scripted runs, and there are no debug buttons.

1. **Get the file**, any one of these:
   - From GitHub: open [builds/ww2-test-build.zip](builds/ww2-test-build.zip) in the repo, click **Download raw file**, then right-click the zip > **Extract All**. Controls and how to play: [builds/README.md](builds/README.md).
   - From the project files (`builds/ww2-test-build.rbxlx`), or from `Documents\WordBearers\builds\` on the owner's PC.
   - The newest CI build: open the repo's **Actions** tab, click the latest green **CI** run for the branch, scroll to **Artifacts**, download `ww2-test-build` and unzip it.
   - Build it yourself (needs the setup in Appendix A): `rojo build default.project.json -o ww2-test-build.rbxlx`.
2. **Open it**: double-click the file, or in Roblox Studio use **File > Open from File** and pick it. It is about 28 MB, so the first open takes a little while.
3. **Press Play** (F5). Give it up to 20 seconds the first time while the world map loads.
4. **If the map stays grey, or Output shows `[map] could not create a map tile image` or `CreateMeshPartAsync failed`**: the place needs mesh and image APIs. Publish it once to a private place (**File > Publish to Roblox**, a new private place or your existing test place), then **Home > Game Settings > Security**, turn on **Allow Mesh / Image APIs** (and **Enable Studio Access to API Services**, which saved settings use), save, and press Play again.

The build does not include the AI rifleman model (it was imported by hand into the published test place). Without it, infantry shows as the built-in low-poly soldiers; that is expected.

## 2. What to try (about 20 minutes)

| # | Try this | You should see |
|---|---|---|
| 1 | Press Play | A "Choose your nation" panel over the world map: major powers first (Germany, UK, France, Poland, Japan, China, Soviet Union, Italy, USA), every other nation below |
| 2 | Pick a nation | The panel closes and you stand as your avatar at your capital. The date (top left, from 1 Sep 1939) moves about one day every 3 seconds. The bottom hint says the AI commands your army until your first order |
| 3 | Walk around with WASD, right-drag to look | Units near you show as small soldiers, trucks and tanks; towns, woods, rails and roads around you |
| 4 | Scroll out (or press V / **Map view**) | The camera switches to the map view; keep scrolling out for the whole of Europe and the world. Scroll all the way in (or V) to get back to your avatar |
| 5 | Click a province | An outline and an info panel (name, owner, terrain, victory points) |
| 6 | Click one of your division counters, then a province next to it | The division moves there. From then on the AI stops commanding your army |
| 7 | Select several counters (Shift+click), press **Hold front**, click enemy land; then **Attack** and an enemy province a few provinces deep | A red front line along the border and an amber attack arrow; your divisions spread along the line and attack along the arrow |
| 8 | Press **F** (Focus) | Your nation's focus tree. Start one; the top line counts down |
| 9 | Watch the **Victory points** list (top left) for a few minutes | Scores change as land changes hands. The match has no fixed length: it ends when a nation reaches the "Win at" score, or when every war is over |
| 10 | Two players: **Test** tab > **Clients and Servers** > 2 players > **Start** | Each window gets the nation picker; a nation the other window picked shows "Taken" and can't be picked. Both windows show the same date, units and moves |
| 11 | Look for missing things | There are no Pause or Speed buttons and nothing changes owner by itself: live matches run at one fixed speed |

## 3. What to report

Post one comment on [issue #32](https://github.com/tahseinmustafa/Roblox-game-colab/issues/32) (or send it to the owner) with:

- Which number from the table above failed, and what you saw instead.
- Any **red lines from the Output window** (View > Output), copied as text.
- Screenshots or a short clip of anything that looks wrong.
- Roughly how smooth it felt: press **F3** (or **Stats**) and note the FPS when standing still and when panning.
- Your device (PC specs, or phone model if you tried a phone) and which nation you picked.
- Anything confusing, boring, or fun. First impressions are useful too.

Copy-paste template:

```
Build: <file name or commit>   Tester: <name>   Device: <PC/phone>   Nation: <picked>
Failed: <numbers from section 2, with what you saw>
FPS: <still> / <panning>
Output errors: <paste red lines>
Notes: <anything else>
```

## Appendix A: developer setup and live sync

Use this to change code while Studio is open. Everything below runs from the branch of the open pull request until it is merged, then from `main`.

### A1. One-time setup (about 10 minutes)

1. **Get the code.** Clone the repo, or in GitHub Desktop: File > Clone repository > `Roblox-game-colab`. Switch to the branch `claude/project-thread-nnz75g` (the playable test build; it contains everything from PR #21). After those PRs are merged, use `main`.
2. **Install Rokit** (it installs the exact tool versions the project uses). From the [Rokit README](https://github.com/rojo-rbx/rokit#installation):
   - Windows, in PowerShell: `Invoke-RestMethod https://raw.githubusercontent.com/rojo-rbx/rokit/main/scripts/install.ps1 | Invoke-Expression`
   - macOS or Linux, in a terminal: `curl -sSf https://raw.githubusercontent.com/rojo-rbx/rokit/main/scripts/install.sh | bash`
   - Close and reopen the terminal afterwards.
3. **Install the project tools.** In a terminal inside the repo folder: `rokit install`. If it asks to trust tools, answer yes. If it stops with "has not been marked as trusted", trust every tool once and run `rokit install` again: `rokit trust rojo-rbx/rojo`, `rokit trust UpliftGames/wally`, `rokit trust JohnnyMorganz/StyLua`, `rokit trust Kampfkarren/selene`, `rokit trust lune-org/lune`, `rokit trust JohnnyMorganz/luau-lsp`.
4. **Install the Rojo plugin for Studio:** run `rojo plugin install` (or get "Rojo" from the Creator Store inside Studio). Restart Studio if it was open.

### A2. Live-sync the code into Studio (every session)

1. In a terminal inside the repo folder run `rojo serve`. Leave it running. It prints that it is listening on port 34872.
2. Open Roblox Studio and create a new **Baseplate** place. Delete the `Baseplate` part in the Explorer.
3. Open the **Plugins** tab, click **Rojo**, then **Connect**. The Explorer now shows `ServerScriptService > Server`, `StarterPlayer > StarterPlayerScripts > Client`, `ReplicatedStorage > Shared` and `ReplicatedStorage > Data`.
4. Code changes on disk sync into Studio automatically while connected. After pulling new commits, just press Play again.

If Connect fails, check that `rojo serve` is still running and that the address in the plugin is `localhost` and port `34872`.

**Published places** (needed for saved settings, I9): in Game Settings > Security turn on **Allow Mesh / Image APIs** as well as **Enable Studio Access to API Services**. Without the first, the map images can't be written; the game warns `[map] EditableImage not writable` and falls back to the meshes renderer (slow on the world map).

### A3. Running tests in Studio

- **Solo:** press **Play** (F5). Pick a nation; the clock is already running.
- **Two players (needed for the multiplayer checks):** open the **Test** tab, in the **Clients and Servers** section set players to **2**, click **Start**. Studio opens a server window and two client windows. Click **Cleanup** (same section) to stop all of them.
- **Phone screen:** in the **Test** tab click **Device** and pick a phone. Mouse clicks then act as touches.
- **Output window:** View > Output. Lines starting `[server]` or `[client]` come from our code. Copy any red error lines into your report.

Controls: drag to pan, mouse wheel or pinch to zoom (Q/E also zoom, WASD pans). F3 or **Stats** shows FPS. F2 or **Renderer** (dev tools only) switches the map renderer. **Pause** and **Speed** (only with `Config.Dev.Enabled = true`) control the game clock. **X**, Backspace or the **Clear** button clears a unit selection (Escape opens the Roblox menu, so it is not used).

## Appendix B: detailed regression checks

For the tester Claude and for digging into one feature. Each check says what to do, what should happen, and what counts as a fail. Write **pass** or **fail** plus a note.

These older checks need extra setup, because a normal build is a plain match:
- **Sections A to G** use the small fictional test map: set `Config.ScenarioId = "test"` in `src/shared/Config.luau`.
- **Checks that use Pause, Speed, Renderer (F2) or Dev: next owner (G)** need `Config.Dev.Enabled = true` (Studio only).
- **Checks that expect "you get a nation automatically"**: either pick one on the nation picker, or set `Config.Match.PickNation = false`.
- If the avatar start gets in the way, set `Config.Ground.StartWalking = false` to start in the map view.

Put every setting back before committing anything.

### A. Map (Phase 1)
| # | Do | Expect | Fail if |
|---|---|---|---|
| A1 | Press Play | A coloured map of four fictional nations fills the screen within a few seconds. Output shows `[client] map renderer image (B)` or `meshes (A)` | Error in Output, black screen, or nothing after 10 s |
| A2 | Press F2 a few times | Map switches between renderer A and B; both look like the same map | One of them is mirrored, rotated, shifted, or has holes |
| A3 | Pan and zoom around, both renderers | Smooth movement; Output prints zoom level changes (strategic, operational, tactical) | Camera gets stuck, jumps, or goes under the map |
| A4 | Click a province | A bright outline around exactly that province and an info panel (name, owner, terrain, victory points) | Outline on a different province, or no panel |
| A5 | Select a land province, press **Dev: next owner** (or G) | It changes colour to the next nation; borders update | No change, or wrong province recolours |
| A6 | Zoom into a border with renderer A | Province triangles have no gaps or slivers | Visible cracks or missing pieces |
| A7 | 2 players: move and click between the client windows for a minute | The map stays visible. If it ever vanishes, it comes back within 2 seconds and Output shows `[client] map renderer ... lost (...)`; copy that line into the report | Map vanishes and stays gone |
| A8 | Renderer B at the lowest graphics quality (1, then 2): pan and zoom in and out, including the default zoomed-out view | The map is drawn at every zoom. Above about 260 studs camera height the camera looks straight down (flat map) | The map disappears (grey) at quality 1 or 2 |

### B. Units (Phase 2, #29)
| # | Do | Expect | Fail if |
|---|---|---|---|
| B1 | Press Play | Top-left shows a date (starts 1 Sep 1939) that advances about 1 day every 3 seconds. The hint at the bottom centre says which nation you play and that the AI commands your army until your first order. Unit counters (coloured boxes with a symbol, two bars, tinted like their country on the map) sit on provinces | No counters, date not moving, or counters not over provinces |
| B2 | Pan and zoom | Counters stay on their provinces | Counters drift away from the map or sit offset by a fixed amount |
| B3 | Wait 1 to 2 minutes | AI nations move units; battles show a red pulsing border on counters; land changes colour when taken | Nothing moves after 2 minutes |
| B4 | Click one of your counters | Yellow outline, message "1 division selected" at the bottom and buttons Move / Hold front / Attack / Add units / Clear above it | Can select another nation's counter, or nothing happens |
| B5 | With it selected, click a province next to it | It moves there (a yellow line shows its route target) | It does not move |
| B6 | Drag one of your counters onto a province and let go | Same as B5 | The map pans instead, or nothing happens |
| B7 | Repeat B4 to B6 in **Device** phone mode (touch) | Same results | Taps do nothing or drag pans the map |
| B8 | **Symbols** button in the top-right toolbar | Counters switch between NATO symbols and text labels (INF, MOT, TANK...). Bars and counts stay the same | Counters disappear or info changes |
| B9 | Narrow the window to about 640 wide (or use a phone device) | Toolbar buttons wrap onto a second row instead of running off the left edge or covering the date; the bottom hint and order buttons do not overlap anything | Buttons cut off or covering the date |

### C. Two players (Phase 2, #29)
Start with 2 players (section 3).
| # | Do | Expect | Fail if |
|---|---|---|---|
| C1 | Look at both client windows | Each plays a different nation (bottom hint). Both show the same counters in the same places and the same date | Different units or positions between windows |
| C2 | Order a unit in client 1 | Client 2 sees it move the same way within a second | Client 2 never sees it, or sees it somewhere else |
| C3 | In client 2, try to select client 1's counters | Nothing happens (you can only order your own) | Client 2 can order client 1's units |

### D. Fronts and arrows (Phase 2, #30)
| # | Do | Expect | Fail if |
|---|---|---|---|
| D1 | Select several of your counters (Shift+click adds; on touch press **Add units** first, then tap counters), press **Hold front**, click enemy land | A red line appears along the border with that enemy; your units spread out along it | No line, or units bunch up in one place |
| D2 | Select units, press **Attack**, click an enemy province a few provinces deep | An amber arrow from your border to that province; units gather near the arrow's start and attack along it | No arrow, or units attack elsewhere |
| D3 | Wait until the target is taken | The arrow disappears and the red front line moves forward | Arrow stays after the target is taken |
| D4 | In 2-player mode, compare windows | Only the player who made the plan sees its line and arrow | The other player sees your plans |
| D5 | Select units, press **Attack**, click your own land, then the sea, then a neutral nation. Then with units selected in Move mode, click the sea | Each time the bottom hint explains why (own land / sea / not at war; "Divisions move over land only" for the move) for a few seconds | Nothing happens and no message |
| D6 | Play solo and do nothing for 2 minutes at 1x | The hint says the AI commands your army; your units move and fight like the AI nations; your nation lasts about as long as the others (starting divisions are now spread inland too, not all on the border; no nation should fall within about 2 in-game weeks). Then give one order: the hint changes and the AI stops moving your units | Your nation collapses in the first days, or the AI keeps moving units after your order |

### F. Scoreboard, speed and winning (#27)
| # | Do | Expect | Fail if |
|---|---|---|---|
| F1 | Press Play | A "Victory points" panel under the date lists the four nations with scores, highest first, yours marked "(you)", and "Win at ... VP" | No panel, or scores stay 0 |
| F2 | Watch while land changes hands | Scores update within a second or two of a capture | Scores never change |
| F3 | Press **Pause**, then **Resume** | The date stops, units stop; Resume starts them again. The panel says "Paused" | Date keeps moving while paused |
| F4 | Press **Speed** a few times | Cycles 0.5x, 1x, 2x, 3x; the date moves faster or slower to match | Speed text changes but the date does not |
| F5 | Leave it running at 3x (a few minutes) | The match ends only when a nation reaches the "Win at" VP, or when every war is over (one war ending while the other goes on does **not** end it). Then a banner says who won | Banner while two nations are still at war |
| F6 | 2 players: press Speed in either client | Both clients show the same speed and date. (Pause and Speed are Studio-only test tools; live PvP matches never show them) | Clients disagree on speed or date |

### G. Ground view: walking on the map (prototype, docs/design/19-ground-view.md)
| # | Do | Expect | Fail if |
|---|---|---|---|
| G1 | Press **Walk (V)** in the toolbar | Your avatar appears at your capital, standing on the map; the camera follows it | Avatar falls through the map, or spawns off the map |
| G2 | Walk with WASD, look around with right-drag | You walk over the painted map; you cannot walk off the edge | You fall off, or WASD moves the map instead |
| G3 | Walk near units | Units show as small soldiers, trucks or tanks in their nation's color, with the counter floating above | No models, or models far from their counters |
| G4 | Click a counter, click the ground in another province | The unit moves there, same as in map view | Click does nothing in ground view |
| G5 | Scroll out until the camera stops, keep scrolling | Switches to the map view above where you were standing | Gets stuck in ground view |
| G6 | In map view, scroll all the way in, keep scrolling | Switches back to your avatar | Stays in map view |
| G7 | 2 players, both press Walk | Each sees the other's avatar; avatars pass through each other | Avatars block each other or are invisible to the other player |
| G8 | Press V a few times quickly | Toggles cleanly; WASD walks in ground view and pans in map view | Camera stuck, or WASD does both at once |

### H. 1939 world map (renderer C, tiles)
The world map is the default scenario (`Config.ScenarioId = "world"`).
| # | Do | Expect | Fail if |
|---|---|---|---|
| H1 | Press Play | The world map appears within about 10 seconds. Output shows `[client] map renderer tiles (C)` | Error in Output, or no map after 20 s |
| H2 | Look at Europe and the rest of the world | Recognisable coastlines; Germany grey, Britain red, France blue, Soviet Union dark red; provinces smaller in Europe | Map mirrored, rotated, or nations on the wrong continents |
| H3 | Zoom in (map view) and pan around slowly | The area under the camera sharpens within a second, fading in. You should **not** see square tiles: no straight lines, colour jumps or steps where sharp meets soft | Visible squares, straight seams, or holes |
| H4 | At graphics quality 1, then 2, then Automatic: zoom from fully out to fully in and pan at each height | The map is drawn at every height. Above about 260 studs camera height the camera looks straight down and the map is drawn flat on screen (sharp near the middle when zoomed in, softer far out); below that it tilts and the 3D map shows | Grey haze with counters floating on it at any quality or height |
| H5 | Click provinces in a few countries | Outline and info panel show sensible names (cities or regions) and the right owner. The score list shows only the top 8 plus you; click its title to fold it; the province panel is on top if they meet | Wrong owner, the panel hidden behind the score list, or a 128-row list |
| H6 | Press Walk, walk around | You walk on the sharp map; units near you show as miniatures | You fall through the map |
| H7 | F3 Stats while zoomed in and while panning | Note FPS, worst frame, memory and instances | Under 30 FPS on PC |
| H8 | Wait 2 minutes without giving orders | The AI commands your Germany until your first order. Germany (50 divisions at the start) pushes into Poland and holds its western border; Japan fights China; counters move. China is teal | Nothing moves, or Germany surrenders within the first two weeks |
| H9 | Zoomed out, watch the German-Polish border | Crossed swords with a pulsing red ring at each battle, drawn above the counters | No marker, markers hidden under counters, or markers where nothing fights |
| H10 | Zoom in on a battle until the camera is low (tactical), or Walk there | The swords go away; each division is a small squad matching its type (riflemen, tanks, trucks, guns) facing the enemy, firing: flashes, tracers, shell bursts, smoke | Squads don't face each other, nothing fires, or FPS drops below 30 |
| H11 | Look at a squad from the side | It stands on the map surface (not floating or sunk) and is about avatar height | Floating, buried, or giant |
| H12 | Zoom all the way out over Europe | Counters of one nation that are close together merge into one counter with the total division count (for example 24). No pile of overlapping counters | Counters overlap in a heap, or a cluster shows the wrong count |
| H13 | Click one of your cluster counters, then click a province (or drag the cluster onto it), from the fully zoomed-out view | Every division in the cluster is selected (the hint shows the count) and they all move. If the province can't be reached (units only cross your land and enemy land), the hint says "No route there" | Only one group moves, or nothing happens with no message |
| H14 | Zoom in until the camera is low (tactical) | Clusters split back into one counter per group | Clusters stay merged up close |
| H15 | While zoomed out (flat), pan and zoom a bit | The flat map moves exactly with the counters; nothing slides or jumps, no gaps between map pieces, north stays up | Counters drift off their provinces, seams, or the map shows rotated or mirrored |
| H16 | With a Hold front or Attack plan active, zoom from tactical all the way out and back, slowly | The red front line and amber arrow stay visible at every zoom, including just under the flat view, and stay on the border while the camera tilts | Plans disappear at some zoom, or slide off the border |
| H18 | Zoom in from the flat view until the camera tilts, at quality 10 and at 1 | The tilted map has the same orientation as the flat one (Europe in the same place, nothing rotated or mirrored); no seams between tiles | Map rotated or mirrored after the tilt. Then try `Config.Map.DecalRotation = 90` (or 180, 270) in `src/shared/Config.luau` and say which value fixes it; `Config.Map.TileSurface = "surfacegui"` brings back the old drawing for comparison |
| H17 | Zoom in and out across the 260-stud line (where the camera starts to tilt) a few times | The tilt eases smoothly; the map never blinks out; the flat and 3D maps line up at the switch | A flash of grey, a jump, or the map shifting at the switch |
| H19 | At quality 10 and Automatic, look at the tilted 3D map close up (below 260 studs) | No white sun glare; tiles all the same brightness, no straight seams. (The map is a Decal with an unlit SurfaceGui over it; at quality 1-2 only the Decal shows, which may be a bit lit) | Glare spot, or tiles differing in brightness at quality 3 and up. Note whether the SurfaceGui and Decal flicker against each other |
| H20 | Flat view (above 260 studs): click a province, and give a plan | The bright selection outline and the plan lines show on the flat map | No outline when zoomed out |
| H21 | World map: look at the Alps, Pyrenees and Carpathians zoomed out, then zoom slowly toward the ground over Germany | Mountains show light and dark relief shading; major rivers (Rhine, Danube, Vistula, Volga) are thin blue lines. As you come down from about 1,200 studs to about 360, country colours fade toward terrain colours while borders stay; the 3D view below 260 studs matches the faded look. Note FPS and memory vs round 5 | No relief or rivers, rivers on the sea, a visible square where faded meets full colour, or a pop instead of a fade |
| H22 | World map: zoom below 260 studs (3D view) over France and Germany, then press Walk near Paris | Small towns (block buildings with dark roofs) at cities, bigger at capitals and urban provinces; clumps of round trees in forest provinces; they appear nearest-first within a second and vanish when you zoom out to the flat map. Nothing on the sea or across borders into the wrong province. Note instances and FPS (F3, PerfOverlay) | No props, props floating or buried, props on the sea, or FPS dropping more than 10 |
| H23 | World map below 260 studs over Germany and France, at Level01 and Level10 (also while walking) | Dark rail trunk lines run between cities (a network, not a line to every neighbour) and lighter roads lead to towns off the railway, both painted into the map so they show at every quality. Short trains run back and forth on some rail lines, trucks on some roads. No lines across the sea. Note instances and FPS with `Config.Props.Enabled = false` for comparison | Lines missing at some quality, a dense triangle mesh of lines, lines across the sea, vehicles off their lines, or FPS dropping more than 10 |
| H24 | Quality 1 and 2, cross the 260-stud line | The tilted 3D map has about the same brightness as the flat map (decals are darkened by `Config.Map.DecalTint`). If it is still lighter or now darker, try values between 0.5 and 0.8 and report the best | The map turns almost white (or much darker) below 260 studs |
| H25 | On the world map, pan the camera to Paris, then press Walk (V) | The avatar appears where the camera was looking (Paris), not at your capital. Walk back to the map and Walk again nearby: the avatar stays where it was | The avatar starts at the capital, falls through the map, or lands in the sea and can't move |
| H26 | World map at Level10, over Germany at camera focus about (8192, 1920). Zoom to 259 studs and hold still; repeat at 240 and 220, and over the France/Germany border (7976, 1914) at 258 | No smeared band along z 2024-2040 (an overview chunk edge, chunks are 2032 studs) and no soft grey area with straight edges: the whole view shows the sharp close-up map. Overview chunks now have no SurfaceGui, so they can't draw over the detail tiles | A smeared band, or a soft, greyer rectangle with straight edges, below 260 studs at quality 3+ |

Known limits of this first version: borders are approximate for 1939. The world map uses 4 studs per map pixel, so it is 16,384 x 7,240 studs.

### I. National focus and saved settings
Works on any scenario. Focus times are real minutes (the root focus takes 1 minute, most others 3).
| # | Do | Expect | Fail if |
|---|---|---|---|
| I1 | Press F (or the "Focus (F)" button) | The focus panel opens with your nation's name, your party, and a "National focus" tab. On the world map as Germany, UK, France or Italy there is a second tab with that nation's tree | Nothing opens, or Output shows an error |
| I2 | Click "Cabinet Formed" (Start column) | The details box shows what it does; effects this build can't do yet are grey and say "not in this build yet". A Start button shows | No details, or Start missing on the first focus |
| I3 | Click Start | The top line shows the focus name and time left counting down, with a gold bar. The card says "In progress". The toolbar button shows a dot | Nothing starts, or the timer doesn't move |
| I4 | Before starting any focus, click the Party button | It cycles Democratic, Fascist, Communist, Non-aligned and the Political column changes. After a focus starts, the party button is greyed out | Party still changes after a focus has started |
| I5 | Wait for the focus to finish | A "Focus complete" note shows at the top for a few seconds; the card turns green; the next focuses become startable | No note, or the card stays "In progress" |
| I6 | Start a focus, wait about 30 s, Cancel, Start it again | It resumes at about half the progress you had | Starts from zero, or from full progress |
| I7 | Find a choice pair (a card that says "Locks: ..." in its details), take one side | The other side shows "Locked" | Both can still be started |
| I8 | France on the world map, France tab: take National Defense Budget, Mobile Reserve Doctrine, then Armored Divisions (about 7 minutes) | When Armored Divisions finishes, new armored divisions appear at Paris. Output shows `completed Armored Divisions (N effects applied, M not in this build)`. To get France, join with a second player, or set `seatOrder` in `data/ww2/world/init.luau` to start with "FRA" | No new divisions |
| I9 | Click Symbols to change the counter style, Stop, Play again | The style you picked is back | It resets to NATO |
| I10 | Two players on two nations | Each sees only their own nation's focuses and progress | One player sees the other's focus |
| I11 | Join a nation the AI had already started a focus for | No focus is running when you join; if you start the one the AI picked, its progress is kept | A focus you didn't pick is running |
| I12 | (World map) let your nation surrender, then try an order and a focus | The bottom hint changes to "(nation) has surrendered. You can watch the rest of the match." and stays; orders and focuses say "surrendered" | Orders silently do nothing, or the hint still says the AI commands your army |

For I9 in Studio: Home > Game Settings > Security > turn on "Enable Studio Access to API Services" (the game must be published once). Without it, Output warns `[settings] ...` once and the style lasts only that session.

### E. Performance (#11, #12, #17)
Press F3 to open Stats. For **each renderer** (F2), note:
- FPS and "worst frame" while sitting still zoomed out, and while panning fast.
- Memory MB and build ms.
- Do this on your PC and, if you can, on a phone (publish to a private place and join from the Roblox app).

## Appendix C: report template for issue #32

Comment on [issue #32](https://github.com/tahseinmustafa/Roblox-game-colab/issues/32) with this template (copy it):

```
Tester: <name>   Date: <date>   Device: <PC specs or phone model>
A1 pass  A2 fail: renderer B is upside down  ...
B1 ...
Performance (renderer A): <fps still> / <fps panning>, worst <ms>, memory <MB>, build <ms>
Performance (renderer B): ...
Errors from Output: <paste red lines>
Screenshots: <drag images here>
```

A screenshot or short clip of anything odd helps a lot.

## Not in the game yet
- **Research tree (PR #19):** data and rules only; nothing in the game shows it yet.
- **Focus effects:** only free divisions are applied in this build. Factories, modifiers, generals, war goals and diplomacy show in the panel as "not in this build yet". Party switching after the first focus (with its cost) and crisis focuses come later.
- Diplomacy, navy, air, production: not built yet. Wars are fixed at the start (world map: the 1939 wars; test map: Red vs Blue, Green vs Yellow).

## For developers: automated checks
CI runs these on every push; run them locally after `rokit install`:
`stylua --check src data tests`, `selene src data`, `lune run tests/run.luau`, `lune run tests/balance.luau`, `rojo build default.project.json -o build.rbxl`.
Test place file: `rojo build default.project.json -o ww2-test-build.rbxlx` (place files are git-ignored except `builds/ww2-test-build.zip`, the current zipped build; CI uploads one per run as the `ww2-test-build` artifact).
Match settings in `src/shared/Config.luau`: `Config.Match.PickNation` (nation picker), `Config.Ground.StartWalking` (start as the avatar), `Config.Dev.Enabled` (Pause/Speed, renderer switch, owner cycling; Studio only, off by default).
World map: `python tools/mapgen/make_world_map.py --fetch CACHE` downloads Natural Earth, `python tools/mapgen/make_world_map.py CACHE mapsrc/ww2/world` rebuilds the source, `python tools/mapgen/make_world_relief.py CACHE mapsrc/ww2/world` builds the full-res basemap, 3D elevation, and 2-tier 10m rivers, then `python tools/mapgen/mapgen.py mapsrc/ww2/world data/ww2/world`. `lune run tests/worldbench.luau [days]` measures the server cost of the world scenario (on the cloud machine: about 6 ms per game hour plus 45 ms per AI pass, about 10% of one core at normal speed).

HOI4 visual overhaul & Blender WW2 kit (`docs/design/20-hoi4-map-and-models.md`):
- Rebuild the 16 low-poly WW2 meshes and `src/client/MapView/GeneratedKitData.luau` with `..\tools\blender\blender.exe -b --python tools/artgen/build_ww2_kit.py`.
- Pure tests cover `BorderField` Chamfer distance + dirty-box updates, HOI4 inner-border glow & occupation hatching (`tests/specs/borderglow.luau`), all 3,322 world province layouts & Bezier rail/road land safety (`tests/specs/provincelayout.luau`), and all 16 generated kit meshes (`tests/specs/kitdata.luau`).
- In Studio Play (F5) on `world`: verify zoomed-out inner-border glow + angled country typography + FlatOverlay above 260 studs; zoomed-in 2x supersampled detail tiles with 3D mountain relief, farmland patchwork, urban street grids, coastal contour rings, pitched-roof towns, smoking factories, capital domes, harbor piers, border bunkers, pine/oak forests, steam trains, and 3-mesh unit mini-dioramas standing flush on terrain with zero sun glare.
