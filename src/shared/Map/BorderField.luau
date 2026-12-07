--!strict
--!native
-- National border & coastline distance field (Chamfer 3-4 metric, clamped to 10 map pixels).
-- Pure Luau so tests and client renderers share it.
-- Used for HOI4 inner-border glow and coastal contour rings (docs/design/20-hoi4-map-and-models.md).

export type BorderField = {
	width: number,
	height: number,
	dist: buffer, -- u8 per map pixel in Chamfer units (3 = 1.0 map pixel, clamped to 30 = 10.0 px)
	-- `dist` blurred by a 5-tap binomial filter (sigma 1 map pixel), same units. Its iso-lines are
	-- smooth curves, so borders and coasts drawn from it have no 4-stud stair steps up close.
	soft: buffer,
	scratch: buffer, -- u16 per map pixel, for the blur's horizontal pass
}

local BorderField = {}

local SCALE = 3 -- cardinal step in Chamfer (3, 4)
local DIAG = 4 -- diagonal step in Chamfer (3, 4)
local MAX_PX = 10
local MAX_DIST = MAX_PX * SCALE -- 30
local DIRTY_PAD = 12 -- > MAX_PX so dirty-box updates match a full build exactly

BorderField.SCALE = SCALE
BorderField.MAX_PX = MAX_PX
BorderField.MAX_DIST = MAX_DIST
BorderField.DIRTY_PAD = DIRTY_PAD

