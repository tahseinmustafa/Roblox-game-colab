--!strict
-- Puts a map EditableImage on the Top face of a part, as a Decal (default) or a SurfaceGui.
-- Playtest #32 round 4: at graphics quality 1 and 2 (which Automatic picks on weak devices and
-- while panning) SurfaceGuis on parts were not drawn at all, so the map vanished below the flat
-- strategic zoom. Decals take an EditableImage too (Decal.TextureContent, Roblox creator-docs
-- classes/Decal.yaml). Config.Map.TileSurface switches back to "surfacegui" for comparison.
--
-- Images are stored transposed (see RendererImage): measured for SurfaceGuis on the Top face. A
-- Decal is assumed to map the same way; Config.Map.DecalRotation (degrees, clockwise on the UVs)
-- corrects it if Studio shows otherwise.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)

export type Surface = {
	kind: "decal" | "surfacegui",
	object: Instance, -- the Decal or the ImageLabel: tween `fadeProperty` on it
	fadeProperty: string,
	instances: number, -- created, for the performance overlay
	-- False if something removed it.
	alive: (self: Surface) -> boolean,
}

local MapSurface = {}

function MapSurface.useDecal(): boolean
	return Config.Map.TileSurface ~= "surfacegui"
end

-- `canvas`: image size without the apron (transposed: map height x map width in image pixels).
-- `pad`: apron pixels on each side. A SurfaceGui draws the apron past the face; a Decal covers the
-- whole face, so with a decal the caller makes the part `pad` image pixels larger on each side.
function MapSurface.attach(part: BasePart, image: EditableImage, canvas: Vector2, pad: number): Surface
	if MapSurface.useDecal() then
		local decal = Instance.new("Decal")
		decal.Face = Enum.NormalId.Top
		decal.TextureContent = Content.fromObject(image)
		decal.Rotation = Config.Map.DecalRotation
		decal.Parent = part
		return {
			kind = "decal",
			object = decal,
			fadeProperty = "Transparency",
			instances = 2,
			alive = function(_: Surface): boolean
				return decal.Parent == part
			end,
		}
	end
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = canvas
	gui.LightInfluence = 0
	gui.ClipsDescendants = false
	gui.Adornee = part
	gui.Parent = part
	local label = Instance.new("ImageLabel")
	label.Position = UDim2.fromOffset(-pad, -pad)
	label.Size = UDim2.new(1, 2 * pad, 1, 2 * pad)
	label.BackgroundTransparency = 1
	label.ImageContent = Content.fromObject(image)
	label.Parent = gui
	return {
		kind = "surfacegui",
		object = label,
		fadeProperty = "ImageTransparency",
		instances = 3,
		alive = function(_: Surface): boolean
			return gui.Parent == part and label.Parent == gui
		end,
	}
end

-- Set the surface's transparency now (0 = opaque).
function MapSurface.setTransparency(surface: Surface, value: number)
	(surface.object :: any)[surface.fadeProperty] = value
end

return MapSurface
