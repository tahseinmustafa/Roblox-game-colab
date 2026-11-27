--!strict
--!native
-- Relief shading and river lines for the map painters (generated Relief.luau, from Natural Earth
-- shaded relief and river centerlines: tools/mapgen/make_world_relief.py). Pure, so tests run it.

export type Relief = {
	scale: number, -- map pixels per shade pixel
	width: number, -- shade raster size
	height: number,
	shade: buffer, -- one byte per shade pixel, 128 = flat
	rivers: buffer?, -- one bit per map pixel, least significant bit first
	rowBytes: number, -- bytes per river row
	mapWidth: number,
	mapHeight: number,
}

local MapRelief = {}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local DECODE = table.create(256, 0)
for i = 1, #ALPHABET do
	DECODE[string.byte(ALPHABET, i) + 1] = i - 1
end

function MapRelief.base64(text: string): buffer
	local n = #text
	local padding = 0
	if n >= 1 and string.byte(text, n) == 61 then
		padding += 1
	end
	if n >= 2 and string.byte(text, n - 1) == 61 then
		padding += 1
	end
	local out = buffer.create(n // 4 * 3 - padding)
	local size = buffer.len(out)
	local o = 0
	for i = 1, n, 4 do
		local a, b, c, d = string.byte(text, i, i + 3)
		local v = DECODE[a + 1] * 262144
			+ DECODE[b + 1] * 4096
			+ DECODE[(c or 65) + 1] * 64
			+ DECODE[(d or 65) + 1]
		buffer.writeu8(out, o, v // 65536)
		if o + 1 < size then
			buffer.writeu8(out, o + 1, (v // 256) % 256)
		end
		if o + 2 < size then
			buffer.writeu8(out, o + 2, v % 256)
		end
		o += 3
	end
	return out
end

function MapRelief.decode(def: any, mapWidth: number, mapHeight: number): Relief
	local rowBytes = math.floor(mapWidth / 8)
	return {
		scale = def.scale,
		width = def.width,
		height = def.height,
		shade = MapRelief.base64(def.shade),
		rivers = if def.rivers then MapRelief.base64(def.rivers) else nil,
		rowBytes = rowBytes,
		mapWidth = mapWidth,
		mapHeight = mapHeight,
	}
end

-- Brightness factor at map pixel (x, y): 1 = flat, below 1 shaded, above 1 lit.
-- `strength` scales the relief (1 = as in the source).
function MapRelief.shadeAt(relief: Relief, x: number, y: number, strength: number): number
	local s = relief.scale
	local sx = math.clamp(x // s, 0, relief.width - 1)
	local sy = math.clamp(y // s, 0, relief.height - 1)
	local v = buffer.readu8(relief.shade, sy * relief.width + sx)
	return 1 + (v - 128) / 128 * strength
end

-- Whether map pixel (x, y) is on a river line.
function MapRelief.riverAt(relief: Relief, x: number, y: number): boolean
	local rivers = relief.rivers
	if not rivers or x < 0 or y < 0 or x >= relief.mapWidth or y >= relief.mapHeight then
		return false
	end
	local byte = buffer.readu8(rivers, y * relief.rowBytes + x // 8)
	return bit32.btest(byte, bit32.lshift(1, x % 8))
end

return MapRelief
