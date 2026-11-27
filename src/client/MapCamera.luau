--!strict
-- Map camera (issue #13): drag to pan, wheel or pinch to zoom, WASD/arrows and Q/E on keyboard.
-- Touch first. Fires `zoomLevelChanged` when crossing strategic / operational / tactical.
-- Taps and clicks that did not drag fire `tapped` with the screen position, for selection.

local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Signal = require(Shared.Signal)

export type ZoomLevel = "strategic" | "operational" | "tactical"

export type MapCamera = {
	focus: Vector2, -- world X, Z the camera looks at
	height: number,
	zoomLevel: ZoomLevel,
	zoomLevelChanged: Signal.Signal<ZoomLevel>,
	tapped: Signal.Signal<Vector2>,
	enabled: boolean, -- false while the ground view (walking avatar) owns the camera
	flat: boolean, -- looking straight down (strategic zoom); the map may be drawn flat on screen
	flatChanged: Signal.Signal<boolean>,
	setEnabled: (self: MapCamera, enabled: boolean) -> (),
	lookAt: (self: MapCamera, worldX: number, worldZ: number, height: number?) -> (),
}

local MapCamera = {}

local DRAG_THRESHOLD = 8 -- screen pixels before a press becomes a drag
local WHEEL_STEP = 0.85 -- height multiplier per wheel notch

-- Zoom levels scale with studs per map pixel, so they mean the same map detail on every map.
local function levelFor(height: number): ZoomLevel
	local scale = Config.studsPerPixel()
	if height < Config.Camera.TacticalBelow * scale then
		return "tactical"
	elseif height < Config.Camera.OperationalBelow * scale then
		return "operational"
	end
	return "strategic"
end

-- worldWidth/worldDepth: map size in studs.
function MapCamera.start(worldWidth: number, worldDepth: number): MapCamera
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable

	local cfg = Config.Camera
	-- Big maps may zoom out further, far enough to see about a third of the world map at once.
	local maxHeight = math.max(cfg.MaxHeight, math.max(worldWidth, worldDepth) * 0.4)
	local initialHeight = math.clamp(
		math.max(worldWidth, worldDepth) * 0.75,
		cfg.MinHeight,
		cfg.MaxHeight * Config.studsPerPixel()
	)
	local self = {
		focus = Vector2.new(worldWidth / 2, worldDepth / 2),
		height = initialHeight,
		zoomLevel = levelFor(initialHeight),
		zoomLevelChanged = Signal.new(),
		tapped = Signal.new(),
		enabled = true,
		flat = false,
		flatChanged = Signal.new(),
	} :: MapCamera

	local function clampFocus()
		self.focus =
			Vector2.new(math.clamp(self.focus.X, 0, worldWidth), math.clamp(self.focus.Y, 0, worldDepth))
	end

	local function setHeight(height: number)
		self.height = math.clamp(height, cfg.MinHeight, maxHeight)
		local level: ZoomLevel = levelFor(self.height) :: ZoomLevel
		if level ~= self.zoomLevel then
			self.zoomLevel = level
			self.zoomLevelChanged:fire(level)
		end
	end

	local flatAt = math.min(cfg.FlatAbove, cfg.OperationalBelow * Config.studsPerPixel())
	local flatFrom = flatAt * cfg.TiltFull
	local function tilt(): number
		return cfg.Tilt * math.clamp((flatAt - self.height) / (flatAt - flatFrom), 0, 1)
	end

	local function cameraPosition(): Vector3
		return Vector3.new(self.focus.X, self.height, self.focus.Y + self.height * tilt())
	end

	-- North stays up on screen at every tilt, straight down included (where the default up
	-- vector would be parallel to the view).
	local NORTH = Vector3.new(0, 0, -1)
	local function frame(): CFrame
		local flat = tilt() == 0
		if flat ~= self.flat then
			self.flat = flat
			self.flatChanged:fire(flat)
		end
		return CFrame.lookAt(cameraPosition(), Vector3.new(self.focus.X, 0, self.focus.Y), NORTH)
	end

	-- World studs per screen pixel at the focus point.
	local function studsPerScreenPixel(): number
		local distance = (cameraPosition() - Vector3.new(self.focus.X, 0, self.focus.Y)).Magnitude
		local viewportHeight = math.max(camera.ViewportSize.Y, 1)
		return 2 * distance * math.tan(math.rad(camera.FieldOfView) / 2) / viewportHeight
	end

	local function panByScreen(delta: Vector2)
		local scale = studsPerScreenPixel()
		self.focus -= Vector2.new(delta.X * scale, delta.Y * scale)
		clampFocus()
	end

	-- Ground point under a screen position, so zooming keeps that point under the cursor.
	local function groundAt(screen: Vector2): Vector2?
		local ray = camera:ScreenPointToRay(screen.X, screen.Y)
		if math.abs(ray.Direction.Y) < 1e-6 then
			return nil
		end
		local t = -ray.Origin.Y / ray.Direction.Y
		if t < 0 then
			return nil
		end
		local hit = ray.Origin + ray.Direction * t
		return Vector2.new(hit.X, hit.Z)
	end

	local function zoomAt(screen: Vector2?, newHeight: number)
		local before = if screen then groundAt(screen) else nil
		setHeight(newHeight)
		if before and screen then
			camera.CFrame = frame()
			local after = groundAt(screen)
			if after then
				self.focus += before - after
				clampFocus()
			end
		end
	end

	-- Mouse: press, drag to pan, release without drag = tap.
	local pressStart: Vector2? = nil
	local lastMouse: Vector2? = nil
	local dragging = false

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not self.enabled then
			return
		end
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.MouseButton2
		then
			local p = Vector2.new(input.Position.X, input.Position.Y)
			pressStart, lastMouse, dragging = p, p, false
		end
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject, processed: boolean)
		if not self.enabled then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement and pressStart and lastMouse then
			local p = Vector2.new(input.Position.X, input.Position.Y)
			if not dragging and (p - pressStart).Magnitude > DRAG_THRESHOLD then
				dragging = true
			end
			if dragging then
				panByScreen(p - lastMouse)
			end
			lastMouse = p
		elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
			local p = Vector2.new(input.Position.X, input.Position.Y)
			zoomAt(p, self.height * (WHEEL_STEP ^ input.Position.Z))
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and pressStart and not dragging then
			self.tapped:fire(pressStart)
		end
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.MouseButton2
		then
			pressStart, lastMouse, dragging = nil, nil, false
		end
	end)

	-- Touch: one-finger pan, pinch zoom, tap.
	local lastPan: Vector2? = nil
	UserInputService.TouchPan:Connect(
		function(
			_positions: { Vector2 },
			translation: Vector2,
			_velocity: Vector2,
			state: Enum.UserInputState,
			processed: boolean
		)
			if processed or not self.enabled then
				return
			end
			if state == Enum.UserInputState.Begin then
				lastPan = translation
			elseif lastPan then
				panByScreen(translation - lastPan)
				lastPan = translation
			end
			if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
				lastPan = nil
			end
		end
	)

	local pinchStartHeight = self.height
	UserInputService.TouchPinch:Connect(
		function(
			positions: { Vector2 },
			scale: number,
			_velocity: number,
			state: Enum.UserInputState,
			processed: boolean
		)
			if processed or not self.enabled then
				return
			end
			if state == Enum.UserInputState.Begin then
				pinchStartHeight = self.height
			elseif scale > 0 then
				local center: Vector2? = nil
				if #positions >= 2 then
					center = (positions[1] + positions[2]) / 2
				end
				zoomAt(center, pinchStartHeight / scale)
			end
		end
	)

	UserInputService.TouchTap:Connect(function(positions: { Vector2 }, processed: boolean)
		if not processed and self.enabled and positions[1] then
			self.tapped:fire(positions[1])
		end
	end)

	-- Keyboard: WASD / arrows pan, Q/E zoom.
	local held: { [Enum.KeyCode]: boolean } = {}
	local KEYS = {
		Enum.KeyCode.W,
		Enum.KeyCode.A,
		Enum.KeyCode.S,
		Enum.KeyCode.D,
		Enum.KeyCode.Up,
		Enum.KeyCode.Down,
		Enum.KeyCode.Left,
		Enum.KeyCode.Right,
		Enum.KeyCode.Q,
		Enum.KeyCode.E,
	}
	local function bindKeys()
		ContextActionService:BindAction(
			"MapCameraKeys",
			function(_, inputState: Enum.UserInputState, input: InputObject)
				held[input.KeyCode] = inputState == Enum.UserInputState.Begin
				return Enum.ContextActionResult.Sink
			end,
			false,
			table.unpack(KEYS)
		)
	end
	bindKeys()

	RunService:BindToRenderStep("MapCamera", Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		if not self.enabled then
			return
		end
		local move = Vector2.zero
		if held[Enum.KeyCode.W] or held[Enum.KeyCode.Up] then
			move += Vector2.new(0, -1)
		end
		if held[Enum.KeyCode.S] or held[Enum.KeyCode.Down] then
			move += Vector2.new(0, 1)
		end
		if held[Enum.KeyCode.A] or held[Enum.KeyCode.Left] then
			move += Vector2.new(-1, 0)
		end
		if held[Enum.KeyCode.D] or held[Enum.KeyCode.Right] then
			move += Vector2.new(1, 0)
		end
		if move.Magnitude > 0 then
			local speed = cfg.PanKeysSpeed * camera.ViewportSize.Y * studsPerScreenPixel()
			self.focus += move.Unit * speed * dt
			clampFocus()
		end
		if held[Enum.KeyCode.Q] then
			setHeight(self.height * (1 + 1.5 * dt))
		elseif held[Enum.KeyCode.E] then
			setHeight(self.height / (1 + 1.5 * dt))
		end

		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = frame()
	end)

	-- The ground view takes the camera and WASD while walking; the map camera gives both back.
	function self.setEnabled(_: MapCamera, enabled: boolean)
		if enabled == self.enabled then
			return
		end
		self.enabled = enabled
		table.clear(held)
		pressStart, lastMouse, dragging, lastPan = nil, nil, false, nil
		if enabled then
			bindKeys()
			camera.CameraType = Enum.CameraType.Scriptable
		else
			ContextActionService:UnbindAction("MapCameraKeys")
		end
	end

	-- Jump the view to a world point (used when leaving the ground view).
	function self.lookAt(_: MapCamera, worldX: number, worldZ: number, height: number?)
		self.focus = Vector2.new(worldX, worldZ)
		clampFocus()
		if height then
			setHeight(height)
		end
	end

	return self
end

return MapCamera
