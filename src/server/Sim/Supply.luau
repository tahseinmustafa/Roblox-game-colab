--!strict
-- Supply-lite (issue #26, docs/design/02-map-and-supply.md#supply-lite).
-- Supply flows from hubs (capital and big cities a nation owns and holds) over provinces the nation
-- controls; rails make it reach further. Recomputed only when control changes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Schema = require(ReplicatedStorage.Shared.Schema)
local Scenario = require(ReplicatedStorage.Shared.Map.Scenario)

export type Status = "supplied" | "strained" | "cut"

local Supply = {}

-- Returns, for one nation, the status of every province it controls (others are absent).
function Supply.compute(
	index: Scenario.Index,
	rules: Schema.LandRules,
	nation: number,
	owners: { number },
	controllers: { number }
): { [number]: Status }
	local provinces = index.map.provinces
	local capital = index.nations[nation].capital
	local cost: { [number]: number } = {}
	local open: { number } = {}
	for id, p in provinces do
		local isHub = owners[id] == nation
			and controllers[id] == nation
			and (id == capital or p.victoryPoints >= rules.supplyHubMinVictoryPoints)
		if isHub then
			cost[id] = 0
			table.insert(open, id)
		end
	end
	while #open > 0 do
		local bestIndex, best = 1, open[1]
		for i = 2, #open do
			if cost[open[i]] < cost[best] then
				bestIndex, best = i, open[i]
			end
		end
		table.remove(open, bestIndex)
		for _, n in index.neighbors[best] do
			if provinces[n].kind == "land" and controllers[n] == nation then
				local c = cost[best] + rules.supplyHopCost[math.clamp(provinces[n].rail, 0, 3) + 1]
				if cost[n] == nil or c < cost[n] then
					if cost[n] == nil then
						table.insert(open, n)
					end
					cost[n] = c
				end
			end
		end
	end

	local status: { [number]: Status } = {}
	for id in provinces do
		if controllers[id] == nation then
			local c = cost[id]
			status[id] = if c == nil then "cut" elseif c <= rules.supplyRange then "supplied" else "strained"
		end
	end
	return status
end

return Supply
