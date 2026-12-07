--!strict
-- Province info panel (issue #14). Built in code so it works without Studio assets.
-- Sized for phones first: bottom-left card, large text, a close button.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Scenario = require(ReplicatedStorage:WaitForChild("Shared").Map.Scenario)

export type InfoPanel = {
	show: (self: InfoPanel, id: number) -> (),
	hide: (self: InfoPanel) -> (),
	refresh: (self: InfoPanel) -> (),
	closed: BindableEvent,
}

local InfoPanel = {}

local TERRAIN_NAMES = {
	plains = "Plains",
	forest = "Forest",
	hills = "Hills",
	mountain = "Mountains",
	marsh = "Marsh",
	urban = "Urban",
	desert = "Desert",
}

local function label(parent: Instance, order: number, textSize: number, bold: boolean?): TextLabel
	local l = Instance.new("TextLabel")
	l.LayoutOrder = order
	l.BackgroundTransparency = 1
	l.Size = UDim2.new(1, 0, 0, textSize + 6)
	l.Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham
	l.TextSize = textSize
	l.TextColor3 = Color3.fromRGB(235, 228, 210)
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.RichText = true
	l.Parent = parent
	return l
end

function InfoPanel.new(
	parent: Instance,
	index: Scenario.Index,
	owners: { number },
	controllers: { number }
): InfoPanel
	local frame = Instance.new("Frame")
	frame.Name = "ProvinceInfo"
	frame.AnchorPoint = Vector2.new(0, 1)
	frame.Position = UDim2.new(0, 12, 1, -12)
	frame.Size = UDim2.fromOffset(280, 0)
	frame.ZIndex = 3 -- above the scoreboard if they meet on a small screen
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundColor3 = Color3.fromRGB(38, 34, 30)
	frame.BackgroundTransparency = 0.1
	frame.Visible = false
	frame.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 12)
	padding.PaddingRight = UDim.new(0, 12)
	padding.Parent = frame
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 0)
	content.AutomaticSize = Enum.AutomaticSize.Y
	content.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 2)
	layout.Parent = content

	local title = label(content, 1, 20, true)
	title.Size = UDim2.new(1, -30, 0, 26)
	local owner = label(content, 2, 15)
	local details = label(content, 3, 15)

	local closed = Instance.new("BindableEvent")
	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, 4, 0, -6)
	close.Size = UDim2.fromOffset(36, 36)
	close.BackgroundTransparency = 1
	close.Text = "×"
	close.TextSize = 26
	close.Font = Enum.Font.GothamBold
	close.TextColor3 = Color3.fromRGB(235, 228, 210)
	close.Parent = frame

	local self = { closed = closed }
	local shown = 0

	local function nationText(nationIndex: number): string
		local nation = index.nations[nationIndex]
		if not nation then
			return "none"
		end
		local c = nation.color
		return `<font color="rgb({c[1]},{c[2]},{c[3]})">■</font> {nation.name}`
	end

	function self.show(_: any, id: number)
		local p = index.map.provinces[id]
		if not p then
			return
		end
		shown = id
		title.Text = p.name
		if p.kind == "sea" then
			owner.Text = "Sea zone"
			details.Text = `Neighbors: {#index.neighbors[id]}\nId: {id}`
		else
			local ownerText = `Owner: {nationText(owners[id])}`
			if controllers[id] ~= owners[id] then
				ownerText ..= `\nController: {nationText(controllers[id])}`
			end
			owner.Text = ownerText
			local slots = p.slots
			details.Text = table.concat({
				`Terrain: {TERRAIN_NAMES[p.terrain] or p.terrain}{if p.coastal then " (coastal)" else ""}`,
				`Victory points: {p.victoryPoints}`,
				`Infrastructure: {p.infrastructure} / 5`,
				`Rail: {p.rail} / 3`,
				`Factories {slots.factory} · Forts {slots.fort} · Ports {slots.port} · Air bases {slots.airBase}`,
				`Id: {id}`,
			}, "\n")
		end
		frame.Visible = true
	end

	function self.hide(_: any)
		shown = 0
		frame.Visible = false
	end

	function self.refresh(_: any)
		if shown ~= 0 then
			self.show(self, shown)
		end
	end

	close.Activated:Connect(function()
		self.hide(self)
		closed:Fire()
	end)

	return self :: any
end

return InfoPanel
