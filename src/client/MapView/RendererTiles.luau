--!strict
--!native
-- HOI4 Tiled Map Renderer (docs/design/20-hoi4-map-and-models.md):
-- * Overview layer: full map at 1:2 scale with Natural Earth basemap, dynamic HOI4 inner-border
--   glow (BorderField), diagonal occupation hatching, and 2-tier 10m rivers.
-- * Detail layer: single 1024x1024 supersampled EditableImage (SUB=2, 508 map px + 2 px apron =
--   2048x2048 studs exact), sliced across 4 Heartbeat frames (256 rows/frame), bilinearly
--   anti-aliased borders/coasts/rivers, close-up procedural micro-textures (farmland patchwork,
--   urban street sprawl, alpine rock & snowcaps, coastal chart contours), and 64x64 EditableMesh
--   3D topographic terrain below Config.Camera.FlatAbove.
--
-- Preserves all Playtest #32 constraints:
-- * EditableImage <= 1024x1024, BasePart <= 2048 studs, evicted images/meshes :Destroy()ed.
-- * Transposed image layout (h - 1 - j, i) shared by SurfaceGui, Decal (90 deg), FlatOverlay
--   (-90 deg), and 3D EditableMesh UVs with zero rotation mismatch.

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BorderField = require(Shared.Map.BorderField)
local Config = require(Shared.Config)
local MapRelief = require(Shared.Map.MapRelief)
local MapStyle = require(Shared.Map.MapStyle)
local FlatOverlay = require(script.Parent.FlatOverlay)
local MapContext = require(script.Parent.MapContext)
local MapLinks = require(script.Parent.MapLinks)
local MapSurface = require(script.Parent.MapSurface)
local RendererTypes = require(script.Parent.RendererTypes)

local RendererTiles = {}

local OVERVIEW_SCALE = 2 -- map pixels per overview image pixel
local MAX_PART_STUDS = 2048
local MAX_IMAGE = 1024
local MAX_DETAIL_IMAGE = 512 -- 512x512 detail tiles (1 MB each, 1.0 stud/px at SUB=4)
local MAX_DETAIL_TILES = 9
local DETAIL_BELOW = 240 -- pre-warm detail tiles below 960 studs so they are crisp before FlatAbove (260)
local STEP_SECONDS = 0.05
local FADE_SECONDS = 0.25
local FEATHER_MAP = 24 -- map pixels of soft edge toward areas with no detail tile
local THICKNESS = 0.05
local DETAIL_Y = -THICKNESS / 2
local OVERVIEW_DROP = 0.5
local DETAIL_STAGGER = 0.05
local OVERVIEW_STAGGER = 0.2
local RELIEF_GRID = 32 -- 32x32 quad grid per 124-px tile (~15.5 studs/vert -> super smooth 3D hills!)
local PAINT_SLICES = 2 -- 256 rows/frame across 2 Heartbeat frames (~2 ms/frame)

local ALPHA = { sea = 0.30, province = 0.48, coast = 0.78, nation = 0.85 }
local OVERVIEW_ALPHA = { sea = 0.18, province = 0.24, coast = 0.58, nation = 0.76 }
local RELIEF_STRENGTH = 0.45 -- subtle extra shade on top of baked basemap (full 0.9 if no basemap)
local RIVER_ALPHA_TRIB = 0.62
local RIVER_ALPHA_MAJOR = 0.88
local OVERVIEW_RIVER_ALPHA = 0.52

type PaintJob = {
	tile: Tile,
	nextJ: number,
	endJ: number,
	sliceRows: number,
}

type Tile = {
	x0: number,
	y0: number,
	w: number,
	h: number,
	scale: number, -- map pixels per image pixel (2 for overview, 1/sub for detail)
	sub: number, -- 1 for overview, DetailSubpixels (2) for detail
	iw: number, -- tile width in image pixels, without apron
	ih: number, -- tile height in image pixels, without apron
	pad: number, -- apron in image pixels on each side
	image: EditableImage,
	mesh: EditableMesh?,
	part: BasePart,
	surface: MapSurface.Surface?,
	open: { left: boolean, right: boolean, top: boolean, bottom: boolean },
	destroyed: boolean,
}

