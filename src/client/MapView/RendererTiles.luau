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
local LocalField = require(Shared.Map.LocalField)
local MapForest = require(Shared.Map.MapForest)
local MapRelief = require(Shared.Map.MapRelief)
local MapStyle = require(Shared.Map.MapStyle)
local FlatOverlay = require(script.Parent.FlatOverlay)
local GroundDetail = require(script.Parent.GroundDetail)
local MapContext = require(script.Parent.MapContext)
local MapLinks = require(script.Parent.MapLinks)
local MapSurface = require(script.Parent.MapSurface)
local ProvinceLayout = require(script.Parent.ProvinceLayout)
local RendererTypes = require(script.Parent.RendererTypes)

local RendererTiles = {}

local OVERVIEW_SCALE = 2 -- map pixels per overview image pixel
local MAX_PART_STUDS = 2048
local MAX_IMAGE = 1024
local MAX_DETAIL_IMAGE = 512 -- 512x512 detail tiles (1 MB each, 1.0 stud/px at SUB=4)
local MAX_DETAIL_TILES = 12 -- 4x3 around the view centre: covers the tilted view's near edge too
local DETAIL_BELOW = 240 -- pre-warm detail tiles below 960 studs so they are crisp before FlatAbove (260)
local STEP_SECONDS = 0.05
local FADE_SECONDS = 0.25
local FEATHER_MAP = 24 -- map pixels of soft edge toward areas with no detail tile
local THICKNESS = 0.05
local DETAIL_Y = -THICKNESS / 2
local OVERVIEW_DROP = 0.5
local DETAIL_STAGGER = 0.05
local OVERVIEW_STAGGER = 0.2
local RELIEF_GRID = 48 -- 48x48 quads per 124-px tile: about 10 studs per vertex, sharper ridges
local PAINT_SLICES = 2 -- 256 rows/frame across 2 Heartbeat frames (~2 ms/frame)

local ALPHA = { sea = 0.16, province = 0.72, coast = 0.7, nation = 0.82 }
local OVERVIEW_ALPHA = { sea = 0.12, province = 0.18, coast = 0.6, nation = 0.8 }
-- Border/coast ink: full strength below INK_IN map pixels of smoothed distance, none past INK_OUT.
local INK_IN, INK_OUT = 0.3, 0.85
-- Forest canopy (MapForest): how much darker each channel gets under full woods.
local FOREST_DARK_R, FOREST_DARK_G, FOREST_DARK_B = 0.42, 0.3, 0.42
local NEIGHBORS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local RELIEF_STRENGTH = 0.45 -- subtle extra shade on top of baked basemap (full 0.9 if no basemap)
-- Close-up ground, woods, towns and rivers (HoI4 close-up references, 2026-12-03).
local GROUND_MOTTLE = 0.22 -- brightness swing of the grass's darker rough patches
local GROUND_GRAIN = 0.035
local CROWN_CELL = 2.6 -- studs between painted tree crowns
local CROWN_R, CROWN_G, CROWN_B = 34, 58, 42
local TOWN_BLOCK = 3.5 -- studs per street block
local TOWN_STREET = 0.45 -- studs of street on each side of a block
local TOWN_SPREAD = 3.0 -- painted town radius (studs) = this * sqrt(buildings), at most TOWN_MAX
local TOWN_MAX = 22
-- River field (LocalField, map pixels): water below RIVER_WATER_IN..OUT, a brown bank to BANK_OUT.
local RIVER_WATER_IN, RIVER_WATER_OUT, RIVER_BANK_OUT = 0.95, 1.2, 1.5
local RIVER_SEED_MAJOR, RIVER_SEED_TRIB = 0, 1 -- Chamfer units: tributaries a little thinner
local RIVER_BANK = { 120, 94, 68 }
local RIVER_MARGIN = 8 -- map pixels of field around a tile

-- Uniform cubic B-spline weight k (0..3) at fraction t.
local function bspline(t: number, k: number): number
	if k == 0 then
		local u = 1 - t
		return u * u * u / 6
	elseif k == 1 then
		return (3 * t * t * t - 6 * t * t + 4) / 6
	elseif k == 2 then
		return (-3 * t * t * t + 3 * t * t + 3 * t + 1) / 6
	end
	return t * t * t / 6
