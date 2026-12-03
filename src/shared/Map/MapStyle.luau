--!strict
--!native
-- Colors, HOI4 inner-border glow, occupation hatching, and monetizable map themes.
-- Pure math on RGB numbers (0 to 255) so both renderers and tests share it.
-- (docs/design/02-map-and-supply.md, docs/design/20-hoi4-map-and-models.md)

local Schema = require(script.Parent.Parent.Schema)

export type Rgb = Schema.Rgb
export type BorderKind = "nation" | "coast" | "province" | "sea"
export type BorderStyle = { color: Rgb, width: number }
export type Theme = {
	id: string,
	name: string,
	borderInk: { [BorderKind]: Rgb },
	oceanTint: Rgb,
	oceanTintWeight: number,
	riverColor: Rgb,
	majorRiverColor: Rgb,
	washBorder: number,
	washInterior: number,
	washCloseBorder: number,
	washCloseInterior: number,
	lipDistPx: number,
	lipWash: number,
	lipCloseWash: number,
	lipDarken: number,
	falloffDistPx: number,
	falloffPower: number,
	grainStrength: number,
	desaturate: number,
	-- Terrain luminance (0-255) at which the country colour is shown as-is; darker ground (shadowed
	-- slopes, forest) darkens the tint and lighter ground lightens it, so relief shows through.
	tintRef: number,
}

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
MapStyle.SEA = { 26, 40, 62 } :: Rgb
MapStyle.WASH = 0.55 -- how strongly the country color covers the terrain (legacy flat fill)
-- Close up the country color fades so the terrain, relief and rivers read (HoI4-style zoom fade).
MapStyle.WASH_CLOSE = 0.2
MapStyle.RIVER = { 62, 98, 132 } :: Rgb
MapStyle.MAJOR_RIVER = { 44, 78, 114 } :: Rgb
-- Rail lines and roads (client MapLinks), painted into the close-up map images.
MapStyle.RAIL = { 46, 38, 34 } :: Rgb
MapStyle.ROAD = { 132, 116, 92 } :: Rgb
MapStyle.RAIL_ALPHA = 0.5
MapStyle.ROAD_ALPHA = 0.28
MapStyle.DESATURATE = 0.15

-- Diagonal occupation hatching constants (Section 1.3.3).
MapStyle.OCCUPATION_STRIPE_PERIOD = 8.0 -- map pixels
MapStyle.OCCUPATION_STRIPE_WIDTH = 2.2 -- map pixels
MapStyle.OCCUPATION_STRIPE_ALPHA = 0.45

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

-- Swappable cosmetic map themes (docs/design/20-hoi4-map-and-models.md, 12-monetization.md).
local THEMES: { [string]: Theme } = {
	default = {
		id = "default",
		name = "Gritty War-Room",
		borderInk = {
			nation = { 46, 30, 26 },
			coast = { 26, 32, 38 },
			province = { 24, 24, 22 },
			sea = { 72, 92, 108 },
		},
		oceanTint = { 46, 64, 80 },
		oceanTintWeight = 0.0,
		riverColor = { 112, 124, 140 },
		majorRiverColor = { 104, 118, 136 },
		washBorder = 0.66,
		washInterior = 0.34,
		-- Close up (detail tiles) the country colour is mostly a glowing band along the border, as
		-- in HoI4's close zoom; the strategic view keeps the stronger fill.
		washCloseBorder = 0.62,
		washCloseInterior = 0.12,
		lipDistPx = 1.3,
		lipWash = 0.82,
		lipCloseWash = 0.85,
		lipDarken = 0.10,
		falloffDistPx = 6.0,
		falloffPower = 1.6,
		grainStrength = 0.02,
		desaturate = 0.15,
		tintRef = 105,
	},
	parchment_brass = {
		id = "parchment_brass",
		name = "Old Parchment & Brass",
		borderInk = {
			nation = { 68, 44, 24 },
			coast = { 54, 42, 30 },
			province = { 126, 106, 78 },
			sea = { 112, 108, 92 },
		},
		oceanTint = { 172, 162, 136 },
		oceanTintWeight = 0.42,
		riverColor = { 92, 110, 116 },
		majorRiverColor = { 68, 86, 94 },
		washBorder = 0.68,
		washInterior = 0.18,
		washCloseBorder = 0.44,
		washCloseInterior = 0.05,
		lipDistPx = 1.8,
		lipWash = 0.72,
		lipCloseWash = 0.48,
		lipDarken = 0.18,
		falloffDistPx = 9.0,
		falloffPower = 2.2,
		grainStrength = 0.055,
		desaturate = 0.28,
		tintRef = 150,
	},
	night_ops = {
		id = "night_ops",
		name = "Night Operations",
		borderInk = {
			nation = { 18, 22, 28 },
			coast = { 14, 20, 28 },
			province = { 58, 66, 76 },
			sea = { 42, 58, 76 },
		},
		oceanTint = { 18, 28, 42 },
		oceanTintWeight = 0.55,
		riverColor = { 48, 86, 122 },
		majorRiverColor = { 34, 68, 104 },
		washBorder = 0.78,
		washInterior = 0.26,
		washCloseBorder = 0.52,
		washCloseInterior = 0.08,
		lipDistPx = 1.8,
		lipWash = 0.82,
		lipCloseWash = 0.56,
		lipDarken = 0.20,
		falloffDistPx = 9.0,
		falloffPower = 2.2,
		grainStrength = 0.025,
		desaturate = 0.22,
		tintRef = 95,
	},
}
MapStyle.THEMES = THEMES
MapStyle.DEFAULT_THEME = "default"

