--!strict
-- Unit counter styles (skins). A style only changes how the unit-type symbol inside a counter is
-- drawn and the symbol box colors. Every style shows exactly the same information: nation color,
-- unit type, division count, strength and organization bars, battle, retreat and selection
-- states. So styles stay cosmetic (docs/design/12-monetization.md).
--
-- Free for everyone: "nato" (NATO-style symbols) and "simple" (plain text labels). Paid regional
-- styles are added here later with a pass id; `usable` gates them on ownership.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Schema = require(ReplicatedStorage:WaitForChild("Shared").Schema)

export type Rgb = Schema.Rgb

export type Style = {
	id: string,
	name: string, -- shown on the settings button
	passId: number?, -- game pass that unlocks it; nil = free for everyone
	paper: Rgb, -- symbol box background
	ink: Rgb, -- symbol and outline color
	-- Draws `symbol` into `box` (w x h pixels). Must draw something distinct for every UnitSymbol.
	draw: (box: Frame, symbol: Schema.UnitSymbol, w: number, h: number, ink: Color3) -> (),
}

local CounterStyles = {}

CounterStyles.DEFAULT = "nato"

-- Every unit symbol a style must handle.
local SYMBOLS: { Schema.UnitSymbol } =
	{ "infantry", "motorized", "mechanized", "armor", "combined", "mountain" }
CounterStyles.SYMBOLS = SYMBOLS

function CounterStyles.line(parent: Instance, name: string, thickness: number, color: Color3): Frame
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
function CounterStyles.placeLine(f: Frame, a: Vector2, b: Vector2)
	local d = b - a
	local mid = (a + b) / 2
	f.Position = UDim2.fromOffset(mid.X, mid.Y)
	f.Size = UDim2.fromOffset(d.Magnitude, f.Size.Y.Offset)
	f.Rotation = math.deg(math.atan2(d.Y, d.X))
end

local line, placeLine = CounterStyles.line, CounterStyles.placeLine

-- NATO-style: infantry cross, armor oval, motorized bar, mountain peak.
local function drawNato(box: Frame, symbol: Schema.UnitSymbol, w: number, h: number, ink: Color3)
	local thick = if h < 16 then 1 else 1.5 -- compact counters (UnitCounters) use a 22 x 12 box
	local function cross(scale: number)
		local cw, ch = w * scale, h * scale
		local x0, y0 = (w - cw) / 2, (h - ch) / 2
		placeLine(line(box, "CrossA", thick, ink), Vector2.new(x0, y0), Vector2.new(x0 + cw, y0 + ch))
		placeLine(line(box, "CrossB", thick, ink), Vector2.new(x0, y0 + ch), Vector2.new(x0 + cw, y0))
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
		stroke.Thickness = thick
		stroke.Color = ink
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
		placeLine(line(box, "Motorized", thick, ink), Vector2.new(w / 2, 0), Vector2.new(w / 2, h))
	elseif symbol == "mountain" then
		cross(1)
		local peak = Instance.new("TextLabel")
		peak.Name = "Mountain"
		peak.BackgroundTransparency = 1
		peak.AnchorPoint = Vector2.new(0.5, 1)
		peak.Position = UDim2.new(0.5, 0, 1, 4)
		peak.Size = UDim2.fromOffset(h, h)
		peak.Font = Enum.Font.GothamBold
		peak.TextSize = h + 2
		peak.TextColor3 = ink
		peak.Text = "^"
		peak.Parent = box
	else
		cross(1)
	end
end

-- Simple: a short plain-language label, for players who do not read military symbols.
CounterStyles.SIMPLE_LABELS = {
	infantry = "INF",
	motorized = "MOT",
	mechanized = "MECH",
	armor = "TANK",
	combined = "MIX",
	mountain = "MTN",
} :: { [string]: string }

local function drawSimple(box: Frame, symbol: Schema.UnitSymbol, _w: number, _h: number, ink: Color3)
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = ink
	label.Text = CounterStyles.SIMPLE_LABELS[symbol] or "?"
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 2)
	pad.PaddingRight = UDim.new(0, 2)
	pad.PaddingTop = UDim.new(0, 2)
	pad.PaddingBottom = UDim.new(0, 2)
	pad.Parent = label
	label.Parent = box
end

CounterStyles.list = {
	{
		id = "nato",
		name = "NATO",
		paper = { 235, 228, 210 },
		ink = { 28, 24, 20 },
		draw = drawNato,
	},
	{
		id = "simple",
		name = "Simple",
		paper = { 235, 228, 210 },
		ink = { 28, 24, 20 },
		draw = drawSimple,
	},
} :: { Style }

CounterStyles.byId = {} :: { [string]: Style }
for _, style in CounterStyles.list do
	CounterStyles.byId[style.id] = style
end

-- Whether this player may use `style`. `ownsPass` checks a game pass (server-confirmed later).
function CounterStyles.usable(style: Style, ownsPass: (number) -> boolean): boolean
	return style.passId == nil or ownsPass(style.passId)
end

-- The style after `id` among the usable ones, for the settings toggle.
function CounterStyles.nextUsable(id: string, ownsPass: (number) -> boolean): Style
	local list = CounterStyles.list
	local start = 1
	for i, style in list do
		if style.id == id then
			start = i
		end
	end
	for step = 1, #list do
		local style = list[(start - 1 + step) % #list + 1]
		if CounterStyles.usable(style, ownsPass) then
			return style
		end
	end
	return CounterStyles.byId[CounterStyles.DEFAULT]
end

return CounterStyles
