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
}

export type Scenario = {
	id: string,
	name: string,
	startDate: string, -- ISO date, e.g. "1939-09-01"
	nations: { NationDef },
	map: MapDef,
}

export type EraPack = {
	id: string, -- "ww2"
	name: string,
	scenarios: { [string]: Scenario },
}

return {}
