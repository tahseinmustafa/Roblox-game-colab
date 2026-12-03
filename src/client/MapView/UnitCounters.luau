--!strict
-- Division counters on the map (issue #29): NATO-style unit symbol, nation color, division count,
-- strength and organization bars. Divisions of one nation in one province moving the same way
-- share a counter. Counters are screen-space GUI placed over the map every frame, so they stay
-- readable at every zoom and work the same with every map renderer. Zoomed out, nearby counters of
-- one nation merge into one cluster counter (setClustering) so a world map stays readable.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Schema = require(Shared.Schema)
local Signal = require(Shared.Signal)
local UnitCodec = require(Shared.Net.UnitCodec)
local CounterStyles = require(script.Parent.CounterStyles)
local MapContext = require(script.Parent.MapContext)
local ProvinceLayout = require(script.Parent.ProvinceLayout)
local UnitClient = require(script.Parent.Parent.UnitClient)
local MapStyle = require(Shared.Map.MapStyle)

export type Group = {
	key: string,
	nation: number,
	location: number,
	nextProvince: number,
	ids: { number }, -- sorted
	screen: Vector2, -- counter center last frame
	visible: boolean,
	symbol: Schema.UnitSymbol,
	world: Vector3, -- smoothed position on the map last frame (y = 0)
	facing: Vector3?, -- where it is heading, if moving
	strength: number, -- 0..1 average, last frame
	inBattle: boolean,
	template: string, -- division template id (all divisions in a group share it)
	battle: number, -- province of its battle this hour, 0 = none
	attacking: boolean,
	cluster: { number }?, -- set on a cluster's shown counter: every division it stands for
	hidden: boolean, -- merged into another group's cluster counter this frame
}

export type UnitCounters = {
	gui: ScreenGui,
	groups: { [string]: Group },
	pressed: Signal.Signal<Group, InputObject>,
	setSelection: (self: UnitCounters, selected: { [number]: boolean }) -> (),
	setDragLine: (self: UnitCounters, from: Vector2?, to: Vector2?) -> (),
	setStyle: (self: UnitCounters, styleId: string) -> (), -- cosmetic only; see CounterStyles
	setLift: (self: UnitCounters, studs: number) -> (), -- raise counters above the ground (ground view)
	setClustering: (self: UnitCounters, on: boolean) -> (), -- merge nearby same-nation counters
	styleId: string,
	destroy: (self: UnitCounters) -> (),
}

local UnitCounters = {}

-- Compact HoI4-sized counters (user, 2026-12-03: counters were oversized): symbol, count and two
-- thin bars. Several counters in one province stack in a column.
local WIDTH, HEIGHT = 42, 20
local STACK_GAP = 2
local SYMBOL_W, SYMBOL_H = 22, 12
local SMOOTHING = 12 -- per second; higher follows the server faster
local COUNTER_TINT = 0.8 -- nation color share; the rest is the map's plains color
local CLUSTER_PIXELS = 64 -- counters of one nation closer than this on screen merge when zoomed out

local PAPER = Color3.fromRGB(235, 228, 210)
local INK = Color3.fromRGB(28, 24, 20)
local SELECTED = Color3.fromRGB(255, 214, 90)
local BATTLE = Color3.fromRGB(220, 60, 50)
local ORGANIZATION = Color3.fromRGB(110, 190, 90)
local STRENGTH = Color3.fromRGB(225, 220, 205)
local ORDER_LINE = Color3.fromRGB(255, 214, 90)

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
	back.Position = UDim2.fromOffset(2, y)
	back.Size = UDim2.new(1, -4, 0, 2)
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

local line, placeLine = CounterStyles.line, CounterStyles.placeLine

local function newCounter(
	parent: Instance,
	style: CounterStyles.Style,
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
	corner.CornerRadius = UDim.new(0, 2)
	corner.Parent = button
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Thickness = 1
	stroke.Color = INK
	stroke.Parent = button

	local box = Instance.new("Frame")
	box.Name = "Symbol"
	box.Position = UDim2.fromOffset(2, 2)
	box.Size = UDim2.fromOffset(SYMBOL_W, SYMBOL_H)
	local styleInk = Color3.fromRGB(style.ink[1], style.ink[2], style.ink[3])
	box.BackgroundColor3 = Color3.fromRGB(style.paper[1], style.paper[2], style.paper[3])
	box.BorderSizePixel = 0
	local boxStroke = Instance.new("UIStroke")
	boxStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	boxStroke.Thickness = 1
	boxStroke.Color = styleInk
	boxStroke.Parent = box
	style.draw(box, symbol, SYMBOL_W, SYMBOL_H, styleInk)
	box.Parent = button

	local count = Instance.new("TextLabel")
	count.Name = "Count"
	count.BackgroundTransparency = 1
	count.Position = UDim2.fromOffset(SYMBOL_W + 2, 1)
	count.Size = UDim2.fromOffset(WIDTH - SYMBOL_W - 4, 14)
	count.Font = Enum.Font.GothamBold
	count.TextSize = 11
	count.TextColor3 = PAPER
	count.TextStrokeTransparency = 0.4
	count.Parent = button

	local counter: Counter = {
		button = button,
		stroke = stroke,
		count = count,
		strengthBar = bar(button, 15, STRENGTH),
		organizationBar = bar(button, 17, ORGANIZATION),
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
	parent: Instance,
	styleId: string?
): UnitCounters
	local gui = Instance.new("ScreenGui")
	gui.Name = "UnitCounters"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false -- same space as InputObject.Position and WorldToScreenPoint
	gui.DisplayOrder = -2 -- below battle markers and the match UI
	gui.Parent = parent

	local templateIds = UnitCodec.templateIds(templates)
	local symbols: { Schema.UnitSymbol } = {}
	for i, id in templateIds do
		symbols[i] = templates[id].symbol
	end

	local index = ctx.index
	local nationColors: { Color3 } = {}
	for i, n in index.nations do
		-- Same warm tint as the country wash on the map, so a counter reads as its land's color
		-- (playtest #32: Germany's grey counters looked blue on grey-beige land).
		nationColors[i] = MapContext.color3(MapStyle.lerp(MapStyle.TERRAIN.plains, n.color, COUNTER_TINT))
	end
	-- Lazy anchor lookup via ProvinceLayout (pole of inaccessibility + 3D groundY), avoiding pile-ups
	-- on water or crescent-shaped coastlines.
	local centers: { Vector3 } = {}
	local function anchorFor(id: number): Vector3
		local cached = centers[id]
		if cached then
			return cached
		end
		local layout = ProvinceLayout.get(ctx, id)
		local spot = if #layout.unitSlots > 0 then layout.unitSlots[1] else layout.anchor
		local pos = Vector3.new(spot.X, ctx:groundY(spot.X, spot.Z) + 1, spot.Z)
		centers[id] = pos
		return pos
	end

	local self = {
		gui = gui,
		groups = {} :: { [string]: Group },
		styleId = CounterStyles.DEFAULT,
		pressed = Signal.new() :: Signal.Signal<Group, InputObject>,
	}
	local counters: { [string]: Counter } = {}
	local style = CounterStyles.byId[styleId or ""] or CounterStyles.byId[CounterStyles.DEFAULT]
	self.styleId = style.id
	local shown: { [number]: Vector3 } = {} -- smoothed world position per division
	local selected: { [number]: boolean } = {}
	local orderLines: { Frame } = {}
	local dragLine = line(gui, "DragLine", 3, ORDER_LINE)
	dragLine.Visible = false
	local battlePulse = 0
	local lift = 0
	local clustering = false

	local function targetPosition(u: UnitCodec.Unit): Vector3
		local here = anchorFor(u.location)
		if u.nextProvince ~= 0 and index.map.provinces[u.nextProvince] then
			-- Attackers wait at the border; movers slide along.
			local share = if u.attacking then 0.3 else u.progress
			local dest = anchorFor(u.nextProvince)
			local lerped = here:Lerp(dest, share)
			return Vector3.new(lerped.X, ctx:groundY(lerped.X, lerped.Z) + 1, lerped.Z)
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
					symbol = symbols[u.template] or "infantry",
					world = Vector3.zero,
					facing = nil,
					strength = 1,
					inBattle = false,
					template = templateIds[u.template] or "infantry",
					battle = 0,
					attacking = false,
					cluster = nil,
					hidden = false,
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
		local c =
			newCounter(gui, style, symbols[u.template] or "infantry", nationColors[g.nation] or INK, g.nation)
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

		type Shown = {
			strength: number,
			organization: number,
			divisions: number,
			inBattle: boolean,
			retreating: boolean,
			selected: boolean,
		}
		local stats: { [Group]: Shown } = {}
		local onScreenGroups: { Group } = {}
		for _, stack in stacks do
			table.sort(stack, function(a, b)
				return a.key < b.key
			end)
			for i, g in stack do
				local position = Vector3.zero
				local strength, organization = 0, 0
				local inBattle, retreating, isSelected = false, true, false
				local battle, attacking = 0, false
				for _, id in g.ids do
					local u = unitClient.units[id]
					position += shown[id]
					strength += u.strength
					organization += u.organization
					inBattle = inBattle or u.inBattle
					if u.battle ~= 0 then
						battle, attacking = u.battle, u.attacking
					end
					retreating = retreating and u.retreating
					isSelected = isSelected or selected[id] == true
				end
				local n = #g.ids
				position /= n
				g.world = Vector3.new(position.X, ctx:groundY(position.X, position.Z), position.Z)
				g.facing = if g.nextProvince ~= 0 and index.map.provinces[g.nextProvince]
					then anchorFor(g.nextProvince)
					else nil
				g.strength = strength / n
				g.inBattle = inBattle
				g.battle, g.attacking = battle, attacking
				g.cluster, g.hidden = nil, false
				local viewport, onScreen = camera:WorldToScreenPoint(position + Vector3.new(0, lift, 0))
				local offset = (i - (#stack + 1) / 2) * (HEIGHT + STACK_GAP)
				g.screen = Vector2.new(viewport.X, viewport.Y + offset)
				g.visible = onScreen
				stats[g] = {
					strength = strength,
					organization = organization,
					divisions = n,
					inBattle = inBattle,
					retreating = retreating,
					selected = isSelected,
				}
				if onScreen then
					table.insert(onScreenGroups, g)
				end
			end
		end

		if clustering then
			-- Greedy screen-space clustering per nation on a grid of CLUSTER_PIXELS cells: each
			-- group joins the first cluster of its nation within range, or starts one.
			table.sort(onScreenGroups, function(a, b)
				return a.key < b.key
			end)
			type Cluster = { nation: number, seed: Vector2, members: { Group } }
			local cells: { [string]: { Cluster } } = {}
			local clusters: { Cluster } = {}
			for _, g in onScreenGroups do
				local cx, cy = g.screen.X // CLUSTER_PIXELS, g.screen.Y // CLUSTER_PIXELS
				local found: Cluster? = nil
				for dx = -1, 1 do
					for dy = -1, 1 do
						local list = cells[`{cx + dx}:{cy + dy}`]
						if list and not found then
							for _, c in list do
								if
									c.nation == g.nation
									and (c.seed - g.screen).Magnitude < CLUSTER_PIXELS
								then
									found = c
									break
								end
							end
						end
					end
				end
				if found then
					table.insert(found.members, g)
				else
					local c: Cluster = { nation = g.nation, seed = g.screen, members = { g } }
					table.insert(clusters, c)
					local cellKey = `{cx}:{cy}`
					cells[cellKey] = cells[cellKey] or {}
					table.insert(cells[cellKey], c)
				end
			end
			for _, c in clusters do
				if #c.members > 1 then
					-- The biggest group shows the cluster (its symbol), at the members' average spot.
					local rep = c.members[1]
					local sum = Vector2.zero
					local total: Shown = {
						strength = 0,
						organization = 0,
						divisions = 0,
						inBattle = false,
						retreating = true,
						selected = false,
					}
					local ids: { number } = {}
					for _, m in c.members do
						local st = stats[m]
						if #m.ids > #rep.ids then
							rep = m
						end
						sum += m.screen
						total.strength += st.strength
						total.organization += st.organization
						total.divisions += st.divisions
						total.inBattle = total.inBattle or st.inBattle
						total.retreating = total.retreating and st.retreating
						total.selected = total.selected or st.selected
						for _, id in m.ids do
							table.insert(ids, id)
						end
					end
					table.sort(ids)
					for _, m in c.members do
						m.hidden = m ~= rep
					end
					rep.screen = sum / #c.members
					rep.cluster = ids
					stats[rep] = total
				end
			end
		end

		for _, g in self.groups do
			local c = counterFor(g)
			local show = g.visible and not g.hidden
			c.button.Visible = show
			if show then
				local st = stats[g]
				local n = st.divisions
				c.button.Position = UDim2.fromOffset(g.screen.X, g.screen.Y)
				c.count.Text = if n > 1 then tostring(n) else ""
				c.count.TextSize = if n >= 100 then 9 elseif n >= 10 then 10 else 11
				c.strengthBar.Size = UDim2.fromScale(math.clamp(st.strength / n, 0, 1), 1)
				c.organizationBar.Size = UDim2.fromScale(math.clamp(st.organization / n, 0, 1), 1)
				c.button.BackgroundTransparency = if st.retreating then 0.45 else 0
				if st.selected then
					c.stroke.Color, c.stroke.Thickness = SELECTED, 3
				elseif st.inBattle then
					c.stroke.Color = BATTLE
					c.stroke.Thickness = 2 + math.sin(battlePulse)
				else
					c.stroke.Color, c.stroke.Thickness = INK, 1.5
				end
			end
		end

		-- Order lines from selected divisions to their targets.
		local used = 0
		for _, g in self.groups do
			if g.visible and not g.hidden then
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
	function counters_.setLift(_: UnitCounters, studs: number)
		lift = studs
	end
	function counters_.setClustering(_: UnitCounters, on: boolean)
		clustering = on
	end
	function counters_.setDragLine(_: UnitCounters, from: Vector2?, to: Vector2?)
		if from and to then
			dragLine.Visible = true
			placeLine(dragLine, from, to)
		else
			dragLine.Visible = false
		end
	end
	-- Switch counter style; counters rebuild next frame with the same information.
	function counters_.setStyle(_: UnitCounters, id: string)
		local nextStyle = CounterStyles.byId[id]
		if not nextStyle or nextStyle == style then
			return
		end
		style = nextStyle
		counters_.styleId = id
		for key, counter in counters do
			counter.button:Destroy()
			counters[key] = nil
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
