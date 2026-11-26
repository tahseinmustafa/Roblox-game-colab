--!strict
-- Unit miniatures for the ground view (docs/design/19-ground-view.md). Each counter group gets a
-- small model built from plain parts (soldiers, trucks, tanks) in its nation's color, standing on
-- the map where the counter is. Client-only, never replicated, built only near the camera, so
-- the cost does not grow with the number of players. Placeholder art: real models replace the
-- builders later without touching the rest.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Schema = require(Shared.Schema)
local MapContext = require(script.Parent.MapContext)
local UnitCounters = require(script.Parent.UnitCounters)

export type UnitModels = {
	setVisible: (self: UnitModels, visible: boolean) -> (),
}

local UnitModels = {}

local DARK = Color3.fromRGB(40, 38, 34)
local SKIN = Color3.fromRGB(205, 170, 140)
local SNOW = Color3.fromRGB(235, 235, 240)

local template = Instance.new("Part")
template.Anchored = true
template.CanCollide = false
template.CanQuery = false
template.CanTouch = false
template.CastShadow = true
template.Material = Enum.Material.SmoothPlastic
template.TopSurface = Enum.SurfaceType.Smooth
template.BottomSurface = Enum.SurfaceType.Smooth

-- Add a part to `model` at `offset` (model space, y up, -z forward).
local function part(model: Model, size: Vector3, offset: Vector3, color: Color3, shape: Enum.PartType?): Part
	local p = template:Clone()
	p.Size = size
	p.Color = color
	if shape then
		p.Shape = shape
	end
	p.CFrame = CFrame.new(offset)
	p.Parent = model
	return p
end

local function soldier(model: Model, x: number, z: number, uniform: Color3, cap: Color3?)
	part(model, Vector3.new(0.9, 1.6, 0.6), Vector3.new(x, 1.5, z), uniform) -- body
	part(model, Vector3.new(0.35, 0.8, 0.35), Vector3.new(x - 0.25, 0.4, z), DARK) -- legs
	part(model, Vector3.new(0.35, 0.8, 0.35), Vector3.new(x + 0.25, 0.4, z), DARK)
	part(model, Vector3.new(0.7, 0.7, 0.7), Vector3.new(x, 2.65, z), SKIN, Enum.PartType.Ball)
	part(model, Vector3.new(0.85, 0.3, 0.85), Vector3.new(x, 3.0, z), cap or uniform) -- helmet
	part(model, Vector3.new(0.15, 0.15, 1.6), Vector3.new(x + 0.5, 1.7, z - 0.4), DARK) -- rifle
end

local function tank(model: Model, x: number, z: number, color: Color3)
	part(model, Vector3.new(3.2, 1.2, 5.2), Vector3.new(x, 1.0, z), color) -- hull
	part(model, Vector3.new(0.7, 1.0, 5.4), Vector3.new(x - 1.6, 0.6, z), DARK) -- tracks
	part(model, Vector3.new(0.7, 1.0, 5.4), Vector3.new(x + 1.6, 0.6, z), DARK)
	part(model, Vector3.new(2.0, 0.9, 2.2), Vector3.new(x, 2.05, z + 0.3), color) -- turret
	part(model, Vector3.new(0.3, 0.3, 2.8), Vector3.new(x, 2.1, z - 2.0), DARK) -- gun
end

local function truck(model: Model, x: number, z: number, color: Color3)
	part(model, Vector3.new(2.2, 1.6, 2.8), Vector3.new(x, 1.5, z + 0.8), color) -- cargo
	part(model, Vector3.new(2.2, 1.4, 1.5), Vector3.new(x, 1.4, z - 1.4), color:Lerp(DARK, 0.3)) -- cab
	for _, wz in { -1.4, 1.2 } do
		for _, wx in { -1.15, 1.15 } do
			local wheel = part(model, Vector3.new(0.4, 0.9, 0.9), Vector3.new(x + wx, 0.45, z + wz), DARK)
			wheel.Shape = Enum.PartType.Cylinder
			wheel.Size = Vector3.new(0.4, 0.9, 0.9)
		end
	end
end

local function build(symbol: Schema.UnitSymbol, color: Color3): Model
	local model = Instance.new("Model")
	model.Name = symbol
	if symbol == "armor" then
		tank(model, -2, 0, color)
		tank(model, 2.2, 1.5, color)
	elseif symbol == "motorized" then
		truck(model, -1.6, 0, color)
		soldier(model, 1.6, -0.5, color)
		soldier(model, 2.6, 0.6, color)
	elseif symbol == "mechanized" then
		truck(model, -1.8, 0, color)
		tank(model, 2.2, 0.5, color)
	elseif symbol == "combined" then
		tank(model, -1.8, 0, color)
		soldier(model, 1.5, -0.8, color)
		soldier(model, 2.5, 0.4, color)
	elseif symbol == "mountain" then
		soldier(model, -1.2, 0, color, SNOW)
		soldier(model, 0, -0.8, color, SNOW)
		soldier(model, 1.2, 0.2, color, SNOW)
	else
		soldier(model, -1.2, 0, color)
		soldier(model, 0, -0.8, color)
		soldier(model, 1.2, 0.2, color)
	end
	-- Pivot at the ground center so PivotTo places it on the map.
	model.WorldPivot = CFrame.new()
	return model
end

function UnitModels.new(ctx: MapContext.MapContext, counters: UnitCounters.UnitCounters): UnitModels
	local folder = Instance.new("Folder")
	folder.Name = "UnitModels"
	folder.Parent = ctx.root
	local nationColors: { Color3 } = {}
	for i, n in ctx.index.nations do
		nationColors[i] = MapContext.color3(n.color)
	end

	local models: { [string]: Model } = {}
	local visible = false

	local function clear()
		for key, model in models do
			model:Destroy()
			models[key] = nil
		end
	end

	RunService.RenderStepped:Connect(function()
		if not visible then
			return
		end
		local camera = workspace.CurrentCamera
		local focus = camera.Focus.Position
		local radius = Config.Ground.ModelRadius
		local seen: { [string]: boolean } = {}
		for key, g in counters.groups do
			local flat = Vector3.new(g.world.X - focus.X, 0, g.world.Z - focus.Z)
			if g.world ~= Vector3.zero and flat.Magnitude <= radius then
				seen[key] = true
				local existing = models[key]
				local model: Model
				if existing then
					model = existing
				else
					model = build(g.symbol, nationColors[g.nation] or DARK)
					model.Parent = folder
					models[key] = model
				end
				local at = g.world
				local facing = g.facing
				local look = if facing and (Vector3.new(facing.X, 0, facing.Z) - at).Magnitude > 0.1
					then CFrame.lookAt(at, Vector3.new(facing.X, 0, facing.Z))
					else CFrame.new(at)
				model:PivotTo(look)
			end
		end
		for key, model in models do
			if not seen[key] then
				model:Destroy()
				models[key] = nil
			end
		end
	end)

	local self = {}
	function self.setVisible(_: UnitModels, value: boolean)
		visible = value
		if not value then
			clear()
		end
	end
	return self :: any
end

return UnitModels
