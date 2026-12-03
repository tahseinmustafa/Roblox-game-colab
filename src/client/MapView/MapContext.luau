--!strict
-- Everything a map renderer needs: scenario data, the decoded ID raster, live province state,
-- map-to-world conversion and the political color rules.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local MapRaster = require(Shared.Map.MapRaster)
local MapRelief = require(Shared.Map.MapRelief)
local MapStyle = require(Shared.Map.MapStyle)
local Scenario = require(Shared.Map.Scenario)
local Schema = require(Shared.Schema)
local ProvinceClient = require(script.Parent.Parent.ProvinceClient)

export type MapContext = {
	index: Scenario.Index,
	map: Schema.MapDef,
	raster: MapRaster.DecodedRaster,
	state: ProvinceClient.ProvinceClient,
	studsPerPixel: number,
	root: Folder,
	relief: MapRelief.Relief?, -- shading, basemap, elevation and rivers, if the scenario has them
	theme: MapStyle.Theme, -- active cosmetic map theme preset

	-- `wash`: country color strength (MapStyle.WASH if nil; MapStyle.WASH_CLOSE for close up).
	fill: (self: MapContext, id: number, wash: number?) -> MapStyle.Rgb,
	borderStyle: (self: MapContext, adjacency: Schema.Adjacency) -> MapStyle.BorderStyle,
	groundY: (self: MapContext, worldX: number, worldZ: number) -> number,
	toWorld: (self: MapContext, x: number, y: number, height: number?) -> Vector3,
	toMap: (self: MapContext, position: Vector3) -> (number, number),
	pick: (self: MapContext, ray: Ray) -> number,
}

local MapContext = {}

local function fill(self: MapContext, id: number, wash: number?): MapStyle.Rgb
	local owner, controller = self.state.owners[id], self.state.controllers[id]
	local nation = self.index.nations[owner]
	local ownerColor = if nation then nation.color else nil
	local occupier = if controller ~= owner then self.index.nations[controller] else nil
	if occupier then
		return MapStyle.occupiedFill(self.map.provinces[id], ownerColor, occupier.color, wash)
	end
	return MapStyle.fill(self.map.provinces[id], ownerColor, wash)
end

local function borderStyle(self: MapContext, adjacency: Schema.Adjacency): MapStyle.BorderStyle
	local a, b = self.map.provinces[adjacency.a], self.map.provinces[adjacency.b]
	local kind =
		MapStyle.borderKind(a.kind, b.kind, self.state.owners[adjacency.a], self.state.owners[adjacency.b])
	return MapStyle.BORDERS[kind :: MapStyle.BorderKind]
end

-- 3D terrain elevation in studs at world coordinates (worldX, worldZ).
-- Returns 0 when 3D relief is disabled or the map has no elevation heightmap.
local function groundY(self: MapContext, worldX: number, worldZ: number): number
	if not Config.Map.Relief3D or not self.relief or not self.relief.elevation then
		return 0
	end
	local spp = self.studsPerPixel
	return MapRelief.heightAt(self.relief, worldX / spp, worldZ / spp, Config.Map.MaxReliefHeight)
end

-- Map pixel (x right, y down) to world: x -> +X, y -> +Z, so north (image top) is -Z.
local function toWorld(self: MapContext, x: number, y: number, height: number?): Vector3
	return Vector3.new(x * self.studsPerPixel, height or 0, y * self.studsPerPixel)
end

local function toMap(self: MapContext, position: Vector3): (number, number)
	return position.X / self.studsPerPixel, position.Z / self.studsPerPixel
end

-- Province under a screen ray, by intersecting the map plane (y = 0) and reading the ID raster.
-- No physics raycast, so it works the same for every renderer. Returns 0 for no province.
local function pick(self: MapContext, ray: Ray): number
	local direction = ray.Direction
	if math.abs(direction.Y) < 1e-6 then
		return 0
	end
	local t = -ray.Origin.Y / direction.Y
	if t < 0 then
		return 0
	end
	local hit = ray.Origin + direction * t
	local x, y = toMap(self, hit)
	return MapRaster.idAt(self.raster, x, y)
end

-- `reliefDef`: the scenario's generated Relief table (Schema.Scenario.relief), if any.
function MapContext.new(
	index: Scenario.Index,
	state: ProvinceClient.ProvinceClient,
	reliefDef: any?
): MapContext
	local root = Instance.new("Folder")
	root.Name = "Map"
	root.Parent = workspace

	return {
		index = index,
		map = index.map,
		raster = MapRaster.decode(index.map.raster),
		state = state,
		studsPerPixel = Config.studsPerPixel(),
		root = root,
		relief = if reliefDef then MapRelief.decode(reliefDef, index.map.width, index.map.height) else nil,
		theme = MapStyle.getTheme(Config.Map.DefaultTheme),
		fill = fill,
		borderStyle = borderStyle,
		groundY = groundY,
		toWorld = toWorld,
		toMap = toMap,
		pick = pick,
	}
end

function MapContext.color3(rgb: MapStyle.Rgb): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

return MapContext
