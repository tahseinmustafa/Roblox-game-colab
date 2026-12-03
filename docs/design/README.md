# Game design doc

Status: draft, converted from the design plan of 2026-11-26. Edit freely; record decisions in the Decisions log below.

Working name: **Roblox Game** (final name is an open question, see [01](01-overview-and-eras.md#name-ideas)).

## Pillars
1. **Readable depth.** Every system has one main decision, not ten sliders. Tooltips show the math.
2. **Fronts, not micro.** Players draw fronts and arrows; armies execute. Micro is optional, never required to win.
3. **Combined arms matter.** Infantry holds, motorized exploits, armor breaks, air and navy decide where breaks are possible.
4. **Sea control is real.** You cannot invade a coast you do not control.
5. **Fair progression.** Anything that changes combat is earned in-match, never bought.

## Sections
| # | Doc | Covers |
|---|---|---|
| 01 | [Overview and eras](01-overview-and-eras.md) | Vision, gripes we fix, match structure, era scope, name ideas |
| 02 | [Map, rails and supply](02-map-and-supply.md) | Provinces, gritty look, supply-lite |
| 03 | [Land units and combat](03-land-combat.md) | Brigades, combat model, balance targets, orders |
| 04 | [Navy and naval invasions](04-navy.md) | Fleets, supremacy, one-order invasions |
| 05 | [Air](05-air.md) | Air regions, missions, air superiority |
| 06 | [Generals](06-generals.md) | Free generals, XP, traits earned by play |
| 07 | [Research and doctrines](07-research.md) | Tech branches, doctrines, national focus |
| 08 | [Light economy](08-economy.md) | Industry, manpower, fuel status, production |
| 09 | [Multiplayer and diplomacy](09-multiplayer.md) | Lobbies, modes, factions, reconnect |
| 10 | [UI and onboarding](10-ui-onboarding.md) | Top bar, map modes, touch, tutorial |
| 11 | [Art, audio and asset licensing](11-art-audio-licensing.md) | Art direction, voice lines, what we may ship |
| 12 | [Monetization](12-monetization.md) | Non-pay-to-win plan: Robux products, pricing, revenue streams |
| 13 | [Technical architecture](13-tech-architecture.md) | Server sim, networking, rendering, tooling |
| 14 | [Roadmap](14-roadmap.md) | Phases, gates, dev split |
| 15 | [National focus](15-national-focus.md) | Focus rules, parties, shared tree, crisis focuses |
| 16 | [Flavor trees for majors](16-focus-trees-majors.md) | Germany, UK, France, Italy; outlines for USSR, US, Japan |
| 17 | [Research tree](17-research-tree.md) | Shared tech tree, 5 branches, year gates |
| 18 | [AI nations](18-ai.md) | AI plays every unpicked nation; behaviors, build order |
| 19 | [Ground view](19-ground-view.md) | Walking on the map, avatar scale, tactical miniatures |
| 20 | [HOI4 map & 3D models overhaul](20-hoi4-map-and-models.md) | Inner border glow, bathymetry, supersampled tiles, province slots, Blender WW2 mesh kit |
| - | [Growth, competitors and monetization research](growth.md) | Competitors, discovery, launch plan, verified subscription terms (PR #18) |

All numbers in these docs are starting guesses for playtesting, not tuned values.

## Open questions
Marked in the section docs with **Open question**. Summary:
- **Game name:** "Roblox Game" for now. Candidates in [01](01-overview-and-eras.md#name-ideas).
- **Second era:** WW1 or Modern?
- **Generals' names:** real historical or fictional? See [06](06-generals.md).
- **Server size:** 8, 12 or 16 players? See [09](09-multiplayer.md).
- **Focus tree size:** 12 shared + 16 per major is a guess; tune after a timed playtest. See [15](15-national-focus.md).
- **Victory threshold:** what score ends a match, and is about 50% the right share for allies? See [01](01-overview-and-eras.md#match-phases).
- **AI strength:** how smart Normal AI should be. See [18](18-ai.md).

## Decisions log
| Date | Decision | Who |
|---|---|---|
| 2026-11-26 | Repo created (private), design plan converted into these docs | Tahsien |
| 2026-11-26 | Millennium Dawn asset permission confirmed; no written copy needed | Tahsien |
| 2026-11-26 | Roblox owner account set up and verified | Tahsien |
| 2026-11-26 | Launch era is WW2; Modern and WW1 stay planned as later updates; engine stays era-agnostic | Tahsien |
| 2026-11-26 | No fixed match length; won on victory points. Puppets' VP count in full, allies' VP count partly (about half, tunable) | Tahsien |
| 2026-11-26 | Party chosen at Setup; switching later costs political power and money (factory output) | Tahsien |
| 2026-11-26 | Keep the "Fascist" party label | Tahsien |
| 2026-11-26 | AI plays every nation no player has picked | Tahsien |