end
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
	river: LocalField.Field?, -- detail tiles: smoothed distance to rivers
	towns: { Town }, -- detail tiles: painted towns reaching into the tile
}

type Town = {
	x: number, -- map pixels
	y: number,
	r: number, -- painted radius, map pixels
	reachSq: number, -- (r * 1.25)^2: outside this no pixel of the town is drawn
	seed: number,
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
	local terrainOf = table.create(count, "plains")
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
		terrainOf[id] = p.terrain
		if sea then
			baseR[id], baseG[id], baseB[id] = MapStyle.SEA[1], MapStyle.SEA[2], MapStyle.SEA[3]
		else
			local tc = MapStyle.TERRAIN[p.terrain] or MapStyle.TERRAIN.plains
			baseR[id], baseG[id], baseB[id] = tc[1], tc[2], tc[3]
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
	-- Smoothed copy: borders, coasts and the country glow are drawn from its iso-lines, which are
	-- curves instead of the 4-stud pixel stairs of the raw field (user feedback 2026-12-03).
	local softBuf = borderField.soft
	local bmBuf = if relief then relief.basemap else nil
	local palBuf = if relief then relief.palette else nil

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
					local distPx = buffer.readu8(softBuf, y * width + x) / BorderField.SCALE
					r, g, b = shadePolitical(id, r, g, b, distPx, x, y, false)
					if not isSea[id] then
						local wood = MapForest.density(relief, x + 0.5, y + 0.5, terrainOf[id])
						if wood > 0 then
							r *= 1 - FOREST_DARK_R * wood
							g *= 1 - FOREST_DARK_G * wood
							b *= 1 - FOREST_DARK_B * wood
						end
					end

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

					local ink = 1 - MapStyle.smoothstep(INK_IN, INK_OUT, distPx)
					local code = 0
					if ink > 0 then
						local s0 = isSea[id]
						local coast = false
						for _, n in NEIGHBORS do
							local nx = math.clamp(x + n[1] * s, 0, width - 1)
							local ny = math.clamp(y + n[2] * s, 0, height - 1)
							if isSea[idAt(nx, ny)] ~= s0 then
								coast = true
								break
							end
						end
						code = if coast then 3 else 4
					else
						if x + s < width then
							code = math.max(code, borderCode(id, idAt(x + s, y), true))
						end
						if y + s < height then
							code = math.max(code, borderCode(id, idAt(x, y + s), true))
						end
						ink = 1
					end
					if code > 0 then
						local a = alphas[code] * ink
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
					local d00 = buffer.readu8(softBuf, row0 + fx0)
					local d10 = buffer.readu8(softBuf, row0 + fx1)
					local d01 = buffer.readu8(softBuf, row1 + fx0)
					local d11 = buffer.readu8(softBuf, row1 + fx1)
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
						r, g, b = shadePolitical(id00, r, g, b, distPx, mapU, mapV, true)
					else
						-- Smooth bilinearly blended political fill across borders/coastlines!
						local r00, g00, b00 = sampleBaseRgb(id00, fx0, fy0)
						r00, g00, b00 = shadePolitical(id00, r00, g00, b00, distPx, mapU, mapV, true)
						local r10, g10, b10 = sampleBaseRgb(id10, fx1, fy0)
						r10, g10, b10 = shadePolitical(id10, r10, g10, b10, distPx, mapU, mapV, true)
						local r01, g01, b01 = sampleBaseRgb(id01, fx0, fy1)
						r01, g01, b01 = shadePolitical(id01, r01, g01, b01, distPx, mapU, mapV, true)
						local r11, g11, b11 = sampleBaseRgb(id11, fx1, fy1)
						r11, g11, b11 = shadePolitical(id11, r11, g11, b11, distPx, mapU, mapV, true)
						r = r00 * w00 + r10 * w10 + r01 * w01 + r11 * w11
						g = g00 * w00 + g10 * w10 + g01 * w01 + g11 * w11
						b = b00 * w00 + b10 * w10 + b01 * w01 + b11 * w11
					end

					-- Close-up ground (playtest feedback 2026-12-03, HoI4 close-up references): grass
					-- mottled with darker rough patches, woods as a dark floor under a carpet of tree
					-- crowns lit from the north-west, towns as street grids with roofs. Each touch is
					-- at stud scale (gx, gy are image pixels = studs at SUB 4).
					local gx = i + tile.x0 * sub
					local gy = j + tile.y0 * sub
					if sea then
						if distPx <= 4 then
							local shoal = (1 - distPx / 4) * 0.18
							r += (52 - r) * shoal
							g += (78 - g) * shoal
							b += (100 - b) * shoal
						end
						local light = 1 + MapStyle.grain(gx, gy) * (grainAmt * 0.8)
						r *= light
						g *= light
						b *= light
					else
						local su, sv = mapU * spp, mapV * spp
						local rough = MapForest.noise(su, sv, 9, 77) * 0.6
							+ MapForest.noise(su, sv, 3, 78) * 0.4
						local light = 1
							+ (0.5 - rough) * GROUND_MOTTLE
							+ MapStyle.grain(gx, gy) * GROUND_GRAIN
						r *= light
						g *= light
						b *= light

						local wood = MapForest.density(relief, mapU, mapV, terrainOf[id])
						if wood > 0 then
							r *= 1 - FOREST_DARK_R * wood
							g *= 1 - FOREST_DARK_G * wood
							b *= 1 - FOREST_DARK_B * wood
							-- Two offset layers of round crowns so the carpet has no visible grid.
							local crownA = math.min(wood * 1.5, 0.95)
							for layer = 0, 1 do
								local off = layer * CROWN_CELL * 0.5
								local seed = 11 + layer * 10
								local cx = (gx + off) // CROWN_CELL
								local cy = (gy + off) // CROWN_CELL
								if MapForest.hash(cx, cy, seed + 3) < wood * 1.15 then
									local rad = 0.95 + MapForest.hash(cx, cy, seed + 2) * 0.5
									local ox = gx
										+ off
										+ 0.5
										- (cx + 0.5) * CROWN_CELL
										- (MapForest.hash(cx, cy, seed) - 0.5)
									local oy = gy
										+ off
										+ 0.5
										- (cy + 0.5) * CROWN_CELL
										- (MapForest.hash(cx, cy, seed + 1) - 0.5)
									local dd = math.sqrt(ox * ox + oy * oy) / rad
									if dd < 1 then
										local tone = 0.85 + MapForest.hash(cx, cy, seed + 4) * 0.3
										local lc = (1.2 - 0.4 * dd - (ox + oy) / rad * 0.22) * tone
										r += (CROWN_R * lc - r) * crownA
										g += (CROWN_G * lc - g) * crownA
										b += (CROWN_B * lc - b) * crownA
									end
								end
							end
						end

						-- Towns: a street grid of small roofs, spilling past the province edge for big cities.
						for _, town in tile.towns do
							local du = mapU - town.x
							local dv = mapV - town.y
							local dSq = du * du + dv * dv
							if dSq < town.reachSq then
								local edge = math.sqrt(dSq) / town.r
									+ (MapForest.noise(su, sv, 6, 91) - 0.5) * 0.5
								if edge < 1 then
									local tu = du * spp + 0.5
									local tv = dv * spp + 0.5
									local pu = tu % TOWN_BLOCK
									local pv = tv % TOWN_BLOCK
									local street = math.abs(pu - TOWN_BLOCK * 0.5)
											> TOWN_BLOCK * 0.5 - TOWN_STREET
										or math.abs(pv - TOWN_BLOCK * 0.5)
											> TOWN_BLOCK * 0.5 - TOWN_STREET
									local tr, tg, tb
									if street then
										tr, tg, tb = 70, 68, 64
									else
										local pick =
											MapForest.hash(tu // TOWN_BLOCK, tv // TOWN_BLOCK, town.seed)
										local shade = 0.85
											+ MapForest.hash(math.floor(tu), math.floor(tv), 22) * 0.3
										if pick < 0.35 then
											tr, tg, tb = 118 * shade, 74 * shade, 60 * shade
										elseif pick < 0.7 then
											tr, tg, tb = 96 * shade, 92 * shade, 88 * shade
										else
											tr, tg, tb = 132 * shade, 120 * shade, 104 * shade
										end
									end
									local fade = math.clamp((1 - edge) * 3, 0, 1) * 0.9
									r += (tr - r) * fade
									g += (tg - g) * fade
									b += (tb - b) * fade
								end
							end
						end
					end
					if relief and not hasBasemap then
						local shade = MapRelief.shadeAt(relief, x, y, shadeStrength)
						r *= shade
						g *= shade
						b *= shade
					end

					-- Province lines: the 0.5 iso-line of a cubic B-spline of "same province as here",
					-- a smooth curve about half a map pixel wide (no stairs). Only near a boundary: with
					-- all four corners alike the spline stays above 0.69 and no line can show.
					if not allSame and not sea then
						local bfx = mapU - 0.5
						local bfy = mapV - 0.5
						local bix = math.floor(bfx)
						local biy = math.floor(bfy)
						local share = 0
						local ttx, tty = bfx - bix, bfy - biy
						for bj = 0, 3 do
							local wy = bspline(tty, bj)
							local ny = math.clamp(biy + bj - 1, 0, height - 1)
							for bi = 0, 3 do
								local nid = idAt(math.clamp(bix + bi - 1, 0, width - 1), ny)
								if nid == id or isSea[nid] then
									share += bspline(ttx, bi) * wy
								end
							end
						end
						local pa = (1 - MapStyle.smoothstep(0.07, 0.16, math.abs(share - 0.5))) * alphas[2]
						if pa > 0 then
							r += (borderR[2] - r) * pa
							g += (borderG[2] - g) * pa
							b += (borderB[2] - b) * pa
						end
					end

					-- Rivers: grey-blue water with a brown bank, from the tile's smoothed river field.
					local riverField = tile.river
					if riverField and not sea then
						local rd = LocalField.sample(riverField, mapU, mapV)
						if rd < RIVER_BANK_OUT then
							local water = 1 - MapStyle.smoothstep(RIVER_WATER_IN, RIVER_WATER_OUT, rd)
							local bank = math.max(
								0,
								1 - MapStyle.smoothstep(RIVER_WATER_OUT, RIVER_BANK_OUT, rd) - water
							) * 0.85
							r += (RIVER_BANK[1] - r) * bank
							g += (RIVER_BANK[2] - g) * bank
							b += (RIVER_BANK[3] - b) * bank
							if water > 0 then
								local streak = 1
									+ (MapForest.noise(mapU * spp, mapV * spp, 2, 55) - 0.5) * 0.12
								r += (riverTribR * streak - r) * water
								g += (riverTribG * streak - g) * water
								b += (riverTribB * streak - b) * water
							end
						end
					end

					-- Ink. National borders and coasts follow the smoothed distance field: a curved line
					-- about two map pixels wide, anti-aliased, with no pixel stairs.
					local ink = 1 - MapStyle.smoothstep(INK_IN, INK_OUT, distPx)
					if ink > 0 then
						local coast = isSea[id00] ~= isSea[id10]
							or isSea[id00] ~= isSea[id01]
							or isSea[id00] ~= isSea[id11]
						if not coast then
							local cx = math.clamp(math.floor(mapU), 1, width - 2)
							local cy = math.clamp(math.floor(mapV), 1, height - 2)
							local s0 = isSea[idAt(cx, cy)]
							coast = isSea[idAt(cx - 1, cy)] ~= s0
								or isSea[idAt(cx + 1, cy)] ~= s0
								or isSea[idAt(cx, cy - 1)] ~= s0
								or isSea[idAt(cx, cy + 1)] ~= s0
						end
						local code = if coast then 3 else 4
						local a = ink * alphas[code]
						r += (borderR[code] - r) * a
						g += (borderG[code] - g) * a
						b += (borderB[code] - b) * a
					elseif not allSame and sea then
						-- Thin, faint sea-zone lines from the 2x2 corner weights.
						local sameW = w00
							+ (if id10 == id00 then w10 else 0)
							+ (if id01 == id00 then w01 else 0)
							+ (if id11 == id00 then w11 else 0)
						if sameW > 0.02 and sameW < 0.98 and isSea[id00] then
							local band = math.clamp(1 - math.abs(sameW - 0.5) / 0.14, 0, 1)
							local a = band * alphas[1]
							r += (borderR[1] - r) * a
							g += (borderG[1] - g) * a
							b += (borderB[1] - b) * a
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

	-- Towns painted on close-up tiles: every land province with victory points or urban ground,
	-- centred where MapProps puts the buildings (ProvinceLayout.townCenter).
	local townIds: { number } = {}
	local townRadius: { [number]: number } = {}
	for id = 1, count do
		local p = provinces[id]
		if p.kind == "land" and (p.victoryPoints > 0 or p.terrain == "urban") then
			local bld = Config.Props.TownBase + p.victoryPoints * 2 + (if p.terrain == "urban" then 6 else 0)
			table.insert(townIds, id)
			townRadius[id] = math.min(TOWN_SPREAD * math.sqrt(bld), TOWN_MAX) / spp
		end
	end
	local townCache: { [number]: Town } = {}
	local noTown: { [number]: boolean } = {}
	local function townOf(id: number): Town?
		local cached = townCache[id]
		if cached or noTown[id] then
			return cached
		end
		local tc = ProvinceLayout.get(ctx, id).townCenter
		if not tc then
			noTown[id] = true
			return nil
		end
		local r = townRadius[id]
		local town: Town = { x = tc.X / spp, y = tc.Z / spp, r = r, reachSq = (r * 1.25) ^ 2, seed = id }
		townCache[id] = town
		return town
	end
	local function townsNear(x0: number, y0: number, w: number, h: number): { Town }
		local reach = TOWN_MAX / spp * 1.25 + RIVER_MARGIN
		local list: { Town } = {}
		for _, id in townIds do
			local b = provinces[id].bounds
			if
				b[3] >= x0 - reach
				and b[1] <= x0 + w + reach
				and b[4] >= y0 - reach
				and b[2] <= y0 + h + reach
			then
				local town = townOf(id)
				if town then
					table.insert(list, town)
				end
			end
		end
		return list
	end

	-- Rivers never change, so each close-up tile keeps its own small smoothed river field.
	local function riverFieldFor(x0: number, y0: number, w: number, h: number): LocalField.Field?
		local rl = relief
		if not rl or not rl.rivers then
			return nil
		end
		return LocalField.build(
			x0 - RIVER_MARGIN,
			y0 - RIVER_MARGIN,
			w + 2 * RIVER_MARGIN,
			h + 2 * RIVER_MARGIN,
			function(x: number, y: number): number
				if x < 0 or y < 0 or x >= width or y >= height then
					return -1
				end
				local tier = MapRelief.riverTierAt(rl, x, y)
				if tier == 0 or isSea[idAt(x, y)] then
					return -1
				end
				return if tier >= 2 then RIVER_SEED_MAJOR else RIVER_SEED_TRIB
			end
		)
	end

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
			river = if isDetail then riverFieldFor(x0, y0, w, h) else nil,
			towns = if isDetail then townsNear(x0, y0, w, h) else {},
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
		if isDetail then
			-- Grass-scale flecks on tiles that are mostly land (they would speckle open sea).
			local land, samples = 0, 0
			for sy = 0, 7 do
				for sx = 0, 7 do
					local mx = math.clamp(math.floor(x0 + (sx + 0.5) * w / 8), 0, width - 1)
					local my = math.clamp(math.floor(y0 + (sy + 0.5) * h / 8), 0, height - 1)
					local sid = idAt(mx, my)
					if sid > 0 and not isSea[sid] then
						land += 1
					end
					samples += 1
				end
			end
			if land / samples >= 0.25 then
				GroundDetail.attach(part)
			end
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
		local loaded = 0
		for _, key in keys do
			keep[key] = true
			if detail[key] then
				loaded += 1
			end
		end
		-- For testers: how many sharp tiles are wanted and how many are on screen yet (a soft band
		-- across the view means these differ, or the band lies outside the wanted tiles).
		root:SetAttribute("DetailWanted", #keys)
		root:SetAttribute("DetailLoaded", loaded)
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
