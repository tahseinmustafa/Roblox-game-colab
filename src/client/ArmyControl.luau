--!strict
-- Selecting and ordering divisions (issue #29). Tap a counter to select it (Shift adds on PC),
-- then tap a province to move there; or drag a counter onto a province. Tap a selected counter
-- again, or press Escape, to deselect. The client only sends intents; the server validates them.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared.Net.Remotes)
local Scenario = require(Shared.Map.Scenario)
local MapContext = require(script.Parent.MapView.MapContext)
local UnitClient = require(script.Parent.UnitClient)
local UnitCounters = require(script.Parent.MapView.UnitCounters)

export type ArmyControl = {
	nation: number,
	selected: { [number]: boolean },
	hasSelection: (self: ArmyControl) -> boolean,
	-- Called for a tap on the map. Returns true if it became a move order.
	tapProvince: (self: ArmyControl, province: number) -> boolean,
	clear: (self: ArmyControl) -> (),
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
		selected = {} :: { [number]: boolean },
	}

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
		if self.nation == 0 then
			hint.Text = "Spectating: every nation is taken"
		elseif n == 0 then
			hint.Text = `Playing {index.nations[self.nation].name}. Tap one of your counters to select it.`
		else
			hint.Text =
				`{n} division{if n == 1 then "" else "s"} selected. Tap a province to move, or drag a counter.`
		end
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
		if not p or p.kind ~= "land" then
			return false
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
			local ids = if self.selected[group.ids[1]] then selectedIds() else group.ids
			if sendMove(ids, provinceAt(pointer(input))) then
				setSelected(ids, false)
			end
			return
		end
		local additive = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
			or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
		local allSelected = true
		for _, id in group.ids do
			allSelected = allSelected and self.selected[id] == true
		end
		if allSelected and not additive then
			setSelected({}, false)
		elseif allSelected then
			for _, id in group.ids do
				self.selected[id] = nil
			end
			setSelected({}, true)
		else
			setSelected(group.ids, additive)
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.Escape then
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

	local function readNation()
		local value = player:GetAttribute("Nation")
		self.nation = if typeof(value) == "number" then value else 0
		setSelected({}, false)
	end
	player:GetAttributeChangedSignal("Nation"):Connect(readNation)
	readNation()

	local control = self :: any
	function control.hasSelection(_: ArmyControl): boolean
		return #selectedIds() > 0
	end
	function control.tapProvince(_: ArmyControl, province: number): boolean
		return sendMove(selectedIds(), province)
	end
	function control.clear(_: ArmyControl)
		setSelected({}, false)
	end
	return control :: ArmyControl
end

return ArmyControl
