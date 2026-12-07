--!strict
-- Front lines (issue #30): the land border between what one nation controls and what an enemy
-- controls. Shared so the server (army orders) and the client (drawing) agree on the same line.
-- Pure Luau; runs in Lune.

local Schema = require(script.Parent.Parent.Schema)
local Scenario = require(script.Parent.Scenario)

local Fronts = {}

local function isLand(index: Scenario.Index, id: number): boolean
	return index.map.provinces[id].kind == "land"
end

-- Land provinces `nation` controls that touch land `enemy` controls, sorted by id.
function Fronts.provinces(
	index: Scenario.Index,
	controllers: { number },
	nation: number,
	enemy: number
): { number }
	local result = {}
	for id, p in index.map.provinces do
		if p.kind == "land" and controllers[id] == nation then
			for _, n in index.neighbors[id] do
				if controllers[n] == enemy and isLand(index, n) then
					table.insert(result, id)
					break
				end
			end
		end
	end
	return result
end

-- Borders between `nation` and `enemy` land, for drawing the line.
function Fronts.edges(
	index: Scenario.Index,
	controllers: { number },
	nation: number,
	enemy: number
): { Schema.Adjacency }
	local result = {}
	for _, adjacency in index.map.adjacencies do
		local ca, cb = controllers[adjacency.a], controllers[adjacency.b]
		if
			((ca == nation and cb == enemy) or (ca == enemy and cb == nation))
			and isLand(index, adjacency.a)
			and isLand(index, adjacency.b)
		then
			table.insert(result, adjacency)
		end
	end
	return result
end

-- Land hops from every land province to `target` (breadth-first). Unreachable provinces are nil.
function Fronts.hopsTo(index: Scenario.Index, target: number): { [number]: number }
	local hops: { [number]: number } = { [target] = 0 }
	local queue = { target }
	local head = 1
	while head <= #queue do
		local current = queue[head]
		head += 1
		for _, n in index.neighbors[current] do
			if hops[n] == nil and isLand(index, n) then
				hops[n] = hops[current] + 1
				table.insert(queue, n)
			end
		end
	end
	return hops
end

-- Province chain for an offensive arrow: from the front province nearest `target`, stepping to a
-- neighbor one hop closer each time, ending at `target`. Nil if the front cannot reach it.
function Fronts.arrow(
	index: Scenario.Index,
	controllers: { number },
	nation: number,
	enemy: number,
	target: number
): { number }?
	local hops = Fronts.hopsTo(index, target)
	local start, startHops = nil, math.huge
	for _, id in Fronts.provinces(index, controllers, nation, enemy) do
		local h = hops[id]
		if h and h < startHops then
			start, startHops = id, h
		end
	end
	if not start then
		return nil
	end
	local chain = { start }
	local current = start
	while current ~= target do
		local nextId, nextHops = nil, hops[current]
		for _, n in index.neighbors[current] do
			local h = hops[n]
			if h and h < nextHops then
				nextId, nextHops = n, h
			end
		end
		if not nextId then
			return nil
		end
		table.insert(chain, nextId)
		current = nextId
	end
	return chain
end

return Fronts
