--!strict
--!native
-- Decodes the province-ID raster (run-length pairs) into a flat u16 buffer for O(1) lookups.
-- Used for tap/click picking and by the image renderer.

local Schema = require(script.Parent.Parent.Schema)

export type DecodedRaster = {
	width: number,
	height: number,
	ids: buffer, -- u16 per pixel, row-major
}

local MapRaster = {}

function MapRaster.decode(raster: Schema.Raster): DecodedRaster
	local width, height = raster.width, raster.height
	local ids = buffer.create(width * height * 2)
	local runs = raster.runs
	local offset = 0
	for i = 1, #runs, 2 do
		local id, count = runs[i], runs[i + 1]
		for _ = 1, count do
			buffer.writeu16(ids, offset, id)
			offset += 2
		end
	end
	assert(offset == width * height * 2, "raster runs do not cover width * height pixels")
	return { width = width, height = height, ids = ids }
end

-- Province id at pixel (x, y), 0-based. Returns 0 outside the map.
function MapRaster.idAt(decoded: DecodedRaster, x: number, y: number): number
	x, y = math.floor(x), math.floor(y)
	if x < 0 or y < 0 or x >= decoded.width or y >= decoded.height then
		return 0
	end
	return buffer.readu16(decoded.ids, (y * decoded.width + x) * 2)
end

return MapRaster
