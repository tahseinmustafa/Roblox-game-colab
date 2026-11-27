--!strict
-- The map drawn flat on screen: map images as screen GUI placed under the camera each frame.
-- Only right while the camera looks straight down with north up (MapCamera.flat): then the map
-- plane projects to an axis-aligned rectangle.
--
-- Why: at graphics quality 1 and 2 (which Automatic picks on many devices) parts farther than
-- roughly 400-500 studs from the camera are not drawn at all, so the 3D map turned into grey haze
-- above that height (playtest #32, rounds 2, 4 and 5). Screen GUI always draws.
--
-- Images are stored transposed for the 3D surfaces (RendererImage, upload), so each label is
-- turned 90 degrees back.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local MapContext = require(script.Parent.MapContext)
local MapStyle = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Map.MapStyle)

type Entry = {
	image: EditableImage,
	-- Map pixels the image covers, apron included.
	x0: number,
	y0: number,
	x1: number,
	y1: number,
	z: number,
	fades: boolean,
	label: ImageLabel?,
}

export type FlatOverlay = {
	-- Show `image` over map pixels [x0, x1) x [y0, y1). Higher `z` draws on top. A `fades` image
	-- takes its transparency from the setFade function every frame.
	add: (
		self: FlatOverlay,
		key: any,
		image: EditableImage,
		x0: number,
		y0: number,
		x1: number,
		y1: number,
		z: number,
		fades: boolean?
	) -> (),
	setFade: (self: FlatOverlay, transparency: () -> number) -> (),
	remove: (self: FlatOverlay, key: any) -> (),
	setOn: (self: FlatOverlay, on: boolean) -> (),
	isOn: (self: FlatOverlay) -> boolean,
}

local FlatOverlay = {}

local STEP = "MapFlatOverlay"

function FlatOverlay.new(studsPerPixel: number): FlatOverlay
	local spp = studsPerPixel
	local entries: { [any]: Entry } = {}
	local gui: ScreenGui? = nil
	local fade: () -> number = function()
		return 0
	end

	local function makeLabel(key: any, e: Entry)
		local g = gui
		if not g then
			return
		end
		local label = Instance.new("ImageLabel")
		label.Name = `Flat_{key}`
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Rotation = -90
		label.BackgroundTransparency = 1
		label.ZIndex = e.z
		label.ImageContent = Content.fromObject(e.image)
		label.Parent = g
		e.label = label
	end

	local function place()
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local view = camera.ViewportSize
		local fadeValue = fade()
		for _, e in entries do
			local label = e.label
			if label then
				if e.fades then
					label.ImageTransparency = fadeValue
				end
				local a = camera:WorldToViewportPoint(Vector3.new(e.x0 * spp, 0, e.y0 * spp))
				local b = camera:WorldToViewportPoint(Vector3.new(e.x1 * spp, 0, e.y1 * spp))
				local onScreen = a.Z > 0 and b.X >= 0 and a.X <= view.X and b.Y >= 0 and a.Y <= view.Y
				label.Visible = onScreen
				if onScreen then
					label.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
					label.Size = UDim2.fromOffset(b.Y - a.Y, b.X - a.X)
				end
			end
		end
	end

	local self = {}
	function self.add(
		_: FlatOverlay,
		key: any,
		image: EditableImage,
		x0: number,
		y0: number,
		x1: number,
		y1: number,
		z: number,
		fades: boolean?
	)
		self.remove(self, key)
		local e: Entry =
			{ image = image, x0 = x0, y0 = y0, x1 = x1, y1 = y1, z = z, fades = fades == true, label = nil }
		entries[key] = e
		makeLabel(key, e)
	end
	function self.remove(_: FlatOverlay, key: any)
		local e = entries[key]
		if e then
			if e.label then
				e.label:Destroy()
			end
			entries[key] = nil
		end
	end
	function self.setFade(_: FlatOverlay, transparency: () -> number)
		fade = transparency
	end
	function self.isOn(_: FlatOverlay): boolean
		return gui ~= nil
	end
	function self.setOn(_: FlatOverlay, on: boolean)
		if on == (gui ~= nil) then
			return
		end
		if not on then
			RunService:UnbindFromRenderStep(STEP)
			if gui then
				gui:Destroy()
			end
			gui = nil
			for _, e in entries do
				e.label = nil
			end
			return
		end
		local g = Instance.new("ScreenGui")
		g.Name = "FlatMap"
		g.IgnoreGuiInset = true -- viewport coordinates, as WorldToViewportPoint
		g.ResetOnSpawn = false
		g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		g.DisplayOrder = -4 -- under battle plans (-3), counters (-2) and battle markers (-1)
		local backdrop = Instance.new("Frame")
		backdrop.Name = "Sea"
		backdrop.Size = UDim2.fromScale(1, 1)
		backdrop.BackgroundColor3 = MapContext.color3(MapStyle.SEA)
		backdrop.BorderSizePixel = 0
		backdrop.ZIndex = 0
		backdrop.Parent = g
		gui = g
		for key, e in entries do
			makeLabel(key, e)
		end
		RunService:BindToRenderStep(STEP, Enum.RenderPriority.Camera.Value + 2, place)
		place()
		g.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	end
	return self :: any
end

return FlatOverlay
