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

local ArmyControl = require(script.ArmyControl)
local CounterStyles = require(script.MapView.CounterStyles)
local BattlePlans = require(script.MapView.BattlePlans)
local BattleMarkers = require(script.MapView.BattleMarkers)
local FocusPanel = require(script.FocusPanel)
local GroundView = require(script.GroundView)
local InfoPanel = require(script.InfoPanel)
local KitRegistry = require(script.MapView.KitRegistry)
local MapCamera = require(script.MapCamera)
local MapContext = require(script.MapView.MapContext)
local MapLabels = require(script.MapView.MapLabels)
local PerfOverlay = require(script.PerfOverlay)
local PlanClient = require(script.PlanClient)
local ProvinceClient = require(script.ProvinceClient)
local Scoreboard = require(script.Scoreboard)
local RendererImage = require(script.MapView.RendererImage)
local RendererMeshes = require(script.MapView.RendererMeshes)
local RendererTiles = require(script.MapView.RendererTiles)
local RendererTypes = require(script.MapView.RendererTypes)
local SelectionOutline = require(script.MapView.SelectionOutline)
local UnitClient = require(script.UnitClient)
local UnitCounters = require(script.MapView.UnitCounters)
local UnitModels = require(script.MapView.UnitModels)
local MapProps = require(script.MapView.MapProps)
local NationPicker = require(script.NationPicker)

local eraFolder = ReplicatedStorage:WaitForChild("Data"):WaitForChild(Config.EraId)
local eraPack = require(eraFolder) :: any
local scenario = eraPack.scenarios[Config.ScenarioId]
local index = Scenario.index(scenario)
local units = UnitClient.start() -- before ProvinceClient, which asks the server for snapshots
local plans = PlanClient.start()
local state = ProvinceClient.start(index.startOwners)
local remotes = Remotes.get()
-- Developer tools (Config.Dev): Studio only, and off unless switched on.
local devTools = RunService:IsStudio() and Config.Dev.Enabled

-- Matte war-room lighting (Config.Map.Lighting): low ambient so the 3D map keeps its colours, sun
-- from the north-west like the baked hillshade, soft shadows, haze and a light colour grade.
local lightCfg = Config.Map.Lighting
local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end
Lighting.GlobalShadows = Config.Map.Relief3D
Lighting.EnvironmentSpecularScale = lightCfg.EnvironmentSpecularScale
Lighting.EnvironmentDiffuseScale = lightCfg.EnvironmentDiffuseScale
Lighting.ClockTime = lightCfg.ClockTime
Lighting.GeographicLatitude = lightCfg.GeographicLatitude
Lighting.Brightness = lightCfg.Brightness
Lighting.Ambient = rgb(lightCfg.Ambient)
Lighting.OutdoorAmbient = rgb(lightCfg.OutdoorAmbient)
Lighting.ShadowSoftness = lightCfg.ShadowSoftness
Lighting.FogEnd = 1e6
local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
atmosphere.Density = lightCfg.AtmosphereDensity
atmosphere.Offset = 0
atmosphere.Haze = lightCfg.AtmosphereHaze
atmosphere.Glare = 0
atmosphere.Color = rgb(lightCfg.AtmosphereColor)
atmosphere.Decay = rgb(lightCfg.AtmosphereDecay)
atmosphere.Parent = Lighting
local grade = Lighting:FindFirstChild("MapGrade") :: ColorCorrectionEffect?
if not grade then
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "MapGrade"
	cc.Parent = Lighting
	grade = cc
end
if grade then
	grade.Contrast = lightCfg.Contrast
	grade.Saturation = lightCfg.Saturation
	grade.TintColor = rgb(lightCfg.Tint)
end

local loadRelief = scenario.relief
local ctx = MapContext.new(index, state, if loadRelief then loadRelief() else nil)

-- Renderers ---------------------------------------------------------------------------------

