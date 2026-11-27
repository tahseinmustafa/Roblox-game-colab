--!strict
--!native
-- Rendering prototype B (issue #12): the whole map is one EditableImage on a flat part.
-- Each pixel is colored from the province-ID raster; borders are painted into the image.
-- Recoloring a province repaints only its bounding box.

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MapStyle = require(ReplicatedStorage:WaitForChild("Shared").Map.MapStyle)
local FlatOverlay = require(script.Parent.FlatOverlay)
local MapContext = require(script.Parent.MapContext)
local MapLinks = require(script.Parent.MapLinks)
local MapSurface = require(script.Parent.MapSurface)
local RendererTypes = require(script.Parent.RendererTypes)

local RendererImage = {}

local GRAIN = 0.04 -- paper texture strength
-- How strongly each border kind covers the fill.
local ALPHA = { sea = 0.35, province = 0.55, coast = 0.85, nation = 0.9 }

-- Returns nil if EditableImage is unavailable (the caller falls back to the meshes renderer).
function RendererImage.new(ctx: MapContext.MapContext): RendererTypes.Renderer?
	local width, height = ctx.map.width, ctx.map.height
	local ok, result = pcall(function()
		-- Transposed: see upload below.
		return AssetService:CreateEditableImage({ Size = Vector2.new(height, width) })
	end)
	if not ok or result == nil then
		warn(`[map] EditableImage unavailable ({result}); use the meshes renderer`)
		return nil
	end
	local image: EditableImage = result

	local provinces = ctx.map.provinces
	local count = #provinces
	local ids = ctx.raster.ids
	local pixels = buffer.create(width * height * 4)

	-- Per-province lookups, refreshed when ownership changes.
	local isSea = table.create(count, false)
	local fillR, fillG, fillB = table.create(count, 0), table.create(count, 0), table.create(count, 0)
	local function updateProvince(id: number)
		local c = ctx:fill(id)
		fillR[id], fillG[id], fillB[id] = c[1], c[2], c[3]
		isSea[id] = provinces[id].kind == "sea"
	end
	for id = 1, count do
		updateProvince(id)
	end

	-- Border codes by priority: 1 sea, 2 province, 3 coast, 4 nation (MapStyle.borderKind).
	local KIND_BY_CODE = { "sea", "province", "coast", "nation" }
	local borderR, borderG, borderB, borderA = {}, {}, {}, {}
	for code, kind in KIND_BY_CODE do
		local color = MapStyle.BORDERS[kind :: any].color
		borderR[code], borderG[code], borderB[code], borderA[code] = color[1], color[2], color[3], ALPHA[kind]
	end
	local owners = ctx.state.owners
	-- Rails and roads (MapLinks).
	local lines = MapLinks.get(ctx).raster
	local lineR = { MapStyle.ROAD[1], MapStyle.RAIL[1] }
	local lineG = { MapStyle.ROAD[2], MapStyle.RAIL[2] }
	local lineB = { MapStyle.ROAD[3], MapStyle.RAIL[3] }
	local lineA = { MapStyle.ROAD_ALPHA, MapStyle.RAIL_ALPHA }

	-- Code of the border this pixel should show toward a neighbor, or 0. Nation borders paint
	-- both sides (2 px), coasts paint the land side, province and sea borders paint the pixel
	-- left of / above the edge only (1 px).
	local function borderCode(id: number, other: number, sideOk: boolean): number
		if other == id or other == 0 then
			return 0
		end
		local seaA, seaB = isSea[id], isSea[other]
		if seaA and seaB then
			return if sideOk then 1 else 0
		elseif seaA ~= seaB then
			return if seaA then 0 else 3
		elseif owners[id] ~= owners[other] then
			return 4
		end
		return if sideOk then 2 else 0
	end

	local function paint(x0: number, y0: number, x1: number, y1: number)
		for y = y0, y1 - 1 do
			local row = y * width
			for x = x0, x1 - 1 do
				local id = buffer.readu16(ids, (row + x) * 2)
				local grain = 1 + MapStyle.grain(x, y) * GRAIN
				local r, g, b = fillR[id] * grain, fillG[id] * grain, fillB[id] * grain
				local line = if isSea[id] then 0 else buffer.readu8(lines, row + x)
				if line > 0 then
					local la = lineA[line]
					r += (lineR[line] - r) * la
					g += (lineG[line] - g) * la
					b += (lineB[line] - b) * la
				end

				local code = 0
				if x + 1 < width then
					code = math.max(code, borderCode(id, buffer.readu16(ids, (row + x + 1) * 2), true))
				end
				if y + 1 < height then
					code = math.max(code, borderCode(id, buffer.readu16(ids, (row + width + x) * 2), true))
				end
				if x > 0 then
					code = math.max(code, borderCode(id, buffer.readu16(ids, (row + x - 1) * 2), false))
				end
				if y > 0 then
					code = math.max(code, borderCode(id, buffer.readu16(ids, (row - width + x) * 2), false))
				end
				if code > 0 then
					local a = borderA[code]
					r += (borderR[code] - r) * a
					g += (borderG[code] - g) * a
					b += (borderB[code] - b) * a
				end

				local offset = (row + x) * 4
				buffer.writeu8(pixels, offset, math.clamp(r, 0, 255))
				buffer.writeu8(pixels, offset + 1, math.clamp(g, 0, 255))
				buffer.writeu8(pixels, offset + 2, math.clamp(b, 0, 255))
				buffer.writeu8(pixels, offset + 3, 255)
			end
		end
	end

	-- A SurfaceGui on the Top face is turned 90 degrees against the world: its x axis runs
	-- along -Z and its y axis along +X (measured in Studio). Map pixel (x, y) belongs at world
	-- (x, y) * spp (MapContext.toWorld), so the image is height wide and width tall, and image
	-- pixel (height - 1 - y, x) holds map pixel (x, y).
	local function upload(x0: number, y0: number, x1: number, y1: number)
		local w, h = x1 - x0, y1 - y0
		local region = buffer.create(w * h * 4)
		for y = y0, y1 - 1 do
			local column = (y1 - 1 - y) * 4
			local source = (y * width + x0) * 4
			for i = 0, w - 1 do
				buffer.writeu32(region, i * h * 4 + column, buffer.readu32(pixels, source + i * 4))
			end
		end
		image:WritePixelsBuffer(Vector2.new(height - y1, x0), Vector2.new(h, w), region)
	end

	paint(0, 0, width, height)
	-- A published place without "Allow Mesh / Image APIs" can create the image but not write
	-- it (playtest #32): fall back to the meshes renderer instead of stopping the client script.
	local uploaded, uploadError = pcall(function()
		upload(0, 0, width, height)
	end)
	if not uploaded then
		warn(`[map] EditableImage not writable ({uploadError}); use the meshes renderer`)
		image:Destroy()
		return nil
	end

	local spp = ctx.studsPerPixel
	local part = Instance.new("Part")
	part.Name = "ImageRenderer"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = MapContext.color3(MapStyle.SEA)
	part.Size = Vector3.new(width * spp, 0.2, height * spp)
	part.CFrame = CFrame.new(width * spp / 2, -0.1, height * spp / 2)

	-- Transposed like the image.
	local surface = MapSurface.attach(part, image, Vector2.new(height, width), 0)

	part.Parent = ctx.root

	local renderer = {
		name = "image (B)",
	}

	-- Zoomed out, the map is drawn on screen (FlatOverlay: far parts vanish at low quality).
	local flat = FlatOverlay.new(spp)
	flat:add("map", image, 0, 0, width, height, 1)
	function renderer.setFlat(_: any, on: boolean)
		flat:setOn(on)
	end

	function renderer.refresh(_: any, changed: { number })
		if #changed == 0 then
			return
		end
		local minX, minY, maxX, maxY = width, height, 0, 0
		for _, id in changed do
			updateProvince(id)
			local bounds = provinces[id].bounds
			-- One pixel of margin: neighbors' border pixels depend on this province too.
			minX = math.min(minX, math.max(0, bounds[1] - 1))
			minY = math.min(minY, math.max(0, bounds[2] - 1))
			maxX = math.max(maxX, math.min(width, bounds[3] + 1))
			maxY = math.max(maxY, math.min(height, bounds[4] + 1))
		end
		paint(minX, minY, maxX, maxY)
		upload(minX, minY, maxX, maxY)
	end

	function renderer.instanceCount(_: any): number
		return surface.instances
	end

	function renderer.destroy(_: any)
		flat:setOn(false)
		part:Destroy()
		image:Destroy()
	end

	function renderer.alive(_: any): (boolean, string?)
		if not part:IsDescendantOf(workspace) then
			return false, "image part left the workspace"
		elseif not surface:alive() then
			return false, `map image {surface.kind} was removed`
		elseif image.Size.X == 0 then
			return false, "editable image was released"
		end
		return true, nil
	end

	return renderer :: any
end

return RendererImage
