--!strict
-- Selecting and ordering divisions (issues #29, #30). Tap a counter to select it (Shift, or the
-- "Add units" button on touch, adds to the selection), then tap a province to move there; or drag
-- a counter onto a province. With divisions selected, "Hold front" then a tap on enemy land makes
-- them an army holding the front against that nation; "Attack" then a tap on an enemy province
-- adds an offensive arrow to it. Tap a selected counter again, press "Clear", or press X or
-- Backspace to deselect (Escape belongs to the Roblox menu). The client only sends intents.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared.Net.Remotes)
local Scenario = require(Shared.Map.Scenario)
local MapContext = require(script.Parent.MapView.MapContext)
local UnitClient = require(script.Parent.UnitClient)
local UnitCounters = require(script.Parent.MapView.UnitCounters)

export type Mode = "move" | "front" | "offensive"

export type ArmyControl = {
	nation: number,
	mode: Mode,
	selected: { [number]: boolean },
	hasSelection: (self: ArmyControl) -> boolean,
	-- Called for a tap on the map. Returns true if it became a move order.
	tapProvince: (self: ArmyControl, province: number) -> boolean,
	clear: (self: ArmyControl) -> (),
	-- Wars as nation pairs, from the match info, so bad Hold front / Attack taps get feedback.
	setWars: (self: ArmyControl, wars: { { number } }) -> (),
	-- Show a short message in the hint for a few seconds (e.g. the server's Notice).
	notify: (self: ArmyControl, message: string) -> (),
}

local ArmyControl = {}

local DRAG_THRESHOLD = 12 -- pixels

local function pointer(input: InputObject): Vector2
	return Vector2.new(input.Position.X, input.Position.Y)
end

function ArmyControl.new(
	ctx: MapContext.MapContext,
	index: Scenario.Index,
	unitClient: UnitClient.UnitClient,
	counters: UnitCounters.UnitCounters,
	hint: TextLabel
): ArmyControl
	local remotes = Remotes.get()
	local player = Players.LocalPlayer
	local self = {
		nation = 0,
		mode = "move" :: Mode,
		selected = {} :: { [number]: boolean },
	}

	local adding = false -- touch-friendly "Add units" toggle, same as holding Shift
	local enemies: { [number]: boolean } = {}
	local notice: string? = nil -- one-off feedback shown in the hint until the next change
	local noticeToken = 0

	-- Plan buttons just above the hint (bottom center), shown while divisions are selected.
	local bar = Instance.new("Frame")
	bar.Name = "PlanButtons"
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -54)
	bar.Size = UDim2.fromOffset(0, 40)
	bar.AutomaticSize = Enum.AutomaticSize.X
	bar.BackgroundTransparency = 1
	bar.Visible = false
	bar.Parent = hint.Parent
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 6)
	layout.Parent = bar
	local modeButtons: { [string]: TextButton } = {}
	local IDLE_COLOR, ACTIVE_COLOR = Color3.fromRGB(38, 34, 30), Color3.fromRGB(120, 92, 40)

	local function selectedIds(): { number }
		local ids = {}
		for id in self.selected do
			if unitClient.units[id] then
				table.insert(ids, id)
			end
		end
		table.sort(ids)
		return ids
	end

	local function refreshHint()
		local n = #selectedIds()
		bar.Visible = n > 0
		if n == 0 then
			self.mode = "move"
			adding = false
		end
		for mode, b in modeButtons do
			local active = if mode == "add" then adding else mode == self.mode
			b.BackgroundColor3 = if active then ACTIVE_COLOR else IDLE_COLOR
		end
		local divisions = `{n} division{if n == 1 then "" else "s"}`
		if notice then
			hint.Text = notice
		elseif self.nation == 0 and player:GetAttribute("PickingNation") == true then
			hint.Text = "Pick a nation to play"
		elseif self.nation == 0 then
			hint.Text = "Spectating: every nation is taken"
		elseif player:GetAttribute("Surrendered") == true then
			hint.Text =
				`{index.nations[self.nation].name} has surrendered. You can watch the rest of the match.`
		elseif n == 0 and player:GetAttribute("AIAssist") == true then
			hint.Text =
				`Playing {index.nations[self.nation].name}. The AI commands your army until your first order.`
		elseif n == 0 then
			hint.Text = `Playing {index.nations[self.nation].name}. Tap one of your counters to select it.`
		elseif self.mode == "front" then
			hint.Text = `{divisions}: tap enemy land to hold the front against that nation.`
		elseif self.mode == "offensive" then
			hint.Text = `{divisions}: tap the enemy province to attack toward.`
		else
			hint.Text = `{divisions} selected. Tap a province to move, or drag a counter.`
		end
	end

	local function modeButton(mode: Mode | "add" | "clear", text: string, order: number)
		local b = Instance.new("TextButton")
		b.LayoutOrder = order
		b.Size = UDim2.fromOffset(0, 40)
		b.AutomaticSize = Enum.AutomaticSize.X
		b.BackgroundColor3 = IDLE_COLOR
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
		b.Activated:Connect(function()
			notice = nil
			if mode == "add" then
				adding = not adding
			elseif mode == "clear" then
				table.clear(self.selected)
				counters:setSelection(self.selected)
			else
				self.mode = mode :: Mode
			end
			refreshHint()
		end)
		b.Parent = bar
		modeButtons[mode] = b
	end
	modeButton("move", "Move", 1)
	modeButton("front", "Hold front", 2)
	modeButton("offensive", "Attack", 3)
	modeButton("add", "Add units", 4)
	modeButton("clear", "Clear", 5)

	-- Show a short message in the hint for a few seconds.
	local function tell(message: string)
		notice = message
		noticeToken += 1
		local token = noticeToken
		refreshHint()
		task.delay(4, function()
			if noticeToken == token then
				notice = nil
				refreshHint()
			end
		end)
	end

	local function setSelected(ids: { number }, add: boolean)
		if not add then
			table.clear(self.selected)
		end
		for _, id in ids do
			self.selected[id] = true
		end
		counters:setSelection(self.selected)
		refreshHint()
	end

	local function sendMove(ids: { number }, province: number): boolean
		if #ids == 0 or province == 0 then
			return false
		end
		local p = index.map.provinces[province]
		if not p then
			return false
		elseif p.kind ~= "land" then
			-- Divisions move over land only (playtest #32 round 4: a sea tap said nothing).
			tell("That is sea. Divisions move over land only.")
			return true
		end
		remotes.OrderMove:FireServer(ids, province)
		return true
	end

	local function provinceAt(screen: Vector2): number
		local ray = workspace.CurrentCamera:ScreenPointToRay(screen.X, screen.Y)
		return ctx:pick(ray)
	end

	-- Press on a counter: a short press selects, a drag orders.
	local press: { group: UnitCounters.Group, start: Vector2, input: InputObject, dragging: boolean }? = nil

	counters.pressed:connect(function(group: UnitCounters.Group, input: InputObject)
		press = { group = group, start = pointer(input), input = input, dragging = false }
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject)
		local p = press
		if not p then
			return
		end
		local moving = input.UserInputType == Enum.UserInputType.MouseMovement
			or (input.UserInputType == Enum.UserInputType.Touch and input == p.input)
		if not moving then
			return
		end
		local at = pointer(input)
		if not p.dragging and (at - p.start).Magnitude > DRAG_THRESHOLD and p.group.nation == self.nation then
			p.dragging = true
		end
		if p.dragging then
			counters:setDragLine(p.group.screen, at)
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		local p = press
		if not p then
			return
		end
		local ends = input.UserInputType == Enum.UserInputType.MouseButton1
			or (input.UserInputType == Enum.UserInputType.Touch and input == p.input)
		if not ends then
			return
		end
		press = nil
		counters:setDragLine(nil, nil)
		local group = p.group
		if group.nation ~= self.nation then
			return -- enemy or allied counter: nothing to order
		end
		if p.dragging then
			-- Drag a selected counter to move the whole selection; otherwise just this counter.
			local own = group.cluster or group.ids
			local ids = if self.selected[own[1]] then selectedIds() else own
			if sendMove(ids, provinceAt(pointer(input))) then
				setSelected(ids, false)
			end
			return
		end
		local additive = adding
			or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
			or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
		local own = group.cluster or group.ids -- a zoomed-out cluster counter selects all it stands for
		local allSelected = true
		for _, id in own do
			allSelected = allSelected and self.selected[id] == true
		end
		if allSelected and not additive then
			setSelected({}, false)
		elseif allSelected then
			for _, id in own do
				self.selected[id] = nil
			end
			setSelected({}, true)
		else
			setSelected(own, additive)
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and (input.KeyCode == Enum.KeyCode.X or input.KeyCode == Enum.KeyCode.Backspace) then
			setSelected({}, false)
		end
	end)

	unitClient.changed:connect(function()
		local pruned = false
		for id in self.selected do
			if not unitClient.units[id] then
				self.selected[id] = nil
				pruned = true
			end
		end
		if pruned then
			counters:setSelection(self.selected)
			refreshHint()
		end
	end)

	local lastWars: { { number } } = {}
	local function readEnemies()
		table.clear(enemies)
		for _, pair in lastWars do
			if pair[1] == self.nation then
				enemies[pair[2]] = true
			elseif pair[2] == self.nation then
				enemies[pair[1]] = true
			end
		end
	end

	local function readNation()
		local value = player:GetAttribute("Nation")
		self.nation = if typeof(value) == "number" then value else 0
		readEnemies()
		setSelected({}, false)
	end
	player:GetAttributeChangedSignal("Nation"):Connect(readNation)
	player:GetAttributeChangedSignal("AIAssist"):Connect(refreshHint)
	player:GetAttributeChangedSignal("PickingNation"):Connect(refreshHint)
	player:GetAttributeChangedSignal("Surrendered"):Connect(refreshHint)
	readNation()

	local control = self :: any
	function control.hasSelection(_: ArmyControl): boolean
		return #selectedIds() > 0
	end
	function control.tapProvince(_: ArmyControl, province: number): boolean
		local ids = selectedIds()
		if self.mode == "move" then
			return sendMove(ids, province)
		end
		local p = index.map.provinces[province]
		if #ids == 0 or not p then
			return false
		end
		local holder = ctx.state.controllers[province]
		if p.kind ~= "land" then
			tell("That is sea. Tap land held by a nation you are at war with.")
			return true
		elseif holder == self.nation then
			tell("That is your own land. Tap a province held by an enemy.")
			return true
		elseif not enemies[holder] then
			local name = if index.nations[holder] then index.nations[holder].name else "That nation"
			tell(`You are not at war with {name}. Tap a province held by an enemy.`)
			return true
		end
		notice = nil
		remotes.OrderArmy:FireServer(ids, self.mode, province)
		self.mode = "move"
		refreshHint()
		return true
	end
	function control.clear(_: ArmyControl)
		setSelected({}, false)
	end
	function control.notify(_: ArmyControl, message: string)
		tell(message)
	end
	function control.setWars(_: ArmyControl, wars: { { number } })
		lastWars = wars
		readEnemies()
	end
	return control :: ArmyControl
end

return ArmyControl
