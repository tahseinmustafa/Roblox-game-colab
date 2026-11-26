--!strict
-- Draws the local player's battle plans on the map (issue #30): a front line along the border
-- with each enemy an army faces, and an arrow from the front to each offensive target. World-space
-- lines on top of either renderer, redrawn when plans or province control change.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Fronts = require(Shared.Map.Fronts)
local MapStyle = require(Shared.Map.MapStyle)
local Lines = require(script.Parent.Lines)
local MapContext = require(script.Parent.MapContext)
local PlanClient = require(script.Parent.Parent.PlanClient)

export type BattlePlans = {
	redraw: (self: BattlePlans) -> (),
}

local BattlePlans = {}

local FRONT_HEIGHT, FRONT_WIDTH = 0.35, 3 -- map pixels
local ARROW_HEIGHT, ARROW_WIDTH = 0.4, 4
local HEAD_LENGTH, HEAD_ANGLE = 12, math.rad(28)

function BattlePlans.new(
	ctx: MapContext.MapContext,
	planClient: PlanClient.PlanClient,
	nation: () -> number
): BattlePlans
	local folder = Instance.new("Folder")
	folder.Name = "BattlePlans"
	folder.Parent = ctx.root
	local frontColor = MapContext.color3(MapStyle.FRONT)
	local arrowColor = MapContext.color3(MapStyle.ARROW)
	local index = ctx.index
	local spp = ctx.studsPerPixel

	local function redraw()
		folder:ClearAllChildren()
		local me = nation()
		if me == 0 then
			return
		end
		local controllers = ctx.state.controllers
		local drawnFronts: { [number]: boolean } = {}
		for _, plan in planClient.plans do
			if not drawnFronts[plan.enemy] then
				drawnFronts[plan.enemy] = true
				for _, adjacency in Fronts.edges(index, controllers, me, plan.enemy) do
					for _, line in adjacency.border do
						Lines.draw(
							line,
							spp,
							FRONT_HEIGHT,
							FRONT_WIDTH * spp,
							frontColor,
							folder,
							Enum.Material.Neon
						)
					end
				end
			end
			if plan.target ~= 0 then
				local chain = Fronts.arrow(index, controllers, me, plan.enemy, plan.target)
				if chain and #chain >= 2 then
					local points = {}
					for _, id in chain do
						local c = index.map.provinces[id].center
						table.insert(points, c[1])
						table.insert(points, c[2])
					end
					Lines.draw(
						points,
						spp,
						ARROW_HEIGHT,
						ARROW_WIDTH * spp,
						arrowColor,
						folder,
						Enum.Material.Neon
					)
					-- Arrowhead at the target, pointing along the last leg.
					local n = #points
					local tipX, tipY = points[n - 1], points[n]
					local angle = math.atan2(points[n - 2] - tipY, points[n - 3] - tipX)
					for _, side in { -1, 1 } do
						local a = angle + side * HEAD_ANGLE
						Lines.draw(
							{ tipX, tipY, tipX + math.cos(a) * HEAD_LENGTH, tipY + math.sin(a) * HEAD_LENGTH },
							spp,
							ARROW_HEIGHT,
							ARROW_WIDTH * spp,
							arrowColor,
							folder,
							Enum.Material.Neon
						)
					end
				end
			end
		end
	end

	planClient.changed:connect(redraw)
	ctx.state.changed:connect(function()
		if #planClient.plans > 0 then
			redraw()
		end
	end)

	local self = {}
	function self.redraw(_: BattlePlans)
		redraw()
	end
	return self :: any
end

return BattlePlans
