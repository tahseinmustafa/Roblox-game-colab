# 15. National focus: rules, parties and the shared tree

Status: draft proposal (2026-11-26). Every number here is a starting guess for playtesting. Tree sizes are tunable once match length is known.

Flavor trees for the majors are in [16](16-focus-trees-majors.md). The research tree is in [17](17-research-tree.md). Game data: `data/ww2/focus/`, checked by `src/shared/Content/FocusTree.luau` and `tests/specs/focus.luau`.

## Decisions this doc proposes
| # | Proposal | Why |
|---|---|---|
| 1 | Every nation gets one **shared tree** (12 focuses visible per player) that changes its party column by party | All nations playable from day one |
| 2 | Majors also get a **flavor tree** (16 visible focuses). Launch: Germany, UK, France, Italy. Later: USSR, US, Japan | Identity for the nations most players pick |
| 3 | Party is picked at Setup (default: historical). **Switching later costs political power and factory output** ([Switching party](#switching-party)) | Decided 2026-11-26 (Tahsien); cost numbers are guesses |
| 4 | Focuses cost **time only**. Political power ([08](08-economy.md)) is spent on switching party, not on focuses | Keeps focuses simple |
| 5 | **One focus slot** for everyone. No paid extra slots, no paid speed-ups | Fair progression pillar ([12](12-monetization.md)) |
| 6 | Every focus has a **visible effect**: a unit, factory, general, war goal, map change or one single modifier | Players should feel each focus within a minute |

Proposal 3 replaces the "pick one of three national focus paths (Industrial, Military, Political)" step in [01](01-overview-and-eras.md#match-phases) with "pick your party".

## Design rules
1. **Small.** Shared tree 12 visible focuses, flavor trees 16. A major sees 28 in total. Choice pairs, not time, force the decisions, because matches have no fixed length ([01](01-overview-and-eras.md#match-phases)).
2. **Concrete over percent.** At most one percentage modifier per focus. Prefer unlocks, free units, factories, generals, war goals and map changes.
3. **No infantry defense stacking.** No focus at launch gives infantry a flat defense or damage-reduction bonus. Defensive focuses give forts, AT, generals or terrain units instead. This protects the "infantry too strong" fix in [03](03-land-combat.md#balance-targets).
4. **Choices lock.** Each tree has at least one choice pair. Taking one side locks the other for the match.
5. **Multiplayer hooks.** Some focuses act on other players: war goals they must answer, guarantees, volunteers, faction-wide effects.
6. **No paywalls.** Generals and traits from focuses are free, as in [06](06-generals.md).

## Timing
Durations are in real minutes, not in-game days, so they do not depend on the game clock.

| Node | Duration (guess) |
|---|---|
| Root | 1 min |
| Standard focus | 3 min |
| Capstone | 5 min |
| Crisis focus | 45 s, in its own slot |
| Repeatable | 3 min |

- Shared tree: about 36 min to finish. Flavor tree: about 48 min. A major needs about 84 min for both; after that, repeatables keep the slot busy (guess).
- **Blitz mode (1941, 30 min):** each nation starts with its root and the first focus of each column already done.
- A focus can be cancelled; progress is kept if it is restarted later (guess: keeps 50%).

Real-minute durations keep focus pacing the same at any host game speed.

## Parties
Four parties. Each gives one identity rule, and swaps the party column of the shared tree.

| Party | Identity rule (guess) | Faction access |
|---|---|---|
| Democratic | War goal justification takes 2x as long, unless the target is already at war | Allies or a custom faction |
| Fascist | War goal justification takes half as long. Democracies can declare war on you without a war goal | Axis or a custom faction |
| Communist | Manpower pool grows 15% faster | Comintern or a custom faction |
| Non-aligned | Cannot declare a war first. Non-aggression pacts are instant | Can join any faction, but only once at war |

The label "Fascist" is kept (decided 2026-11-26, Tahsien).

## Switching party
Decided 2026-11-26 (Tahsien): party is chosen at Setup and can be switched later for a cost. Numbers are guesses.
- **Cost:** 120 political power, plus -25% factory output for 5 min. The design has no money stockpile ([08](08-economy.md)), so lost factory output stands in for a money cost.
- **Delay:** the new party takes effect 2 min after paying.
- **Limits:** one switch per 20 min; not allowed while your capital is occupied.
- **Focuses:** the shared tree's party column and the flavor tree's political column swap. Finished focuses in the old column stop giving ongoing effects; one-shot gains (factories, units, generals) are kept. Switching back restores what you had finished.
- **Factions:** a nation that switches leaves the Allies, Axis or Comintern if its new party no longer matches. Custom factions keep it.
- The AI follows the same rules ([18](18-ai.md)).

## Node types
| Type | How it works |
|---|---|
| Standard | Takes the focus slot for its duration |
| Choice pair | Two nodes side by side; taking one locks the other |
| Capstone | Needs any 2 of the 3 columns finished |
| Crisis | Appears only when its trigger fires. Runs in a separate crisis slot, so it never blocks the main slot. Each one once per match |
| Repeatable | Unlocks after the shared capstone, for nations that run out of focuses (mostly minors) |
| Faction | Only in a faction leader's flavor tree. Its effect reaches every member of the faction |

## Shared tree (all nations)
Layout: root, then three columns (Industry, Army, Party), then a capstone. 12 focuses visible to any one player.

```
                    [Cabinet Formed]
        ┌──────────────────┼──────────────────┐
  [Factory Census]   [Staff College]     [Party 1]
  [Guns | Rails]*    [Motor | Tanks]*    [Party 2]
  [Coal-to-Oil]      [Field Maneuvers]   [Party 3]
                                         [Party 4]
        └────────── [War Footing] ────────────┘   (needs 2 of 3 columns)
* choice pair
```

### Root and neutral columns
| Focus | Needs | Time | Effect |
|---|---|---|---|
| Cabinet Formed | - | 1 min | Unlocks the custom division template slot ([03](03-land-combat.md#divisions)) and the party column |
| Factory Census | Cabinet Formed | 3 min | +2 civilian factories in the capital region |
| Guns First *(choice)* | Factory Census | 3 min | +3 military factories |
| National Rail Plan *(choice)* | Factory Census | 3 min | +1 rail level on every line from the capital to each land border; captured rails repair 50% faster |
| Coal-to-Oil Plant | Guns First or National Rail Plan | 3 min | Builds one synthetic fuel plant in the capital region. It counts as one oil province for Fuel status ([08](08-economy.md)) |
| Staff College | Cabinet Formed | 3 min | A free general. The player picks 1 of 3 starting traits |
| Motor Pool *(choice)* | Staff College | 3 min | 4 free motorized brigades; motorized brigades cost 25% less IP for 10 min |
| Tank School *(choice)* | Staff College | 3 min | 2 free armor brigades; armor reliability +10% |
| Field Maneuvers | Motor Pool or Tank School | 3 min | +1 Planning skill for every current general (max 5) |
| War Footing *(capstone)* | 2 of 3 columns | 5 min | +10% factory output for the rest of the match. Unlocks repeatables |

### Party column
4 focuses, all 3 min. Only the player's party column is visible.

**Democratic**
| Focus | Effect |
|---|---|
| Allied Liaison Office | Guarantees of independence are instant and free; lend-lease you send arrives at +25% value |
| Science Council | +1 research slot |
| Coastal Air Patrols | Aircraft over your home sea zones count 25% more toward naval supremacy ([04](04-navy.md#naval-supremacy)) |
| Volunteer Corps | You may send up to 2 divisions as volunteers to a faction member at war, even while you are at peace |

**Fascist**
| Focus | Effect |
|---|---|
| Grievance Campaign | War goal justification time a further -30% |
| Emergency Call-Up | Manpower pool +25% at once; factory output -5% for 10 min |
| Spearhead Orders | Motorized and armor brigades deal +10% damage while attacking along an offensive arrow |
| Occupation Authority | Captured factories start working at 50% at once instead of after a delay |

**Communist**
| Focus | Effect |
|---|---|
| Planning Bureau | Production line efficiency grows twice as fast ([08](08-economy.md#production)) |
| Partisan Networks | Provinces you lost to an enemy give that enemy -25% supply, and have a small chance per hour to cut a rail |
| Commissar System | Divisions recover organization 20% faster after a battle |
| Fraternal Advisers | Faction members get -10% research time on techs you already finished |

**Non-aligned**
| Focus | Effect |
|---|---|
| Armed Neutrality | Border forts build 50% faster |
| Open Markets | +10% IP while at peace; you may receive lend-lease from any side |
| Highland Battalions | Mountain brigades unlocked from the start; 1 free mountain division |
| Courted by All | When you first join a faction, gain +4 military factories at once |

## Crisis focuses (all nations)
Each appears when its trigger fires, runs 45 s in the crisis slot, and can be used once per match.

| Focus | Trigger | Effect |
|---|---|---|
| Last Line at the Capital | Enemy division within 2 provinces of your capital | 2 free garrison divisions that cannot leave the capital region |
| Fuel Rationing | Fuel status drops to Critical | Fuel status counts as Low for 5 min |
| Coastal Alarm | An enemy invasion plan targeting your coast becomes visible to you | +1 coastal fort level in 3 coastal provinces you choose |
| Answer the Call | A faction member's surrender meter passes 50% | Your volunteer or expeditionary divisions may deploy once directly to that ally's capital |

These give a comeback tool without a stat bonus that stacks over a whole war.

## Repeatables (after War Footing)
| Focus | Effect |
|---|---|
| Expand Industry | +1 military factory |
| Call Up Reserves | Manpower pool +5% |
| Officer Exercises | One chosen general +1 skill point (max 5) |

## Reference notes: the competitor's trees
Tahsien shared three screen recordings of Countryball Conquest WW2 (2026-11-25) as a loose reference, not a model. What the recordings show:
- One tree per ideology (Democracy, Communism, Fascism), the same for every country of that ideology (Turkey and Italy shown). 18 focuses each, the same 5-tier, 5-column shape in all three.
- Costs per tier: 25, 35, 50, 60, 80 political power. In-game durations rise from 94 to 214 days. Switching ideology costs 150 political power plus 50M money.
- One focus slot, with an "Unlock a 2nd focus" button and a "GET 2x SPEED" button on both the focus and research screens. The recordings do not show whether the slot unlock costs Robux.
- Effects are mostly one-line percentage modifiers (for example "infantry hit 10% harder"). A few are one-shots: free divisions, manpower, money, a fort level on borders, faster research.
- The research tree is 4 pages (Infantry and Tanks; Anti-Tank, Motorised, Home Front and Industry; Navy; page 4 not shown), 4 tiers, paid in money, 3 research slots.

What we take as lessons, not content:
- Good: short, readable tooltips that show time and the prerequisite; a small tree fits a short match.
- Avoid: the same shape and overlapping effects in every ideology, so the choice changes little. At least 8 of the focuses seen cut infantry or all-division damage taken, which feeds the "infantry too strong" problem. No mutually exclusive choices, no war goals or diplomacy, no country identity. Speed-ups sold next to the tree.

Our trees use their own names, layout and effects.