local renderer: RendererTypes.Renderer
local buildMs = 0
local onRendererBuilt: (() -> ())? = nil -- set once the views that follow the renderer exist

-- Big maps (the world map) only fit the tiled renderer: one editable image is at most 1024 x 1024
-- and one part at most 2048 studs, and per-province parts would be far too many.
local bigMap = ctx.map.width > 1024 or ctx.map.height > 1024 or #ctx.map.provinces > 600

local function buildRenderer(kind: string)
	local started = os.clock()
	local built: RendererTypes.Renderer? = nil
	if bigMap or kind == "tiles" then
		built = RendererTiles.new(ctx)
	elseif kind == "image" then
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
	if onRendererBuilt then
		onRendererBuilt()
	end
end

buildRenderer(Config.Map.Renderer)

local function kindOf(r: RendererTypes.Renderer): string
	return if r.name == "meshes (A)" then "meshes" elseif r.name == "tiles (C)" then "tiles" else "image"
end

local function switchRenderer()
	-- Small maps cycle A -> B -> C; big maps only have C, so this just rebuilds it.
	local order = { meshes = "image", image = "tiles", tiles = "meshes" }
	local next = order[kindOf(renderer)]
	renderer:destroy()
	buildRenderer(next)
end

-- Watchdog (playtest #32): in multi-window Studio tests the map surface sometimes vanished until
-- the renderer was rebuilt. Log why and rebuild the same renderer, so the next test shows the cause.
task.spawn(function()
	while true do
		task.wait(2)
		local called, ok, reason = pcall(renderer.alive, renderer)
		if not called then
			ok, reason = false, tostring(ok)
		end
		if not ok then
			local camera = workspace.CurrentCamera
			warn(
				`[client] map renderer {renderer.name} lost ({reason}); rebuilding. Camera {camera.CameraType.Name} at {camera.CFrame.Position}`
			)
			if not ctx.root:IsDescendantOf(workspace) then
				ctx.root.Parent = workspace
			end
			local kind = kindOf(renderer)
			pcall(function()
				renderer:destroy()
			end)
			buildRenderer(kind)
		end
	end
end)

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

-- Divisions: counters, selection and move orders (#29).
local function hudLabel(name: string, anchor: Vector2, position: UDim2, textSize: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.AnchorPoint = anchor
	l.Position = position
	l.Size = UDim2.fromOffset(0, textSize + 14)
	l.AutomaticSize = Enum.AutomaticSize.X
	l.BackgroundColor3 = Color3.fromRGB(38, 34, 30)
	l.BackgroundTransparency = 0.15
	l.TextColor3 = Color3.fromRGB(235, 228, 210)
	l.Font = Enum.Font.GothamMedium
	l.TextSize = textSize
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.Parent = l
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = l
	l.Parent = gui
	return l
end

-- Bottom center, clear of the toolbar (top right), scores (top left) and province panel.
local hint = hudLabel("OrderHint", Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -12), 15)
local clock = hudLabel("Clock", Vector2.new(0, 0), UDim2.fromOffset(12, 8), 15)
local counters =
	UnitCounters.new(ctx, units, eraPack.templates, gui.Parent :: Instance, Config.Counters.DefaultStyle)
local army = ArmyControl.new(ctx, index, units, counters, hint)
local battlePlans = BattlePlans.new(ctx, plans, function()
	return army.nation
end)
local scoreboard = Scoreboard.new(gui, index, function()
	return army.nation
end)
scoreboard.changed:connect(function(info: Scoreboard.MatchInfo)
	army:setWars(info.wars or {})
end)
remotes.Notice.OnClientEvent:Connect(function(message: unknown)
	if typeof(message) == "string" then
		army:notify(message)
	end
end)

-- Game date from the scenario start date and the server's game hour.
local year, month, day = string.match(scenario.startDate, "^(%d+)-(%d+)-(%d+)$")
local startTime = DateTime.fromUniversalTime(tonumber(year) or 1939, tonumber(month) or 9, tonumber(day) or 1)
local function refreshClock()
	local now = DateTime.fromUnixTimestamp(startTime.UnixTimestamp + units.hour * 3600)
	clock.Text = now:FormatUniversalTime("D MMM YYYY, HH:00", "en-us")
end
units.changed:connect(refreshClock)
refreshClock()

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

local function onMapTap(screen: Vector2)
	local ray = workspace.CurrentCamera:ScreenPointToRay(screen.X, screen.Y)
	local id = ctx:pick(ray)
	if army:hasSelection() then
		army:tapProvince(id) -- with divisions selected, a tap on the map is a move order
		return
	end
	selectProvince(if id == selected then 0 else id)
end
camera.tapped:connect(onMapTap)

-- Ground view: walk on the map and see units as miniatures (docs/design/19-ground-view.md).
KitRegistry.preload()
local models = UnitModels.new(ctx, counters, eraPack.templates)
local props = MapProps.new(ctx)
local _mapLabels = MapLabels.new(ctx, gui.Parent :: Instance)
local ground = GroundView.new(camera, counters, models, function(wx: number, wz: number): number
	return ctx:groundY(wx, wz)
end)
ground.tapped:connect(onMapTap)

-- Battles: squads fight it out close up (tactical zoom below the flat map, or walking); crossed
-- swords further out.
local battleMarkers = BattleMarkers.new(ctx, counters)
local function updateBattleViews()
	-- Above Config.Camera.FlatAbove the camera looks straight down and the renderer draws the map
	-- flat on screen, so it shows at every graphics quality (playtest #32, H4, round 5). That GUI
	-- covers 3D objects: squads, outline and plans switch to their screen forms while it shows.
	local flat = camera.flat and ground.mode == "map"
	local setFlat = renderer.setFlat
	if setFlat then
		setFlat(renderer, flat)
	end
	local flatDrawn = flat and setFlat ~= nil
	local tactical = camera.zoomLevel == "tactical"
	local squads = ground.mode == "ground" or (tactical and not flatDrawn)
	models:setZoomVisible(ground.mode == "map" and tactical and not flatDrawn)
	battleMarkers:setVisible(not squads)
	counters:setClustering(not (ground.mode == "ground" or tactical))
	counters:setLift(if squads then Config.Ground.CounterLift else 0)
	outline:setGround(ground.mode == "ground")
	outline:setFlat(flatDrawn)
	props:setActive(not flatDrawn)
	-- Plans are screen lines in the whole map view (round 4, H16).
	battlePlans:setFlat(ground.mode == "map")
end
camera.zoomLevelChanged:connect(updateBattleViews)
camera.flatChanged:connect(updateBattleViews)
ground.modeChanged:connect(updateBattleViews)
onRendererBuilt = updateBattleViews
updateBattleViews()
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
		return renderer:instanceCount() + props:instanceCount()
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
-- Leave the top-left corner to the date and scores; buttons wrap onto a second row on narrow
-- screens instead of running off the left edge (playtest B9).
toolbar.Size = UDim2.new(1, -260, 0, 40)
toolbar.AutomaticSize = Enum.AutomaticSize.Y
toolbar.BackgroundTransparency = 1
toolbar.Parent = gui
local toolbarLayout = Instance.new("UIListLayout")
toolbarLayout.FillDirection = Enum.FillDirection.Horizontal
toolbarLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
toolbarLayout.Wraps = true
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
if devTools and Config.Dev.DebugButtons then
	button("Renderer", switchRenderer)
end

-- Dev tools only: Pause and Speed for testing. Live PvP matches run at a fixed speed.
if devTools and Config.Dev.ClockControls then
	local pauseButton = button("Pause", function()
		remotes.SetSpeed:FireServer(0)
	end)
	local speedButton = button("Speed 1x", function()
		local options = Config.Clock.SpeedOptions
		local current = if scoreboard.info then scoreboard.info.speed else 1
		local i = table.find(options, current) or 1
		remotes.SetSpeed:FireServer(options[i % #options + 1])
	end)
	scoreboard.changed:connect(function(info)
		pauseButton.Text = if info.paused then "Resume" else "Pause"
		speedButton.Text = `Speed {info.speed}x`
	end)
end

if Config.Ground.Enabled then
	local walkButton: TextButton
	walkButton = button("Walk (V)", function()
		ground:toggle()
	end)
	ground.modeChanged:connect(function(mode)
		walkButton.Text = if mode == "ground" then "Map view (V)" else "Walk (V)"
	end)
end

-- Counter style toggle (cosmetic). Paid styles will check pass ownership confirmed by the server;
-- until those exist, only the free styles are listed. Kept for this session only for now.
local function ownsPass(_passId: number): boolean
	return false
end
local symbolsButton: TextButton
symbolsButton = button(`Symbols: {CounterStyles.byId[counters.styleId].name}`, function()
	local nextStyle = CounterStyles.nextUsable(counters.styleId, ownsPass)
	counters:setStyle(nextStyle.id)
	symbolsButton.Text = `Symbols: {nextStyle.name}`
	remotes.Settings:FireServer("counterStyle", nextStyle.id)
end)

-- Saved settings arrive once after joining (src/server/PlayerSettings.luau).
remotes.Settings.OnClientEvent:Connect(function(saved: { [string]: any })
	local style = CounterStyles.byId[if type(saved) == "table" then saved.counterStyle or "" else ""]
	if style and CounterStyles.usable(style, ownsPass) then
		counters:setStyle(style.id)
		symbolsButton.Text = `Symbols: {style.name}`
	end
end)

-- National focus panel (F). Only for eras with a focus pack.
local focusModule = eraFolder:FindFirstChild("focus")
local focusPanel: FocusPanel.FocusPanel? = nil
if focusModule and focusModule:IsA("ModuleScript") then
	local pack = require(focusModule) :: any
	local panelGui = Instance.new("ScreenGui")
	panelGui.Name = "FocusUI"
	panelGui.ResetOnSpawn = false
	panelGui.DisplayOrder = 5
	-- Sibling: with the default Global behaviour every label and card (ZIndex 1) drew under
	-- the panel's own background (ZIndex 10), so the panel read as an empty dark box (#32, I1).
	panelGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	panelGui.Parent = gui.Parent
	local created = FocusPanel.new(panelGui, pack, function(kind: string, id: string?)
		remotes.FocusOrder:FireServer(kind, id)
	end)
	focusPanel = created
	local focusButton = button("Focus (F)", function()
		created:toggle()
	end)
	local toast = hudLabel("FocusToast", Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 56), 16)
	toast.Visible = false
	local toastToken = 0
	created.completed.Event:Connect(function(name: string)
		toast.Text = `Focus complete: {name}`
		toast.Visible = true
		toastToken += 1
		local token = toastToken
		task.delay(5, function()
			if token == toastToken then
				toast.Visible = false
			end
		end)
	end)
	remotes.Focus.OnClientEvent:Connect(function(view: FocusPanel.View)
		created:setView(view)
		focusButton.Text = if view.current ~= "" then "Focus (F) ●" else "Focus (F)"
	end)
	local function readNation()
		local nation = index.nations[army.nation]
		created:setNation(if nation then nation.tag else nil, if nation then nation.name else nil)
	end
	Players.LocalPlayer:GetAttributeChangedSignal("Nation"):Connect(readNation)
	readNation()
	scoreboard.changed:connect(function(info: Scoreboard.MatchInfo)
		local atWarWithMajor = false
		local wars: { { number } } = info.wars or {}
		for _, pair in wars do
			local other = if pair[1] == army.nation
				then pair[2]
				elseif pair[2] == army.nation then pair[1]
				else 0
			local n = index.nations[other]
			atWarWithMajor = atWarWithMajor or (n ~= nil and n.major ~= false)
		end
		created:setConditions({ at_war_with_major = atWarWithMajor })
	end)
end

-- Studio only: give the selected province to the next nation, to test replication (#15, #16).
local function devCycleOwner()
	local province = index.map.provinces[selected]
	if not province or province.kind ~= "land" then
		return
	end
	local nextOwner = state.owners[selected] % #index.nations + 1
	remotes.DevSetOwner:FireServer(selected, nextOwner)
end
if devTools and Config.Dev.DebugButtons then
	button("Dev: next owner", devCycleOwner)
end

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.F3 then
		overlay:toggle()
	elseif input.KeyCode == Enum.KeyCode.F and focusPanel then
		focusPanel:toggle()
	elseif input.KeyCode == Enum.KeyCode.F2 and devTools and Config.Dev.DebugButtons then
		switchRenderer()
	elseif input.KeyCode == Enum.KeyCode.G and devTools and Config.Dev.DebugButtons then
		devCycleOwner()
	end
end)

-- Nation picker (Config.Match.PickNation): every joining player picks a free nation; the AI plays
-- the rest. The server sets "PickingNation" while the picker should show.
local localPlayer = Players.LocalPlayer
local picker: NationPicker.NationPicker
picker = NationPicker.new(gui.Parent :: Instance, index, scenario.seatOrder, function(nation: number)
	picker:setMessage("")
	remotes.PickNation:FireServer(nation)
end)
local function refreshPicker()
	local unavailable: { [number]: string } = {}
	local info = scoreboard.info
	if info then
		for nation, gone in info.capitulated do
			if gone then
				unavailable[nation] = "Surrendered"
			end
		end
	end
	for _, other in Players:GetPlayers() do
		local nation = other:GetAttribute("Nation")
		if other ~= localPlayer and typeof(nation) == "number" and nation > 0 then
			unavailable[nation] = `Taken by {other.DisplayName}`
		end
	end
	picker:setUnavailable(unavailable)
	picker:setVisible(localPlayer:GetAttribute("PickingNation") == true)
end
local function watchPlayer(other: Player)
	other:GetAttributeChangedSignal("Nation"):Connect(refreshPicker)
end
for _, other in Players:GetPlayers() do
	watchPlayer(other)
end
Players.PlayerAdded:Connect(function(other)
	watchPlayer(other)
	refreshPicker()
end)
Players.PlayerRemoving:Connect(function()
	task.defer(refreshPicker)
end)
localPlayer:GetAttributeChangedSignal("PickingNation"):Connect(refreshPicker)
scoreboard.changed:connect(function()
	if localPlayer:GetAttribute("PickingNation") == true then
		refreshPicker()
	end
end)
remotes.Notice.OnClientEvent:Connect(function(message: unknown)
	if typeof(message) == "string" and localPlayer:GetAttribute("PickingNation") == true then
		picker:setMessage(message) -- e.g. "already taken": the hint is hidden behind the picker
	end
end)
refreshPicker()

-- Start as an avatar standing at your capital once you have a nation (Config.Ground.StartWalking).
-- Scrolling out, or V, switches to the map view.
local startedWalking = false
local function startAtCapital()
	local nation = localPlayer:GetAttribute("Nation")
	if startedWalking or typeof(nation) ~= "number" or nation <= 0 then
		return
	end
	startedWalking = true
	local def = index.nations[nation]
	local capital = if def then index.map.provinces[def.capital] else nil
	if capital then
		camera:lookAt(capital.center[1] * ctx.studsPerPixel, capital.center[2] * ctx.studsPerPixel, 220)
	end
	if Config.Ground.Enabled and Config.Ground.StartWalking and ground.mode == "map" then
		ground:setMode("ground")
	end
end
localPlayer:GetAttributeChangedSignal("Nation"):Connect(startAtCapital)
startAtCapital()
