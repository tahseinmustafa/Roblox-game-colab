--!strict
-- Era-pack data schema. Every era (WW2 now, Modern and WW1 later) ships data in this shape
-- under data/<era>/. The engine reads only these types, so adding an era is content, not code.
-- See docs/design/02-map-and-supply.md#province-data and 13-tech-architecture.md#era-packs.

export type Terrain = "plains" | "forest" | "hills" | "mountain" | "marsh" | "urban" | "desert"
export type ProvinceKind = "land" | "sea"

-- RGB, 0 to 255 each. Plain numbers so data stays loadable outside Roblox (tests, tools).
export type Rgb = { number }

export type Slots = {
	factory: number,
	fort: number,
	port: number,
	airBase: number,
}

export type ProvinceDef = {
	id: number, -- 1..N, equals the index in MapDef.provinces
	name: string,
	kind: ProvinceKind,
	terrain: Terrain, -- sea zones use "plains"; ignored for sea
	owner: string?, -- nation tag at scenario start; nil for sea zones and unowned land
	victoryPoints: number,
	infrastructure: number, -- 0 to 5
	rail: number, -- 0 to 3
	slots: Slots,
	coastal: boolean,
	center: { number }, -- {x, y} in map pixels
	bounds: { number }, -- {minX, minY, maxX, maxY} in map pixels, max exclusive
	area: number, -- pixels
	triangles: { number }, -- flat {x1, y1, x2, y2, x3, y3, ...} in map pixels
}

export type Adjacency = {
	a: number, -- province id, a < b
	b: number,
	river: boolean, -- crossing this border crosses a river
	length: number, -- shared border length in pixels
	border: { { number } }, -- polylines, each flat {x1, y1, x2, y2, ...}
}

-- Province-ID raster: row-major run-length pairs {id, count, id, count, ...}.
-- Runs never cross a row end. Used for picking and for the image renderer.
export type Raster = {
	width: number,
	height: number,
	runs: { number },
}

export type MapDef = {
	id: string,
	name: string,
	width: number,
	height: number,
	provinces: { ProvinceDef },
	adjacencies: { Adjacency },
	edgeBorders: { { number } }, -- polylines along the map frame
	raster: Raster,
}

export type NationDef = {
	tag: string, -- short unique id, e.g. "RED"
	name: string,
	color: Rgb,
	capital: number, -- province id
	major: boolean?, -- majors decide "all enemy majors capitulated"; nil counts as major
}

export type Scenario = {
	id: string,
	name: string,
	startDate: string, -- ISO date, e.g. "1939-09-01"
	nations: { NationDef },
	map: MapDef,
	wars: { { string } }?, -- nation tag pairs at war at the start date (Config.Match.StartWars if nil)
	seatOrder: { string }?,
	-- Starting divisions by nation tag, instead of one per ProvincesPerDivision provinces. For nations
	-- whose province count says little about their 1939 army (empires, small but armed states).
	startingDivisions: { [string]: number }?, -- nation tags players get first, in order (then majors, then minors)
	-- Loads the map's relief and river rasters (generated Relief.luau, MapRelief.decode). A function
	-- so only clients that draw the map pay for the few megabytes.
	relief: (() -> any)?,
}

-- Land units (docs/design/03-land-combat.md). Stats are per brigade; divisions sum them.
export type BrigadeDef = {
	id: string,
	name: string,
	speed: number, -- relative; 1.0 = infantry
	softAttack: number, -- vs unarmored targets
	hardAttack: number, -- vs armored targets
	defense: number, -- absorbs attacks while defending
	breakthrough: number, -- absorbs attacks while attacking
	armor: number,
	piercing: number,
	hardness: number, -- 0 (soft) to 1 (fully armored)
	strength: number, -- hit points
	organization: number, -- morale; a division whose organization breaks retreats
	width: number, -- combat width used in battle
	cost: number, -- industry points
	manpower: number,
	usesFuel: boolean,
	terrainBonus: { [Terrain]: number }?, -- e.g. mountain troops: { mountain = 0.25 }
}

-- Symbol drawn on the division's map counter (NATO-style, docs/design/03-land-combat.md).
export type UnitSymbol = "infantry" | "motorized" | "mechanized" | "armor" | "combined" | "mountain"

export type DivisionTemplate = {
	id: string,
	name: string,
	symbol: UnitSymbol,
	brigades: { string }, -- brigade ids, at most 5
}

export type TerrainRule = {
	move: number, -- movement time multiplier
	width: number, -- combat width of a battle in this terrain
	attack: number, -- attacker modifier, e.g. -0.25
	armorAttack: number, -- extra attacker modifier for armored divisions (hardness-weighted)
}

-- Tunable land rules for an era. All numbers are starting guesses for playtesting.
export type LandRules = {
	terrain: { [Terrain]: TerrainRule },
	pixelsPerHour: number, -- map pixels a speed-1.0 division covers per in-game hour on plains
	infrastructureSpeed: number, -- movement speed bonus per infrastructure level
	riverMove: number, -- movement time multiplier across a river border
	riverAttack: number, -- attack modifier across a river border
	hitChanceBelowDefense: number, -- share of attacks that hit while covered by defense
	hitChanceAboveDefense: number, -- share of attacks that hit beyond the target's defense
	strengthDamagePerHit: number,
	organizationDamagePerHit: number,
	armorDamageTaken: number, -- damage multiplier when armor beats the attacker's piercing
	armorDamageDealt: number, -- attack multiplier when armor beats the target's piercing
	organizationRecovery: number, -- share of max organization regained per hour out of battle
	reinforcement: number, -- share of max strength regained per hour in supply
	strainedAttack: number, -- attack modifier while supply is strained
	cutOrganizationLoss: number, -- share of max organization lost per hour while cut off
	supplyHubMinVictoryPoints: number, -- owned provinces with at least this many VP are supply hubs
	supplyRange: number, -- supply cost reachable from a hub while still in supply
	supplyHopCost: { number }, -- cost of entering a province by its rail level (index rail + 1)
	overrunMinSpeed: number, -- divisions at least this fast can overrun
	overrunOrganization: number, -- defenders below this share of max organization can be overrun
	capitulationThreshold: number, -- share of a nation's victory points held by enemies that forces surrender
	-- Match end (docs/design/01-overview-and-eras.md#match-phases): no end date, won on victory points.
	puppetScoreShare: number, -- share of a puppet's VP its overlord scores
	allyScoreShare: number, -- share of an ally's VP a nation scores
	winScoreShare: number, -- score, as a share of all VP on the map, that wins the match
}

export type EraPack = {
	id: string, -- "ww2"
	name: string,
	brigades: { [string]: BrigadeDef },
	templates: { [string]: DivisionTemplate },
	landRules: LandRules,
	startingArmy: { string }, -- template ids, cycled over a nation's provinces at match start
	scenarios: { [string]: Scenario },
}

return {}
