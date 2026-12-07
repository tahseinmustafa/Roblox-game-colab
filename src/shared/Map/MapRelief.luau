--!strict
--!native
-- Relief shading, full-res Natural Earth landcover/bathymetry basemap, 3D elevation heightmap,
-- and 2-tier river lines (generated Relief.luau from tools/mapgen/make_world_relief.py).
-- Pure Luau so tests and client renderers share it.

export type Relief = {
	scale: number, -- map pixels per shade/elevation pixel
	width: number, -- shade/elevation raster size
	height: number,
	shade: buffer, -- one byte per relief pixel, 128 = flat
	palette: buffer?, -- 256 x 3 RGB bytes (indices 0..191 land, 192..255 sea)
	basemap: buffer?, -- one byte per map pixel (palette index)
	elevation: buffer?, -- one byte per relief pixel (0=deep sea, 32=shore, 36=plains, 37..255=mountains)
	rivers: buffer?, -- 2 bits per map pixel (0=none, 1=tributary, 2=major) or legacy 1 bit
	riverBits: number, -- 1 or 2
	rowBytes: number, -- bytes per river row
	mapWidth: number,
	mapHeight: number,
}

local MapRelief = {}

MapRelief.MAX_RELIEF_HEIGHT = 14
MapRelief.SHORE_DROP = -0.35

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
	local riverBits = if def.riverBits == 2 then 2 else 1
	local pixelsPerByte = if riverBits == 2 then 4 else 8
	local rowBytes = math.floor(mapWidth / pixelsPerByte)
	return {
		scale = def.scale,
		width = def.width,
		height = def.height,
		shade = MapRelief.base64(def.shade),
		palette = if def.palette then MapRelief.base64(def.palette) else nil,
		basemap = if def.basemap then MapRelief.base64(def.basemap) else nil,
		elevation = if def.elevation then MapRelief.base64(def.elevation) else nil,
		rivers = if def.rivers then MapRelief.base64(def.rivers) else nil,
		riverBits = riverBits,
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

-- Elevation in studs at fractional map coordinates (mapX, mapY), bilinearly interpolated.
-- Returns 0 when relief or elevation is absent.
function MapRelief.heightAt(relief: Relief?, mapX: number, mapY: number, maxHeight: number?): number
	if not relief then
		return 0
	end
	local elev = relief.elevation
	if not elev then
		return 0
	end
	local s = relief.scale
	local w = relief.width
	local h = relief.height
	local fx = math.clamp(mapX / s - 0.5, 0, w - 1)
	local fy = math.clamp(mapY / s - 0.5, 0, h - 1)
	local x0 = math.floor(fx)
	local y0 = math.floor(fy)
	local x1 = math.min(x0 + 1, w - 1)
	local y1 = math.min(y0 + 1, h - 1)
	local tx = fx - x0
	local ty = fy - y0

	local row0 = y0 * w
	local row1 = y1 * w
	local v00 = buffer.readu8(elev, row0 + x0)
	local v10 = buffer.readu8(elev, row0 + x1)
	local v01 = buffer.readu8(elev, row1 + x0)
	local v11 = buffer.readu8(elev, row1 + x1)
	local top = v00 + (v10 - v00) * tx
	local bot = v01 + (v11 - v01) * tx
	local v = top + (bot - top) * ty

	if v <= 32 then
		return MapRelief.SHORE_DROP
	elseif v < 36 then
		return MapRelief.SHORE_DROP * (1 - (v - 32) / 4)
	end
	local peak = maxHeight or MapRelief.MAX_RELIEF_HEIGHT
	return ((v - 36) / 219) * peak
end

-- Full-res paletted basemap RGB at integer map pixel (x, y), or nil if no basemap is loaded.
function MapRelief.basemapRgbAt(relief: Relief, x: number, y: number): (number?, number?, number?)
	local bm = relief.basemap
	local pal = relief.palette
	if not bm or not pal then
		return nil, nil, nil
	end
	local cx = math.clamp(x, 0, relief.mapWidth - 1)
	local cy = math.clamp(y, 0, relief.mapHeight - 1)
	local pIdx = buffer.readu8(bm, cy * relief.mapWidth + cx) * 3
	return buffer.readu8(pal, pIdx), buffer.readu8(pal, pIdx + 1), buffer.readu8(pal, pIdx + 2)
end

-- River tier at map pixel (x, y): 0 = none, 1 = tributary (rank 4-6), 2 = major river (rank 1-3).
function MapRelief.riverTierAt(relief: Relief, x: number, y: number): number
	local rivers = relief.rivers
	if not rivers or x < 0 or y < 0 or x >= relief.mapWidth or y >= relief.mapHeight then
		return 0
	end
	if relief.riverBits == 2 then
		local byte = buffer.readu8(rivers, y * relief.rowBytes + x // 4)
		return bit32.band(bit32.rshift(byte, (x % 4) * 2), 3)
	end
	local byte = buffer.readu8(rivers, y * relief.rowBytes + x // 8)
	return if bit32.btest(byte, bit32.lshift(1, x % 8)) then 1 else 0
end

-- Whether map pixel (x, y) is on any river line.
function MapRelief.riverAt(relief: Relief, x: number, y: number): boolean
	return MapRelief.riverTierAt(relief, x, y) > 0
end

return MapRelief
