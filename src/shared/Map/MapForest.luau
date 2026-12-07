--!strict
--!native
-- Where the woods are: a 0..1 forest density per map position, shared by the map painter (dark
-- canopy under the woods, seen at every zoom) and MapProps (3D trees on the same spots), so the
-- painted forest and the trees match. Pure Luau for tests.
--
-- Natural Earth has no land-cover layer that marks forest in Europe, so the woods are procedural:
-- patchy value noise, only on vegetated ground (green in the basemap: not desert, rock or snow),
-- denser in forest and hill provinces, thinner in towns and on plains.

local MapRelief = require(script.Parent.MapRelief)

local MapForest = {}

local CELL = 7 -- map pixels per noise cell: woods a few provinces wide in Europe
local FINE = 2.5 -- map pixels per fine noise cell: ragged edges and clearings

local BIAS: { [string]: number } = {
	forest = 0.3,
	hills = 0.1,
	mountain = 0.05,
	marsh = -0.05,
	plains = -0.06,
	urban = -0.4,
	desert = -1,
}

local function hash(x: number, y: number, seed: number): number
	local h = bit32.bxor(x * 374761393 + seed * 1442695041, y * 668265263)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = (h * 1274126177) % 4294967296
	return bit32.band(h, 0xffff) / 0xffff
end

-- Smooth value noise in [0, 1].
local function noise(x: number, y: number, cell: number, seed: number): number
	local fx, fy = x / cell, y / cell
	local ix, iy = math.floor(fx), math.floor(fy)
	local tx, ty = fx - ix, fy - iy
	tx = tx * tx * (3 - 2 * tx)
	ty = ty * ty * (3 - 2 * ty)
	local a = hash(ix, iy, seed)
	local b = hash(ix + 1, iy, seed)
	local c = hash(ix, iy + 1, seed)
	local d = hash(ix + 1, iy + 1, seed)
	return (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty
end

-- How green (vegetated) the basemap is at map pixel (x, y): 0 on desert, bare rock, snow and sea.
local function vegetation(relief: MapRelief.Relief?, x: number, y: number): number
	if not relief then
		return 1
	end
	local r, g, b = MapRelief.basemapRgbAt(relief, math.floor(x), math.floor(y))
	if not r or not g or not b then
		return 1
	end
	local luma = r * 0.299 + g * 0.587 + b * 0.114
	-- Green over red: olive and green ground; tan desert and steppe have more red than green.
	-- Blue over green is water.
	local green = math.min((g - r + 2) / 10, (g - b) / 10)
	local lumaOk = math.clamp((150 - luma) / 30, 0, 1) * math.clamp((luma - 22) / 12, 0, 1)
	return math.clamp(green, 0, 1) * lumaOk
end

-- Forest density in [0, 1] at map position (x, y) (fractional pixels), on a province of `terrain`.
function MapForest.density(relief: MapRelief.Relief?, x: number, y: number, terrain: string?): number
	local veg = vegetation(relief, x, y)
	if veg <= 0 then
		return 0
	end
	local n = noise(x, y, CELL, 1939) * 0.75 + noise(x, y, FINE, 1944) * 0.25
	n += BIAS[terrain or "plains"] or 0
	local t = math.clamp((n - 0.52) / 0.16, 0, 1)
	return t * t * (3 - 2 * t) * veg
end

MapForest.noise = noise
-- Hash of integer cell (x, y) with `seed`, in [0, 1]: crowns and town roofs on close-up tiles.
MapForest.hash = hash

return MapForest
