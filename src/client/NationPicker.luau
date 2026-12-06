--!strict
-- Nation picker: shown when a player joins a match (Config.Match.PickNation). The player picks
-- any nation nobody else plays; the AI plays every other nation (issue #22). The server checks
-- the pick (Setup.pick) and answers with the player's "Nation" attribute, or a Notice.

local Scenario = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Map.Scenario)

export type NationPicker = {
	gui: ScreenGui,
	setVisible: (self: NationPicker, visible: boolean) -> (),
	-- Nations that can't be picked, by nation index, with the reason shown on their button.
	setUnavailable: (self: NationPicker, unavailable: { [number]: string }) -> (),
	setMessage: (self: NationPicker, text: string) -> (),
}

local NationPicker = {}

local PANEL = Color3.fromRGB(34, 31, 27)
local CARD = Color3.fromRGB(52, 47, 41)
local CARD_OFF = Color3.fromRGB(40, 37, 33)
local TEXT = Color3.fromRGB(235, 228, 210)
local DIM = Color3.fromRGB(150, 143, 128)
local GOLD = Color3.fromRGB(214, 178, 94)

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, text: string, size: number, color: Color3, font: Enum.Font): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.TextColor3 = color
	l.Font = font
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Size = UDim2.fromScale(1, 0)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.Parent = parent
	return l
end

