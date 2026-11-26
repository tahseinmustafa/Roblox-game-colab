--!strict
-- Movement times and shortest paths over the land province graph (issue #24).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Schema = require(ReplicatedStorage.Shared.Schema)
local Scenario = require(ReplicatedStorage.Shared.Map.Scenario)

local Pathing = {}

local function riverBetween(index: Scenario.Index, a: number, b: number): boolean
	for _, adjacency in index.adjacenciesOf[a] do
		if (adjacency.a == b or adjacency.b == b) and adjacency.river then
			return true
		end
	end
	return false
end
Pathing.riverBetween = riverBetween

-- In-game hours for a division of the given speed to move from province `from` into neighbor `to`.
function Pathing.stepHours(
	index: Scenario.Index,
	rules: Schema.LandRules,
	from: number,
	to: number,
	speed: number
): number
	local a, b = index.map.provinces[from], index.map.provinces[to]
	local dx, dy = a.center[1] - b.center[1], a.center[2] - b.center[2]
	local distance = math.sqrt(dx * dx + dy * dy)
	local terrain = rules.terrain[b.terrain]
	local hours = distance / (rules.pixelsPerHour * speed) * terrain.move
	hours /= 1 + rules.infrastructureSpeed * b.infrastructure
	if riverBetween(index, from, to) then
		hours *= rules.riverMove
	end
	return hours
end

-- Cheapest path in hours from `from` to `to` over land provinces where `canEnter(id)` is true.
-- Returns the provinces to enter in order (excluding `from`) and the total hours, or nil.
function Pathing.find(
	index: Scenario.Index,
	rules: Schema.LandRules,
	from: number,
	to: number,
	speed: number,
	canEnter: (number) -> boolean
): ({ number }?, number)
	if from == to then
		return {}, 0
	end
	local provinces = index.map.provinces
	local dist: { [number]: number } = { [from] = 0 }
	local previous: { [number]: number } = {}
	local done: { [number]: boolean } = {}
	-- Province graphs are small (hundreds of nodes), so a linear-scan Dijkstra is fast enough.
	local open: { number } = { from }
	while #open > 0 do
		local bestIndex, best = 1, open[1]
		for i = 2, #open do
			if dist[open[i]] < dist[best] then
				bestIndex, best = i, open[i]
			end
		end
		table.remove(open, bestIndex)
		if best == to then
			break
		end
		if not done[best] then
			done[best] = true
			for _, n in index.neighbors[best] do
				if not done[n] and provinces[n].kind == "land" and canEnter(n) then
					local d = dist[best] + Pathing.stepHours(index, rules, best, n, speed)
					if dist[n] == nil or d < dist[n] then
						if dist[n] == nil then
							table.insert(open, n)
						end
						dist[n] = d
						previous[n] = best
					end
				end
			end
		end
	end
	if dist[to] == nil then
		return nil, math.huge
	end
	local path: { number } = {}
	local current = to
	while current ~= from do
		table.insert(path, 1, current)
		current = previous[current]
	end
	return path, dist[to]
end

-- Hours from `from` to every reachable land province where `canEnter(id)` is true.
function Pathing.hoursFrom(
	index: Scenario.Index,
	rules: Schema.LandRules,
	from: number,
	speed: number,
	canEnter: (number) -> boolean
): { [number]: number }
	local provinces = index.map.provinces
	local dist: { [number]: number } = { [from] = 0 }
	local done: { [number]: boolean } = {}
	local open: { number } = { from }
	while #open > 0 do
		local bestIndex, best = 1, open[1]
		for i = 2, #open do
			if dist[open[i]] < dist[best] then
				bestIndex, best = i, open[i]
			end
		end
		table.remove(open, bestIndex)
		if not done[best] then
			done[best] = true
			for _, n in index.neighbors[best] do
				if not done[n] and provinces[n].kind == "land" and canEnter(n) then
					local d = dist[best] + Pathing.stepHours(index, rules, best, n, speed)
					if dist[n] == nil or d < dist[n] then
						if dist[n] == nil then
							table.insert(open, n)
						end
						dist[n] = d
					end
				end
			end
		end
	end
	return dist
end

return Pathing
