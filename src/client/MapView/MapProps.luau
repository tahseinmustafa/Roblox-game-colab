--!strict
-- Living map props (user's living-map notes, 2026-11-27): small towns at victory-point and urban
-- provinces, tree clumps in forest provinces, rail lines with trains between rail provinces and
-- roads with trucks between well-built ones, built only near the camera while the 3D map
-- shows (below Config.Camera.FlatAbove, or walking). Cosmetic and client-side: plain parts, no
-- assets (free first), placed deterministically so every visit looks the same.
--
-- Sizes are in studs at avatar scale (like the unit miniatures), not map pixels.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)
local MapRaster = require(ReplicatedStorage:WaitForChild("Shared").Map.MapRaster)
local MapContext = require(script.Parent.MapContext)

export type MapProps = {
	-- On while the 3D map shows (not the flat screen map): props are built near the camera.
	setActive: (self: MapProps, on: boolean) -> (),
	instanceCount: (self: MapProps) -> number,
	destroy: (self: MapProps) -> (),
}

local MapProps = {}

local STEP_SECONDS = 0.25
local BUILDS_PER_STEP = 3 -- provinces built per step, so a fast pan never stalls a frame
local BUCKET = 64 -- map pixels per spatial bucket

local BUILDING_COLORS = {
	Color3.fromRGB(168, 150, 128),
	Color3.fromRGB(150, 128, 108),
	Color3.fromRGB(180, 170, 152),
	Color3.fromRGB(132, 112, 96),
	Color3.fromRGB(160, 140, 120),
}
local ROOF_COLOR = Color3.fromRGB(110, 72, 60)
local RAIL_COLOR = Color3.fromRGB(58, 50, 44)
local ROAD_COLOR = Color3.fromRGB(150, 136, 110)
local TRAIN_COLORS = { Color3.fromRGB(40, 40, 44), Color3.fromRGB(96, 70, 52), Color3.fromRGB(96, 70, 52) }
local TRUCK_COLOR = Color3.fromRGB(88, 96, 70)
local TREE_COLORS = {
	Color3.fromRGB(62, 88, 52),
	Color3.fromRGB(74, 98, 58),
	Color3.fromRGB(56, 78, 50),
	Color3.fromRGB(84, 104, 64),
}

-- Deterministic pseudo-random numbers per province.
local function rng(seed: number): () -> number
	local state = seed % 2147483646 + 1
	return function(): number
		state = (state * 48271) % 2147483647
		return state / 2147483647
	end
end

