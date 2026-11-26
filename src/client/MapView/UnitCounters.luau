--!strict
-- Division counters on the map (issue #29): NATO-style unit symbol, nation color, division count,
-- strength and organization bars. Divisions of one nation in one province moving the same way
-- share a counter. Counters are screen-space GUI placed over the map every frame, so they stay
-- readable at every zoom and work the same with both map renderers.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Schema = require(Shared.Schema)
local Signal = require(Shared.Signal)
local UnitCodec = require(Shared.Net.UnitCodec)
local MapContext = require(script.Parent.MapContext)
local UnitClient = require(script.Parent.Parent.UnitClient)

export type Group = {
	key: string,
	nation: number,
	location: number,
	nextProvince: number,
	ids: { number }, -- sorted
	screen: Vector2, -- counter center last frame
	visible: boolean,
}

export type UnitCounters = {
	gui: ScreenGui,
	groups: { [string]: Group },
	pressed: Signal.Signal<Group, InputObject>,
	setSelection: (self: UnitCounters, selected: { [number]: boolean }) -> (),
	setDragLine: (self: UnitCounters, from: Vector2?, to: Vector2?) -> (),
	destroy: (self: UnitCounters) -> (),
}

local UnitCounters = {}

local WIDTH, HEIGHT = 50, 40
local STACK_GAP = 6
local SMOOTHING = 12 -- per second; higher follows the server faster

local PAPER = Color3.fromRGB(235, 228, 210)
local INK = Color3.fromRGB(28, 24, 20)
local SELECTED = Color3.fromRGB(255, 214, 90)
local BATTLE = Color3.fromRGB(220, 60, 50)
local ORGANIZATION = Color3.fromRGB(110, 190, 90)
local STRENGTH = Color3.fromRGB(225, 220, 205)
local ORDER_LINE = Color3.fromRGB(255, 214, 90)

local function line(parent: Instance, name: string, thickness: number, color: Color3): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.BorderSizePixel = 0
	f.BackgroundColor3 = color
	f.Size = UDim2.fromOffset(0, thickness)
	f.Parent = parent
	return f
end

-- Place a line frame between two points (offsets in its parent).
local function placeLine(f: Frame, a: Vector2, b: Vector2)
	local d = b - a
	local mid = (a + b) / 2
	f.Position = UDim2.fromOffset(mid.X, mid.Y)
	f.Size = UDim2.fromOffset(d.Magnitude, f.Size.Y.Offset)
	f.Rotation = math.deg(math.atan2(d.Y, d.X))
end

-- Draw a NATO-style symbol inside a box frame of size w x h.
local function drawSymbol(box: Frame, symbol: Schema.UnitSymbol, w: number, h: number)
	local function cross(scale: number)
		local cw, ch = w * scale, h * scale
		local x0, y0 = (w - cw) / 2, (h - ch) / 2
		placeLine(line(box, "CrossA", 1.5, INK), Vector2.new(x0, y0), Vector2.new(x0 + cw, y0 + ch))
		placeLine(line(box, "CrossB", 1.5, INK), Vector2.new(x0, y0 + ch), Vector2.new(x0 + cw, y0))
	end
	local function oval(sw: number, sh: number)
		local o = Instance.new("Frame")
		o.Name = "Oval"
		o.AnchorPoint = Vector2.new(0.5, 0.5)
		o.Position = UDim2.fromScale(0.5, 0.5)
		o.Size = UDim2.fromOffset(sw, sh)
		o.BackgroundTransparency = 1
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = o
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 1.5
		stroke.Color = INK
		stroke.Parent = o
		o.Parent = box
	end
	if symbol == "armor" then
		oval(w * 0.7, h * 0.55)
	elseif symbol == "mechanized" then
		cross(1)
		oval(w * 0.7, h * 0.55)
	elseif symbol == "combined" then
		oval(w * 0.7, h * 0.55)
		cross(0.55)
	elseif symbol == "motorized" then
		cross(1)
		placeLine(line(box, "Motorized", 1.5, INK), Vector2.new(w / 2, 0), Vector2.new(w / 2, h))
	elseif symbol == "mountain" then
		cross(1)
		local peak = Instance.new("TextLabel")
		peak.Name = "Mountain"
		peak.BackgroundTransparency = 1
		peak.AnchorPoint = Vector2.new(0.5, 1)
		peak.Position = UDim2.new(0.5, 0, 1, 4)
		peak.Size = UDim2.fromOffset(12, 12)
		peak.Font = Enum.Font.GothamBold
		peak.TextSize = 14
		peak.TextColor3 = INK
		peak.Text = "^"
		peak.Parent = box
	else
		cross(1)
	end
end

type Counter = {
	button: TextButton,
	stroke: UIStroke,
	count: TextLabel,
	strengthBar: Frame,
	organizationBar: Frame,
	symbol: string,
	nation: number,
}

local function bar(parent: Instance, y: number, color: Color3): Frame
	local back = Instance.new("Frame")
	back.Position = UDim2.fromOffset(4, y)
	back.Size = UDim2.new(1, -8, 0, 4)
	back.BackgroundColor3 = INK
	back.BorderSizePixel = 0
	back.Parent = parent
	local fillFrame = Instance.new("Frame")
	fillFrame.Name = "Fill"
	fillFrame.Size = UDim2.fromScale(1, 1)
	fillFrame.BackgroundColor3 = color
	fillFrame.BorderSizePixel = 0
	fillFrame.Parent = back
	return fillFrame
end

local function newCounter(
	parent: Instance,
	symbol: Schema.UnitSymbol,
	nationColor: Color3,
	nation: number
): Counter
	local button = Instance.new("TextButton")
	button.Name = "Counter"
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	button.Size = UDim2.fromOffset(WIDTH, HEIGHT)
	button.BackgroundColor3 = nationColor
	button.AutoButtonColor = false
	button.Text = ""
	button.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 3)
	corner.Parent = button
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = 1.5
	stroke.Color = INK
	stroke.Parent = button

	local box = Instance.new("Frame")
	box.Name = "Symbol"
	box.Position = UDim2.fromOffset(4, 4)
	box.Size = UDim2.fromOffset(26, 18)
	box.BackgroundColor3 = PAPER
	box.BorderSizePixel = 0
	local boxStroke = Instance.new("UIStroke")
	boxStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	boxStroke.Thickness = 1
	boxStroke.Color = INK
	boxStroke.Parent = box
	drawSymbol(box, symbol, 26, 18)
	box.Parent = button

	local count = Instance.new("TextLabel")
	count.Name = "Count"
	count.BackgroundTransparency = 1
	count.Position = UDim2.fromOffset(30, 4)
	count.Size = UDim2.fromOffset(18, 18)
	count.Font = Enum.Font.GothamBold
	count.TextSize = 14
	count.TextColor3 = PAPER
	count.TextStrokeTransparency = 0.4
	count.Parent = button

	local counter: Counter = {
		button = button,
		stroke = stroke,
		count = count,
		strengthBar = bar(button, 26, STRENGTH),
		organizationBar = bar(button, 33, ORGANIZATION),
		symbol = symbol,
		nation = nation,
	}
	button.Parent = parent
	return counter
