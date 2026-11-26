--!strict
-- National focus panel (docs/design/15 and 16): the shared tree, the nation's flavor tree and the
-- repeatables, in columns. Click a focus to see what it does, then Start. One slot: the running
-- focus shows at the top with time left and Cancel (keeps half the progress).
-- The server owns progress; this panel shows the last state it sent (Focus.View) and counts down
-- locally between updates.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FocusTree = require(Shared.Content.FocusTree)
local Effects = require(Shared.Content.Effects)

export type View = {
	party: string,
	done: { string },
	repeats: { [string]: number },
	current: string,
	progress: number,
	total: number,
	partyLocked: boolean,
	running: boolean?, -- false while the clock is stopped (Studio pause, match over)
}

export type FocusPanel = {
	frame: Frame,
	open: boolean,
	toggle: (self: FocusPanel) -> (),
	setNation: (self: FocusPanel, tag: string?, name: string?) -> (),
	setView: (self: FocusPanel, view: View) -> (),
	setConditions: (self: FocusPanel, conditions: { [string]: boolean }) -> (),
	completed: BindableEvent, -- fires (focusName) when a focus finishes
}

local FocusPanel = {}

local PAPER = Color3.fromRGB(235, 228, 210)
local DARK = Color3.fromRGB(38, 34, 30)
local PANEL = Color3.fromRGB(30, 27, 24)
local INK = Color3.fromRGB(28, 24, 20)
local MUTED = Color3.fromRGB(150, 142, 128)
local GOLD = Color3.fromRGB(255, 214, 90)
local DONE = Color3.fromRGB(96, 150, 84)
local LOCKED = Color3.fromRGB(120, 70, 64)
local WAITING = Color3.fromRGB(88, 82, 74)

local CARD_W, CARD_H = 156, 58
local GAP = 8
local COLUMN_NAMES: { [string]: string } = {
	root = "Start",
	industry = "Industry",
	military = "Military",
	political = "Political",
	capstone = "Capstone",
	repeatable = "Repeatable",
}
local NO_GROUPS: { { string } } = {}
local COLUMN_ORDER = { "root", "industry", "military", "political", "capstone", "repeatable" }

local function words(s: string?): string
	return (string.gsub(s or "", "_", " "))
end

local function signed(n: number?): string
	local v = n or 0
	return if v >= 0 then `+{v}` else tostring(v)
end

-- One line per effect, in plain words.
function FocusPanel.describe(e: Effects.Effect): string
	local k = e.kind
	local at = if e.at then ` ({words(e.at)})` else ""
	if k == "build" then
		return `{signed(e.amount)} {words(e.building)}{at}`
	elseif k == "units" then
		return `{e.amount or 1} free {words(e.unit)} {e.size or "division"}{at}`
	elseif k == "modifier" then
		local time = if e.minutes then ` for {e.minutes} min` else ""
		return `{signed(e.amount)}% {words(e.stat)}{time}`
	elseif k == "unlock" then
		local what = string.gsub(e.unlock or "", "^%a+:", "")
		return `Unlocks {words(what)}`
	elseif k == "researchSlot" then
		return `{signed(e.amount)} research slot`
	elseif k == "general" then
		return if e.trait then `Free general ({words(e.trait)})` else "Free general"
	elseif k == "generalSkill" then
		return `{signed(e.amount)} {words(e.stat)} for generals`
	elseif k == "manpower" then
		return `{signed(e.amount)}% manpower`
	elseif k == "warGoal" then
		return `War goal on {e.target or "a neighbor"}`
	elseif k == "diplomacy" then
		return words(e.action)
	end
	return words(e.special)
end

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, text: string, size: number, color: Color3?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.Font = Enum.Font.GothamMedium
	l.TextColor3 = color or PAPER
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.Parent = parent
	return l
end

local function textButton(parent: Instance, text: string): TextButton
	local b = Instance.new("TextButton")
	b.BackgroundColor3 = DARK
	b.TextColor3 = PAPER
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 14
	b.Text = text
	b.AutoButtonColor = true
	corner(b, 6)
	b.Parent = parent
	return b