function RendererTiles.new(ctx: MapContext.MapContext): RendererTypes.Renderer?
	local width, height = ctx.map.width, ctx.map.height
	local spp = ctx.studsPerPixel
	local provinces = ctx.map.provinces
	local count = #provinces
	local ids = ctx.raster.ids
	local owners = ctx.state.owners
	local controllers = ctx.state.controllers
	local nations = ctx.index.nations
	local relief = ctx.relief
	local theme = ctx.theme
	local hasBasemap = relief ~= nil and relief.basemap ~= nil and relief.palette ~= nil
	local hasElevation = Config.Map.Relief3D and relief ~= nil and relief.elevation ~= nil
	local maxReliefH = Config.Map.MaxReliefHeight or MapRelief.MAX_RELIEF_HEIGHT

	local isSea = table.create(count, false)
	local isPlainsFarm = table.create(count, false)
	local isMountain = table.create(count, false)
	local urbanCX = table.create(count, -1)
	local urbanCY = table.create(count, -1)
	local urbanRadSq = table.create(count, 0)
	local baseR = table.create(count, 0)
	local baseG = table.create(count, 0)
	local baseB = table.create(count, 0)

	for id = 1, count do
		local p = provinces[id]
		local sea = p.kind == "sea"
		isSea[id] = sea
		if sea then
			baseR[id], baseG[id], baseB[id] = MapStyle.SEA[1], MapStyle.SEA[2], MapStyle.SEA[3]
		else
			local tc = MapStyle.TERRAIN[p.terrain] or MapStyle.TERRAIN.plains
			baseR[id], baseG[id], baseB[id] = tc[1], tc[2], tc[3]
			if p.terrain == "plains" and p.infrastructure >= 2 then
				isPlainsFarm[id] = true
			elseif p.terrain == "mountain" then
				isMountain[id] = true
			end
			if p.victoryPoints > 0 or p.terrain == "urban" then
				urbanCX[id] = p.center[1]
				urbanCY[id] = p.center[2]
				local bld = Config.Props.TownBase
					+ p.victoryPoints * 2
					+ (if p.terrain == "urban" then 6 else 0)
				local radMap = math.min(14, Config.Props.TownSpread * math.sqrt(bld)) / spp * 1.4
				urbanRadSq[id] = radMap * radMap
			end
		end
	end

	-- Flat nation RGB lookup tables (index 0 = unowned).
	local nationR = table.create(#nations, 0)
	local nationG = table.create(#nations, 0)
	local nationB = table.create(#nations, 0)
	for i, n in nations do
		nationR[i], nationG[i], nationB[i] = n.color[1], n.color[2], n.color[3]
	end

	-- Dynamic HOI4 national border & coastline distance field.
	local borderField = BorderField.build(ids, width, height, isSea, owners, controllers)
	local distBuf = borderField.dist
	local bmBuf = if relief then relief.basemap else nil
	local palBuf = if relief then relief.palette else nil
	local elevBuf = if relief then relief.elevation else nil
	local reliefScale = if relief then relief.scale else 2
	local reliefW = if relief then relief.width else 1
	local reliefH = if relief then relief.height else 1

	local linksData = MapLinks.get(ctx)
	local allLinks = linksData.links
	type BoundedLink = {
		link: MapLinks.Link,
		minX: number,
		maxX: number,
		minY: number,
		maxY: number,
	}
	local boundedLinks: { BoundedLink } = table.create(#allLinks)
	for i, lnk in allLinks do
		boundedLinks[i] = {
			link = lnk,
			minX = math.min(lnk.p0x, lnk.p1x, lnk.p2x) - 2,
			maxX = math.max(lnk.p0x, lnk.p1x, lnk.p2x) + 2,
			minY = math.min(lnk.p0y, lnk.p1y, lnk.p2y) - 2,
			maxY = math.max(lnk.p0y, lnk.p1y, lnk.p2y) + 2,
		}
	end
	local roadR, roadG, roadB, roadA =
		MapStyle.ROAD[1], MapStyle.ROAD[2], MapStyle.ROAD[3], MapStyle.ROAD_ALPHA
	local railR, railG, railB, railA =
		MapStyle.RAIL[1], MapStyle.RAIL[2], MapStyle.RAIL[3], MapStyle.RAIL_ALPHA

	local KIND_BY_CODE = { "sea", "province", "coast", "nation" }
	local borderR, borderG, borderB, borderA, overviewA = {}, {}, {}, {}, {}
	for code, kind in KIND_BY_CODE do
		local color = theme.borderInk[kind :: MapStyle.BorderKind] or MapStyle.BORDERS[kind :: any].color
		borderR[code], borderG[code], borderB[code] = color[1], color[2], color[3]
		borderA[code] = ALPHA[kind]
		overviewA[code] = OVERVIEW_ALPHA[kind]
	end

	local riverTribR, riverTribG, riverTribB = theme.riverColor[1], theme.riverColor[2], theme.riverColor[3]
	local riverMajR, riverMajG, riverMajB =
		theme.majorRiverColor[1], theme.majorRiverColor[2], theme.majorRiverColor[3]
	local oceanTintR, oceanTintG, oceanTintB = theme.oceanTint[1], theme.oceanTint[2], theme.oceanTint[3]
	local oceanTintW = theme.oceanTintWeight
	local grainAmt = theme.grainStrength
	local shadeStrength = if hasBasemap then RELIEF_STRENGTH else 0.9

	local function effCtrl(id: number): number
		local c = controllers[id]
		return if c and c ~= 0 then c else owners[id]
	end

	local function borderCode(id: number, other: number, sideOk: boolean): number
		if other == id or other == 0 then
			return 0
		end
		local seaA, seaB = isSea[id], isSea[other]
		if seaA and seaB then
			return if sideOk then 1 else 0
		elseif seaA ~= seaB then
			return if seaA then 0 else 3
		elseif effCtrl(id) ~= effCtrl(other) then
			return if sideOk then 4 else 0
		end
		return if sideOk then 2 else 0
	end

	local function edgeAlpha(tile: Tile, i: number, j: number): number
		local open = tile.open
		local feather = FEATHER_MAP * tile.sub
		local d = feather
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
		if d >= feather then
			return 1
		end
		local t = math.max(d, 0) / feather
		return t * t * (3 - 2 * t)
	end

	local function idAt(x: number, y: number): number
		return buffer.readu16(ids, (y * width + x) * 2)
	end

	-- Base RGB (Natural Earth basemap if present, else terrain/sea fallback) + theme ocean tint.
	local function sampleBaseRgb(id: number, x: number, y: number): (number, number, number)
		local r, g, b
		if bmBuf and palBuf then
			local pIdx = buffer.readu8(bmBuf, y * width + x) * 3
			r = buffer.readu8(palBuf, pIdx)
			g = buffer.readu8(palBuf, pIdx + 1)
			b = buffer.readu8(palBuf, pIdx + 2)
		else
			r, g, b = baseR[id], baseG[id], baseB[id]
		end
		if isSea[id] and oceanTintW > 0 then
			local inv = 1 - oceanTintW
			r = r * inv + oceanTintR * oceanTintW
			g = g * inv + oceanTintG * oceanTintW
			b = b * inv + oceanTintB * oceanTintW
		end
		return r, g, b
	end

	-- Apply HOI4 inner-border glow or occupied diagonal stripes to a land pixel.
	local function shadePolitical(
		id: number,
		r: number,
		g: number,
		b: number,
		distPx: number,
		mapX: number,
		mapY: number,
		closeUp: boolean
	): (number, number, number)
		if isSea[id] then
			return r, g, b
		end
		local own = owners[id]
		local ctrl = controllers[id]
		if ctrl ~= 0 and ctrl ~= own and own ~= 0 then
			return MapStyle.applyOccupation(
				r,
				g,
				b,
				nationR[own],
				nationG[own],
				nationB[own],
				nationR[ctrl],
				nationG[ctrl],
				nationB[ctrl],
				distPx,
				mapX,
				mapY,
				closeUp,
				theme
			)
		elseif own ~= 0 then
			return MapStyle.applyBorderGlow(
				r,
				g,
				b,
				nationR[own],
				nationG[own],
				nationB[own],
				distPx,
				closeUp,
				theme
			)
		end
		return r, g, b
	end

	-- Paint tile image pixels [i0, i1) x [j0, j1) and upload to tile.image.
	local function paint(tile: Tile, i0: number, j0: number, i1: number, j1: number)
		if tile.destroyed then
			return
		end
		local pad = tile.pad
		local isDetail = tile.sub > 1 or tile.scale == 1
		local sub = tile.sub
		local s = tile.scale
		local alphas = if isDetail then borderA else overviewA
		local rows, cols = i1 - i0, j1 - j0
		local region = buffer.create(rows * cols * 4)

		if not isDetail then
			-- Overview tile (1 image pixel per OVERVIEW_SCALE map pixels).
			local half = s // 2
			for j = j0, j1 - 1 do
				local y = math.clamp(tile.y0 + j * s + half, 0, height - 1)
				local column = (j1 - 1 - j) * 4
				for i = i0, i1 - 1 do
					local x = math.clamp(tile.x0 + i * s + half, 0, width - 1)
					local id = idAt(x, y)
					local r, g, b = sampleBaseRgb(id, x, y)
					local distPx = buffer.readu8(distBuf, y * width + x) / BorderField.SCALE
					r, g, b = shadePolitical(id, r, g, b, distPx, x, y, false)

					local light = 1 + MapStyle.grain(x // 2, y // 2) * grainAmt
					local riverTier = 0
					if relief then
						if not hasBasemap then
							light *= MapRelief.shadeAt(relief, x, y, shadeStrength)
						end
						if not isSea[id] then
							riverTier = MapRelief.riverTierAt(relief, x, y)
							if riverTier == 0 then
								riverTier = math.max(
									MapRelief.riverTierAt(relief, x - 1, y),
									MapRelief.riverTierAt(relief, x, y - 1),
									MapRelief.riverTierAt(relief, x - 1, y - 1)
								)
							end
						end
					end
					r *= light
					g *= light
					b *= light

					if riverTier > 0 then
						local ra = if riverTier >= 2
							then OVERVIEW_RIVER_ALPHA * 1.25
							else OVERVIEW_RIVER_ALPHA * 0.75
						local rr = if riverTier >= 2 then riverMajR else riverTribR
						local rg = if riverTier >= 2 then riverMajG else riverTribG
						local rb = if riverTier >= 2 then riverMajB else riverTribB
						r += (rr - r) * ra
						g += (rg - g) * ra
						b += (rb - b) * ra
					end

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
					if code > 0 then
						local a = alphas[code]
						r += (borderR[code] - r) * a
						g += (borderG[code] - g) * a
						b += (borderB[code] - b) * a
					end

					local offset = (i - i0) * cols * 4 + column
					buffer.writeu8(region, offset, math.clamp(math.floor(r + 0.5), 0, 255))
					buffer.writeu8(region, offset + 1, math.clamp(math.floor(g + 0.5), 0, 255))
					buffer.writeu8(region, offset + 2, math.clamp(math.floor(b + 0.5), 0, 255))
					buffer.writeu8(region, offset + 3, 255)
				end
			end
		else
			-- Supersampled HOI4 detail tile (SUB = 4 -> 1.0 stud/px on 512x512):
			-- * Bilinearly interpolated Natural Earth basemap & smooth political contour boundaries
			--   (zero 4-stud stair-stepping on coastlines, borders, fills, or rivers).
			-- * Crisp 1-stud procedural farmland patchwork, urban street grids, alpine snow, shoals.
			-- * Vector quadratic Bezier railways (with crosstie cadence) & roads drawn directly at 1 stud/px.
			local invSub = 1 / sub
			for j = j0, j1 - 1 do
				local mapV = tile.y0 + (j + 0.5) * invSub
				local y = math.clamp(math.floor(mapV), 0, height - 1)
				local fy0 = math.clamp(math.floor(mapV - 0.5), 0, height - 1)
				local fy1 = math.min(fy0 + 1, height - 1)
				local ty = math.clamp(mapV - 0.5 - fy0, 0, 1)
				local column = (j1 - 1 - j) * 4
				local row0 = fy0 * width
				local row1 = fy1 * width

				for i = i0, i1 - 1 do
					local mapU = tile.x0 + (i + 0.5) * invSub
					local x = math.clamp(math.floor(mapU), 0, width - 1)
					local fx0 = math.clamp(math.floor(mapU - 0.5), 0, width - 1)
					local fx1 = math.min(fx0 + 1, width - 1)
					local tx = math.clamp(mapU - 0.5 - fx0, 0, 1)

					local w00 = (1 - tx) * (1 - ty)
					local w10 = tx * (1 - ty)
					local w01 = (1 - tx) * ty
					local w11 = tx * ty

					local id00 = buffer.readu16(ids, (row0 + fx0) * 2)
					local id10 = buffer.readu16(ids, (row0 + fx1) * 2)
					local id01 = buffer.readu16(ids, (row1 + fx0) * 2)
					local id11 = buffer.readu16(ids, (row1 + fx1) * 2)
					local id = idAt(x, y)
					local sea = isSea[id]

					-- Bilinearly interpolated border distance for smooth sub-pixel inner-border glow.
					local d00 = buffer.readu8(distBuf, row0 + fx0)
					local d10 = buffer.readu8(distBuf, row0 + fx1)
					local d01 = buffer.readu8(distBuf, row1 + fx0)
					local d11 = buffer.readu8(distBuf, row1 + fx1)
					local distPx = (d00 * w00 + d10 * w10 + d01 * w01 + d11 * w11) / BorderField.SCALE

					local r, g, b
					local allSame = id00 == id10 and id00 == id01 and id00 == id11
					if allSame then
						-- Bilinearly interpolate Natural Earth basemap across 4 corners (eliminates 4-stud blocks).
						local r00, g00, b00 = sampleBaseRgb(id00, fx0, fy0)
						local r10, g10, b10 = sampleBaseRgb(id00, fx1, fy0)
						local r01, g01, b01 = sampleBaseRgb(id00, fx0, fy1)
						local r11, g11, b11 = sampleBaseRgb(id00, fx1, fy1)
						r = r00 * w00 + r10 * w10 + r01 * w01 + r11 * w11
						g = g00 * w00 + g10 * w10 + g01 * w01 + g11 * w11
						b = b00 * w00 + b10 * w10 + b01 * w01 + b11 * w11
						r, g, b = shadePolitical(id00, r, g, b, distPx, mapU, mapV, false)
					else
						-- Smooth bilinearly blended political fill across borders/coastlines!
						local r00, g00, b00 = sampleBaseRgb(id00, fx0, fy0)
						r00, g00, b00 = shadePolitical(id00, r00, g00, b00, distPx, mapU, mapV, false)
						local r10, g10, b10 = sampleBaseRgb(id10, fx1, fy0)
						r10, g10, b10 = shadePolitical(id10, r10, g10, b10, distPx, mapU, mapV, false)
						local r01, g01, b01 = sampleBaseRgb(id01, fx0, fy1)
						r01, g01, b01 = shadePolitical(id01, r01, g01, b01, distPx, mapU, mapV, false)
						local r11, g11, b11 = sampleBaseRgb(id11, fx1, fy1)
						r11, g11, b11 = shadePolitical(id11, r11, g11, b11, distPx, mapU, mapV, false)
						r = r00 * w00 + r10 * w10 + r01 * w01 + r11 * w11
						g = g00 * w00 + g10 * w10 + g01 * w01 + g11 * w11
						b = b00 * w00 + b10 * w10 + b01 * w01 + b11 * w11
					end

					-- Close-up procedural micro-textures at 1.0 stud/px.
					if sea then
						if distPx <= 5.5 then
							local shoal = math.clamp(1 - distPx / 5.5, 0, 1) * 0.22
							r += (86 - r) * shoal
							g += (118 - g) * shoal
							b += (132 - b) * shoal
							local ring1 = math.abs(distPx - 2.0)
							local ring2 = math.abs(distPx - 4.8)
							if ring1 < 0.22 or ring2 < 0.20 then
								local ra = if ring1 < 0.22 then 0.24 else 0.16
								r += (132 - r) * ra
								g += (156 - g) * ra
								b += (168 - b) * ra
							end
						end
					else
						-- 1. Plains farmland patchwork (rotated field parcels, crisp hedgerows at 1 stud/px).
						if isPlainsFarm[id] then
							local rx = mapU * 0.866 + mapV * 0.5
							local ry = -mapU * 0.5 + mapV * 0.866
							local pxCell = math.floor(rx / 3.2)
							local pyCell = math.floor(ry / 2.0)
							local fg = MapStyle.grain(pxCell, pyCell)
							local mod = 1 + fg * 0.045
							r = r * mod + (if fg > 0 then 3 else -2)
							g = g * mod + (if fg > 0 then 2 else 1)
							b = b * mod - 1
							local edgeX = rx / 3.2 - pxCell
							local edgeY = ry / 2.0 - pyCell
							if edgeX < 0.06 or edgeY < 0.07 then
								r *= 0.91
								g *= 0.94
								b *= 0.89
							end
						end

						-- 2. Urban street sprawl under VP / urban towns.
						local uRadSq = urbanRadSq[id]
						if uRadSq > 0 then
							local dxU = mapU - urbanCX[id]
							local dyU = mapV - urbanCY[id]
							local dSq = dxU * dxU + dyU * dyU
							if dSq < uRadSq then
								local falloff = 1 - math.sqrt(dSq / uRadSq)
								local gx = (mapU * 2.4) % 1
								local gy = (mapV * 2.4) % 1
								if gx < 0.20 or gy < 0.20 then
									local sa = 0.44 * falloff
									r += (58 - r) * sa
									g += (54 - g) * sa
									b += (52 - b) * sa
								elseif MapStyle.grain(math.floor(mapU * 4), math.floor(mapV * 4)) > 0.74 then
									local la = 0.36 * falloff
									r += (232 - r) * la
									g += (186 - g) * la
									b += (112 - b) * la
								end
							end
						end

						-- 3. Alpine rock ridge contrast & snowcaps on high peaks.
						if isMountain[id] and elevBuf then
							local ex = math.clamp(x // reliefScale, 0, reliefW - 1)
							local ey = math.clamp(y // reliefScale, 0, reliefH - 1)
							local ev = buffer.readu8(elevBuf, ey * reliefW + ex)
							if ev > 170 then
								local snow = math.clamp((ev - 170) / 55, 0, 0.75)
								r += (238 - r) * snow
								g += (240 - g) * snow
								b += (244 - b) * snow
							elseif ev > 115 then
								local rock = math.clamp((ev - 115) / 80, 0, 0.26)
								r += (118 - r) * rock
								g += (114 - g) * rock
								b += (110 - b) * rock
							end
						end
					end

					-- High-frequency subtle surface micro-grain (1 stud/px so ground feels tactile, not blurry).
					local fineGrain = MapStyle.grain(i + tile.x0 * sub, j + tile.y0 * sub) * (grainAmt * 0.8)
					local light = 1 + fineGrain
					if relief and not hasBasemap then
						light *= MapRelief.shadeAt(relief, x, y, shadeStrength)
					end
					r *= light
					g *= light
					b *= light

					-- Smooth bilinearly sampled 2-tier 10m rivers (no 4-stud staircases).
					if relief and not sea then
						local t00 = MapRelief.riverTierAt(relief, fx0, fy0)
						local t10 = MapRelief.riverTierAt(relief, fx1, fy0)
						local t01 = MapRelief.riverTierAt(relief, fx0, fy1)
						local t11 = MapRelief.riverTierAt(relief, fx1, fy1)
						if t00 > 0 or t10 > 0 or t01 > 0 or t11 > 0 then
							local rWeight = (if t00 > 0 then w00 else 0)
								+ (if t10 > 0 then w10 else 0)
								+ (if t01 > 0 then w01 else 0)
								+ (if t11 > 0 then w11 else 0)
							if rWeight > 0.34 then
								local isMajor = math.max(t00, t10, t01, t11) >= 2
								local peakA = if isMajor then RIVER_ALPHA_MAJOR else RIVER_ALPHA_TRIB
								local ra = math.clamp((rWeight - 0.34) * 2.6, 0, 1) * peakA
								local rr = if isMajor then riverMajR else riverTribR
								local rg = if isMajor then riverMajG else riverTribG
								local rb = if isMajor then riverMajB else riverTribB
								r += (rr - r) * ra
								g += (rg - g) * ra
								b += (rb - b) * ra
							end
						end
					end

					-- Smooth 0.5-isocontour curved ink borders (razor-thin ~1.5 stud curves, zero 4-stud blocks).
					if not allSame then
						local landW = (if not isSea[id00] then w00 else 0)
							+ (if not isSea[id10] then w10 else 0)
							+ (if not isSea[id01] then w01 else 0)
							+ (if not isSea[id11] then w11 else 0)
						local bestCode = 0
						local bestAA = 0

						-- Coastline contour at landW == 0.5
						if landW > 0.02 and landW < 0.98 then
							local band = math.clamp(1 - math.abs(landW - 0.5) / 0.20, 0, 1)
							if band > 0 then
								bestCode = 3
								bestAA = band * alphas[3]
							end
						elseif landW >= 0.98 then
							-- National border contour at ctrlW == 0.5
							local c0 = effCtrl(id00)
							local sameCtrlW = w00
								+ (if effCtrl(id10) == c0 then w10 else 0)
								+ (if effCtrl(id01) == c0 then w01 else 0)
								+ (if effCtrl(id11) == c0 then w11 else 0)
							if sameCtrlW > 0.02 and sameCtrlW < 0.98 then
								local band = math.clamp(1 - math.abs(sameCtrlW - 0.5) / 0.22, 0, 1)
								if band > 0 then
									bestCode = 4
									bestAA = band * alphas[4]
								end
							else
								-- Internal province border contour at provW == 0.5 (subtle thin line)
								local sameProvW = w00
									+ (if id10 == id00 then w10 else 0)
									+ (if id01 == id00 then w01 else 0)
									+ (if id11 == id00 then w11 else 0)
								if sameProvW > 0.02 and sameProvW < 0.98 then
									local band = math.clamp(1 - math.abs(sameProvW - 0.5) / 0.14, 0, 1)
									if band > 0 then
										bestCode = 2
										bestAA = band * alphas[2]
									end
								end
							end
						else
							-- Subtle sea zone lane contour
							local sameSeaW = w00
								+ (if id10 == id00 then w10 else 0)
								+ (if id01 == id00 then w01 else 0)
								+ (if id11 == id00 then w11 else 0)
							if sameSeaW > 0.02 and sameSeaW < 0.98 then
								local band = math.clamp(1 - math.abs(sameSeaW - 0.5) / 0.12, 0, 1)
								if band > 0 then
									bestCode = 1
									bestAA = band * alphas[1]
								end
							end
						end

						if bestCode > 0 and bestAA > 0 then
							r += (borderR[bestCode] - r) * bestAA
							g += (borderG[bestCode] - g) * bestAA
							b += (borderB[bestCode] - b) * bestAA
						end
					end

					local offset = (i - i0) * cols * 4 + column
					local alpha = if tile.surface then 255 * edgeAlpha(tile, i, j) else 255
					buffer.writeu8(region, offset, math.clamp(math.floor(r + 0.5), 0, 255))
					buffer.writeu8(region, offset + 1, math.clamp(math.floor(g + 0.5), 0, 255))
					buffer.writeu8(region, offset + 2, math.clamp(math.floor(b + 0.5), 0, 255))
					buffer.writeu8(region, offset + 3, math.clamp(math.floor(alpha + 0.5), 0, 255))
				end
			end

			-- Draw smooth vector quadratic Bezier railways & roads directly at 1.0 stud/px
			-- (replaces the old 4-stud integer raster staircases!).
			local sliceMinX = tile.x0 + i0 * invSub
			local sliceMaxX = tile.x0 + i1 * invSub
			local sliceMinY = tile.y0 + j0 * invSub
			local sliceMaxY = tile.y0 + j1 * invSub
			for _, bl in boundedLinks do
				if
					bl.maxX >= sliceMinX
					and bl.minX <= sliceMaxX
					and bl.maxY >= sliceMinY
					and bl.minY <= sliceMaxY
				then
					local lnk = bl.link
					local lr = if lnk.rail then railR else roadR
					local lg = if lnk.rail then railG else roadG
					local lb = if lnk.rail then railB else roadB
					local baseLA = if lnk.rail then railA else roadA
					local approxLen = math.sqrt((lnk.p1x - lnk.p0x) ^ 2 + (lnk.p1y - lnk.p0y) ^ 2)
						+ math.sqrt((lnk.p2x - lnk.p1x) ^ 2 + (lnk.p2y - lnk.p1y) ^ 2)
					local steps = math.max(8, math.ceil(approxLen * sub * 1.5))
					for step = 0, steps do
						local px, py = MapLinks.evalBezier(lnk, step / steps)
						local fi = (px - tile.x0) * sub - 0.5
						local fj = (py - tile.y0) * sub - 0.5
						local ci = math.floor(fi + 0.5)
						local cj = math.floor(fj + 0.5)
						if ci >= i0 and ci < i1 and cj >= j0 and cj < j1 then
							local midId = idAt(
								math.clamp(math.floor(px), 0, width - 1),
								math.clamp(math.floor(py), 0, height - 1)
							)
							if midId > 0 and not isSea[midId] then
								local la = baseLA
								if lnk.rail and (step % 3 == 0) then
									la = math.min(1, baseLA * 1.15)
								end
								local off = (ci - i0) * cols * 4 + (j1 - 1 - cj) * 4
								local or_ = buffer.readu8(region, off)
								local og = buffer.readu8(region, off + 1)
								local ob = buffer.readu8(region, off + 2)
								buffer.writeu8(
									region,
									off,
									math.clamp(math.floor(or_ + (lr - or_) * la + 0.5), 0, 255)
								)
								buffer.writeu8(
									region,
									off + 1,
									math.clamp(math.floor(og + (lg - og) * la + 0.5), 0, 255)
								)
								buffer.writeu8(
									region,
									off + 2,
									math.clamp(math.floor(ob + (lb - ob) * la + 0.5), 0, 255)
								)
							end
						end
					end
				end
			end
		end

		local at = Vector2.new(tile.ih + pad - j1, i0 + pad)
		local size = Vector2.new(cols, rows)
		tile.image:WritePixelsBuffer(at, size, region)
	end

	-- Build a 32x32 FixedSize EditableMesh -> MeshPart displaced by MapRelief.heightAt, with smooth
	-- explicit terrain normals and UVs matching the exact transposed image layout.
	local function buildReliefMeshPart(
		x0: number,
		y0: number,
		w: number,
		h: number,
		iw: number,
		ih: number,
		pad: number,
		yBase: number,
		image: EditableImage
	): (MeshPart?, EditableMesh?)
		if not hasElevation or not relief then
			return nil, nil
		end
		local grid = RELIEF_GRID
		local stride = grid + 1
		local heights = table.create(stride * stride, 0)
		local minY, maxY = math.huge, -math.huge
		for gz = 0, grid do
			local fz = gz / grid
			local mapY = y0 + fz * h
			for gx = 0, grid do
				local fx = gx / grid
				local mapX = x0 + fx * w
				local elevY = MapRelief.heightAt(relief, mapX, mapY, maxReliefH)
				heights[gz * stride + gx + 1] = elevY
				if elevY < minY then
					minY = elevY
				end
				if elevY > maxY then
					maxY = elevY
				end
			end
		end
		-- Completely flat tiles (e.g. open ocean) have 0 height span; use crisp flat Part+MapSurface.
		if maxY - minY < 0.05 then
			return nil, nil
		end

		local okRaw, rawResult = pcall(function()
			return AssetService:CreateEditableMesh()
		end)
		if not okRaw or not rawResult then
			return nil, nil
		end
		local rawMesh = rawResult :: EditableMesh
		local vertIds = table.create(stride * stride, 0)
		local uvIds = table.create(stride * stride, 0)
		local normIds = table.create(stride * stride, 0)
		local halfW = w * spp * 0.5
		local halfH = h * spp * 0.5
		local stepX = w * spp / grid
		local stepZ = h * spp / grid
		local imgW = ih + 2 * pad
		local imgH = iw + 2 * pad

		for gz = 0, grid do
			local fz = gz / grid
			local localZ = fz * h * spp - halfH
			local uvU = (pad + (1 - fz) * ih) / imgW
			for gx = 0, grid do
				local fx = gx / grid
				local localX = fx * w * spp - halfW
				local idx = gz * stride + gx + 1
				local elevY = heights[idx]
				local uvV = (pad + fx * iw) / imgH
				-- Smooth finite-difference terrain normal for crisp directional mountain shading.
				local hL = heights[gz * stride + math.max(gx - 1, 0) + 1]
				local hR = heights[gz * stride + math.min(gx + 1, grid) + 1]
				local hU = heights[math.max(gz - 1, 0) * stride + gx + 1]
				local hD = heights[math.min(gz + 1, grid) * stride + gx + 1]
				local normal = Vector3.new((hL - hR) / (2 * stepX), 1, (hU - hD) / (2 * stepZ)).Unit
				vertIds[idx] = rawMesh:AddVertex(Vector3.new(localX, elevY, localZ))
				uvIds[idx] = rawMesh:AddUV(Vector2.new(uvU, uvV))
				normIds[idx] = rawMesh:AddNormal(normal)
			end
		end

		for gz = 0, grid - 1 do
			for gx = 0, grid - 1 do
				local a = gz * stride + gx + 1
				local b = a + 1
				local c = a + stride
				local d = c + 1
				local f1 = rawMesh:AddTriangle(vertIds[a], vertIds[c], vertIds[b])
				rawMesh:SetFaceUVs(f1, { uvIds[a], uvIds[c], uvIds[b] })
				rawMesh:SetFaceNormals(f1, { normIds[a], normIds[c], normIds[b] })
				local f2 = rawMesh:AddTriangle(vertIds[b], vertIds[c], vertIds[d])
				rawMesh:SetFaceUVs(f2, { uvIds[b], uvIds[c], uvIds[d] })
				rawMesh:SetFaceNormals(f2, { normIds[b], normIds[c], normIds[d] })
			end
		end

		-- Bake into a compact FixedSize EditableMesh, then immediately destroy the raw EditableMesh.
		local okFixed, fixedResult = pcall(function()
			return AssetService:CreateEditableMeshAsync(Content.fromObject(rawMesh), {
				FixedSize = true,
			})
		end)
		rawMesh:Destroy()
		if not okFixed or not fixedResult then
			warn(`[map] ReliefTile FixedSize bake failed ({fixedResult})`)
			return nil, nil
		end
		local fixedMesh = fixedResult :: EditableMesh

		local okPart, partResult = pcall(function()
			return AssetService:CreateMeshPartAsync(Content.fromObject(fixedMesh), {
				CollisionFidelity = Enum.CollisionFidelity.Default,
			})
		end)
		if not okPart or not partResult then
			warn(`[map] ReliefTile CreateMeshPartAsync failed ({partResult})`)
			fixedMesh:Destroy()
			return nil, nil
		end
		local mp = partResult :: MeshPart
		mp.Name = `ReliefTile_{x0}_{y0}`
		mp.Anchored = true
		mp.CanCollide = true
		mp.CanQuery = false
		mp.CanTouch = false
		mp.CastShadow = false
		mp.DoubleSided = true
		mp.Material = Enum.Material.SmoothPlastic
		mp.Color = Color3.new(1, 1, 1)
		mp.TextureContent = Content.fromObject(image)
		local centerY = (minY + maxY) * 0.5
		mp.CFrame = CFrame.new((x0 + w * 0.5) * spp, yBase + centerY, (y0 + h * 0.5) * spp)
		return mp, fixedMesh
	end

	local root = Instance.new("Folder")
	root.Name = "TilesRenderer"
	root.Parent = ctx.root

	local CLOSED = { left = false, right = false, top = false, bottom = false }
	local paintQueue: { PaintJob } = {}

	local function makeTile(
		x0: number,
		y0: number,
		w: number,
		h: number,
		scale: number,
		sub: number,
		pad: number,
		y: number,
		open: { left: boolean, right: boolean, top: boolean, bottom: boolean }?,
		sliced: boolean
	): Tile?
		local isDetail = sub > 1 or scale == 1
		local iw = if isDetail then w * sub else math.ceil(w / scale)
		local ih = if isDetail then h * sub else math.ceil(h / scale)
		local okImg, imgResult = pcall(function()
			return AssetService:CreateEditableImage({ Size = Vector2.new(ih + 2 * pad, iw + 2 * pad) })
		end)
		if not okImg or imgResult == nil then
			warn(`[map] could not create a map tile image ({imgResult})`)
			return nil
		end
		local image = imgResult :: EditableImage

		local part: BasePart
		local surface: MapSurface.Surface? = nil
		local mesh: EditableMesh? = nil

		if isDetail and hasElevation then
			local mp, m = buildReliefMeshPart(x0, y0, w, h, iw, ih, pad, y, image)
			if mp then
				part = mp
				mesh = m
			end
		end

		if not part then
			local p = Instance.new("Part")
			p.Name = if isDetail then `Tile_{x0}_{y0}` else `Overview_{x0}_{y0}`
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
			p.Material = Enum.Material.SmoothPlastic
			p.Color = MapContext.color3(MapStyle.SEA)
			p.Transparency = if isDetail then 1 else 0
			local padMap = pad / sub * (if isDetail then 1 else scale)
			local grow = if MapSurface.useDecal() then padMap else 0
			p.Size = Vector3.new((w + 2 * grow) * spp, THICKNESS, (h + 2 * grow) * spp)
			p.CFrame = CFrame.new((x0 + w / 2) * spp, y, (y0 + h / 2) * spp)
			surface = MapSurface.attach(p, image, Vector2.new(ih, iw), pad, not isDetail) -- overview: decal only (round 10)
			part = p
		end

		local tile: Tile = {
			x0 = x0,
			y0 = y0,
			w = w,
			h = h,
			scale = scale,
			sub = sub,
			iw = iw,
			ih = ih,
			pad = pad,
			image = image,
			mesh = mesh,
			part = part,
			surface = surface,
			open = open or CLOSED,
			destroyed = false,
		}

		if sliced then
			local totalJ = ih + 2 * pad
			local sliceRows = math.max(1, math.ceil(totalJ / PAINT_SLICES))
			local firstEnd = math.min(-pad + sliceRows, ih + pad)
			local painted, paintError = pcall(function()
				paint(tile, -pad, -pad, iw + pad, firstEnd)
			end)
			if not painted then
				warn(`[map] could not paint a map tile image ({paintError})`)
				tile.destroyed = true
				part:Destroy()
				image:Destroy()
				if mesh then
					mesh:Destroy()
				end
				return nil
			end
			if firstEnd < ih + pad then
				table.insert(paintQueue, {
					tile = tile,
					nextJ = firstEnd,
					endJ = ih + pad,
					sliceRows = sliceRows,
				})
			end
		else
			local painted, paintError = pcall(function()
				paint(tile, -pad, -pad, iw + pad, ih + pad)
			end)
			if not painted then
				warn(`[map] could not paint a map tile image ({paintError})`)
				tile.destroyed = true
				part:Destroy()
				image:Destroy()
				if mesh then
					mesh:Destroy()
				end
				return nil
			end
		end

		if isDetail and surface then
			MapSurface.setTransparency(surface, 1)
			MapSurface.fadeTo(surface, 0, FADE_SECONDS)
		end
		part.Parent = root
		return tile
	end

	local flat = FlatOverlay.new(spp)
	local function showFlat(tile: Tile, z: number)
		local p = if tile.sub > 1 then tile.pad / tile.sub else tile.pad * tile.scale
		local x0, y0, x1, y1 = tile.x0 - p, tile.y0 - p, tile.x0 + tile.w + p, tile.y0 + tile.h + p
		flat:add(tile, tile.image, x0, y0, x1, y1, z)
	end

	local function destroyTile(tile: Tile)
		tile.destroyed = true
		flat:remove(tile)
		tile.part:Destroy()
		tile.image:Destroy()
		if tile.mesh then
			tile.mesh:Destroy()
			tile.mesh = nil
		end
	end

	-- Overview chunks (1:2 scale, political HOI4 border-glow map).
	local overview: { Tile } = {}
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
				1,
				1,
				-(OVERVIEW_DROP - ((x0 // chunk + y0 // chunk) % 2) * OVERVIEW_STAGGER) * spp,
				nil,
				false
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

	-- Supersampled detail tiles near the camera (SUB = 2 -> 252 map px + 2 px apron = 512x512 exact, 1 MB each).
	local detail: { [number]: Tile } = {}
	local SUB = math.clamp(Config.Map.DetailSubpixels or 2, 1, 4)
	local PAD_MAP = 2
	local PAD_IMG = PAD_MAP * SUB
	local TILE = math.min(
		math.floor((MAX_DETAIL_IMAGE - 2 * PAD_IMG) / SUB),
		math.floor(MAX_PART_STUDS / spp) - 2 * PAD_MAP
	)
	local columns = math.ceil(width / TILE)
	local rowsCount = math.ceil(height / TILE)

	local function wanted(): { number }
		local camera = workspace.CurrentCamera
		local position = camera.CFrame.Position
		local above = position.Y - DETAIL_Y
		if above > DETAIL_BELOW * spp then
			return {}
		end
		local look = camera.CFrame.LookVector
		local reach = if look.Y < -0.05 then math.min(above / -look.Y, 1500) else 300
		local focus = position + look * reach
		local fx, fz = focus.X / spp, focus.Z / spp
		-- Always cover at least a 3x3 detail ring around focus so no overview seams appear in tactical view.
		local radius = math.max(above * 2.2 / spp, TILE * 1.35)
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
	local buildingTile = false
	local loggedDetail = false
	local destroyed = false
	local connection = RunService.Heartbeat:Connect(function(dt: number)
		-- Advance 1 slice of the frame-budgeted detail paint queue per Heartbeat (~256 rows).
		if #paintQueue > 0 then
			local job = paintQueue[1]
			if job.tile.destroyed then
				table.remove(paintQueue, 1)
			else
				local j1 = math.min(job.nextJ + job.sliceRows, job.endJ)
				local ok = pcall(paint, job.tile, -job.tile.pad, job.nextJ, job.tile.iw + job.tile.pad, j1)
				job.nextJ = j1
				if not ok or job.nextJ >= job.endJ then
					table.remove(paintQueue, 1)
				end
			end
		end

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
		-- Spawn at most one new detail tile asynchronously (CreateMeshPartAsync yields).
		if not buildingTile and #paintQueue == 0 then
			for _, key in keys do
				if not detail[key] then
					buildingTile = true
					local c, r = key % columns, key // columns
					local x0, y0 = c * TILE, r * TILE
					task.spawn(function()
						local tile = makeTile(
							x0,
							y0,
							math.min(TILE, width - x0),
							math.min(TILE, height - y0),
							1 / SUB,
							SUB,
							PAD_IMG,
							if hasElevation then 0 else DETAIL_Y + ((c + r) % 2) * DETAIL_STAGGER * spp,
							openSides(key),
							true
						)
						buildingTile = false
						if tile then
							if destroyed or detail[key] then
								destroyTile(tile)
							else
								detail[key] = tile
								showFlat(tile, 2)
								if not loggedDetail then
									loggedDetail = true
									print(
										`[map] detail tile active: {tile.part.Name} ({tile.iw + 2 * tile.pad}x{tile.ih + 2 * tile.pad}, {spp / tile.sub} stud/px)`
									)
								end
							end
						end
					end)
					break
				end
			end
		end
		-- Re-feather tiles whose neighbors came or went.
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
				local f = math.min(FEATHER_MAP * tile.sub, tile.iw, tile.ih)
				local p, iw, ih = tile.pad, tile.iw, tile.ih
				if open.left ~= old.left then
					paint(tile, -p, -p, f, ih + p)
				end
				if open.right ~= old.right then
					paint(tile, iw - f, -p, iw + p, ih + p)
				end
				if open.top ~= old.top then
					paint(tile, -p, -p, iw + p, f)
				end
				if open.bottom ~= old.bottom then
					paint(tile, -p, ih - f, iw + p, ih + p)
				end
			end
		end
	end)

	local function repaint(tile: Tile, x0: number, y0: number, x1: number, y1: number)
		local pad = tile.pad
		local i0, j0, i1, j1
		if tile.sub > 1 then
			local sub = tile.sub
			i0 = math.max(-pad, math.floor((x0 - tile.x0) * sub))
			j0 = math.max(-pad, math.floor((y0 - tile.y0) * sub))
			i1 = math.min(tile.iw + pad, math.ceil((x1 - tile.x0) * sub))
			j1 = math.min(tile.ih + pad, math.ceil((y1 - tile.y0) * sub))
		else
			local s = tile.scale
			i0 = math.max(-pad, (x0 - tile.x0) // s)
			j0 = math.max(-pad, (y0 - tile.y0) // s)
			i1 = math.min(tile.iw + pad, math.ceil((x1 - tile.x0) / s))
			j1 = math.min(tile.ih + pad, math.ceil((y1 - tile.y0) / s))
		end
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
			local bounds = provinces[id].bounds
			minX = math.min(minX, bounds[1])
			minY = math.min(minY, bounds[2])
			maxX = math.max(maxX, bounds[3])
			maxY = math.max(maxY, bounds[4])
		end
		-- Update Chamfer border distance field in < 0.1 ms for the dirty region.
		BorderField.update(borderField, ids, isSea, owners, controllers, minX, minY, maxX, maxY)
		local pad = BorderField.DIRTY_PAD
		local rx0 = math.max(0, minX - pad)
		local ry0 = math.max(0, minY - pad)
		local rx1 = math.min(width, maxX + pad)
		local ry1 = math.min(height, maxY + pad)
		for _, tile in overview do
			repaint(tile, rx0, ry0, rx1, ry1)
		end
		for _, tile in detail do
			repaint(tile, rx0, ry0, rx1, ry1)
		end
	end

	function renderer.instanceCount(_: any): number
		local n = 1
		for _, tile in overview do
			n += if tile.surface then tile.surface.instances else 1
		end
		for _, tile in detail do
			n += if tile.surface then tile.surface.instances else 1
		end
		return n
	end

	function renderer.setFlat(_: any, on: boolean)
		flat:setOn(on)
	end

	function renderer.destroy(_: any)
		destroyed = true
		renderer.setFlat(renderer, false)
		connection:Disconnect()
		table.clear(paintQueue)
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
			if tile.surface and not tile.surface:alive() then
				return false, `an overview tile's {tile.surface.kind} was removed`
			end
		end
		return true, nil
	end

	return renderer :: any
end

return RendererTiles