local function block(
	parent: Instance,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = color
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cframe
	p.Parent = parent
	return p
end

function MapProps.new(ctx: MapContext.MapContext): MapProps
	local cfg = Config.Props
	local spp = ctx.studsPerPixel
	local provinces = ctx.map.provinces

	local folder = Instance.new("Folder")
	folder.Name = "Props"
	folder.Parent = ctx.root

	-- Candidate provinces by bucket of their centre.
	local buckets: { [number]: { number } } = {}
	local columns = math.ceil(ctx.map.width / BUCKET)
	for id, p in provinces do
		local wanted = p.victoryPoints > 0
			or p.terrain == "urban"
			or p.terrain == "forest"
			or p.rail > 0
			or p.infrastructure >= cfg.RoadInfrastructure
		if p.kind == "land" and wanted then
			local key = (p.center[2] // BUCKET) * columns + p.center[1] // BUCKET
			local list = buckets[key]
			if not list then
				list = {}
				buckets[key] = list
			end
			table.insert(list, id)
		end
	end

	-- Whether world point (sx, sz) in studs lies in province `id`.
	local function inside(id: number, sx: number, sz: number): boolean
		return MapRaster.idAt(ctx.raster, sx / spp, sz / spp) == id
	end

	local function buildTown(model: Model, id: number, random: () -> number)
		local p = provinces[id]
		local count =
			math.clamp(cfg.TownBase + p.victoryPoints * 2 + (if p.terrain == "urban" then 6 else 0), 3, 40)
		local cx, cz = p.center[1] * spp, p.center[2] * spp
		local radius = cfg.TownSpread * math.sqrt(count)
		for _ = 1, count * 2 do
			if #model:GetChildren() >= count * 2 then
				break
			end
			local angle = random() * math.pi * 2
			local d = radius * math.sqrt(random())
			local x, z = cx + math.cos(angle) * d, cz + math.sin(angle) * d
			if inside(id, x, z) then
				local w, l = 1.6 + random() * 2.4, 1.6 + random() * 2.4
				-- Taller near the centre, like a town around its square.
				local h = 1.5 + random() * 2.5 + (1 - d / radius) * p.victoryPoints * 0.25
				local turn =
					CFrame.Angles(0, math.floor(random() * 4) * math.pi / 2 + (random() - 0.5) * 0.3, 0)
				local base = CFrame.new(x, h / 2, z) * turn
				block(
					model,
					Vector3.new(w, h, l),
					base,
					BUILDING_COLORS[1 + math.floor(random() * #BUILDING_COLORS)]
				)
				block(
					model,
					Vector3.new(w + 0.2, 0.35, l + 0.2),
					base * CFrame.new(0, h / 2 + 0.17, 0),
					ROOF_COLOR
				)
			end
		end
	end

	local function buildForest(model: Model, id: number, random: () -> number)
		local p = provinces[id]
		local b = p.bounds
		local patches = math.clamp(math.floor(p.area / cfg.ForestAreaPerPatch), 1, cfg.ForestMaxPatches)
		for _ = 1, patches * 3 do
			if patches <= 0 then
				break
			end
			local px = (b[1] + random() * (b[3] - b[1])) * spp
			local pz = (b[2] + random() * (b[4] - b[2])) * spp
			if inside(id, px, pz) then
				patches -= 1
				local trees = cfg.TreesPerPatch + math.floor(random() * cfg.TreesPerPatch)
				for _ = 1, trees do
					local angle = random() * math.pi * 2
					local d = cfg.PatchRadius * math.sqrt(random())
					local x, z = px + math.cos(angle) * d, pz + math.sin(angle) * d
					if inside(id, x, z) then
						local size = 2.2 + random() * 1.8
						block(
							model,
							Vector3.new(size, size * 1.2, size),
							CFrame.new(x, size * 0.55, z),
							TREE_COLORS[1 + math.floor(random() * #TREE_COLORS)],
							Enum.PartType.Ball
						)
					end
				end
			end
		end
	end

	-- Moving vehicles: parts that run back and forth along a link (see the Heartbeat below).
	type Mover =
		{ parts: { BasePart }, offsets: { CFrame }, a: Vector3, b: Vector3, t: number, speed: number }
	local movers: { [Model]: { Mover } } = {}

	-- A straight link from a's centre to b's centre, if it stays on land (Voronoi provinces are
	-- convex, but a coast or a lake can lie between).
	local function landLink(a: number, b: number): (Vector3?, Vector3?)
		local ca, cb = provinces[a].center, provinces[b].center
		for k = 1, 7 do
			local t = k / 8
			local x, y = ca[1] + (cb[1] - ca[1]) * t, ca[2] + (cb[2] - ca[2]) * t
			local id = MapRaster.idAt(ctx.raster, x, y)
			if id == 0 or provinces[id].kind ~= "land" then
				return nil, nil
			end
		end
		return Vector3.new(ca[1] * spp, 0, ca[2] * spp), Vector3.new(cb[1] * spp, 0, cb[2] * spp)
	end

	local function strip(model: Model, a: Vector3, b: Vector3, width: number, color: Color3)
		local length = (b - a).Magnitude
		local mid = (a + b) / 2
		block(
			model,
			Vector3.new(width, 0.12, length),
			CFrame.lookAt(mid + Vector3.new(0, 0.06, 0), b + Vector3.new(0, 0.06, 0)),
			color
		)
	end

	-- Vehicle of `cars` boxes (length, width, height each) following each other.
	local function vehicle(
		model: Model,
		a: Vector3,
		b: Vector3,
		cars: { Vector3 },
		colors: { Color3 },
		speed: number,
		random: () -> number
	): Mover
		local list: { BasePart }, offsets: { CFrame } = {}, {}
		local z = 0
		for i, size in cars do
			local part = block(model, size, CFrame.new(a), colors[(i - 1) % #colors + 1])
			table.insert(list, part)
			table.insert(offsets, CFrame.new(0, size.Y / 2 + 0.1, z + size.Z / 2))
			z += size.Z + 0.25
		end
		return {
			parts = list,
			offsets = offsets,
			a = a,
			b = b,
			t = random(),
			speed = speed / math.max((b - a).Magnitude, 1),
		}
	end

	-- Rail lines and roads from province `id` to its neighbours with a higher id (each link once).
	local function buildLinks(model: Model, id: number, random: () -> number): { Mover }
		local list: { Mover } = {}
		local p = provinces[id]
		for _, other in ctx.index.neighbors[id] do
			local q = provinces[other]
			if other > id and q.kind == "land" then
				local rail = p.rail > 0 and q.rail > 0
				local road = not rail
					and p.infrastructure >= cfg.RoadInfrastructure
					and q.infrastructure >= cfg.RoadInfrastructure
				if rail or road then
					local a, b = landLink(id, other)
					if a and b then
						if rail then
							strip(model, a, b, 0.5, RAIL_COLOR)
							if random() < cfg.TrainChance then
								local wagon = Vector3.new(1.1, 1.1, 2.2)
								table.insert(
									list,
									vehicle(
										model,
										a,
										b,
										{ Vector3.new(1.2, 1.4, 2.4), wagon, wagon, wagon },
										TRAIN_COLORS,
										cfg.TrainSpeed,
										random
									)
								)
							end
						else
							strip(model, a, b, 0.8, ROAD_COLOR)
							if random() < cfg.TruckChance then
								table.insert(
									list,
									vehicle(
										model,
										a,
										b,
										{ Vector3.new(1, 1, 1.1), Vector3.new(1.1, 1.3, 2) },
										{ TRUCK_COLOR },
										cfg.TruckSpeed,
										random
									)
								)
							end
						end
					end
				end
			end
		end
		return list
	end

	local built: { [number]: Model } = {}
	local parts = 0
	local function build(id: number)
		local p = provinces[id]
		local model = Instance.new("Model")
		model.Name = `Props_{id}`
		local random = rng(id * 7919 + 17)
		if p.victoryPoints > 0 or p.terrain == "urban" then
			buildTown(model, id, random)
		end
		if p.terrain == "forest" then
			buildForest(model, id, random)
		end
		local moving = buildLinks(model, id, random)
		if #moving > 0 then
			movers[model] = moving
		end
		parts += #model:GetChildren()
		model.Parent = folder
		built[id] = model
	end
	local function unbuild(id: number)
		local model = built[id]
		if model then
			parts -= #model:GetChildren()
			movers[model] = nil
			model:Destroy()
			built[id] = nil
		end
	end

	-- Where the camera looks on the map plane, in map pixels.
	local function focus(): (number?, number?)
		local camera = workspace.CurrentCamera
		if not camera then
			return nil, nil
		end
		local position = camera.CFrame.Position
		local look = camera.CFrame.LookVector
		if look.Y > -0.05 then
			return position.X / spp, position.Z / spp
		end
		local t = -position.Y / look.Y
		local hit = position + look * math.min(t, cfg.Radius)
		return hit.X / spp, hit.Z / spp
	end

	local active = false
	local elapsed = 0
	local connection = RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < STEP_SECONDS then
			return
		end
		elapsed = 0
		if not active then
			for id in built do
				unbuild(id)
			end
			return
		end
		local fx, fz = focus()
		if not fx or not fz then
			return
		end
		local radius = cfg.Radius / spp
		local wanted: { [number]: number } = {} -- id -> squared distance
		local c0, c1 = (fx - radius) // BUCKET, (fx + radius) // BUCKET
		local r0, r1 = (fz - radius) // BUCKET, (fz + radius) // BUCKET
		for r = r0, r1 do
			for c = c0, c1 do
				local list = buckets[r * columns + c]
				if list and c >= 0 and c < columns then
					for _, id in list do
						local center = provinces[id].center
						local d2 = (center[1] - fx) ^ 2 + (center[2] - fz) ^ 2
						if d2 <= radius * radius then
							wanted[id] = d2
						end
					end
				end
			end
		end
		for id in built do
			if not wanted[id] then
				unbuild(id)
			end
		end
		-- Nearest first, a few per step.
		local missing = {}
		for id, d2 in wanted do
			if not built[id] then
				table.insert(missing, { id = id, d2 = d2 })
			end
		end
		table.sort(missing, function(a, b)
			return a.d2 < b.d2
		end)
		for i = 1, math.min(BUILDS_PER_STEP, #missing) do
			build(missing[i].id)
		end
	end)

	-- Move every vehicle back and forth along its link, all parts in one BulkMoveTo.
	local moveParts: { BasePart } = {}
	local moveFrames: { CFrame } = {}
	local moving = RunService.Heartbeat:Connect(function(dt: number)
		if not active or next(movers) == nil then
			return
		end
		table.clear(moveParts)
		table.clear(moveFrames)
		for _, list in movers do
			for _, m in list do
				m.t = (m.t + dt * m.speed) % 2
				local forward = m.t < 1
				local u = if forward then m.t else 2 - m.t
				local from, to = if forward then m.a else m.b, if forward then m.b else m.a
				local position = m.a:Lerp(m.b, u)
				local base = CFrame.lookAt(position, position + (to - from))
				for i, part in m.parts do
					table.insert(moveParts, part)
					table.insert(moveFrames, base * m.offsets[i])
				end
			end
		end
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end)

	local self = {}
	function self.setActive(_: MapProps, on: boolean)
		active = on and cfg.Enabled
	end
	function self.instanceCount(_: MapProps): number
		return parts
	end
	function self.destroy(_: MapProps)
		connection:Disconnect()
		moving:Disconnect()
		folder:Destroy()
		table.clear(built)
	end
	return self :: any
end

return MapProps
