--!strict
-- Performance overlay for the Phase 1 gate (issues #11, #12, #17): FPS, slowest frame,
-- client memory and the renderer's instance count. Toggle with F3 or the Stats button.

local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

export type Info = {
	renderer: () -> string,
	instances: () -> number,
	buildMs: () -> number,
	zoomLevel: () -> string,
	serverTick: () -> number,
}

export type PerfOverlay = {
	setVisible: (self: PerfOverlay, visible: boolean) -> (),
	toggle: (self: PerfOverlay) -> (),
}

local PerfOverlay = {}

local WINDOW = 1 -- seconds per sample

function PerfOverlay.new(parent: Instance, info: Info): PerfOverlay
	local text = Instance.new("TextLabel")
	text.Name = "PerfOverlay"
	text.AnchorPoint = Vector2.new(1, 0)
	text.Position = UDim2.new(1, -12, 0, 56)
	text.Size = UDim2.fromOffset(250, 0)
	text.AutomaticSize = Enum.AutomaticSize.Y
	text.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	text.BackgroundTransparency = 0.35
	text.TextColor3 = Color3.fromRGB(220, 255, 220)
	text.Font = Enum.Font.Code
	text.TextSize = 14
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Text = ""
	text.Visible = false
	text.Parent = parent
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 6)
	padding.PaddingTop = UDim.new(0, 4)
	padding.PaddingBottom = UDim.new(0, 4)
	padding.Parent = text

	local frames, elapsed, worst = 0, 0, 0
	RunService.RenderStepped:Connect(function(dt: number)
		frames += 1
		elapsed += dt
		worst = math.max(worst, dt)
		if elapsed < WINDOW then
			return
		end
		if text.Visible then
			local fps = frames / elapsed
			text.Text = table.concat({
				string.format("FPS        %5.1f", fps),
				string.format("worst ms   %5.1f", worst * 1000),
				string.format("memory MB  %5.0f", Stats:GetTotalMemoryUsageMb()),
				string.format("instances  %5d", info.instances()),
				string.format("build ms   %5.0f", info.buildMs()),
				`renderer   {info.renderer()}`,
				`zoom       {info.zoomLevel()}`,
				`tick       {info.serverTick()}`,
			}, "\n")
		end
		frames, elapsed, worst = 0, 0, 0
	end)

	local self = {}
	function self.setVisible(_: any, visible: boolean)
		text.Visible = visible
	end
	function self.toggle(_: any)
		text.Visible = not text.Visible
	end
	return self :: any
end

return PerfOverlay
