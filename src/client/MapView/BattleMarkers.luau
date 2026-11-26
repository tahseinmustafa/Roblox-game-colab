--!strict
-- Battle markers for the zoomed-out map: crossed swords with a pulsing ring where a battle is
-- going on, between the attacking and defending counters. Closer in (tactical zoom and the ground
-- view) the squads fight it out instead (UnitModels). Screen-space GUI like the counters, built
-- from the replicated unit state, so it costs no network traffic.

local RunService = game:GetService("RunService")

local UnitCounters = require(script.Parent.UnitCounters)
local MapContext = require(script.Parent.MapContext)

export type BattleMarkers = {
	setVisible: (self: BattleMarkers, visible: boolean) -> (),
}

local BattleMarkers = {}

local SIZE = 30
local INK = Color3.fromRGB(250, 236, 200)
local EDGE = Color3.fromRGB(40, 28, 24)
local RING = Color3.fromRGB(214, 64, 48)

type Marker = { root: Frame, ring: Frame, stroke: UIStroke }

local function blade(parent: Frame, angle: number)
	local b = Instance.new("Frame")
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Position = UDim2.fromScale(0.5, 0.5)
	b.Size = UDim2.fromOffset(4, SIZE - 6)
	b.Rotation = angle
	b.BackgroundColor3 = INK
	b.BorderSizePixel = 0
	local stroke = Instance.new("UIStroke")
	stroke.Color = EDGE
	stroke.Thickness = 1.5
	stroke.Parent = b
	b.Parent = parent
	-- Hilt: a short cross bar near the lower end.
	local hilt = Instance.new("Frame")
	hilt.AnchorPoint = Vector2.new(0.5, 0.5)
	hilt.Position = UDim2.new(0.5, 0, 1, -6)
	hilt.Size = UDim2.fromOffset(12, 3)
	hilt.BackgroundColor3 = INK
	hilt.BorderSizePixel = 0
	local hiltStroke = stroke:Clone()
	hiltStroke.Parent = hilt
	hilt.Parent = b
end

local function newMarker(parent: Instance): Marker
	local root = Instance.new("Frame")
	root.Name = "Battle"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Size = UDim2.fromOffset(SIZE, SIZE)
	root.BackgroundTransparency = 1
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromOffset(SIZE, SIZE)
	ring.BackgroundTransparency = 1
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.Color = RING
	stroke.Thickness = 2.5
	stroke.Parent = ring
	ring.Parent = root
	blade(root, 45)
	blade(root, -45)
	root.Parent = parent
	return { root = root, ring = ring, stroke = stroke }
end

function BattleMarkers.new(ctx: MapContext.MapContext, counters: UnitCounters.UnitCounters): BattleMarkers
	local gui = Instance.new("ScreenGui")
	gui.Name = "BattleMarkers"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false -- same space as WorldToScreenPoint
	gui.DisplayOrder = -1 -- above the counters (-2), below the match UI (playtest H9)
	gui.Parent = counters.gui.Parent

	local centers: { Vector3 } = {}
	for id, p in ctx.index.map.provinces do
		centers[id] = ctx:toWorld(p.center[1], p.center[2], 0)
	end
	local markers: { [number]: Marker } = {}
	local visible = true

	RunService.RenderStepped:Connect(function()
		if not visible then
			return
		end
		-- One marker per battle, at the middle of its attackers and the defended province.
		local sum: { [number]: Vector3 } = {}
		local count: { [number]: number } = {}
		for _, g in counters.groups do
			if g.battle ~= 0 and g.attacking and g.world ~= Vector3.zero then
				sum[g.battle] = (sum[g.battle] or Vector3.zero) + g.world
				count[g.battle] = (count[g.battle] or 0) + 1
			end
		end
		local camera = workspace.CurrentCamera
		local pulse = (math.sin(os.clock() * 5) + 1) / 2
		for province, total in sum do
			local marker = markers[province] or newMarker(gui)
			markers[province] = marker
			local center = centers[province]
			local front = if center
				then center:Lerp(total / count[province], 0.35)
				else total / count[province]
			local screen, onScreen = camera:WorldToScreenPoint(front)
			marker.root.Visible = onScreen
			if onScreen then
				marker.root.Position = UDim2.fromOffset(screen.X, screen.Y)
				local ring = SIZE + pulse * 14
				marker.ring.Size = UDim2.fromOffset(ring, ring)
				marker.stroke.Transparency = pulse * 0.7
			end
		end
		for province, marker in markers do
			if not sum[province] then
				marker.root:Destroy()
				markers[province] = nil
			end
		end
	end)

	local self = {}
	function self.setVisible(_: BattleMarkers, value: boolean)
		visible = value
		gui.Enabled = value
	end
	return self :: any
end

return BattleMarkers
