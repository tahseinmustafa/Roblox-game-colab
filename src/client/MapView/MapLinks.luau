--!strict
--!native
-- Rail lines and roads of the living map: 3-point quadratic Bezier links between neighboring
-- provinces routed through the midpoint of their longest shared Adjacency.border polyline so
-- rails, roads, trains, and trucks never cut across sea bays or third countries
-- (docs/design/20-hoi4-map-and-models.md#21).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local MapRaster = require(Shared.Map.MapRaster)
local Scenario = require(Shared.Map.Scenario)
local Schema = require(Shared.Schema)
local ProvinceLayout = require(script.Parent.ProvinceLayout)

export type Link = {
	a: number,
	b: number,
	rail: boolean,
	-- Quadratic Bezier control points in map pixels: P0 = anchor(a), P1 = shared border mid, P2 = anchor(b).
	p0x: number,
	p0y: number,
	p1x: number,
	p1y: number,
	p2x: number,
	p2y: number,
}
export type Links = {
	links: { Link },
	byProvince: { [number]: { Link } }, -- links listed under their lower province id
	-- One byte per map pixel: 0 none, 1 road, 2 rail.
	raster: buffer,
}

-- What MapLinks reads from a MapContext (plain, so tests can build one from a scenario index).
export type Source = {
	map: Schema.MapDef,
	index: Scenario.Index,
	raster: MapRaster.DecodedRaster?,
	studsPerPixel: number?,
}

local MapLinks = {}

local cache: { [any]: Links } = setmetatable({}, { __mode = "k" }) :: any

-- Evaluate quadratic Bezier B(t) in map pixels for t in [0, 1].
function MapLinks.evalBezier(link: Link, t: number): (number, number)
	local u = 1 - t
	local uu = u * u
	local ut2 = 2 * u * t
	local tt = t * t
	return uu * link.p0x + ut2 * link.p1x + tt * link.p2x, uu * link.p0y + ut2 * link.p1y + tt * link.p2y
end

-- Tangent vector B'(t) in map pixels.
function MapLinks.bezierTangent(link: Link, t: number): (number, number)
	local u = 1 - t
	return 2 * u * (link.p1x - link.p0x) + 2 * t * (link.p2x - link.p1x),
		2 * u * (link.p1y - link.p0y) + 2 * t * (link.p2y - link.p1y)
end

-- Small binary heap of { cost, id } for the path searches.
type Heap = { { number } }
local function push(heap: Heap, cost: number, id: number)
	table.insert(heap, { cost, id })
	local i = #heap
	while i > 1 do
		local parent = i // 2
		if heap[parent][1] <= heap[i][1] then
			break
		end
		heap[parent], heap[i] = heap[i], heap[parent]
		i = parent
	end
end
local function pop(heap: Heap): (number, number)
	local top = heap[1]
	local last = table.remove(heap) :: { number }
	if #heap > 0 then
		heap[1] = last
		local i = 1
		while true do
			local l, r, m = i * 2, i * 2 + 1, i
			if l <= #heap and heap[l][1] < heap[m][1] then
				m = l
			end
			if r <= #heap and heap[r][1] < heap[m][1] then
				m = r
			end
			if m == i then
				break
			end
			heap[m], heap[i] = heap[i], heap[m]
			i = m
		end
	end
	return top[1], top[2]
end

-- Midpoint of the longest shared border polyline between neighbors a and b, nudged onto land if needed.
local function sharedBorderMidpoint(
	adj: Schema.Adjacency?,
	a: number,
	b: number,
	ax: number,
	ay: number,
	bx: number,
	by: number,
	raster: MapRaster.DecodedRaster?,
	provinces: { Schema.ProvinceDef }
): (number, number)
	if not adj or not adj.border or #adj.border == 0 then
		return (ax + bx) * 0.5, (ay + by) * 0.5
	end
	local bestPoly: { number }? = nil
	local bestLen = -1
	for _, poly in adj.border do
		local pts = #poly // 2
		if pts >= 2 then
			local len = 0
			for i = 1, pts - 1 do
				local dx = poly[i * 2 + 1] - poly[i * 2 - 1]
				local dy = poly[i * 2 + 2] - poly[i * 2]
				len += math.sqrt(dx * dx + dy * dy)
			end
			if len > bestLen then
				bestLen = len
				bestPoly = poly
			end
		end
	end
	if not bestPoly then
		return (ax + bx) * 0.5, (ay + by) * 0.5
	end
	-- Walk half the polyline arc length to find the true midpoint.
	local target = bestLen * 0.5
	local acc = 0
	local mx, my = bestPoly[1], bestPoly[2]
	local pts = #bestPoly // 2
	for i = 1, pts - 1 do
		local x0, y0 = bestPoly[i * 2 - 1], bestPoly[i * 2]
		local x1, y1 = bestPoly[i * 2 + 1], bestPoly[i * 2 + 2]
		local seg = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
		if acc + seg >= target and seg > 1e-6 then
			local f = (target - acc) / seg
			mx = x0 + (x1 - x0) * f
			my = y0 + (y1 - y0) * f
			break
		end
		acc += seg
	end

	-- Lattice points sit on pixel corners; snap onto an adjacent land pixel (a or b) if the corner
	-- floors onto a sea pixel.
	if raster then
		local id = MapRaster.idAt(raster, mx, my)
		if id == 0 or provinces[id].kind ~= "land" then
			local offsets = {
				{ 0.5, 0.5 },
				{ -0.5, 0.5 },
				{ 0.5, -0.5 },
				{ -0.5, -0.5 },
				{ 1, 0 },
				{ -1, 0 },
				{ 0, 1 },
				{ 0, -1 },
			}
			for _, off in offsets do
				local cx, cy = mx + off[1], my + off[2]
				local nid = MapRaster.idAt(raster, cx, cy)
				if nid == a or nid == b then
					return cx, cy
				end
			end
		end
	end
	return mx, my
end

function MapLinks.get(ctx: Source): Links
	local cached = cache[ctx]
	if cached then
		return cached
	end
	local cfg = Config.Props
	local provinces = ctx.map.provinces
	local neighbors = ctx.index.neighbors
	local width, height = ctx.map.width, ctx.map.height
	local raster = ctx.raster

	-- Lookup table for Adjacency by (min(a,b), max(a,b)).
	local adjMap: { [number]: { [number]: Schema.Adjacency } } = {}
	for _, adj in ctx.map.adjacencies do
		local lo, hi = math.min(adj.a, adj.b), math.max(adj.a, adj.b)
		local row = adjMap[lo]
		if not row then
			row = {}
			adjMap[lo] = row
		end
		row[hi] = adj
	end

	local function anchorXY(id: number): (number, number)
		if raster then
			local layout = ProvinceLayout.get({
				map = ctx.map,
				index = ctx.index,
				raster = raster,
				studsPerPixel = ctx.studsPerPixel or Config.studsPerPixel(),
			}, id)
			return layout.anchorMapX, layout.anchorMapY
		end
		local c = provinces[id].center
		return c[1], c[2]
	end

	local function distance(a: number, b: number): number
		local ca, cb = provinces[a].center, provinces[b].center
		return math.sqrt((ca[1] - cb[1]) ^ 2 + (ca[2] - cb[2]) ^ 2)
	end
	local function linkable(a: number, b: number): boolean
		return distance(a, b) <= 1.5 * (math.sqrt(provinces[a].area) + math.sqrt(provinces[b].area))
	end

	local function paths(
		sources: { number },
		isTarget: { [number]: boolean },
		allowed: (number) -> boolean,
		k: number,
		maxHops: number
	): { [number]: { [number]: boolean } }
		local edges: { [number]: { [number]: boolean } } = {}
		for _, s in sources do
			local best: { [number]: number } = { [s] = 0 }
			local prev: { [number]: number } = {}
			local heap: Heap = {}
			push(heap, 0, s)
			local found = 0
			while #heap > 0 do
				local cost, u = pop(heap)
				if cost <= best[u] and cost < maxHops + 1 then
					if u ~= s and isTarget[u] then
						found += 1
						local v = u
						while v ~= s do
							local w = prev[v]
							local lo, hi = math.min(v, w), math.max(v, w)
							edges[lo] = edges[lo] or {}
							edges[lo][hi] = true
							v = w
						end
						if found >= k then
							break
						end
					else
						for _, w in neighbors[u] do
							if allowed(w) and linkable(u, w) then
								local c = cost + 1 + distance(u, w) * 1e-4
								if c < (best[w] or math.huge) then
									best[w] = c
									prev[w] = u
									push(heap, c, w)
								end
							end
						end
					end
				end
			end
		end
		return edges
	end

	local function isLand(id: number): boolean
		return provinces[id].kind == "land"
	end

	local railTowns, isRailTown = {}, {}
	local towns, isTown = {}, {}
	for id, p in provinces do
		if p.kind == "land" and (p.victoryPoints > 0 or p.terrain == "urban") then
			table.insert(towns, id)
			if p.rail > 0 then
				table.insert(railTowns, id)
				isRailTown[id] = true
			end
		end
	end
	local railEdges = paths(railTowns, isRailTown, function(id: number): boolean
		return isLand(id) and provinces[id].rail > 0
	end, cfg.RailLinksPerTown, cfg.RailMaxHops)

	local onRail: { [number]: boolean } = {}
	for a, list in railEdges do
		onRail[a] = true
		for b in list do
			onRail[b] = true
		end
	end
	local roadSources = {}
	for _, id in towns do
		isTown[id] = true
		if not onRail[id] then
			table.insert(roadSources, id)
		end
	end
	local roadTargets: { [number]: boolean } = table.clone(onRail)
	for id in isTown do
		roadTargets[id] = true
	end
	local roadEdges = paths(roadSources, roadTargets, isLand, cfg.RoadLinksPerTown, cfg.RoadMaxHops)

	local links: { Link } = {}
	local byProvince: { [number]: { Link } } = {}
	local lineRaster = buffer.create(width * height)

	local function add(a: number, b: number, rail: boolean)
		local ax, ay = anchorXY(a)
		local bx, by = anchorXY(b)
		local lo, hi = math.min(a, b), math.max(a, b)
		local adj = if adjMap[lo] then adjMap[lo][hi] else nil
		local mx, my = sharedBorderMidpoint(adj, a, b, ax, ay, bx, by, raster, provinces)
		local link: Link = {
			a = a,
			b = b,
			rail = rail,
			p0x = ax,
			p0y = ay,
			p1x = mx,
			p1y = my,
			p2x = bx,
			p2y = by,
		}
		table.insert(links, link)
		local list = byProvince[a]
		if not list then
			list = {}
			byProvince[a] = list
		end
		table.insert(list, link)

		local len = math.sqrt((mx - ax) ^ 2 + (my - ay) ^ 2) + math.sqrt((bx - mx) ^ 2 + (by - my) ^ 2)
		local steps = math.max(4, math.ceil(len * 2))
		local code = if rail then 2 else 1
		for k = 0, steps do
			local px, py = MapLinks.evalBezier(link, k / steps)
			local x = math.floor(px)
			local y = math.floor(py)
			if x >= 0 and y >= 0 and x < width and y < height then
				local ok = true
				if raster then
					local pid = MapRaster.idAt(raster, x, y)
					ok = pid > 0 and provinces[pid].kind == "land"
				end
				if ok then
					local offset = y * width + x
					if buffer.readu8(lineRaster, offset) < code then
						buffer.writeu8(lineRaster, offset, code)
					end
				end
			end
		end
	end

	for a, list in railEdges do
		for b in list do
			add(a, b, true)
		end
	end
	for a, list in roadEdges do
		for b in list do
			if not (railEdges[a] and railEdges[a][b]) then
				add(a, b, false)
			end
		end
	end

	local result = { links = links, byProvince = byProvince, raster = lineRaster }
	cache[ctx] = result
	return result
end

return MapLinks
