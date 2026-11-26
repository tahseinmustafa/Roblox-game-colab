--!strict
-- Minimal army AI: attack the weakest adjacent enemy province, otherwise move to the least
-- crowded front province. Used by the headless runner and later for empty nation slots.
-- A stand-in until fronts and offensive arrows (issue #30).

local World = require(script.Parent.World)
local Pathing = require(script.Parent.Pathing)

local SimpleAI = {}

local function defenseAt(world: World.World, nation: number, province: number): number
	local total = 0
	for _, d in World.defendersAgainst(world, nation, province) do
		total += d.stats.defense * (d.organization / math.max(d.stats.maxOrganization, 1)) * (d.strength / d.stats.maxStrength)
	end
	return total
end

local function isFront(world: World.World, nation: number, province: number): boolean
	if world.state.controllers[province] ~= nation then
		return false
	end
	for _, n in world.index.neighbors[province] do
		if world.index.map.provinces[n].kind == "land" and World.hostile(world, nation, n) then
			return true
		end
	end
	return false
end

local function atWarWithAnyone(world: World.World, nation: number): boolean
	for other in world.war[nation] do
		if World.atWar(world, nation, other) and not world.capitulated[other] then
			return true
		end
	end
	return false
end

-- Give orders to every idle division of `nation`.
function SimpleAI.think(world: World.World, nation: number)
	if world.capitulated[nation] or not atWarWithAnyone(world, nation) then
		return -- nations at peace keep their garrisons where they are
	end
	World.withLocations(world, function()
		SimpleAI._think(world, nation)
	end)
end

function SimpleAI._think(world: World.World, nation: number)
	local crowd: { [number]: number } = {}
	local idle = {}
	for _, d in world.divisions do
		if d.nation == nation then
			local at = d.path[#d.path] or d.location
			crowd[at] = (crowd[at] or 0) + 1
			if #d.path == 0 and not d.retreating then
				table.insert(idle, d)
			end
		end
	end
	if #idle == 0 then
		return
	end
	table.sort(idle, function(a, b)
		return a.id < b.id
	end)

	-- Front provinces, in id order (computed once, not per division).
	local fronts: { number } = {}
	local isFrontProvince: { [number]: boolean } = {}
	for id in world.index.map.provinces do
		if isFront(world, nation, id) then
			table.insert(fronts, id)
			isFrontProvince[id] = true
		end
	end
	local function own(p: number): boolean
		return world.state.controllers[p] == nation
	end

	for _, d in idle do
		-- Rested enough to attack?
		if d.organization >= 0.7 * d.stats.maxOrganization then
			local best, bestDefense = nil, math.huge
			for _, n in world.index.neighbors[d.location] do
				if world.index.map.provinces[n].kind == "land" and World.hostile(world, nation, n) then
					local defense = defenseAt(world, nation, n)
					if defense < bestDefense then
						best, bestDefense = n, defense
					end
				end
			end
			if best then
				World.order(world, d.id, best)
				continue
			end
		end
		if not isFrontProvince[d.location] and #fronts > 0 then
			-- Walk to the least crowded front province within reach (one search for all fronts).
			local hours = Pathing.hoursFrom(world.index, world.rules, d.location, d.stats.speed, own)
			local target, targetScore = nil, math.huge
			for _, id in fronts do
				local h = hours[id]
				if h then
					local score = h + 48 * (crowd[id] or 0)
					if score < targetScore then
						target, targetScore = id, score
					end
				end
			end
			if target then
				World.order(world, d.id, target)
				crowd[target] = (crowd[target] or 0) + 1
			end
		end
	end
end

return SimpleAI