end

local function clock(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

function FocusPanel.new(
	parent: Instance,
	pack: FocusTree.FocusPack,
	send: (string, string?) -> ()
): FocusPanel
	local frame = Instance.new("Frame")
	frame.Name = "FocusPanel"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.new(1, -32, 1, -120)
	frame.BackgroundColor3 = PANEL
	frame.BackgroundTransparency = 0.04
	frame.Visible = false
	frame.ZIndex = 10
	frame.Active = true -- clicks on the panel do not reach the map
	corner(frame, 8)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(1000, 640)
	limit.Parent = frame
	frame.Parent = parent

	-- Header: title, party, close.
	local title = label(frame, "National focus", 18)
	title.Font = Enum.Font.GothamBold
	title.Position = UDim2.fromOffset(14, 8)
	title.Size = UDim2.new(1, -260, 0, 26)
	local partyButton = textButton(frame, "Party")
	partyButton.AnchorPoint = Vector2.new(1, 0)
	partyButton.Position = UDim2.new(1, -54, 0, 8)
	partyButton.Size = UDim2.fromOffset(190, 28)
	local close = textButton(frame, "X")
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -10, 0, 8)
	close.Size = UDim2.fromOffset(36, 28)

	-- Running focus: name, bar, time left, cancel.
	local status = label(frame, "No focus running. Pick one below.", 14, MUTED)
	status.Position = UDim2.fromOffset(14, 40)
	status.Size = UDim2.new(1, -140, 0, 20)
	local barBack = Instance.new("Frame")
	barBack.Position = UDim2.fromOffset(14, 62)
	barBack.Size = UDim2.new(1, -140, 0, 6)
	barBack.BackgroundColor3 = INK
	barBack.BorderSizePixel = 0
	barBack.Parent = frame
	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = GOLD
	barFill.BorderSizePixel = 0
	barFill.Parent = barBack
	local cancel = textButton(frame, "Cancel")
	cancel.AnchorPoint = Vector2.new(1, 0)
	cancel.Position = UDim2.new(1, -14, 0, 40)
	cancel.Size = UDim2.fromOffset(110, 28)
	cancel.Visible = false

	-- Tabs.
	local tabs = Instance.new("Frame")
	tabs.BackgroundTransparency = 1
	tabs.Position = UDim2.fromOffset(14, 76)
	tabs.Size = UDim2.new(1, -28, 0, 28)
	tabs.Parent = frame
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 6)
	tabLayout.Parent = tabs

	-- Columns of focus cards, and the details pane under them.
	local DETAILS_H = 112
	local scroll = Instance.new("ScrollingFrame")
	scroll.Position = UDim2.fromOffset(14, 110)
	scroll.Size = UDim2.new(1, -28, 1, -(110 + DETAILS_H + 10))
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 6
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.XY
	scroll.CanvasSize = UDim2.new()
	scroll.Parent = frame

	local details = Instance.new("Frame")
	details.AnchorPoint = Vector2.new(0, 1)
	details.Position = UDim2.new(0, 14, 1, -10)
	details.Size = UDim2.new(1, -28, 0, DETAILS_H)
	details.BackgroundColor3 = DARK
	corner(details, 6)
	details.Parent = frame
	local detailName = label(details, "Click a focus to see what it does.", 15)
	detailName.Font = Enum.Font.GothamBold
	detailName.Position = UDim2.fromOffset(10, 6)
	detailName.Size = UDim2.new(1, -150, 0, 20)
	local detailText = label(details, "", 13, PAPER)
	detailText.Position = UDim2.fromOffset(10, 28)
	detailText.Size = UDim2.new(1, -150, 1, -32)
	detailText.TextYAlignment = Enum.TextYAlignment.Top
	detailText.RichText = true
	local startButton = textButton(details, "Start")
	startButton.AnchorPoint = Vector2.new(1, 0)
	startButton.Position = UDim2.new(1, -10, 0, 10)
	startButton.Size = UDim2.fromOffset(120, 34)
	startButton.BackgroundColor3 = Color3.fromRGB(70, 96, 58)
	startButton.Visible = false
	local reasonLabel = label(details, "", 12, MUTED)
	reasonLabel.AnchorPoint = Vector2.new(1, 0)
	reasonLabel.Position = UDim2.new(1, -10, 0, 48)
	reasonLabel.Size = UDim2.fromOffset(120, 56)
	reasonLabel.TextXAlignment = Enum.TextXAlignment.Center

	local self = {
		frame = frame,
		open = false,
		completed = Instance.new("BindableEvent"),
	}

	local tag: string? = nil
	local view: View? = nil
	local receivedAt = os.clock()
	local done: { [string]: boolean } = {}
	local conditions: { [string]: boolean } = {}
	local tabId = "shared"
	local chosen: string? = nil
	local byId: { [string]: FocusTree.Focus } = {}
	local cards: { [string]: { button: TextButton, stroke: UIStroke, state: TextLabel } } = {}
	local tabButtons: { [string]: TextButton } = {}

	for _, f in pack.shared.focuses do
		byId[f.id] = f
	end
	for _, f in pack.repeatables do
		byId[f.id] = f
	end
	for _, tree in pack.flavor do
		for _, f in tree.focuses do
			byId[f.id] = f
		end
	end

	local function party(): string
		return if view then view.party else "non_aligned"
	end

	local function partyName(id: string): string
		for _, p in pack.parties do
			if p.id == id then
				return p.name
			end
		end
		return words(id)
	end

	-- Same rules as the server (src/server/Sim/Focus.luau canStart), for display only.
	local function startState(f: FocusTree.Focus): (boolean, string?)
		local running = view ~= nil and view.current ~= ""
		local ctx: FocusTree.Context = { party = party(), done = done, conditions = conditions }
		local ok, reason
		if f.column == "repeatable" then
			local probe = table.clone(f)
			probe.id = "\0" .. f.id
			ok, reason = FocusTree.canStart(probe :: any, ctx)
		else
			ok, reason = FocusTree.canStart(f, ctx)
		end
		if ok and running then
			return false, "busy"
		end
		return ok, reason
	end

	local function needsText(f: FocusTree.Focus): string
		local parts = {}
		for _, group in f.requires or NO_GROUPS do
			local names = {}
			local met = false
			for _, id in group do
				met = met or done[id] == true
				table.insert(names, if byId[id] then byId[id].name else id)
			end
			if not met then
				table.insert(parts, table.concat(names, " or "))
			end
		end
		return table.concat(parts, "; ")
	end

	local REASONS: { [string]: string } = {
		done = "Done",
		busy = "Another focus is running",
		locked = "Locked by an earlier choice",
		condition = "Needs a war with a major",
		party = "Other party only",
	}

	local function showDetails()
		local f = if chosen then byId[chosen] else nil
		if not f then
			detailName.Text = "Click a focus to see what it does."
			detailText.Text = ""
			startButton.Visible = false
			reasonLabel.Text = ""
			return
		end
		detailName.Text = `{f.name}  ·  {f.minutes} min`
		local lines = { f.desc }
		for _, e in f.effects do
			local live = FocusTree.liveTemplate(pack, e) ~= nil
			local text = FocusPanel.describe(e)
			table.insert(
				lines,
				if live
					then `• {text}`
					else `<font color="#968e80">• {text} (not in this build yet)</font>`
			)
		end
		if f.exclusiveWith and #f.exclusiveWith > 0 then
			local names = {}
			for _, id in f.exclusiveWith do
				table.insert(names, if byId[id] then byId[id].name else id)
			end
			table.insert(lines, `<font color="#d08070">Locks: {table.concat(names, ", ")}</font>`)
		end
		detailText.Text = table.concat(lines, "\n")
		local ok, reason = startState(f)
		local isCurrent = view ~= nil and view.current == f.id
		startButton.Visible = ok
		reasonLabel.Text = if isCurrent
			then "Running"
			elseif ok then ""
			elseif reason == "requires" then `Needs: {needsText(f)}`
			else REASONS[reason or ""] or ""
	end

	local function paintCards()
		for id, c in cards do
			local f = byId[id]
			local isCurrent = view ~= nil and view.current == id
			local ok, reason = startState(f)
			local color, text, textColor = WAITING, `{f.minutes} min`, MUTED
			if isCurrent then
				color, text, textColor = DARK, "In progress", GOLD
			elseif done[id] then
				color, text, textColor = DONE, "Done", PAPER
			elseif ok or reason == "busy" then
				color, text, textColor = DARK, `{f.minutes} min`, PAPER
			elseif reason == "locked" then
				color, text, textColor = LOCKED, "Locked", PAPER
			elseif reason == "condition" then
				text = "Needs war"
			end
			if f.column == "repeatable" and view and (view.repeats[id] or 0) > 0 then
				text ..= `  ·  x{view.repeats[id]}`
			end
			c.button.BackgroundColor3 = color
			c.state.Text = text
			c.state.TextColor3 = textColor
			c.stroke.Color = if isCurrent then GOLD elseif chosen == id then PAPER else INK
			c.stroke.Thickness = if isCurrent or chosen == id then 2 else 1
		end
		showDetails()
	end

	-- Depth in the requirement graph, for top-to-bottom order inside a column.
	local function depthOf(f: FocusTree.Focus, memo: { [string]: number }): number
		if memo[f.id] then
			return memo[f.id]
		end
		memo[f.id] = 0
		local d = 0
		for _, group in f.requires or NO_GROUPS do
			for _, id in group do
				local other = byId[id]
				if other then
					d = math.max(d, depthOf(other, memo) + 1)
				end
			end
		end
		memo[f.id] = d
		return d
	end

	local function buildTab()
		for _, child in scroll:GetChildren() do
			child:Destroy()
		end
		table.clear(cards)
		local list: { FocusTree.Focus } = {}
		local flavor = if tag then FocusTree.flavorFor(pack, tag) else nil
		if tabId == "flavor" and flavor then
			list = flavor.focuses
		else
			list = table.clone(pack.shared.focuses)
			for _, f in pack.repeatables do
				table.insert(list, f)
			end
		end
		local columns: { [string]: { FocusTree.Focus } } = {}
		for _, f in list do
			if FocusTree.isVisible(f, party()) then
				columns[f.column] = columns[f.column] or {}
				table.insert(columns[f.column], f)
			end
		end
		local memo = {}
		local x = 0
		for _, column in COLUMN_ORDER do
			local items = columns[column]
			if items then
				table.sort(items, function(a, b)
					local da, db = depthOf(a, memo), depthOf(b, memo)
					if da ~= db then
						return da < db
					end
					return a.id < b.id
				end)
				local heading = label(scroll, COLUMN_NAMES[column] or column, 13, MUTED)
				heading.Position = UDim2.fromOffset(x, 0)
				heading.Size = UDim2.fromOffset(CARD_W, 18)
				for i, f in items do
					local b = Instance.new("TextButton")
					b.Text = ""
					b.AutoButtonColor = true
					b.Position = UDim2.fromOffset(x, 22 + (i - 1) * (CARD_H + GAP))
					b.Size = UDim2.fromOffset(CARD_W, CARD_H)
					corner(b, 6)
					local stroke = Instance.new("UIStroke")
					stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
					stroke.Parent = b
					local name = label(b, f.name, 13)
					name.Position = UDim2.fromOffset(8, 4)
					name.Size = UDim2.new(1, -16, 0, 32)
					name.TextYAlignment = Enum.TextYAlignment.Top
					local state = label(b, "", 12, MUTED)
					state.Position = UDim2.new(0, 8, 1, -18)
					state.Size = UDim2.new(1, -16, 0, 14)
					b.Activated:Connect(function()
						chosen = f.id
						paintCards()
					end)
					b.Parent = scroll
					cards[f.id] = { button = b, stroke = stroke, state = state }
				end
				x += CARD_W + GAP
			end
		end
		paintCards()
	end

	local function buildTabs()
		for _, b in tabButtons do
			b:Destroy()
		end
		table.clear(tabButtons)
		local flavor = if tag then FocusTree.flavorFor(pack, tag) else nil
		local entries = { { "shared", pack.shared.name } }
		if flavor then
			table.insert(entries, { "flavor", flavor.name })
		elseif tabId == "flavor" then
			tabId = "shared"
		end
		for _, entry in entries do
			local id, text = entry[1], entry[2]
			local b = textButton(tabs, text)
			b.Size = UDim2.fromOffset(0, 28)
			b.AutomaticSize = Enum.AutomaticSize.X
			local pad = Instance.new("UIPadding")
			pad.PaddingLeft = UDim.new(0, 12)
			pad.PaddingRight = UDim.new(0, 12)
			pad.Parent = b
			b.BackgroundColor3 = if id == tabId then Color3.fromRGB(70, 62, 52) else DARK
			b.Activated:Connect(function()
				tabId = id
				buildTabs()
				buildTab()
			end)
			tabButtons[id] = b
		end
	end

	local function refreshHeader()
		partyButton.Text = `Party: {partyName(party())}`
		partyButton.AutoButtonColor = not (view and view.partyLocked)
		partyButton.TextColor3 = if view and view.partyLocked then MUTED else PAPER
	end

	partyButton.Activated:Connect(function()
		if not view or view.partyLocked then
			return
		end
		local ids = {}
		for _, p in pack.parties do
			table.insert(ids, p.id)
		end
		local i = table.find(ids, view.party) or 0
		send("party", ids[i % #ids + 1])
	end)
	startButton.Activated:Connect(function()
		if chosen then
			send("start", chosen)
		end
	end)
	cancel.Activated:Connect(function()
		send("cancel", nil)
	end)

	RunService.RenderStepped:Connect(function()
		if not view or view.current == "" then
			return
		end
		local f = byId[view.current]
		-- The server stops focus progress while the clock is stopped; don't count down then.
		local since = if view.running == false then 0 else os.clock() - receivedAt
		local elapsed = math.min(view.total, view.progress + since)
		local left = view.total - elapsed
		status.Text = `{if f then f.name else view.current}  ·  {clock(left)} left`
		barFill.Size = UDim2.fromScale(if view.total > 0 then elapsed / view.total else 0, 1)
	end)

	local panel = self :: any
	function panel.toggle(_: FocusPanel)
		panel.open = not panel.open
		frame.Visible = panel.open
		if panel.open then
			buildTabs()
			buildTab()
		end
	end
	function panel.close(_: FocusPanel)
		panel.open = false
		frame.Visible = false
	end
	close.Activated:Connect(function()
		panel.open = false
		frame.Visible = false
	end)
	function panel.setNation(_: FocusPanel, nextTag: string?, nationName: string?)
		if nextTag == tag then
			return
		end
		tag = nextTag
		title.Text = if nationName then `National focus · {nationName}` else "National focus"
		chosen = nil
		if panel.open then
			buildTabs()
			buildTab()
		end
	end
	function panel.setView(_: FocusPanel, nextView: View)
		local before = done
		local hadView = view ~= nil
		local partyChanged = view == nil or view.party ~= nextView.party
		view = nextView
		receivedAt = os.clock()
		done = {}
		for _, id in nextView.done do
			done[id] = true
			if hadView and not before[id] and byId[id] then
				self.completed:Fire(byId[id].name)
			end
		end
		if nextView.current == "" then
			status.Text = "No focus running. Pick one below."
			barFill.Size = UDim2.fromScale(0, 1)
		end
		cancel.Visible = nextView.current ~= ""
		refreshHeader()
		if panel.open then
			if partyChanged then
				buildTab()
			else
				paintCards()
			end
		end
	end
	function panel.setConditions(_: FocusPanel, next_: { [string]: boolean })
		conditions = next_
		if panel.open then
			paintCards()
		end
	end
	return panel :: FocusPanel
end

return FocusPanel
