--!strict
-- Match client: map rendering, camera, selection and UI. Renders server state; sends intents only.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Remotes = require(Shared.Net.Remotes)
local Scenario = require(Shared.Map.Scenario)

local InfoPanel = require(script.InfoPanel)
local MapCamera = require(script.MapCamera)
local MapContext = require(script.MapView.MapContext)
local PerfOverlay = require(script.PerfOverlay)
local ProvinceClient = require(script.ProvinceClient)
local RendererImage = require(script.MapView.RendererImage)
local RendererMeshes = require(script.MapView.RendererMeshes)
local RendererTypes = require(script.MapView.RendererTypes)
local SelectionOutline = require(script.MapView.SelectionOutline)

local eraPack = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild(Config.EraId)) :: any
local index = Scenario.index(eraPack.scenarios[Config.ScenarioId])
local state = ProvinceClient.start(index.startOwners)
local remotes = Remotes.get()

-- Flat, even light so map colors read as printed.
Lighting.GlobalShadows = false
Lighting.ClockTime = 12
Lighting.Ambient = Color3.fromRGB(180, 180, 180)
Lighting.OutdoorAmbient = Color3.fromRGB(180, 180, 180)

local ctx = MapContext.new(index, state)

-- Renderers ---------------------------------------------------------------------------------

local renderer: RendererTypes.Renderer
local buildMs = 0

local function buildRenderer(kind: string)
	local started = os.clock()
	local built: RendererTypes.Renderer? = nil
	if kind == "image" then
		built = RendererImage.new(ctx)
	end
	if not built then
		built = RendererMeshes.new(ctx)
	end
	buildMs = (os.clock() - started) * 1000
	renderer = built :: RendererTypes.Renderer
	print(
		`[client] map renderer {renderer.name}: {renderer:instanceCount()} instances in {math.floor(buildMs)} ms`
	)
end

buildRenderer(Config.Map.Renderer)

local function switchRenderer()
	local next = if renderer.name == "meshes (A)" then "image" else "meshes"
	renderer:destroy()
	buildRenderer(next)
end

-- Camera and selection ------------------------------------------------------------------------

local camera = MapCamera.start(index.map.width * ctx.studsPerPixel, index.map.height * ctx.studsPerPixel)
camera.zoomLevelChanged:connect(function(level)
	print(`[client] zoom level: {level}`)
end)

local gui = Instance.new("ScreenGui")
gui.Name = "MatchUI"
gui.ResetOnSpawn = false
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local panel = InfoPanel.new(gui, index, state.owners, state.controllers)
local outline = SelectionOutline.new(ctx)
local selected = 0

local function selectProvince(id: number)
	selected = id
	if id == 0 then
		outline:clear()
		panel:hide()
	else
		outline:select(id)
		panel:show(id)
	end
end

camera.tapped:connect(function(screen: Vector2)
	local ray = workspace.CurrentCamera:ScreenPointToRay(screen.X, screen.Y)
	local id = ctx:pick(ray)
	selectProvince(if id == selected then 0 else id)
end)
panel.closed.Event:Connect(function()
	selectProvince(0)
end)

-- Replication -> visuals ----------------------------------------------------------------------

state.changed:connect(function(ids: { number })
	renderer:refresh(ids)
	if selected ~= 0 then
		panel:refresh()
	end
end)

-- Toolbar and performance overlay ---------------------------------------------------------------

local overlay = PerfOverlay.new(gui, {
	renderer = function()
		return renderer.name
	end,
	instances = function()
		return renderer:instanceCount()
	end,
	buildMs = function()
		return buildMs
	end,
	zoomLevel = function()
		return camera.zoomLevel
	end,
	serverTick = function()
		return state.serverTick
	end,
})

local toolbar = Instance.new("Frame")
toolbar.Name = "Toolbar"
toolbar.AnchorPoint = Vector2.new(1, 0)
toolbar.Position = UDim2.new(1, -12, 0, 8)
toolbar.Size = UDim2.fromOffset(0, 40)
toolbar.AutomaticSize = Enum.AutomaticSize.X
toolbar.BackgroundTransparency = 1
toolbar.Parent = gui
local toolbarLayout = Instance.new("UIListLayout")
toolbarLayout.FillDirection = Enum.FillDirection.Horizontal
toolbarLayout.Padding = UDim.new(0, 6)
toolbarLayout.Parent = toolbar

local function button(text: string, onActivated: () -> ())
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(0, 40)
	b.AutomaticSize = Enum.AutomaticSize.X
	b.BackgroundColor3 = Color3.fromRGB(38, 34, 30)
	b.BackgroundTransparency = 0.1
	b.TextColor3 = Color3.fromRGB(235, 228, 210)
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 15
	b.Text = text
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.Parent = b
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = b
	b.Activated:Connect(onActivated)
	b.Parent = toolbar
	return b
end

button("Stats", function()
	overlay:toggle()
end)
button("Renderer", switchRenderer)

-- Studio only: give the selected province to the next nation, to test replication (#15, #16).
local function devCycleOwner()
	local province = index.map.provinces[selected]
	if not province or province.kind ~= "land" then
		return
	end
	local nextOwner = state.owners[selected] % #index.nations + 1
	remotes.DevSetOwner:FireServer(selected, nextOwner)
end
if RunService:IsStudio() then
	button("Dev: next owner", devCycleOwner)
end

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.F3 then
		overlay:toggle()
	elseif input.KeyCode == Enum.KeyCode.F2 then
		switchRenderer()
	elseif input.KeyCode == Enum.KeyCode.G and RunService:IsStudio() then
		devCycleOwner()
	end
end)
