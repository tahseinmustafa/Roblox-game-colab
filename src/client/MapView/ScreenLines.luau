--!strict
-- Map polylines drawn as screen GUI, placed under the camera every frame. Used while the map is
-- drawn on screen (FlatOverlay): world-space lines would sit under that GUI.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local CounterStyles = require(script.Parent.CounterStyles)

-- `points`: x1, y1, x2, y2, ... in map pixels. `pixels`: screen thickness.
export type Polyline = { points: { number }, color: Color3, pixels: number }

export type ScreenLines = {
	polylines: { Polyline }, -- edit freely; drawn next frame
	setOn: (self: ScreenLines, on: boolean) -> (),
}

local ScreenLines = {}

-- `displayOrder`: where the lines sit among the map's screen layers (see init.client.luau).
function ScreenLines.new(name: string, displayOrder: number, studsPerPixel: number): ScreenLines
	local spp = studsPerPixel
	local self = { polylines = {} :: { Polyline } }
	local gui: ScreenGui? = nil
	local pool: { Frame } = {}
	local step = `ScreenLines_{name}`

	local function place()
		local camera = workspace.CurrentCamera
		local g = gui
		if not camera or not g then
			return
		end
		local used = 0
		for _, polyline in self.polylines do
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
						f = CounterStyles.line(g, "Line", polyline.pixels, polyline.color)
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

	function self.setOn(_: ScreenLines, on: boolean)
		if on == (gui ~= nil) then
			return
		end
		if not on then
			RunService:UnbindFromRenderStep(step)
			if gui then
				gui:Destroy()
			end
			gui = nil
			table.clear(pool)
			return
		end
		local g = Instance.new("ScreenGui")
		g.Name = name
		g.IgnoreGuiInset = true -- viewport coordinates, as WorldToViewportPoint
		g.ResetOnSpawn = false
		g.DisplayOrder = displayOrder
		g.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		gui = g
		RunService:BindToRenderStep(step, Enum.RenderPriority.Camera.Value + 3, place)
	end

	return self :: any
end

return ScreenLines