-- `preferredTags`: nations listed first under "Major powers" (the scenario's seatOrder), then
-- every other major. All remaining nations are listed by name under "Other nations".
function NationPicker.new(
	parent: Instance,
	index: Scenario.Index,
	preferredTags: { string }?,
	onPick: (nation: number) -> ()
): NationPicker
	local gui = Instance.new("ScreenGui")
	gui.Name = "NationPickerUI"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.IgnoreGuiInset = true
	gui.Enabled = false
	gui.Parent = parent

	local dim = Instance.new("Frame")
	dim.Size = UDim2.fromScale(1, 1)
	dim.BackgroundColor3 = Color3.new(0, 0, 0)
	dim.BackgroundTransparency = 0.45
	dim.Active = true -- swallow clicks so the map behind doesn't react
	dim.Parent = gui

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.92, 0.86)
	panel.BackgroundColor3 = PANEL
	panel.Parent = dim
	corner(panel, 10)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(780, 600)
	limit.Parent = panel
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 16)
	pad.PaddingBottom = UDim.new(0, 16)
	pad.PaddingLeft = UDim.new(0, 18)
	pad.PaddingRight = UDim.new(0, 18)
	pad.Parent = panel

	local header = Instance.new("Frame")
	header.BackgroundTransparency = 1
	header.Size = UDim2.fromScale(1, 0)
	header.AutomaticSize = Enum.AutomaticSize.Y
	header.Parent = panel
	local headerLayout = Instance.new("UIListLayout")
	headerLayout.Padding = UDim.new(0, 4)
	headerLayout.SortOrder = Enum.SortOrder.LayoutOrder
	headerLayout.Parent = header
	local title = label(header, "Choose your nation", 24, GOLD, Enum.Font.GothamBold)
	title.LayoutOrder = 1
	local sub = label(
		header,
		"1 September 1939. The AI plays every nation nobody picks. Your pick lasts the whole match.",
		14,
		DIM,
		Enum.Font.Gotham
	)
	sub.LayoutOrder = 2
	local message = label(header, "", 14, Color3.fromRGB(230, 120, 100), Enum.Font.GothamMedium)
	message.LayoutOrder = 3
	message.Visible = false

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Nations"
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, 74)
	scroll.Size = UDim2.new(1, 0, 1, -74)
	scroll.CanvasSize = UDim2.new()
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.ScrollBarThickness = 8
	scroll.Parent = panel
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 10)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = scroll
	-- Keep the header's real height clear of the list (the subtitle wraps on narrow screens).
	header:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local h = header.AbsoluteSize.Y + 10
		scroll.Position = UDim2.fromOffset(0, h)
		scroll.Size = UDim2.new(1, 0, 1, -h)
	end)

	local order = 0
	local function section(text: string): Frame
		order += 1
		local heading = label(scroll, text, 16, TEXT, Enum.Font.GothamBold)
		heading.LayoutOrder = order
		order += 1
		local grid = Instance.new("Frame")
		grid.BackgroundTransparency = 1
		grid.Size = UDim2.new(1, -10, 0, 0)
		grid.AutomaticSize = Enum.AutomaticSize.Y
		grid.LayoutOrder = order
		grid.Parent = scroll
		local layout = Instance.new("UIGridLayout")
		layout.CellSize = UDim2.fromOffset(176, 56)
		layout.CellPadding = UDim2.fromOffset(8, 8)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = grid
		return grid
	end

	local buttons: { [number]: { button: TextButton, status: TextLabel } } = {}
	local unavailable: { [number]: string } = {}

	local function card(grid: Frame, nation: number, layoutOrder: number)
		local def = index.nations[nation]
		local b = Instance.new("TextButton")
		b.Name = def.tag
		b.Text = ""
		b.AutoButtonColor = true
		b.BackgroundColor3 = CARD
		b.LayoutOrder = layoutOrder
		b.Parent = grid
		corner(b, 6)
		local swatch = Instance.new("Frame")
		swatch.Size = UDim2.new(0, 10, 1, -12)
		swatch.Position = UDim2.fromOffset(6, 6)
		swatch.BorderSizePixel = 0
		swatch.BackgroundColor3 = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
		swatch.Parent = b
		corner(swatch, 3)
		local name = label(b, def.name, 15, TEXT, Enum.Font.GothamMedium)
		name.Position = UDim2.fromOffset(24, 7)
		name.Size = UDim2.new(1, -30, 0, 0)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		name.TextWrapped = false
		local status = label(b, "", 12, DIM, Enum.Font.Gotham)
		status.Position = UDim2.new(0, 24, 1, -22)
		status.Size = UDim2.new(1, -30, 0, 0)
		b.Activated:Connect(function()
			if unavailable[nation] == nil then
				onPick(nation)
			end
		end)
		buttons[nation] = { button = b, status = status }
	end

	-- Major powers first, in the scenario's seat order.
	local listed: { [number]: boolean } = {}
	local majors: { number } = {}
	local preferred: { string } = preferredTags or {}
	for _, tag in preferred do
		local n = index.nationIndexByTag[tag]
		if n and not listed[n] then
			listed[n] = true
			table.insert(majors, n)
		end
	end
	for i, def in index.nations do
		if def.major ~= false and not listed[i] then
			listed[i] = true
			table.insert(majors, i)
		end
	end
	local majorGrid = section("Major powers")
	for i, n in majors do
		card(majorGrid, n, i)
	end
	local others: { number } = {}
	for i in index.nations do
		if not listed[i] then
			table.insert(others, i)
		end
	end
	if #others > 0 then
		table.sort(others, function(a, b)
			return index.nations[a].name < index.nations[b].name
		end)
		local otherGrid = section("Other nations (harder: small armies)")
		for i, n in others do
			card(otherGrid, n, i)
		end
	end

	local self = { gui = gui }
	local picker = self :: any

	function picker.setVisible(_: NationPicker, visible: boolean)
		gui.Enabled = visible
	end

	function picker.setUnavailable(_: NationPicker, next: { [number]: string })
		unavailable = next
		for nation, entry in buttons do
			local why = unavailable[nation]
			entry.status.Text = why or (if index.nations[nation].major ~= false then "Major power" else "")
			entry.button.BackgroundColor3 = if why then CARD_OFF else CARD
			entry.button.AutoButtonColor = why == nil
		end
	end

	function picker.setMessage(_: NationPicker, text: string)
		message.Text = text
		message.Visible = text ~= ""
	end

	picker:setUnavailable({})
	return picker :: NationPicker
end

return NationPicker