-- Build a flat lookup array: province id -> effective group (-1 for sea/outside, else controller or owner).
local function buildGroupTable(isSea: { boolean }, owners: { number }, controllers: { number }?): { number }
	local count = math.max(#isSea, #owners)
	local group = table.create(count + 1, -1)
	if controllers then
		for id = 1, count do
			if isSea[id] then
				group[id] = -1
			else
				local c = controllers[id]
				group[id] = if c and c ~= 0 then c else (owners[id] or 0)
			end
		end
	else
		for id = 1, count do
			if isSea[id] then
				group[id] = -1
			else
				group[id] = owners[id] or 0
			end
		end
	end
	return group
end

local function recomputeBox(
	dist: buffer,
	ids: buffer,
	width: number,
	height: number,
	group: { number },
	bx0: number,
	by0: number,
	bx1: number,
	by1: number
)
	local maxX = width - 1
	local maxY = height - 1

	-- Pass 0: seed 0 on pixels touching a different effective controller or coastline, MAX_DIST elsewhere.
	for y = by0, by1 do
		local rowOff = y * width
		for x = bx0, bx1 do
			local idx = rowOff + x
			local id = buffer.readu16(ids, idx * 2)
			local g = if id > 0 then group[id] else -1
			local onBorder = false
			if x > 0 then
				local nid = buffer.readu16(ids, (idx - 1) * 2)
				if (if nid > 0 then group[nid] else -1) ~= g then
					onBorder = true
				end
			end
			if not onBorder and x < maxX then
				local nid = buffer.readu16(ids, (idx + 1) * 2)
				if (if nid > 0 then group[nid] else -1) ~= g then
					onBorder = true
				end
			end
			if not onBorder and y > 0 then
				local nid = buffer.readu16(ids, (idx - width) * 2)
				if (if nid > 0 then group[nid] else -1) ~= g then
					onBorder = true
				end
			end
			if not onBorder and y < maxY then
				local nid = buffer.readu16(ids, (idx + width) * 2)
				if (if nid > 0 then group[nid] else -1) ~= g then
					onBorder = true
				end
			end
			buffer.writeu8(dist, idx, if onBorder then 0 else MAX_DIST)
		end
	end

	-- Pass 1: top-left to bottom-right Chamfer (3, 4).
	for y = by0, by1 do
		local rowOff = y * width
		local prevRowOff = rowOff - width
		for x = bx0, bx1 do
			local idx = rowOff + x
			local d = buffer.readu8(dist, idx)
			if d > 0 then
				if x > 0 then
					local v = buffer.readu8(dist, idx - 1) + SCALE
					if v < d then
						d = v
					end
				end
				if y > 0 then
					local v = buffer.readu8(dist, prevRowOff + x) + SCALE
					if v < d then
						d = v
					end
					if x > 0 then
						local d1 = buffer.readu8(dist, prevRowOff + x - 1) + DIAG
						if d1 < d then
							d = d1
						end
					end
					if x < maxX then
						local d2 = buffer.readu8(dist, prevRowOff + x + 1) + DIAG
						if d2 < d then
							d = d2
						end
					end
				end
				buffer.writeu8(dist, idx, d)
			end
		end
	end

	-- Pass 2: bottom-right to top-left Chamfer (3, 4).
	for y = by1, by0, -1 do
		local rowOff = y * width
		local nextRowOff = rowOff + width
		for x = bx1, bx0, -1 do
			local idx = rowOff + x
			local d = buffer.readu8(dist, idx)
			if d > 0 then
				if x < maxX then
					local v = buffer.readu8(dist, idx + 1) + SCALE
					if v < d then
						d = v
					end
				end
				if y < maxY then
					local v = buffer.readu8(dist, nextRowOff + x) + SCALE
					if v < d then
						d = v
					end
					if x < maxX then
						local d1 = buffer.readu8(dist, nextRowOff + x + 1) + DIAG
						if d1 < d then
							d = d1
						end
					end
					if x > 0 then
						local d2 = buffer.readu8(dist, nextRowOff + x - 1) + DIAG
						if d2 < d then
							d = d2
						end
					end
				end
				buffer.writeu8(dist, idx, d)
			end
		end
	end
end

-- Separable binomial blur (1 4 6 4 1) / 16 of `dist` into `soft` over [bx0..bx1] x [by0..by1].
-- Reads up to two pixels outside the box (clamped at the map edge).
local function blurBox(field: BorderField, bx0: number, by0: number, bx1: number, by1: number)
	local dist, soft, tmp = field.dist, field.soft, field.scratch
	local w, h = field.width, field.height
	local maxX, maxY = w - 1, h - 1
	local ty0, ty1 = math.max(0, by0 - 2), math.min(maxY, by1 + 2)
	for y = ty0, ty1 do
		local row = y * w
		for x = bx0, bx1 do
			local xm2 = if x >= 2 then x - 2 else 0
			local xm1 = if x >= 1 then x - 1 else 0
			local xp1 = if x < maxX then x + 1 else maxX
			local xp2 = if x < maxX - 1 then x + 2 else maxX
			local v = buffer.readu8(dist, row + xm2)
				+ 4 * buffer.readu8(dist, row + xm1)
				+ 6 * buffer.readu8(dist, row + x)
				+ 4 * buffer.readu8(dist, row + xp1)
				+ buffer.readu8(dist, row + xp2)
			buffer.writeu16(tmp, (row + x) * 2, v)
		end
	end
	for y = by0, by1 do
		local ym2 = math.max(ty0, y - 2) * w
		local ym1 = math.max(ty0, y - 1) * w
		local y0 = y * w
		local yp1 = math.min(ty1, y + 1) * w
		local yp2 = math.min(ty1, y + 2) * w
		for x = bx0, bx1 do
			local v = buffer.readu16(tmp, (ym2 + x) * 2)
				+ 4 * buffer.readu16(tmp, (ym1 + x) * 2)
				+ 6 * buffer.readu16(tmp, (y0 + x) * 2)
				+ 4 * buffer.readu16(tmp, (yp1 + x) * 2)
				+ buffer.readu16(tmp, (yp2 + x) * 2)
			buffer.writeu8(soft, y0 + x, (v + 128) // 256)
		end
	end
end

function BorderField.build(
	ids: buffer,
	width: number,
	height: number,
	isSea: { boolean },
	owners: { number },
	controllers: { number }?
): BorderField
	local dist = buffer.create(width * height)
	local group = buildGroupTable(isSea, owners, controllers)
	recomputeBox(dist, ids, width, height, group, 0, 0, width - 1, height - 1)
	local field: BorderField = {
		width = width,
		height = height,
		dist = dist,
		soft = buffer.create(width * height),
		scratch = buffer.create(width * height * 2),
	}
	blurBox(field, 0, 0, width - 1, height - 1)
	return field
end

-- Update only the dirty bounding box [x0..x1, y0..y1] expanded by DIRTY_PAD pixels.
function BorderField.update(
	field: BorderField,
	ids: buffer,
	isSea: { boolean },
	owners: { number },
	controllers: { number }?,
	x0: number,
	y0: number,
	x1: number,
	y1: number
)
	local bx0 = math.max(0, math.floor(x0) - DIRTY_PAD)
	local by0 = math.max(0, math.floor(y0) - DIRTY_PAD)
	local bx1 = math.min(field.width - 1, math.floor(x1) + DIRTY_PAD)
	local by1 = math.min(field.height - 1, math.floor(y1) + DIRTY_PAD)
	if bx0 > bx1 or by0 > by1 then
		return
	end
	local group = buildGroupTable(isSea, owners, controllers)
	recomputeBox(field.dist, ids, field.width, field.height, group, bx0, by0, bx1, by1)
	blurBox(field, bx0, by0, bx1, by1)
end

-- Smoothed distance in map pixels, bilinear at fractional map coordinates (pixel centres at +0.5).
function BorderField.softPxAt(field: BorderField, u: number, v: number): number
	local w, h = field.width, field.height
	local fx, fy = u - 0.5, v - 0.5
	local x0 = math.clamp(math.floor(fx), 0, w - 1)
	local y0 = math.clamp(math.floor(fy), 0, h - 1)
	local x1, y1 = math.min(x0 + 1, w - 1), math.min(y0 + 1, h - 1)
	local tx, ty = math.clamp(fx - x0, 0, 1), math.clamp(fy - y0, 0, 1)
	local soft = field.soft
	local a = buffer.readu8(soft, y0 * w + x0)
	local b = buffer.readu8(soft, y0 * w + x1)
	local c = buffer.readu8(soft, y1 * w + x0)
	local d = buffer.readu8(soft, y1 * w + x1)
	return ((a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty) / SCALE
end

-- Distance in map pixels [0 .. MAX_PX] to the nearest foreign border or coastline.
function BorderField.distPxAt(field: BorderField, x: number, y: number): number
	if x < 0 or y < 0 or x >= field.width or y >= field.height then
		return 0
	end
	return buffer.readu8(field.dist, y * field.width + x) / SCALE
end

return BorderField
