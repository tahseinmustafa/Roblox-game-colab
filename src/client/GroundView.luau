--!strict
-- Ground view (docs/design/19-ground-view.md): walk on the map as an avatar and see units as
-- miniatures, then zoom out to the strategic map camera. Scroll out past the avatar camera's
-- maximum distance (or pinch out) to switch to the map; on the map, scroll in at the lowest
-- height to switch back. V or the Walk / Map button toggles directly. Orders work the same in
-- both views: taps go through the same handler.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Remotes = require(Shared.Net.Remotes)
local Signal = require(Shared.Signal)
local MapCamera = require(script.Parent.MapCamera)
local UnitCounters = require(script.Parent.MapView.UnitCounters)
local UnitModels = require(script.Parent.MapView.UnitModels)

export type Mode = "map" | "ground"

export type GroundView = {
	mode: Mode,
	modeChanged: Signal.Signal<Mode>,
	tapped: Signal.Signal<Vector2>, -- taps on the map while walking
	setMode: (self: GroundView, mode: Mode) -> (),
	toggle: (self: GroundView) -> (),
}

local GroundView = {}

local DRAG_THRESHOLD = 8

-- The default PlayerModule's controls, if this place has one in PlayerScripts. Newer places
-- load the default controls elsewhere, so never wait for it: WaitForChild here blocked
-- switching back to the map forever (playtest #32, G5 and G8).
local function controls(): any?
	local scripts = Players.LocalPlayer:FindFirstChild("PlayerScripts")
	local module = if scripts then scripts:FindFirstChild("PlayerModule") else nil
	if not module or not module:IsA("ModuleScript") then
		return nil
	end
	local ok, result = pcall(function()
		return (require(module) :: any):GetControls()
	end)
	return if ok then result else nil
end

function GroundView.new(
	mapCamera: MapCamera.MapCamera,
	counters: UnitCounters.UnitCounters,
	models: UnitModels.UnitModels,
	groundY: ((number, number) -> number)?
): GroundView
	local player = Players.LocalPlayer
	local remotes = Remotes.get()
	local cfg = Config.Ground
	local self = {
		mode = "map" :: Mode,
		modeChanged = Signal.new() :: Signal.Signal<Mode>,
		tapped = Signal.new() :: Signal.Signal<Vector2>,
	}

	local function humanoid(): Humanoid?
		local character = player.Character
		return if character then character:FindFirstChildOfClass("Humanoid") else nil
	end

	-- Without the PlayerModule the avatar is held still instead, so WASD only pans the map.
	local defaultJump: number? = nil
	local function setControls(enabled: boolean)
		local c = controls()
		if c then
			if enabled then
				c:Enable()
			else
				c:Disable()
			end
		end
		local h = humanoid()
		if h then
			defaultJump = defaultJump or h.JumpHeight
			h.WalkSpeed = if enabled then cfg.WalkSpeed else 0
			h.JumpHeight = if enabled then defaultJump :: number else 0
		end
	end

	local function enterGround()
		-- The server spawns a new avatar at this point (else at the capital).
		remotes.Avatar:FireServer(true, mapCamera.focus)
		local character = player.Character or player.CharacterAdded:Wait()
		local h = character:WaitForChild("Humanoid", 10) :: Humanoid?
		if not h or self.mode ~= "ground" then
			return
		end
		-- Walk where the map camera was looking, not back at the capital (playtest #32 round 7).
		-- Walking gives no advantage (Avatars.luau), so the avatar may simply move there.
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local focus = mapCamera.focus
		local elevY = if groundY then groundY(focus.X, focus.Y) else 0
		if root and (Vector2.new(root.Position.X, root.Position.Z) - focus).Magnitude > cfg.MaxZoom * 2 then
			character:PivotTo(CFrame.new(focus.X, math.max(0, elevY) + 4, focus.Y))
		end
		mapCamera:setEnabled(false)
		player.CameraMinZoomDistance = cfg.MinZoom
		player.CameraMaxZoomDistance = cfg.MaxZoom
		local camera = workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Custom
		camera.CameraSubject = h
		setControls(true)
		counters:setLift(cfg.CounterLift)
		models:setVisible(true)
	end

	local function enterMap()
		setControls(false)
		models:setVisible(false)
		counters:setLift(0)
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		if root then
			mapCamera:lookAt(root.Position.X, root.Position.Z, Config.Camera.MinHeight * 1.5)
		end
		mapCamera:setEnabled(true)
	end

	local function setMode(_: GroundView, mode: Mode)
		if mode == self.mode or not cfg.Enabled then
			return
		end
		self.mode = mode
		if mode == "ground" then
			task.spawn(enterGround)
		else
			enterMap()
		end
		self.modeChanged:fire(mode)
	end

	local function cameraDistance(): number
		local camera = workspace.CurrentCamera
		return (camera.CFrame.Position - camera.Focus.Position).Magnitude
	end

	-- Scroll transitions between the two cameras.
	UserInputService.InputChanged:Connect(function(input: InputObject, processed: boolean)
		if processed or input.UserInputType ~= Enum.UserInputType.MouseWheel then
			return
		end
		if self.mode == "ground" and input.Position.Z < 0 and cameraDistance() >= cfg.MaxZoom - 1 then
			setMode(self :: any, "map")
		elseif
			self.mode == "map"
			and input.Position.Z > 0
			and mapCamera.height <= Config.Camera.MinHeight + 0.01
			and humanoid()
		then
			setMode(self :: any, "ground")
		end
	end)
	UserInputService.TouchPinch:Connect(
		function(
			_positions: { Vector2 },
			scale: number,
			_velocity: number,
			state: Enum.UserInputState,
			processed: boolean
		)
			if processed or state ~= Enum.UserInputState.Change then
				return
			end
			if self.mode == "ground" and scale < 0.8 and cameraDistance() >= cfg.MaxZoom - 1 then
				setMode(self :: any, "map")
			end
		end
	)

	-- Taps while walking (the map camera handles taps in the map view).
	local pressStart: Vector2? = nil
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or self.mode ~= "ground" then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			pressStart = Vector2.new(input.Position.X, input.Position.Y)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			and pressStart
			and self.mode == "ground"
		then
			local p = Vector2.new(input.Position.X, input.Position.Y)
			if (p - pressStart).Magnitude <= DRAG_THRESHOLD then
				self.tapped:fire(pressStart)
			end
		end
		pressStart = nil
	end)
	UserInputService.TouchTap:Connect(function(positions: { Vector2 }, processed: boolean)
		if not processed and self.mode == "ground" and positions[1] then
			self.tapped:fire(positions[1])
		end
	end)
	-- V toggles between the views.
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.V then
			setMode(self :: any, if self.mode == "map" then "ground" else "map")
		end
	end)

	-- The map view starts with the avatar's controls off, so WASD pans the map.
	player.CharacterAdded:Connect(function()
		if self.mode == "map" then
			task.defer(setControls, false)
		end
	end)

	local view = self :: any
	view.setMode = setMode
	function view.toggle(_: GroundView)
		setMode(view, if self.mode == "map" then "ground" else "map")
	end
	return view :: GroundView
end

return GroundView
