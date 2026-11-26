--!strict
-- Victory-point scoreboard, game speed and the end-of-match banner (#27). Shows what the server
-- sends on the MatchInfo remote; the client decides nothing.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared.Net.Remotes)
local Scenario = require(Shared.Map.Scenario)
local Signal = require(Shared.Signal)

export type MatchInfo = {
	hour: number,
	speed: number,
	paused: boolean,
	scores: { number },
	capitulated: { boolean },
	winAt: number,
	winner: number, -- 0 while the match goes on
	reason: string,
	wars: { { number } }, -- nation pairs at war
}

export type Scoreboard = {
	info: MatchInfo?,
	changed: Signal.Signal<MatchInfo>,
}

local Scoreboard = {}

local PAPER = Color3.fromRGB(235, 228, 210)
local TOP_ROWS = 8 -- leaders shown; your nation is added below them if it isn't among them
local PANEL = Color3.fromRGB(38, 34, 30)

local function text(parent: Instance, order: number, size: number, bold: boolean?): TextLabel
	local l = Instance.new("TextLabel")
	l.LayoutOrder = order
	l.BackgroundTransparency = 1
	l.Size = UDim2.new(1, 0, 0, size + 6)
	l.Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham
	l.TextSize = size
	l.TextColor3 = PAPER
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.RichText = true
	l.Parent = parent
	return l
end

function Scoreboard.new(gui: ScreenGui, index: Scenario.Index, myNation: () -> number): Scoreboard
	local remotes = Remotes.get()

	local frame = Instance.new("Frame")
	frame.Name = "Scoreboard"
	frame.Position = UDim2.fromOffset(12, 50)
	frame.Size = UDim2.fromOffset(220, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundColor3 = PANEL
	frame.BackgroundTransparency = 0.15
	frame.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingBottom = UDim.new(0, 6)
	pad.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame

	local title = text(frame, 0, 14, true)
	title.Text = "Victory points"
	-- Click the title to fold the list away (it covers the map on small screens).
	local folded = false
	local titleButton = Instance.new("TextButton")
	titleButton.BackgroundTransparency = 1
	titleButton.Text = ""
	titleButton.Size = UDim2.fromScale(1, 1)
	titleButton.Parent = title
	local shown = math.min(#index.nations, TOP_ROWS + 1)
	local rows: { TextLabel } = {}
	for i = 1, shown do
		rows[i] = text(frame, i, 14)
	end
	local footer = text(frame, shown + 1, 12)
	footer.TextColor3 = Color3.fromRGB(190, 182, 165)

	local banner = Instance.new("TextLabel")
	banner.Name = "Result"
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.fromScale(0.5, 0.4)
	banner.Size = UDim2.fromOffset(0, 70)
	banner.AutomaticSize = Enum.AutomaticSize.X
	banner.BackgroundColor3 = PANEL
	banner.BackgroundTransparency = 0.05
	banner.TextColor3 = PAPER
	banner.Font = Enum.Font.GothamBold
	banner.TextSize = 26
	banner.Visible = false
	local bannerPad = Instance.new("UIPadding")
	bannerPad.PaddingLeft = UDim.new(0, 24)
	bannerPad.PaddingRight = UDim.new(0, 24)
	bannerPad.Parent = banner
	local bannerCorner = Instance.new("UICorner")
	bannerCorner.CornerRadius = UDim.new(0, 8)
	bannerCorner.Parent = banner
	banner.Parent = gui

	local self: Scoreboard = { info = nil, changed = Signal.new() }

	local function render(info: MatchInfo)
		local order = {}
		for nation = 1, #index.nations do
			table.insert(order, nation)
		end
		table.sort(order, function(a, b)
			local sa, sb = info.scores[a] or 0, info.scores[b] or 0
			if sa ~= sb then
				return sa > sb
			end
			return a < b
		end)
		local me = myNation()
		local list = {}
		for i, nation in order do
			if i <= TOP_ROWS or #order <= TOP_ROWS + 1 then
				table.insert(list, { rank = i, nation = nation })
			elseif nation == me then
				table.insert(list, { rank = i, nation = nation })
			end
		end
		for i, row in rows do
			row.Visible = not folded and list[i] ~= nil
		end
		footer.Visible = not folded
		title.Text = if folded then "Victory points  (show)" else "Victory points"
		for i, entry in list do
			local nation = entry.nation
			local n = index.nations[nation]
			local c = n.color
			local swatch = string.format("#%02X%02X%02X", c[1], c[2], c[3])
			local name = if nation == me then `<b>{n.name} (you)</b>` else n.name
			local status = if info.capitulated[nation] then "  surrendered" else ""
			local rank = if entry.rank > TOP_ROWS then `{entry.rank}. ` else ""
			rows[i].Text = `{rank}<font color="{swatch}">■</font> {name}  <b>{math.floor(
				(info.scores[nation] or 0) + 0.5
			)}</b>{status}`
		end
		local speedText = if info.paused then "Paused" else `Speed {info.speed}x`
		footer.Text = `Win at {math.ceil(info.winAt)} VP or when every war is over. {speedText}`
		footer.TextWrapped = true
		footer.AutomaticSize = Enum.AutomaticSize.Y
		if info.winner ~= 0 then
			local winnerName = index.nations[info.winner].name
			local why = if info.reason == "score" then "on victory points" else "every war is over"
			banner.Text = if info.winner == me
				then `Victory! {winnerName} wins ({why})`
				else `{winnerName} wins the war ({why})`
			banner.Visible = true
		else
			banner.Visible = false
		end
	end

	titleButton.Activated:Connect(function()
		folded = not folded
		if self.info then
			render(self.info)
		end
	end)

	remotes.MatchInfo.OnClientEvent:Connect(function(info: MatchInfo)
		self.info = info
		render(info)
		self.changed:fire(info)
	end)
	return self
end

return Scoreboard
