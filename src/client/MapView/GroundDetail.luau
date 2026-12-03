--!strict
-- Fine ground texture on close-up map tiles (HoI4 close-up references, user 2026-12-03).
-- The painted tile images hold about one pixel per stud, which looks smooth and flat when the
-- camera is close. A tiling Texture with a small generated image adds grass-scale light and dark
-- flecks on top: one shared 256 x 256 EditableImage, repeated every Config.Map.GroundDetailStuds.
-- Transparent where it adds nothing, so the painted map shows through.
--
-- Not yet checked in Studio: whether a Texture draws on the EditableMesh relief MeshParts the
-- same way as on flat parts (playtest round 13 asks).

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)
local MapForest = require(ReplicatedStorage:WaitForChild("Shared").Map.MapForest)

local GroundDetail = {}

local SIZE = 256
local DARK_ALPHA = 0.34
local LIGHT_ALPHA = 0.1

local image: EditableImage? = nil
local failed = false

-- Value noise with cells `cx` x `cy` pixels that repeats every SIZE pixels (SIZE a multiple of both).
local function periodicNoise(x: number, y: number, cx: number, cy: number, seed: number): number
	local nx, ny = SIZE // cx, SIZE // cy
	local fx, fy = x / cx, y / cy
	local ix, iy = math.floor(fx), math.floor(fy)
	local tx, ty = fx - ix, fy - iy
	tx = tx * tx * (3 - 2 * tx)
	ty = ty * ty * (3 - 2 * ty)
	local x0, x1 = ix % nx, (ix + 1) % nx
	local y0, y1 = iy % ny, (iy + 1) % ny
	local a = MapForest.hash(x0, y0, seed)
	local b = MapForest.hash(x1, y0, seed)
	local c = MapForest.hash(x0, y1, seed)
	local d = MapForest.hash(x1, y1, seed)
	return (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty
end

local function build(): EditableImage?
	local ok, result = pcall(function()
		return AssetService:CreateEditableImage({ Size = Vector2.new(SIZE, SIZE) })
	end)
	if not ok or not result then
		warn(`[map] ground detail image not created ({result})`)
		return nil
	end
	local img = result :: EditableImage
	local buf = buffer.create(SIZE * SIZE * 4)
	for y = 0, SIZE - 1 do
		for x = 0, SIZE - 1 do
			-- Grass flecks: fine noise, short strokes stretched along one axis, and soft clumps.
			local n = periodicNoise(x, y, 2, 2, 301) * 0.45
				+ periodicNoise(x, y, 2, 8, 302) * 0.3
				+ periodicNoise(x, y, 16, 16, 303) * 0.25
				- 0.5
			local o = (y * SIZE + x) * 4
			if n < 0 then
				buffer.writeu8(buf, o, 18)
				buffer.writeu8(buf, o + 1, 26)
				buffer.writeu8(buf, o + 2, 14)
				buffer.writeu8(buf, o + 3, math.clamp(math.floor(-n * 2 * DARK_ALPHA * 255), 0, 255))
			else
				buffer.writeu8(buf, o, 214)
				buffer.writeu8(buf, o + 1, 226)
				buffer.writeu8(buf, o + 2, 184)
				buffer.writeu8(buf, o + 3, math.clamp(math.floor(n * 2 * LIGHT_ALPHA * 255), 0, 255))
			end
		end
	end
	img:WritePixelsBuffer(Vector2.zero, Vector2.new(SIZE, SIZE), buf)
	return img
end

-- Puts the detail texture on the top face of a close-up tile part. Does nothing when turned off
-- in Config.Map.GroundDetail or when the image could not be made.
function GroundDetail.attach(part: BasePart)
	if not Config.Map.GroundDetail or failed then
		return
	end
	if not image then
		image = build()
		if not image then
			failed = true
			return
		end
	end
	local tex = Instance.new("Texture")
	tex.Name = "GroundDetail"
	tex.Face = Enum.NormalId.Top
	tex.TextureContent = Content.fromObject(image :: EditableImage)
	tex.StudsPerTileU = Config.Map.GroundDetailStuds
	tex.StudsPerTileV = Config.Map.GroundDetailStuds
	tex.Parent = part
end

return GroundDetail
