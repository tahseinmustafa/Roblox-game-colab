--!strict
--!native
-- Small smoothed distance fields over one box of the map, built when a close-up tile is made.
-- Province lines and rivers never change during a match, so each detail tile builds its own
-- field once (about 150 x 150 map pixels) instead of the client keeping a whole-map copy.
--
-- Same metric as BorderField: Chamfer (3, 4), so 3 units = 1 map pixel, then the 1-4-6-4-1
-- binomial blur. Iso-lines of the blurred field are smooth curves, so lines drawn from it have
-- no 4-stud stair steps up close (user, 2026-12-03: HoI4-style soft province lines and rivers).

export type Field = {
	x0: number,
	y0: number,
	w: number,
	h: number,
	soft: buffer, -- u8 per pixel, blurred Chamfer units
}

local LocalField = {}

local SCALE = 3
local DIAG = 4
local MAX_DIST = 24 -- 8 map pixels

LocalField.SCALE = SCALE
LocalField.MAX_DIST = MAX_DIST

-- `seedAt(x, y)` gives the starting distance in Chamfer units for a map pixel on a line (0 for
-- the line's centre; larger values make a thinner line), or -1 for no line. Pixels outside the
-- map are never seeds.
function LocalField.build(
	x0: number,
	y0: number,
	w: number,
	h: number,
	seedAt: (x: number, y: number) -> number
): Field
	local n = w * h
	local dist = buffer.create(n)
	for ly = 0, h - 1 do
		local row = ly * w
		for lx = 0, w - 1 do
			local s = seedAt(x0 + lx, y0 + ly)
			buffer.writeu8(dist, row + lx, if s >= 0 then math.min(s, MAX_DIST) else MAX_DIST)
		end
	end

	for ly = 0, h - 1 do
		local row = ly * w
		for lx = 0, w - 1 do
			local i = row + lx
			local d = buffer.readu8(dist, i)
			if d > 0 then
				if lx > 0 then
					d = math.min(d, buffer.readu8(dist, i - 1) + SCALE)
				end
				if ly > 0 then
					d = math.min(d, buffer.readu8(dist, i - w) + SCALE)
					if lx > 0 then
						d = math.min(d, buffer.readu8(dist, i - w - 1) + DIAG)
					end
					if lx < w - 1 then
						d = math.min(d, buffer.readu8(dist, i - w + 1) + DIAG)
					end
				end
				buffer.writeu8(dist, i, d)
			end
		end
	end
	for ly = h - 1, 0, -1 do
		local row = ly * w
		for lx = w - 1, 0, -1 do
			local i = row + lx
			local d = buffer.readu8(dist, i)
			if d > 0 then
				if lx < w - 1 then
					d = math.min(d, buffer.readu8(dist, i + 1) + SCALE)
				end
				if ly < h - 1 then
					d = math.min(d, buffer.readu8(dist, i + w) + SCALE)
					if lx < w - 1 then
						d = math.min(d, buffer.readu8(dist, i + w + 1) + DIAG)
					end
					if lx > 0 then
						d = math.min(d, buffer.readu8(dist, i + w - 1) + DIAG)
					end
				end
				buffer.writeu8(dist, i, d)
			end
		end
	end

	-- Separable 1-4-6-4-1 blur, clamped at the box edge.
	local tmp = buffer.create(n * 2)
	local maxX, maxY = w - 1, h - 1
	for ly = 0, maxY do
		local row = ly * w
		for lx = 0, maxX do
			local v = buffer.readu8(dist, row + math.max(lx - 2, 0))
				+ 4 * buffer.readu8(dist, row + math.max(lx - 1, 0))
				+ 6 * buffer.readu8(dist, row + lx)
				+ 4 * buffer.readu8(dist, row + math.min(lx + 1, maxX))
				+ buffer.readu8(dist, row + math.min(lx + 2, maxX))
			buffer.writeu16(tmp, (row + lx) * 2, v)
		end
	end
	local soft = buffer.create(n)
	for ly = 0, maxY do
		local rm2 = math.max(ly - 2, 0) * w
		local rm1 = math.max(ly - 1, 0) * w
		local r0 = ly * w
		local rp1 = math.min(ly + 1, maxY) * w
		local rp2 = math.min(ly + 2, maxY) * w
		for lx = 0, maxX do
			local v = buffer.readu16(tmp, (rm2 + lx) * 2)
				+ 4 * buffer.readu16(tmp, (rm1 + lx) * 2)
				+ 6 * buffer.readu16(tmp, (r0 + lx) * 2)
				+ 4 * buffer.readu16(tmp, (rp1 + lx) * 2)
				+ buffer.readu16(tmp, (rp2 + lx) * 2)
			buffer.writeu8(soft, r0 + lx, (v + 128) // 256)
		end
	end

	return { x0 = x0, y0 = y0, w = w, h = h, soft = soft }
end

-- Blurred distance in map pixels at fractional map coordinates (pixel centres at +0.5),
-- bilinear. Outside the box it reads the nearest edge pixel.
function LocalField.sample(f: Field, u: number, v: number): number
	local w, h = f.w, f.h
	local fx = u - f.x0 - 0.5
	local fy = v - f.y0 - 0.5
	local ix = math.clamp(math.floor(fx), 0, w - 1)
	local iy = math.clamp(math.floor(fy), 0, h - 1)
	local ix1 = math.min(ix + 1, w - 1)
	local iy1 = math.min(iy + 1, h - 1)
	local tx = math.clamp(fx - ix, 0, 1)
	local ty = math.clamp(fy - iy, 0, 1)
	local soft = f.soft
	local a = buffer.readu8(soft, iy * w + ix)
	local b = buffer.readu8(soft, iy * w + ix1)
	local c = buffer.readu8(soft, iy1 * w + ix)
	local d = buffer.readu8(soft, iy1 * w + ix1)
	return ((a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty) / SCALE
end

return LocalField
