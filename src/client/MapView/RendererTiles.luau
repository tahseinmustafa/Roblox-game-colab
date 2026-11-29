--!strict
--!native
-- Tiled image renderer for maps bigger than one EditableImage (at most 1024 x 1024 pixels,
-- Roblox creator-docs, classes/EditableImage.yaml) and than one part
-- (at most 2048 studs per side). Used for the world map.
--
-- Two layers:
-- * Overview: the whole map at 1 image pixel per OVERVIEW_SCALE map pixels, split into chunks of
--   at most 2048 studs, slightly below the detail layer. Always present, so the map never has
--   holes, and cheap in memory.
-- * Detail: 1:1 tiles of TILE map pixels, created only near the camera focus when the camera is
--   low enough to see the difference, at most MAX_DETAIL_TILES at a time, one new tile per step.
--   Far tiles are destroyed to free their memory (editable images have a per-device budget).
--
-- Painting is the same as the single-image renderer (RendererImage.luau): fill color per province
-- from the ID raster, paper grain, borders painted into the image. A SurfaceGui on the Top face
-- runs its x axis along -Z and its y axis along +X (measured in Studio, playtest #32), so each
-- image is stored transposed: image pixel (h - 1 - j, i) holds tile pixel (i, j). Images sit on
-- their parts as Decals by default (MapSurface.luau: SurfaceGuis vanish at graphics quality 1-2).

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MapStyle = require(ReplicatedStorage:WaitForChild("Shared").Map.MapStyle)
local FlatOverlay = require(script.Parent.FlatOverlay)
local MapContext = require(script.Parent.MapContext)
local MapLinks = require(script.Parent.MapLinks)
local MapRelief = require(ReplicatedStorage:WaitForChild("Shared").Map.MapRelief)
local MapSurface = require(script.Parent.MapSurface)
local RendererTypes = require(script.Parent.RendererTypes)

local RendererTiles = {}

local MAX_TILE = 512 -- detail tile size in map pixels, at most (smaller if a part would pass 2048 studs)
local OVERVIEW_SCALE = 2 -- map pixels per overview image pixel
local MAX_PART_STUDS = 2048
local MAX_IMAGE = 1024
local MAX_DETAIL_TILES = 12
local DETAIL_BELOW = 1100 -- camera height in studs per map pixel under which detail streams in
local STEP_SECONDS = 0.2
local FADE_SECONDS = 0.35 -- new detail tiles fade in over the overview
local FEATHER = 48 -- detail pixels of soft edge toward areas with no detail tile
local THICKNESS = 0.05
local DETAIL_Y = -THICKNESS / 2 -- detail top face at y = 0 (the walking floor)
local OVERVIEW_DROP = 0.5 -- overview this many studs per map pixel lower, clear of depth fighting
-- Every other detail tile sits this much higher, in studs per map pixel, so the one-pixel apron
-- where two tiles overlap never depth-fights (0.2 studs on the world map; walking over the step
-- is not noticeable, playtest #32 round 10).
local DETAIL_STAGGER = 0.05
local OVERVIEW_STAGGER = 0.2 -- every other overview chunk sits this much higher (see below)

-- No seams (user feedback 2026-11-26: tiles must not show). The two layers are painted to match:
-- * the paper grain is defined on 2 x 2 map-pixel blocks, so the overview (1 pixel per block)
--   and the detail tiles show the same grain;
-- * the overview paints the same borders, with alpha scaled for its wider pixels;
-- * detail tiles sit on invisible parts, fade in, and feather their edges toward areas that have
--   no detail tile, so the sharp area blends into the overview instead of ending in a line.
local GRAIN = 0.035
local ALPHA = { sea = 0.35, province = 0.55, coast = 0.85, nation = 0.9 }
local OVERVIEW_ALPHA = { sea = 0.2, province = 0.3, coast = 0.65, nation = 0.9 }
-- Relief and rivers (MapRelief), on maps that have them.
local RELIEF_STRENGTH = 0.9
local RIVER_ALPHA, OVERVIEW_RIVER_ALPHA = 0.85, 0.5

-- Zoom fade (user's living-map notes, 2026-11-27): detail tiles also carry a close-up image with a
-- light country wash (MapStyle.WASH_CLOSE), so terrain, relief and rivers read near the ground.
-- The 3D map shows the close image (it only exists below Config.Camera.FlatAbove); the flat map
-- fades it in over the political one between these camera heights, in studs per map pixel.
local CLOSE_FADE_FROM, CLOSE_FADE_TO = 300, 90

type Tile = {
	x0: number, -- first map pixel column
	y0: number, -- first map pixel row
	w: number, -- map pixels covered
	h: number,
	scale: number, -- map pixels per image pixel
	iw: number, -- tile size in image pixels, without the apron
	ih: number,
	pad: number, -- apron: image pixels painted past each side, over the neighbor's chunk
	image: EditableImage, -- political: full country wash
	close: EditableImage?, -- detail tiles: light wash (zoom fade)
	part: Part,
	surface: MapSurface.Surface,
	-- Detail tiles: which sides face an area with no detail tile (feathered).
	open: { left: boolean, right: boolean, top: boolean, bottom: boolean },
}

-- Returns nil if EditableImage is unavailable.
function RendererTiles.new(ctx: MapContext.MapContext): RendererTypes.Renderer?
	local width, height = ctx.map.width, ctx.map.height
	local spp = ctx.studsPerPixel
	local provinces = ctx.map.provinces
	local count = #provinces
	local ids = ctx.raster.ids
	local owners = ctx.state.owners

	local isSea = table.create(count, false)
	local fillR, fillG, fillB = table.create(count, 0), table.create(count, 0), table.create(count, 0)
	local closeR, closeG, closeB = table.create(count, 0), table.create(count, 0), table.create(count, 0)
	local function updateProvince(id: number)
		local c = ctx:fill(id)
		fillR[id], fillG[id], fillB[id] = c[1], c[2], c[3]
		local cc = ctx:fill(id, MapStyle.WASH_CLOSE)
		closeR[id], closeG[id], closeB[id] = cc[1], cc[2], cc[3]
		isSea[id] = provinces[id].kind == "sea"
	end
	local relief = ctx.relief
	local riverR, riverG, riverB = MapStyle.RIVER[1], MapStyle.RIVER[2], MapStyle.RIVER[3]
	-- Rails and roads, on detail tiles only (the zoomed-out map stays clean).
	local lines = MapLinks.get(ctx).raster
	local lineR = { MapStyle.ROAD[1], MapStyle.RAIL[1] }
	local lineG = { MapStyle.ROAD[2], MapStyle.RAIL[2] }
	local lineB = { MapStyle.ROAD[3], MapStyle.RAIL[3] }
	local lineA = { MapStyle.ROAD_ALPHA, MapStyle.RAIL_ALPHA }
	for id = 1, count do
		updateProvince(id)
	end

	local KIND_BY_CODE = { "sea", "province", "coast", "nation" }
	local borderR, borderG, borderB, borderA, overviewA = {}, {}, {}, {}, {}
	for code, kind in KIND_BY_CODE do
		local color = MapStyle.BORDERS[kind :: any].color
		borderR[code], borderG[code], borderB[code], borderA[code] = color[1], color[2], color[3], ALPHA[kind]
		overviewA[code] = OVERVIEW_ALPHA[kind]
	end

	-- Border code toward a neighbor (see RendererImage).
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

	-- 0..1 opacity of a detail pixel at tile pixel (i, j): smooth ramp toward open sides.
	local function edgeAlpha(tile: Tile, i: number, j: number): number
		local open = tile.open
		local d = FEATHER
		if open.left then
			d = math.min(d, i)
		end
		if open.right then
			d = math.min(d, tile.iw - 1 - i)
		end
		if open.top then
			d = math.min(d, j)
		end
		if open.bottom then
			d = math.min(d, tile.ih - 1 - j)
		end
		if d >= FEATHER then
			return 1
		end
		local t = math.max(d, 0) / FEATHER -- apron pixels past an open side are clear
		return t * t * (3 - 2 * t)
	end

	local function idAt(x: number, y: number): number
		return buffer.readu16(ids, (y * width + x) * 2)
	end

	-- Paint tile pixels [i0, i1) x [j0, j1) of a tile and upload them. With an apron, i and j run
	-- from -pad to iw + pad - 1.
	local function paint(tile: Tile, i0: number, j0: number, i1: number, j1: number)
		local s = tile.scale
		local pad = tile.pad
		local alphas = if s > 1 then overviewA else borderA
		local riverAlpha = if s > 1 then OVERVIEW_RIVER_ALPHA else RIVER_ALPHA
		local feather = s == 1
		local half = s // 2
		local rows, cols = i1 - i0, j1 - j0
		local region = buffer.create(rows * cols * 4)
		local closeImage = tile.close
		local closeRegion = if closeImage then buffer.create(rows * cols * 4) else nil
		for j = j0, j1 - 1 do
			local y = math.clamp(tile.y0 + j * s + half, 0, height - 1)
			local column = (j1 - 1 - j) * 4
			for i = i0, i1 - 1 do
				local x = math.clamp(tile.x0 + i * s + half, 0, width - 1)
				local id = idAt(x, y)
				local light = 1 + MapStyle.grain(x // 2, y // 2) * GRAIN
				local river = false
				if relief then
					light *= MapRelief.shadeAt(relief, x, y, RELIEF_STRENGTH)
					if not isSea[id] then
						river = MapRelief.riverAt(relief, x, y)
						if not river and s > 1 then
							river = MapRelief.riverAt(relief, x - 1, y)
								or MapRelief.riverAt(relief, x, y - 1)
								or MapRelief.riverAt(relief, x - 1, y - 1)
						end
					end
				end
				local line = if feather and not isSea[id] then buffer.readu8(lines, y * width + x) else 0
				local code = 0
				if x + s < width then
					code = math.max(code, borderCode(id, idAt(x + s, y), true))
				end
				if y + s < height then
					code = math.max(code, borderCode(id, idAt(x, y + s), true))
				end
				if x - s >= 0 then
					code = math.max(code, borderCode(id, idAt(x - s, y), false))
				end
				if y - s >= 0 then
					code = math.max(code, borderCode(id, idAt(x, y - s), false))
				end
				local offset = (i - i0) * cols * 4 + column
				local alpha = if feather then 255 * edgeAlpha(tile, i, j) else 255
				-- Political image, then the close-up one with the light wash.
				for layer = 1, if closeRegion then 2 else 1 do
					local r, g, b
					if layer == 1 then
						r, g, b = fillR[id] * light, fillG[id] * light, fillB[id] * light
					else
						r, g, b = closeR[id] * light, closeG[id] * light, closeB[id] * light
					end
					if river then
						r += (riverR - r) * riverAlpha
						g += (riverG - g) * riverAlpha
						b += (riverB - b) * riverAlpha
					end
					-- Close-up image only: on the political one the lines would end at the edge of the
					-- detail area when zoomed out.
					if line > 0 and layer == 2 then
						local la = lineA[line]
						r += (lineR[line] - r) * la
						g += (lineG[line] - g) * la
						b += (lineB[line] - b) * la
					end
					if code > 0 then
						local a = alphas[code]
						r += (borderR[code] - r) * a
						g += (borderG[code] - g) * a
						b += (borderB[code] - b) * a
					end
					local out = if layer == 1 then region else closeRegion :: buffer
					buffer.writeu8(out, offset, math.clamp(r, 0, 255))
					buffer.writeu8(out, offset + 1, math.clamp(g, 0, 255))
					buffer.writeu8(out, offset + 2, math.clamp(b, 0, 255))
					buffer.writeu8(out, offset + 3, alpha)
				end
			end
		end
		local at, size = Vector2.new(tile.ih + pad - j1, i0 + pad), Vector2.new(cols, rows)
		tile.image:WritePixelsBuffer(at, size, region)
		if closeImage and closeRegion then
			closeImage:WritePixelsBuffer(at, size, closeRegion)
		end
	end

	local root = Instance.new("Folder")
	root.Name = "TilesRenderer"
	root.Parent = ctx.root

	local CLOSED = { left = false, right = false, top = false, bottom = false }

	local function makeTile(
		x0: number,
		y0: number,
		w: number,
		h: number,
		scale: number,
		y: number,
		open: { left: boolean, right: boolean, top: boolean, bottom: boolean }?
	): Tile?
		local iw, ih = math.ceil(w / scale), math.ceil(h / scale)
		-- An image edge is drawn soft, which showed what lies beneath as a straight line between
		-- tiles (playtest #32, H3). A one-pixel apron painted from the neighbor's map pixels and
		-- drawn past the face puts that soft edge over the neighbor.
		local detail = scale == 1
		local pad = 1
		local function newImage(): EditableImage?
			local ok, result = pcall(function()
				return AssetService:CreateEditableImage({ Size = Vector2.new(ih + 2 * pad, iw + 2 * pad) })
			end)
			if not ok or result == nil then
				warn(`[map] could not create a map tile image ({result})`)
				return nil
			end
			return result
		end
		local image = newImage()
		if not image then
			return nil
		end
		local close: EditableImage? = nil
		if detail then
			close = newImage()
			if not close then
				image:Destroy()
				return nil
			end
		end
		local part = Instance.new("Part")
		part.Name = if detail then `Tile_{x0}_{y0}` else `Overview_{x0}_{y0}`
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		part.Color = MapContext.color3(MapStyle.SEA)
		-- Detail parts are invisible so feathered edges show the overview beneath, not the part.
		part.Transparency = if detail then 1 else 0
		-- A decal covers exactly its face, so the part grows by the apron instead (a SurfaceGui
		-- draws the apron past the face). Chunk and tile sizes leave room for it under 2048 studs.
		local grow = if MapSurface.useDecal() then pad * scale else 0
		part.Size = Vector3.new((w + 2 * grow) * spp, THICKNESS, (h + 2 * grow) * spp)
		part.CFrame = CFrame.new((x0 + w / 2) * spp, y, (y0 + h / 2) * spp)
		-- The 3D map is only seen close up (below Config.Camera.FlatAbove): detail tiles show the
		-- light-wash image there. Overview chunks get no SurfaceGui (see MapSurface.attach): theirs
		-- drew over the detail tiles at quality 3+.
		local surface = MapSurface.attach(part, close or image, Vector2.new(ih, iw), pad, not detail)
		local tile: Tile = {
			x0 = x0,
			y0 = y0,
			w = w,
			h = h,
			scale = scale,
			iw = iw,
			ih = ih,
			pad = pad,
			image = image,
			close = close,
			part = part,
			surface = surface,
			open = open or CLOSED,
		}
		-- Writing fails in a published place without "Allow Mesh / Image APIs" (see RendererImage).
		local painted, paintError = pcall(function()
			paint(tile, -pad, -pad, iw + pad, ih + pad)
		end)
		if not painted then
			warn(`[map] could not paint a map tile image ({paintError})`)
			part:Destroy()
			image:Destroy()
			if close then
				close:Destroy()
			end
			return nil
		end
		if detail then
			MapSurface.setTransparency(surface, 1)
			MapSurface.fadeTo(surface, 0, FADE_SECONDS)
		end
		part.Parent = root
		return tile
	end

	local flat = FlatOverlay.new(spp)
	local function showFlat(tile: Tile, z: number)
		local p = tile.pad * tile.scale -- apron in map pixels
		local x0, y0, x1, y1 = tile.x0 - p, tile.y0 - p, tile.x0 + tile.w + p, tile.y0 + tile.h + p
		flat:add(tile, tile.image, x0, y0, x1, y1, z)
		local close = tile.close
		if close then
			flat:add(close, close, x0, y0, x1, y1, z + 1, true)
		end
	end
	-- Close-up images fade in as the camera comes down (CLOSE_FADE_FROM to CLOSE_FADE_TO).
	flat:setFade(function(): number
		local camera = workspace.CurrentCamera
		local above = if camera then camera.CFrame.Position.Y / spp else math.huge
		return math.clamp((above - CLOSE_FADE_TO) / (CLOSE_FADE_FROM - CLOSE_FADE_TO), 0, 1)
	end)

	local function destroyTile(tile: Tile)
		flat:remove(tile)
		tile.part:Destroy()
		tile.image:Destroy()
		local close = tile.close
		if close then
			flat:remove(close)
			close:Destroy()
		end
	end

	-- Overview chunks.
	local overview: { Tile } = {}
	-- Room for the one-pixel apron on each side: in the image, and on the part (decals).
	local chunk = math.floor(
		math.min(MAX_PART_STUDS / spp - 2 * OVERVIEW_SCALE, (MAX_IMAGE - 2) * OVERVIEW_SCALE) / OVERVIEW_SCALE
	) * OVERVIEW_SCALE
	for y0 = 0, height - 1, chunk do
		for x0 = 0, width - 1, chunk do
			local tile = makeTile(
				x0,
				y0,
				math.min(chunk, width - x0),
				math.min(chunk, height - y0),
				OVERVIEW_SCALE,
					-- Checkerboard heights: where aprons overlap, the raised chunk always draws on top,
					-- instead of two coplanar strips flickering against each other.
				-(OVERVIEW_DROP - ((x0 // chunk + y0 // chunk) % 2) * OVERVIEW_STAGGER) * spp
			)
			if not tile then
				for _, t in overview do
					destroyTile(t)
				end
				root:Destroy()
				return nil
			end
			table.insert(overview, tile)
			showFlat(tile, 1)
		end
	end

	-- Detail tiles near the camera.
	local detail: { [number]: Tile } = {} -- key = row * columns + column
	local TILE = math.min(MAX_TILE, MAX_IMAGE - 2, math.floor(MAX_PART_STUDS / spp) - 2)
	local columns = math.ceil(width / TILE)
	local rowsCount = math.ceil(height / TILE)

	local function wanted(): { number }
		local camera = workspace.CurrentCamera
		local position = camera.CFrame.Position
		local above = position.Y - DETAIL_Y
		if above > DETAIL_BELOW * spp then
			return {}
		end
		-- Center on where the camera looks at the map plane (not Camera.Focus: the map camera is
		-- scriptable and does not set it), with a radius that grows with height.
		local look = camera.CFrame.LookVector
		local reach = if look.Y < -0.05 then math.min(above / -look.Y, 1500) else 300
		local focus = position + look * reach
		local fx, fz = focus.X / spp, focus.Z / spp
		local radius = math.clamp(above * 1.6, 300 * spp, 1400 * spp) / spp
		local c0 = math.max(0, math.floor((fx - radius) / TILE))
		local c1 = math.min(columns - 1, math.floor((fx + radius) / TILE))
		local r0 = math.max(0, math.floor((fz - radius) / TILE))
		local r1 = math.min(rowsCount - 1, math.floor((fz + radius) / TILE))
		local keys = {}
		for r = r0, r1 do
			for c = c0, c1 do
				table.insert(keys, r * columns + c)
			end
		end
		-- Nearest first, so the cap drops the far ones.
		table.sort(keys, function(a: number, b: number): boolean
			local ax, az = (a % columns + 0.5) * TILE - fx, (a // columns + 0.5) * TILE - fz
			local bx, bz = (b % columns + 0.5) * TILE - fx, (b // columns + 0.5) * TILE - fz
			return ax * ax + az * az < bx * bx + bz * bz
		end)
		while #keys > MAX_DETAIL_TILES do
			table.remove(keys)
		end
		return keys
	end

	-- Sides of tile `key` with no loaded detail tile next to it (map edges count as closed).
	local function openSides(key: number): { left: boolean, right: boolean, top: boolean, bottom: boolean }
		local c, r = key % columns, key // columns
		return {
			left = c > 0 and detail[key - 1] == nil,
			right = c < columns - 1 and detail[key + 1] == nil,
			top = r > 0 and detail[key - columns] == nil,
			bottom = r < rowsCount - 1 and detail[key + columns] == nil,
		}
	end

	local elapsed = 0
	local connection = RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < STEP_SECONDS then
			return
		end
		elapsed = 0
		local keys = wanted()
		local keep: { [number]: boolean } = {}
		for _, key in keys do
			keep[key] = true
		end
		for key, tile in detail do
			if not keep[key] then
				destroyTile(tile)
				detail[key] = nil
			end
		end
		-- One new tile per step keeps each frame's painting short.
		for _, key in keys do
			if not detail[key] then
				local c, r = key % columns, key // columns
				local x0, y0 = c * TILE, r * TILE
				local tile = makeTile(
					x0,
					y0,
					math.min(TILE, width - x0),
					math.min(TILE, height - y0),
					1,
					-- Checkerboard heights, as for the overview chunks.
					DETAIL_Y + ((c + r) % 2) * DETAIL_STAGGER * spp,
					openSides(key)
				)
				if tile then
					detail[key] = tile
					showFlat(tile, 2)
				end
				break
			end
		end
		-- Re-feather tiles whose neighbors came or went: repaint only the changed edge strips.
		do
			for key, tile in detail do
				local open = openSides(key)
				local old = tile.open
				if
					open.left ~= old.left
					or open.right ~= old.right
					or open.top ~= old.top
					or open.bottom ~= old.bottom
				then
					tile.open = open
					local f = math.min(FEATHER, tile.iw, tile.ih)
					local p, w, h = tile.pad, tile.iw, tile.ih
					if open.left ~= old.left then
						paint(tile, -p, -p, f, h + p)
					end
					if open.right ~= old.right then
						paint(tile, w - f, -p, w + p, h + p)
					end
					if open.top ~= old.top then
						paint(tile, -p, -p, w + p, f)
					end
					if open.bottom ~= old.bottom then
						paint(tile, -p, h - f, w + p, h + p)
					end
				end
			end
		end
	end)

	-- Repaint the part of `tile` covering map pixels [x0, x1) x [y0, y1).
	local function repaint(tile: Tile, x0: number, y0: number, x1: number, y1: number)
		local s, pad = tile.scale, tile.pad
		local i0 = math.max(-pad, (x0 - tile.x0) // s)
		local j0 = math.max(-pad, (y0 - tile.y0) // s)
		local i1 = math.min(tile.iw + pad, math.ceil((x1 - tile.x0) / s))
		local j1 = math.min(tile.ih + pad, math.ceil((y1 - tile.y0) / s))
		if i1 > i0 and j1 > j0 then
			paint(tile, i0, j0, i1, j1)
		end
	end

	local renderer = { name = "tiles (C)" }

	function renderer.refresh(_: any, changed: { number })
		if #changed == 0 then
			return
		end
		local minX, minY, maxX, maxY = width, height, 0, 0
		for _, id in changed do
			updateProvince(id)
			local bounds = provinces[id].bounds
			minX = math.min(minX, math.max(0, bounds[1] - OVERVIEW_SCALE))
			minY = math.min(minY, math.max(0, bounds[2] - OVERVIEW_SCALE))
			maxX = math.max(maxX, math.min(width, bounds[3] + OVERVIEW_SCALE))
			maxY = math.max(maxY, math.min(height, bounds[4] + OVERVIEW_SCALE))
		end
		for _, tile in overview do
			repaint(tile, minX, minY, maxX, maxY)
		end
		for _, tile in detail do
			repaint(tile, minX, minY, maxX, maxY)
		end
	end

	function renderer.instanceCount(_: any): number
		local n = 1
		for _, tile in overview do
			n += tile.surface.instances
		end
		for _, tile in detail do
			n += tile.surface.instances
		end
		return n
	end

	-- Flat map (FlatOverlay): overview images, with the sharp detail tiles near the camera on top.
	function renderer.setFlat(_: any, on: boolean)
		flat:setOn(on)
	end

	function renderer.destroy(_: any)
		renderer.setFlat(renderer, false)
		connection:Disconnect()
		for _, tile in overview do
			destroyTile(tile)
		end
		for _, tile in detail do
			destroyTile(tile)
		end
		table.clear(detail)
		root:Destroy()
	end

	function renderer.alive(_: any): (boolean, string?)
		if not root:IsDescendantOf(workspace) then
			return false, "tiles folder left the workspace"
		end
		for _, tile in overview do
			if not tile.part:IsDescendantOf(root) then
				return false, "an overview tile was removed"
			end
			if not tile.surface:alive() then
				return false, `an overview tile's {tile.surface.kind} was removed`
			end
		end
		return true, nil
	end

	return renderer :: any
end

return RendererTiles
