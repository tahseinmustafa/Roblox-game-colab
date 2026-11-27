--!strict
-- Colors and line styles for the political map. Pure math on RGB numbers (0 to 255) so both
-- renderers and tests share it. Look: desaturated terrain, translucent country wash, crisp
-- ink borders (docs/design/02-map-and-supply.md#gritty-hoi4-style-look).

local Schema = require(script.Parent.Parent.Schema)

export type Rgb = Schema.Rgb
export type BorderKind = "nation" | "coast" | "province" | "sea"
export type BorderStyle = { color: Rgb, width: number }

local MapStyle = {}

local TERRAIN: { [string]: Rgb } = {
	plains = { 201, 192, 160 },
	forest = { 150, 160, 120 },
	hills = { 186, 170, 135 },
	mountain = { 160, 150, 138 },
	marsh = { 160, 170, 150 },
	urban = { 182, 172, 160 },
	desert = { 220, 204, 160 },
}
MapStyle.TERRAIN = TERRAIN
MapStyle.SEA = { 46, 64, 80 } :: Rgb
MapStyle.WASH = 0.55 -- how strongly the country color covers the terrain
-- Close up the country color fades so the terrain, relief and rivers read (HoI4-style zoom fade;
-- user's living-map notes, 2026-11-27). Borders stay.
MapStyle.WASH_CLOSE = 0.2
MapStyle.RIVER = { 62, 98, 132 } :: Rgb
-- Rail lines and roads (client MapLinks), painted into the close-up map images.
MapStyle.RAIL = { 52, 44, 40 } :: Rgb
MapStyle.ROAD = { 120, 102, 78 } :: Rgb
MapStyle.RAIL_ALPHA = 0.8
MapStyle.ROAD_ALPHA = 0.55
MapStyle.DESATURATE = 0.15

-- Line widths are in map pixels; renderers scale them by studs per pixel.
local BORDERS: { [BorderKind]: BorderStyle } = {
	nation = { color = { 52, 34, 30 }, width = 2.0 },
	coast = { color = { 28, 32, 36 }, width = 1.4 },
	province = { color = { 96, 88, 76 }, width = 0.6 },
	sea = { color = { 76, 96, 112 }, width = 0.5 },
}
MapStyle.BORDERS = BORDERS
MapStyle.SELECTED = { 255, 236, 150 } :: Rgb
-- Battle plans (#30): the player's front lines and offensive arrows.
MapStyle.FRONT = { 214, 64, 48 } :: Rgb
MapStyle.ARROW = { 240, 190, 70 } :: Rgb

local function clamp255(v: number): number
	return math.clamp(math.floor(v + 0.5), 0, 255)
end

function MapStyle.lerp(a: Rgb, b: Rgb, t: number): Rgb
	return {
		clamp255(a[1] + (b[1] - a[1]) * t),
		clamp255(a[2] + (b[2] - a[2]) * t),
		clamp255(a[3] + (b[3] - a[3]) * t),
	}
end

function MapStyle.desaturate(c: Rgb, amount: number): Rgb
	local grey = c[1] * 0.299 + c[2] * 0.587 + c[3] * 0.114
	return MapStyle.lerp(c, { grey, grey, grey }, amount)
end

-- Fill color of a province given the color of the nation that owns it (nil = unowned).
-- `wash`: how strongly the country color covers the terrain (MapStyle.WASH if nil).
function MapStyle.fill(province: Schema.ProvinceDef, ownerColor: Rgb?, wash: number?): Rgb
	if province.kind == "sea" then
		return MapStyle.SEA
	end
	local base = TERRAIN[province.terrain] or TERRAIN.plains
	if ownerColor then
		base = MapStyle.lerp(base, ownerColor, wash or MapStyle.WASH)
	end
	return MapStyle.desaturate(base, MapStyle.DESATURATE)
end

-- Border between two provinces. Owners are nation indexes (0 = none).
-- Occupied land (controller is not the owner) mixes toward the occupier's fill, so captures show
-- on the map while the owner's color still shows through.
MapStyle.OCCUPIED_MIX = 0.6

function MapStyle.occupiedFill(
	province: Schema.ProvinceDef,
	ownerColor: Rgb?,
	controllerColor: Rgb,
	wash: number?
): Rgb
	return MapStyle.lerp(
		MapStyle.fill(province, ownerColor, wash),
		MapStyle.fill(province, controllerColor, wash),
		MapStyle.OCCUPIED_MIX
	)
end

function MapStyle.borderKind(kindA: string, kindB: string, ownerA: number, ownerB: number): BorderKind
	if kindA == "sea" and kindB == "sea" then
		return "sea"
	elseif kindA ~= kindB then
		return "coast"
	elseif ownerA ~= ownerB then
		return "nation"
	end
	return "province"
end

-- Deterministic per-pixel grain in [-1, 1] for the paper texture (image renderer).
function MapStyle.grain(x: number, y: number): number
	local h = bit32.bxor(x * 374761393, y * 668265263)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = (h * 1274126177) % 4294967296
	return (bit32.band(h, 0xffff) / 0xffff) * 2 - 1
end

return MapStyle