function MapStyle.getTheme(themeId: string?): Theme
	if themeId and THEMES[themeId] then
		return THEMES[themeId]
	end
	return THEMES.default
end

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

local function smoothstep(e0: number, e1: number, x: number): number
	local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
	return t * t * (3 - 2 * t)
end
MapStyle.smoothstep = smoothstep

-- HOI4 inner-border glow curve: returns (wash, darkenMultiplier) at distance `distPx` from the
-- nearest foreign border or coastline. The strong lip blends into the falloff smoothly (no hard
-- step that would trace the 4-stud pixel grid). `closeUp` picks the close-up wash values; the
-- default theme uses the same values for both so the overview and detail tiles match.
function MapStyle.borderGlowWash(distPx: number, closeUp: boolean?, theme: Theme?): (number, number)
	local th = theme or THEMES.default
	local wb = if closeUp then th.washCloseBorder else th.washBorder
	local wi = if closeUp then th.washCloseInterior else th.washInterior
	local wl = if closeUp then th.lipCloseWash else th.lipWash
	local t = math.clamp((distPx - th.lipDistPx) / th.falloffDistPx, 0, 1)
	local wash = wi + (wb - wi) * (1 - t) ^ th.falloffPower
	local lip = 1 - smoothstep(th.lipDistPx - 0.6, th.lipDistPx + 0.4, distPx)
	return wash + (wl - wash) * lip, 1 - th.lipDarken * lip
end

-- Zero-allocation HOI4 political color blend for hot tile-painting loops. The country colour is a
-- see-through tint scaled by the terrain's own light (theme.tintRef), so hills, forests and snow
-- keep their shading under it instead of turning into a flat coloured sheet.
function MapStyle.applyBorderGlow(
	baseR: number,
	baseG: number,
	baseB: number,
	ownerR: number,
	ownerG: number,
	ownerB: number,
	distPx: number,
	closeUp: boolean?,
	theme: Theme?
): (number, number, number)
	local th = theme or THEMES.default
	local wash, darken = MapStyle.borderGlowWash(distPx, closeUp, th)
	local k = math.clamp((baseR * 0.299 + baseG * 0.587 + baseB * 0.114) / th.tintRef, 0.35, 1.5)
	local inv = 1 - wash
	local r = (baseR * inv + ownerR * k * wash) * darken
	local g = (baseG * inv + ownerG * k * wash) * darken
	local b = (baseB * inv + ownerB * k * wash) * darken
	return math.clamp(math.floor(r + 0.5), 0, 255),
		math.clamp(math.floor(g + 0.5), 0, 255),
		math.clamp(math.floor(b + 0.5), 0, 255)
end

-- Anti-aliased 45-degree diagonal occupation stripe alpha in [0, 0.45].
-- Period = 8 map px, stripe width = 2.2 map px. Works for both integer and sub-pixel coords.
function MapStyle.occupationStripeAlpha(mapX: number, mapY: number): number
	local period = MapStyle.OCCUPATION_STRIPE_PERIOD
	local phase = (mapX + mapY) % period
	local d = math.min(phase, period - phase)
	local halfWidth = MapStyle.OCCUPATION_STRIPE_WIDTH * 0.5
	local aa = 0.5
	if d <= halfWidth - aa then
		return MapStyle.OCCUPATION_STRIPE_ALPHA
	elseif d < halfWidth + aa then
		return MapStyle.OCCUPATION_STRIPE_ALPHA * (1 - (d - (halfWidth - aa)) / (2 * aa))
	end
	return 0
end

-- Occupied territory color: controller's inner-border-glow wash + anti-aliased diagonal stripes
-- of the original owner's color.
function MapStyle.applyOccupation(
	baseR: number,
	baseG: number,
	baseB: number,
	ownerR: number,
	ownerG: number,
	ownerB: number,
	ctrlR: number,
	ctrlG: number,
	ctrlB: number,
	distPx: number,
	mapX: number,
	mapY: number,
	closeUp: boolean?,
	theme: Theme?
): (number, number, number)
	local r, g, b = MapStyle.applyBorderGlow(baseR, baseG, baseB, ctrlR, ctrlG, ctrlB, distPx, closeUp, theme)
	local stripeA = MapStyle.occupationStripeAlpha(mapX, mapY)
	if stripeA > 0 then
		local inv = 1 - stripeA
		r = math.clamp(math.floor(r * inv + ownerR * stripeA + 0.5), 0, 255)
		g = math.clamp(math.floor(g * inv + ownerG * stripeA + 0.5), 0, 255)
		b = math.clamp(math.floor(b * inv + ownerB * stripeA + 0.5), 0, 255)
	end
	return r, g, b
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
