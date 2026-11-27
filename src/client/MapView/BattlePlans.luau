--!strict
-- Draws the local player's battle plans on the map (issue #30): a front line along the border
-- with each enemy an army faces, and an arrow from the front to each offensive target. World-space
-- lines on top of either renderer, redrawn when plans or province control change.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Fronts = require(Shared.Map.Fronts)
local MapStyle = require(Shared.Map.MapStyle)
local CounterStyles = require(script.Parent.CounterStyles)
local Lines = require(script.Parent.Lines)
local MapContext = require(script.Parent.MapContext)
local PlanClient = require(script.Parent.Parent.PlanClient)

export type BattlePlans = {
	redraw: (self: BattlePlans) -> (),
	-- In the map view the plans are drawn as screen lines (instead of the world-space ones): the
	-- flat strategic map is screen GUI that world lines sit under, and just below it the tile images
	-- still drew over thin lines (playtest #32 round 4, H16). World lines stay for the ground view.
	setFlat: (self: BattlePlans, on: boolean) -> (),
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

	-- Every polyline drawn, for the flat (screen) copy: points in map pixels.
	type Polyline = { points: { number }, color: Color3, pixels: number }
	local polylines: { Polyline } = {}
	local function draw(points: { number }, height: number, width: number, color: Color3, pixels: number)
		-- Height in map pixels like the width: at 0.35 studs the world map's tile images (4 studs
		-- per pixel) drew over the lines from the map camera (playtest #32 round 4).
		Lines.draw(points, spp, height * spp, width * spp, color, folder, Enum.Material.Neon)
		table.insert(polylines, { points = points, color = color, pixels = pixels })
	end

	local function redraw()
		folder:ClearAllChildren()
		table.clear(polylines)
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
						draw(line, FRONT_HEIGHT, FRONT_WIDTH, frontColor, 3)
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
					draw(points, ARROW_HEIGHT, ARROW_WIDTH, arrowColor, 4)
					-- Arrowhead at the target, pointing along the last leg.
					local n = #points
					local tipX, tipY = points[n - 1], points[n]
					local angle = math.atan2(points[n - 2] - tipY, points[n - 3] - tipX)
					for _, side in { -1, 1 } do
						local a = angle + side * HEAD_ANGLE
						draw(
							{ tipX, tipY, tipX + math.cos(a) * HEAD_LENGTH, tipY + math.sin(a) * HEAD_LENGTH },
							ARROW_HEIGHT,
							ARROW_WIDTH,
							arrowColor,
							4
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

	local flatGui: ScreenGui? = nil
	local pool: { Frame } = {}
	local FLAT_STEP = "BattlePlansFlat"
	local function placeFlat()
		local camera = workspace.CurrentCamera
		local gui = flatGui
		if not camera or not gui then
			return
		end
		local used = 0
		for _, polyline in polylines do
			local points = polyline.points
			local previous: Vector2? = nil
			for i = 1, #points - 1, 2 do
				local v = camera:WorldToViewportPoint(Vector3.new(points[i] * spp, 0, points[i + 1] * spp))
				-- Behind the camera (tilted views): break the line there.
				local here: Vector2? = if v.Z > 0 then Vector2.new(v.X, v.Y) else nil
				if previous and here then
					used += 1
					local f = pool[used]
					if not f then
						f = CounterStyles.line(gui, "PlanLine", polyline.pixels, polyline.color)
						pool[used] = f
					end
					f.Visible = true
					f.BackgroundColor3 = polyline.color
					f.Size = UDim2.fromOffset(f.Size.X.Offset, polyline.pixels)
					CounterStyles.placeLine(f, previous, here)
				end
				previous = here
			end
		end
		for i = used + 1, #pool do
			pool[i].Visible = false
		end
	end

	local self = {}
	function self.redraw(_: BattlePlans)
		redraw()
	end
	function self.setFlat(_: BattlePlans, on: boolean)
		if on == (flatGui ~= nil) then
			return
		end
		if not on then
			RunService:UnbindFromRenderStep(FLAT_STEP)
			folder.Parent = ctx.root
			if flatGui then
				flatGui:Destroy()
			end
			flatGui = nil
			table.clear(pool)
			return
		end
		local gui = Instance.new("ScreenGui")
		gui.Name = "BattlePlansFlat"
		gui.IgnoreGuiInset = true
		gui.ResetOnSpawn = false
		gui.DisplayOrder = -3 -- over the flat map (-4), under counters (-2)
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		flatGui = gui
		folder.Parent = nil
		RunService:BindToRenderStep(FLAT_STEP, Enum.RenderPriority.Camera.Value + 3, placeFlat)
	end
	return self :: any
end

return BattlePlans
