--!strict
--!native
-- Rail lines and roads of the living map: straight links between neighbouring province centres.
-- Rail: trunk lines along rail provinces from each rail town (victory points) to its nearest few;
-- roads: from towns off the rail network to their nearest towns or stations. A network, not a link
-- between every pair of neighbours (that drew a triangle mesh). Painted into the map images (a 3D strip was hidden under
-- the map's unlit SurfaceGui at quality 3 and up, playtest #32 round 7, H23); MapProps runs trains
-- and trucks along them. Computed once per map context.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)
local Scenario = require(ReplicatedStorage:WaitForChild("Shared").Map.Scenario)
local Schema = require(ReplicatedStorage:WaitForChild("Shared").Schema)

export type Link = { a: number, b: number, rail: boolean }
export type Links = {
	links: { Link },
	byProvince: { [number]: { Link } }, -- links listed under their lower province id
	-- One byte per map pixel: 0 none, 1 road, 2 rail.
	raster: buffer,
}

-- What MapLinks reads from a MapContext (plain, so tests can build one from a scenario index).
export type Source = { map: Schema.MapDef, index: Scenario.Index }

local MapLinks = {}

local cache: { [any]: Links } = setmetatable({}, { __mode = "k" }) :: any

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

function MapLinks.get(ctx: Source): Links
	local cached = cache[ctx]
	if cached then
		return cached
	end
	local cfg = Config.Props
	local provinces = ctx.map.provinces
	local neighbors = ctx.index.neighbors
	local width, height = ctx.map.width, ctx.map.height

	local function distance(a: number, b: number): number
		local ca, cb = provinces[a].center, provinces[b].center
		return math.sqrt((ca[1] - cb[1]) ^ 2 + (ca[2] - cb[2]) ^ 2)
	end
	-- A neighbour pair whose centres are far apart for their size (a province in pieces) would
	-- draw a long line across other provinces: not a link.
	local function linkable(a: number, b: number): boolean
		return distance(a, b) <= 1.5 * (math.sqrt(provinces[a].area) + math.sqrt(provinces[b].area))
	end

	-- From every source, the paths (in province hops, ties broken by length) to its `k` nearest
	-- targets within `maxHops`, over provinces that pass `allowed`. Returns the edges used.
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
	-- Rail: trunk lines between rail towns (victory points), each to its nearest few.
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
	-- Roads: towns off the rail network to their nearest towns or stations.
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
	local raster = buffer.create(width * height)
	local function add(a: number, b: number, rail: boolean)
		local link: Link = { a = a, b = b, rail = rail }
		table.insert(links, link)
		local list = byProvince[a]
		if not list then
			list = {}
			byProvince[a] = list
		end
		table.insert(list, link)
		local ca, cb = provinces[a].center, provinces[b].center
		local dx, dy = cb[1] - ca[1], cb[2] - ca[2]
		local steps = math.max(2, math.ceil(math.max(math.abs(dx), math.abs(dy)) * 2))
		local code = if rail then 2 else 1
		for k = 0, steps do
			local x = math.floor(ca[1] + dx * k / steps)
			local y = math.floor(ca[2] + dy * k / steps)
			if x >= 0 and y >= 0 and x < width and y < height then
				local offset = y * width + x
				if buffer.readu8(raster, offset) < code then
					buffer.writeu8(raster, offset, code)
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
	local result = { links = links, byProvince = byProvince, raster = raster }
	cache[ctx] = result
	return result
end

return MapLinks