end

function UnitCounters.new(
	ctx: MapContext.MapContext,
	unitClient: UnitClient.UnitClient,
	templates: { [string]: Schema.DivisionTemplate },
	parent: Instance
): UnitCounters
	local gui = Instance.new("ScreenGui")
	gui.Name = "UnitCounters"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false -- same space as InputObject.Position and WorldToScreenPoint
	gui.DisplayOrder = -1 -- below the match UI
	gui.Parent = parent

	local templateIds = UnitCodec.templateIds(templates)
	local symbols: { Schema.UnitSymbol } = {}
	for i, id in templateIds do
		symbols[i] = templates[id].symbol
	end

	local index = ctx.index
	local nationColors: { Color3 } = {}
	for i, n in index.nations do
		nationColors[i] = MapContext.color3(n.color)
	end
	local centers: { Vector3 } = {}
	for id, p in index.map.provinces do
		centers[id] = ctx:toWorld(p.center[1], p.center[2], 1)
	end

	local self = {
		gui = gui,
		groups = {} :: { [string]: Group },
		pressed = Signal.new() :: Signal.Signal<Group, InputObject>,
	}
	local counters: { [string]: Counter } = {}
	local shown: { [number]: Vector3 } = {} -- smoothed world position per division
	local selected: { [number]: boolean } = {}
	local orderLines: { Frame } = {}
	local dragLine = line(gui, "DragLine", 3, ORDER_LINE)
	dragLine.Visible = false
	local battlePulse = 0

	local function targetPosition(u: UnitCodec.Unit): Vector3
		local here = centers[u.location]
		if u.nextProvince ~= 0 and centers[u.nextProvince] then
			-- Attackers wait at the border; movers slide along.
			local share = if u.attacking then 0.3 else u.progress
			return here:Lerp(centers[u.nextProvince], share)
		end
		return here
	end

	-- Rebuild groups from the replicated units.
	local function regroup()
		local groups: { [string]: Group } = {}
		for id, u in unitClient.units do
			local key = `{u.nation}:{u.location}:{u.nextProvince}:{u.template}`
			local g = groups[key]
			if not g then
				g = {
					key = key,
					nation = u.nation,
					location = u.location,
					nextProvince = u.nextProvince,
					ids = {},
					screen = Vector2.zero,
					visible = false,
				}
				groups[key] = g
			end
			table.insert(g.ids, id)
		end
		for _, g in groups do
			table.sort(g.ids)
		end
		for key, counter in counters do
			if not groups[key] then
				counter.button:Destroy()
				counters[key] = nil
			end
		end
		for id in shown do
			if not unitClient.units[id] then
				shown[id] = nil
			end
		end
		self.groups = groups
	end

	local function counterFor(g: Group): Counter
		local existing = counters[g.key]
		if existing then
			return existing
		end
		local u = unitClient.units[g.ids[1]]
		local c = newCounter(gui, symbols[u.template] or "infantry", nationColors[g.nation] or INK, g.nation)
		c.button.InputBegan:Connect(function(input: InputObject)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				local group = self.groups[g.key]
				if group then
					self.pressed:fire(group, input)
				end
			end
		end)
		counters[g.key] = c
		return c
	end

	local function orderLine(i: number): Frame
		local existing = orderLines[i]
		if existing then
			return existing
		end
		local created = line(gui, "OrderLine", 2, ORDER_LINE)
		created.BackgroundTransparency = 0.25
		created.ZIndex = 0
		orderLines[i] = created
		return created
	end

	local function update(dt: number)
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		battlePulse = (battlePulse + dt * 3) % (2 * math.pi)
		local alpha = 1 - math.exp(-SMOOTHING * dt)

		-- Smooth each division toward where the server says it is.
		for id, u in unitClient.units do
			local goal = targetPosition(u)
			local current = shown[id]
			shown[id] = if current then current:Lerp(goal, alpha) else goal
		end

		-- Groups standing in the same province sit side by side.
		local stacks: { [string]: { Group } } = {}
		for _, g in self.groups do
			local stackKey = `{g.location}:{g.nextProvince}`
			stacks[stackKey] = stacks[stackKey] or {}
			table.insert(stacks[stackKey], g)
		end

		for _, stack in stacks do
			table.sort(stack, function(a, b)
				return a.key < b.key
			end)
			for i, g in stack do
				local c = counterFor(g)
				local position = Vector3.zero
				local strength, organization = 0, 0
				local inBattle, retreating, isSelected = false, true, false
				for _, id in g.ids do
					local u = unitClient.units[id]
					position += shown[id]
					strength += u.strength
					organization += u.organization
					inBattle = inBattle or u.inBattle
					retreating = retreating and u.retreating
					isSelected = isSelected or selected[id] == true
				end
				local n = #g.ids
				position /= n
				local viewport, onScreen = camera:WorldToScreenPoint(position)
				local offset = (i - (#stack + 1) / 2) * (WIDTH + STACK_GAP)
				g.screen = Vector2.new(viewport.X + offset, viewport.Y)
				g.visible = onScreen
				c.button.Visible = onScreen
				if onScreen then
					c.button.Position = UDim2.fromOffset(g.screen.X, g.screen.Y)
					c.count.Text = if n > 1 then tostring(n) else ""
					c.strengthBar.Size = UDim2.fromScale(math.clamp(strength / n, 0, 1), 1)
					c.organizationBar.Size = UDim2.fromScale(math.clamp(organization / n, 0, 1), 1)
					c.button.BackgroundTransparency = if retreating then 0.45 else 0
					if isSelected then
						c.stroke.Color, c.stroke.Thickness = SELECTED, 3
					elseif inBattle then
						c.stroke.Color = BATTLE
						c.stroke.Thickness = 2 + math.sin(battlePulse)
					else
						c.stroke.Color, c.stroke.Thickness = INK, 1.5
					end
				end
			end
		end

		-- Order lines from selected divisions to their targets.
		local used = 0
		for _, g in self.groups do
			if g.visible then
				local u = unitClient.units[g.ids[1]]
				if selected[u.id] and u.target ~= 0 and centers[u.target] then
					local target, onScreen = camera:WorldToScreenPoint(centers[u.target])
					if onScreen then
						used += 1
						local f = orderLine(used)
						f.Visible = true
						placeLine(f, g.screen, Vector2.new(target.X, target.Y))
					end
				end
			end
		end
		for i = used + 1, #orderLines do
			orderLines[i].Visible = false
		end
	end

	regroup()
	local changedConnection = unitClient.changed:connect(regroup)
	local renderConnection = RunService.RenderStepped:Connect(update)

	local counters_ = self :: any
	function counters_.setSelection(_: UnitCounters, set: { [number]: boolean })
		selected = set
	end
	function counters_.setDragLine(_: UnitCounters, from: Vector2?, to: Vector2?)
		if from and to then
			dragLine.Visible = true
			placeLine(dragLine, from, to)
		else
			dragLine.Visible = false
		end
	end
	function counters_.destroy(_: UnitCounters)
		changedConnection:disconnect()
		renderConnection:Disconnect()
		gui:Destroy()
	end
	return counters_ :: UnitCounters
end

return UnitCounters
