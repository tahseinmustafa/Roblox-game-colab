--!strict
-- Loads a scenario from an era pack and builds the lookups the engine needs.
-- Nations are referred to at runtime by a small index (1..N, 0 = none) so state packs into bytes.

local Schema = require(script.Parent.Parent.Schema)

export type Index = {
	scenario: Schema.Scenario,
	map: Schema.MapDef,
	nations: { Schema.NationDef }, -- by nation index
	nationIndexByTag: { [string]: number },
	neighbors: { { number } }, -- by province id
	adjacenciesOf: { { Schema.Adjacency } }, -- by province id
	startOwners: { number }, -- nation index by province id, 0 = none
}

local Scenario = {}

local TERRAINS = {
	plains = true,
	forest = true,
	hills = true,
	mountain = true,
	marsh = true,
	urban = true,
	desert = true,
}

-- Returns a list of human-readable problems; empty when the scenario is valid.
function Scenario.validate(scenario: Schema.Scenario): { string }
	local errors: { string } = {}
	local function fail(message: string)
		table.insert(errors, message)
	end

	local map = scenario.map
	local tags: { [string]: boolean } = {}
	for _, nation in scenario.nations do
		if tags[nation.tag] then
			fail(`nation {nation.tag}: duplicate tag`)
		end
		tags[nation.tag] = true
		if #nation.color ~= 3 then
			fail(`nation {nation.tag}: color must have 3 components (r, g, b)`)
		end
		local capital = map.provinces[nation.capital]
		if not capital then
			fail(`nation {nation.tag}: capital {nation.capital} is not a province`)
		elseif capital.owner ~= nation.tag then
			fail(`nation {nation.tag}: capital {nation.capital} is not owned by it`)
		end
	end

	for index, province in map.provinces do
		local where = `province {index}`
		if province.id ~= index then
			fail(`{where}: id {province.id} does not match its position`)
		end
		if province.kind ~= "land" and province.kind ~= "sea" then
			fail(`{where}: unknown kind {province.kind}`)
		end
		if not TERRAINS[province.terrain] then
			fail(`{where}: unknown terrain {province.terrain}`)
		end
		if province.owner and not tags[province.owner] then
			fail(`{where}: owner {province.owner} is not a nation in this scenario`)
		end
		if province.kind == "sea" and province.owner then
			fail(`{where}: sea zones cannot have an owner`)
		end
		if province.infrastructure < 0 or province.infrastructure > 5 then
			fail(`{where}: infrastructure must be 0 to 5`)
		end
		if province.rail < 0 or province.rail > 3 then
			fail(`{where}: rail must be 0 to 3`)
		end
		if #province.triangles % 6 ~= 0 then
			fail(`{where}: triangles must be a multiple of 6 numbers`)
		end
	end

	local seen: { [number]: boolean } = {}
	local count = #map.provinces
	for _, adjacency in map.adjacencies do
		local a, b = adjacency.a, adjacency.b
		if not (a >= 1 and b <= count and a < b) then
			fail(`adjacency {a}-{b}: ids must satisfy 1 <= a < b <= {count}`)
		end
		local key = a * 65536 + b
		if seen[key] then
			fail(`adjacency {a}-{b}: duplicate`)
		end
		seen[key] = true
	end

	local raster = map.raster
	if raster.width ~= map.width or raster.height ~= map.height then
		fail("raster size does not match map size")
	end
	local pixels = 0
	for i = 2, #raster.runs, 2 do
		pixels += raster.runs[i]
		local id = raster.runs[i - 1]
		if id < 1 or id > count then
			fail(`raster: province id {id} out of range`)
			break
		end
	end
	if pixels ~= raster.width * raster.height then
		fail(`raster: runs cover {pixels} pixels, expected {raster.width * raster.height}`)
	end

	return errors
end

function Scenario.index(scenario: Schema.Scenario): Index
	local errors = Scenario.validate(scenario)
	if #errors > 0 then
		error(`scenario {scenario.id} is invalid:\n` .. table.concat(errors, "\n"), 2)
	end

	local map = scenario.map
	local nationIndexByTag: { [string]: number } = {}
	for i, nation in scenario.nations do
		nationIndexByTag[nation.tag] = i
	end

	local neighbors: { { number } } = {}
	local adjacenciesOf: { { Schema.Adjacency } } = {}
	local startOwners: { number } = {}
	for id, province in map.provinces do
		neighbors[id] = {}
		adjacenciesOf[id] = {}
		startOwners[id] = if province.owner then nationIndexByTag[province.owner] else 0
	end
	for _, adjacency in map.adjacencies do
		table.insert(neighbors[adjacency.a], adjacency.b)
		table.insert(neighbors[adjacency.b], adjacency.a)
		table.insert(adjacenciesOf[adjacency.a], adjacency)
		table.insert(adjacenciesOf[adjacency.b], adjacency)
	end

	return {
		scenario = scenario,
		map = map,
		nations = scenario.nations,
		nationIndexByTag = nationIndexByTag,
		neighbors = neighbors,
		adjacenciesOf = adjacenciesOf,
		startOwners = startOwners,
	}
end

return Scenario
