--!strict
-- Puts a map EditableImage on the Top face of a part, as a Decal, a SurfaceGui, or both.
-- Playtest #32 round 4: at graphics quality 1 and 2 (which Automatic picks on weak devices and
-- while panning) SurfaceGuis on parts were not drawn at all, so the map vanished below the flat
-- strategic zoom. Decals take an EditableImage too (Decal.TextureContent, Roblox creator-docs
-- classes/Decal.yaml). Config.Map.TileSurface picks "decal", "surfacegui" or both (default).
--
-- Images are stored transposed (see RendererImage): measured for SurfaceGuis on the Top face. A
-- Decal maps them turned, corrected by Config.Map.DecalRotation = 90 (playtest #32 round 5, H18).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)

export type Surface = {
	kind: string, -- "decal", "surfacegui" or "decal+surfacegui"
	-- What to fade: each object with its transparency property.
	fades: { { object: Instance, property: string } },
	instances: number, -- created, for the performance overlay
	-- False if something removed it.
	alive: (self: Surface) -> boolean,
}

local MapSurface = {}

-- Whether the part must cover the apron itself (a decal covers exactly its face; a SurfaceGui
-- can draw past it).
function MapSurface.useDecal(): boolean
	return Config.Map.TileSurface ~= "surfacegui"
end

local function decalOn(part: BasePart, image: EditableImage): Decal
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.TextureContent = Content.fromObject(image)
	decal.Rotation = Config.Map.DecalRotation
	local tint = Config.Map.DecalTint
	decal.Color3 = Color3.new(tint, tint, tint)
	decal.Parent = part
	return decal
end

local function guiOn(
	part: BasePart,
	image: EditableImage,
	canvas: Vector2,
	pad: number
): (SurfaceGui, ImageLabel)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.LightInfluence = 0 -- unlit: no sun glare, same brightness on every tile
	gui.Adornee = part
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.ImageContent = Content.fromObject(image)
	label.Parent = gui
	if MapSurface.useDecal() then
		-- The part already covers the apron: the canvas is the whole image.
		gui.CanvasSize = canvas + Vector2.new(2 * pad, 2 * pad)
		label.Size = UDim2.fromScale(1, 1)
	else
		gui.CanvasSize = canvas
		gui.ClipsDescendants = false
		label.Position = UDim2.fromOffset(-pad, -pad)
		label.Size = UDim2.new(1, 2 * pad, 1, 2 * pad)
	end
	gui.Parent = part
	return gui, label
end

-- `canvas`: image size without the apron (transposed: map height x map width in image pixels).
-- `pad`: apron pixels on each side. With a decal the caller makes the part `pad` image pixels
-- larger on each side.
--
-- "decal+surfacegui" (default): the decal shows at every graphics quality but is lit (sun glare,
-- tiles differing in brightness: round 5); the unlit SurfaceGui draws over it wherever SurfaceGuis
-- are drawn (quality 3 and up), so those look as before.
--
-- `decalOnly`: in the default mode, attach the decal alone. For layers that lie under other map
-- surfaces (the tiled renderer's overview). Playtest #32 round 10: at quality 3+ the overview
-- chunks' SurfaceGuis showed over the detail tiles despite lying lower (a smeared band exactly on
-- an overview chunk edge, and a soft grey area); with decals only there was none. Why is not
-- measured (probably SurfaceGuis being sorted as transparent layers, not by depth).
function MapSurface.attach(
	part: BasePart,
	image: EditableImage,
	canvas: Vector2,
	pad: number,
	decalOnly: boolean?
): Surface
	local mode = Config.Map.TileSurface
	if decalOnly and mode ~= "surfacegui" then
		mode = "decal"
	end
	local fades = {}
	local checks: { () -> boolean } = {}
	local instances = 0
	if mode ~= "surfacegui" then
		local decal = decalOn(part, image)
		table.insert(fades, { object = decal :: Instance, property = "Transparency" })
		table.insert(checks, function()
			return decal.Parent == part
		end)
		instances += 1
	end
	if mode ~= "decal" then
		local gui, label = guiOn(part, image, canvas, pad)
		table.insert(fades, { object = label :: Instance, property = "ImageTransparency" })
		table.insert(checks, function()
			return gui.Parent == part and label.Parent == gui
		end)
		instances += 2
	end
	return {
		kind = if mode == "decal" or mode == "surfacegui" then mode else "decal+surfacegui",
		fades = fades,
		instances = 1 + instances,
		alive = function(_: Surface): boolean
			for _, check in checks do
				if not check() then
					return false
				end
			end
			return true
		end,
	}
end

-- Set the surface's transparency now (0 = opaque).
function MapSurface.setTransparency(surface: Surface, value: number)
	for _, f in surface.fades do
		(f.object :: any)[f.property] = value
	end
end

-- Tween the surface's transparency to `value`.
function MapSurface.fadeTo(surface: Surface, value: number, seconds: number)
	local TweenService = game:GetService("TweenService")
	for _, f in surface.fades do
		TweenService:Create(f.object, TweenInfo.new(seconds), { [f.property] = value }):Play()
	end
end

return MapSurface
