--!strict
-- Living map props (docs/design/20-hoi4-map-and-models.md#22-24):
-- * Towns (4-12 buildings max): pitched-roof prop_house_a / prop_house_b, smoking prop_factory,
--   and iconic prop_capitol dome placed once at every nation.capital townCenter.
-- * Ports & Forts: prop_port harbor piers on coastal port provinces, prop_bunker pillboxes on
--   border fort provinces.
-- * Forests: prop_tree_pine (boreal/hills/mountain) and prop_tree_oak (temperate) respecting
--   town, unitSlot, and rail/road exclusion zones.
-- * Steam Trains & Trucks: prop_locomotive (with steam puff!) + 2 prop_wagon boxcars along
--   quadratic Bezier rail links, unit_truck along road links, all flush with 3D terrain (ctx:groundY).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)
local MapForest = require(ReplicatedStorage:WaitForChild("Shared").Map.MapForest)
local MapRaster = require(ReplicatedStorage:WaitForChild("Shared").Map.MapRaster)
local KitRegistry = require(script.Parent.KitRegistry)
local MapContext = require(script.Parent.MapContext)
local MapLinks = require(script.Parent.MapLinks)
local ProvinceLayout = require(script.Parent.ProvinceLayout)

export type MapProps = {
	setActive: (self: MapProps, on: boolean) -> (),
	instanceCount: (self: MapProps) -> number,
	destroy: (self: MapProps) -> (),
}

local MapProps = {}

local STEP_SECONDS = 0.12
local BUILDS_PER_STEP = 8
local BUCKET = 64

local BUILDING_COLORS = {
	Color3.fromRGB(178, 162, 140),
	Color3.fromRGB(160, 140, 118),
	Color3.fromRGB(188, 178, 160),
	Color3.fromRGB(146, 128, 110),
	Color3.fromRGB(170, 152, 132),
}
local FACTORY_COLOR = Color3.fromRGB(142, 124, 112)
local CAPITOL_COLOR = Color3.fromRGB(216, 206, 186)
local PORT_COLOR = Color3.fromRGB(154, 142, 126)
local BUNKER_COLOR = Color3.fromRGB(148, 146, 140)
local LOCO_COLOR = Color3.fromRGB(52, 54, 58)
local WAGON_COLOR = Color3.fromRGB(122, 86, 62)
local TRUCK_COLOR = Color3.fromRGB(92, 102, 74)
-- Dark conifers like HoI4's close-up forests (user references 2026-12-03).
local PINE_COLORS = {
	Color3.fromRGB(34, 56, 38),
	Color3.fromRGB(40, 62, 42),
	Color3.fromRGB(30, 50, 34),
}
local RUNWAY_COLOR = Color3.fromRGB(64, 64, 62)
local RUNWAY_MARK_COLOR = Color3.fromRGB(196, 196, 186)
local HANGAR_COLOR = Color3.fromRGB(150, 150, 146)
local PLANE_COLOR = Color3.fromRGB(112, 116, 108)
local RUNWAY_LENGTH = 16
local AIRFIELD_CLEAR = 10 -- studs around an airfield kept free of trees
local OAK_COLORS = {
	Color3.fromRGB(72, 98, 56),
	Color3.fromRGB(84, 108, 62),
	Color3.fromRGB(64, 88, 50),
}
local STEAM_COLOR = Color3.fromRGB(228, 228, 224)

local function rng(seed: number): () -> number
	local state = seed % 2147483646 + 1
	return function(): number
		state = (state * 48271) % 2147483647
		return state / 2147483647
	end
end

local function fallbackPart(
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

local function placeProp(
	parent: Instance,
	meshId: string,
	cframe: CFrame,
	color: Color3,
	fallbackSize: Vector3,
	fallbackShape: Enum.PartType?
): BasePart
	local mp = KitRegistry.get(meshId, nil, color)
	if mp then
		mp:PivotTo(cframe)
		mp.Parent = parent
		return mp
	end
	return fallbackPart(
		parent,
		fallbackSize,
		cframe * CFrame.new(0, fallbackSize.Y * 0.5, 0),
		color,
		fallbackShape
	)
end

-- Attach a gentle rising white smoke puff emitter (for factories and steam locomotives).
local function attachSmokePuff(part: BasePart, rate: number, lifetime: number, size: number)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "SmokePuff"
	emitter.Color = ColorSequence.new(STEAM_COLOR)
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size * 0.5),
		NumberSequenceKeypoint.new(1, size * 1.8),
	})
	emitter.Lifetime = NumberRange.new(lifetime * 0.8, lifetime * 1.2)
	emitter.Rate = rate
	emitter.Speed = NumberRange.new(1.2, 2.2)
	emitter.SpreadAngle = Vector2.new(14, 14)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Parent = part
end

function MapProps.new(ctx: MapContext.MapContext): MapProps
	local cfg = Config.Props
	local spp = ctx.studsPerPixel
	local provinces = ctx.map.provinces

	local folder = Instance.new("Folder")
	folder.Name = "Props"
	folder.Parent = ctx.root

	local links = MapLinks.get(ctx)

	-- Track capital provinces so each nation.capital gets an iconic prop_capitol at townCenter.
	local isCapital: { [number]: boolean } = {}
	for _, n in ctx.index.nations do
		if n.capital then
			isCapital[n.capital] = true
		end
	end

	-- Candidate provinces by spatial bucket of their center.
	local buckets: { [number]: { number } } = {}
	local columns = math.ceil(ctx.map.width / BUCKET)
	for id, p in provinces do
		-- Every land province: woods (MapForest) can grow anywhere green.
		if p.kind == "land" then
			local key = (p.center[2] // BUCKET) * columns + p.center[1] // BUCKET
			local list = buckets[key]
			if not list then
				list = {}
				buckets[key] = list
			end
			table.insert(list, id)
		end
	end

	local function inside(id: number, sx: number, sz: number): boolean
		return MapRaster.idAt(ctx.raster, sx / spp, sz / spp) == id
	end

	local lineRaster = links.raster
	local mapW, mapH = ctx.map.width, ctx.map.height
	local function nearLine(sx: number, sz: number): boolean
		local mx, mz = math.floor(sx / spp), math.floor(sz / spp)
		for dy = -1, 1 do
			local ny = mz + dy
			if ny >= 0 and ny < mapH then
				local rowOff = ny * mapW
				for dx = -1, 1 do
					local nx = mx + dx
					if nx >= 0 and nx < mapW and buffer.readu8(lineRaster, rowOff + nx) > 0 then
						return true
					end
				end
			end
		end
		return false
	end

	local function buildTown(model: Model, id: number, random: () -> number)
		local p = provinces[id]
		local layout = ProvinceLayout.get(ctx, id)
		local tc = layout.townCenter
		if not tc then
			return
		end
		local cx, cz = tc.X, tc.Z
		local radius = math.max(layout.townRadius, 3.0)
		local maxBuildings =
			math.clamp(cfg.TownBase + p.victoryPoints + (if p.terrain == "urban" then 4 else 0), 4, 12)
		local placed = 0

		-- Place iconic capitol dome once at townCenter of every nation.capital.
		if isCapital[id] then
			local gy = ctx:groundY(cx, cz)
			placeProp(
				model,
				"prop_capitol",
				CFrame.new(cx, gy, cz),
				CAPITOL_COLOR,
				Vector3.new(4.2, 6.2, 4.2)
			)
			placed += 1
		end

		-- Place smoking factory on factory/urban provinces.
		if p.slots.factory > 0 or p.terrain == "urban" then
			local angle = random() * math.pi * 2
			local d = radius * 0.65
			local fx, fz = cx + math.cos(angle) * d, cz + math.sin(angle) * d
			if inside(id, fx, fz) then
				local gy = ctx:groundY(fx, fz)
				local fac = placeProp(
					model,
					"prop_factory",
					CFrame.new(fx, gy, fz) * CFrame.Angles(0, random() * math.pi * 2, 0),
					FACTORY_COLOR,
					Vector3.new(3.6, 4.6, 4.2)
				)
				attachSmokePuff(fac, 2.2, 2.6, 1.0)
				placed += 1
			end
		end

		local minCenterGap = if isCapital[id] then 3.8 else 0
		for _ = 1, maxBuildings * 3 do
			if placed >= maxBuildings then
				break
			end
			local angle = random() * math.pi * 2
			local d = minCenterGap + (radius - minCenterGap) * math.sqrt(random())
			local x, z = cx + math.cos(angle) * d, cz + math.sin(angle) * d
			if inside(id, x, z) then
				local gy = ctx:groundY(x, z)
				local turn =
					CFrame.Angles(0, math.floor(random() * 4) * math.pi / 2 + (random() - 0.5) * 0.25, 0)
				local meshId = if random() < 0.55 then "prop_house_a" else "prop_house_b"
				local fSize = if meshId == "prop_house_a"
					then Vector3.new(2.4, 3.0, 2.6)
					else Vector3.new(2.8, 3.6, 3.0)
				placeProp(
					model,
					meshId,
					CFrame.new(x, gy, z) * turn,
					BUILDING_COLORS[1 + math.floor(random() * #BUILDING_COLORS)],
					fSize
				)
				placed += 1
			end
		end
	end

	local function buildPortAndForts(model: Model, id: number)
		local p = provinces[id]
		local layout = ProvinceLayout.get(ctx, id)
		if p.slots.port > 0 and layout.portSpot then
			local ps = layout.portSpot
			local gy = ctx:groundY(ps.X, ps.Z)
			placeProp(
				model,
				"prop_port",
				CFrame.new(ps.X, gy, ps.Z) * CFrame.Angles(0, layout.portYaw, 0),
				PORT_COLOR,
				Vector3.new(2.4, 2.2, 3.6)
			)
		end
		if p.slots.fort > 0 then
			for _, cf in layout.fortSpots do
				placeProp(model, "prop_bunker", cf, BUNKER_COLOR, Vector3.new(2.0, 1.2, 2.0))
			end
		end
	end

	-- Airfields (province airBase slot, or big cities): a runway with markings, a hangar, a tower and two parked
	-- planes from plain parts, beside the town on fairly level ground.
	local airfieldAt: { [number]: Vector3 } = {}
	local function buildAirfield(model: Model, id: number, random: () -> number)
		local p = provinces[id]
		local layout = ProvinceLayout.get(ctx, id)
		local baseX, baseZ, gap
		if layout.townCenter then
			baseX, baseZ, gap = layout.townCenter.X, layout.townCenter.Z, layout.townRadius + 9
		else
			baseX, baseZ, gap = p.center[1] * spp, p.center[2] * spp, 0
		end
		local half = RUNWAY_LENGTH * 0.5
		for attempt = 0, 11 do
			local angle = attempt * math.pi / 6 + random() * 0.3
			local d = if attempt == 0 and gap == 0 then 0 else gap
			local x, z = baseX + math.cos(angle) * d, baseZ + math.sin(angle) * d
			local yaw = if random() < 0.5 then 0 else math.pi / 2
			local ax, az = math.cos(yaw) * half, -math.sin(yaw) * half
			local slotClear = true
			for _, slot in layout.unitSlots do
				local dx, dz = x - slot.X, z - slot.Z
				if dx * dx + dz * dz < 64 then
					slotClear = false
				end
			end
			if
				slotClear
				and inside(id, x, z)
				and inside(id, x + ax, z + az)
				and inside(id, x - ax, z - az)
				and not nearLine(x, z)
			then
				local y1, y2, y0 = ctx:groundY(x + ax, z + az), ctx:groundY(x - ax, z - az), ctx:groundY(x, z)
				if math.abs(y1 - y2) < 1.5 and math.abs(y0 - (y1 + y2) * 0.5) < 1 then
					local frame = CFrame.new(x, y0, z) * CFrame.Angles(0, yaw, 0)
					fallbackPart(
						model,
						Vector3.new(RUNWAY_LENGTH, 0.16, 2.6),
						frame * CFrame.new(0, 0.08, 0),
						RUNWAY_COLOR
					)
					for k = -1, 1 do
						fallbackPart(
							model,
							Vector3.new(1.6, 0.17, 0.22),
							frame * CFrame.new(k * 4.5, 0.09, 0),
							RUNWAY_MARK_COLOR
						)
					end
					-- Hangar: a half-buried cylinder lying along the runway.
					fallbackPart(
						model,
						Vector3.new(4.2, 3.2, 3.2),
						frame * CFrame.new(1.5, 0, 3.4),
						HANGAR_COLOR,
						Enum.PartType.Cylinder
					)
					fallbackPart(
						model,
						Vector3.new(0.9, 1.8, 0.9),
						frame * CFrame.new(5.2, 0.9, 3.0),
						HANGAR_COLOR
					)
					for k = 0, 1 do
						local at = frame * CFrame.new(-3 - k * 2.6, 0.25, 2.8)
						fallbackPart(model, Vector3.new(1.6, 0.25, 0.3), at, PLANE_COLOR)
						fallbackPart(
							model,
							Vector3.new(0.3, 0.12, 1.8),
							at * CFrame.new(0.2, 0.05, 0),
							PLANE_COLOR
						)
					end
					airfieldAt[id] = Vector3.new(x, y0, z)
					return
				end
			end
		end
	end

	local function buildForest(model: Model, id: number, random: () -> number)
		local p = provinces[id]
		local layout = ProvinceLayout.get(ctx, id)
		local b = p.bounds
		local townExclSq = if layout.townCenter then (layout.townRadius + 3) ^ 2 else 0
		local unitExclSq = 5.5 * 5.5
		-- Conifers for northern latitudes (top 38% of world map) or hills/mountain; oaks for temperate.
		local usePine = p.terrain == "mountain" or p.terrain == "hills" or (p.center[2] / mapH) < 0.36
		local treeMesh = if usePine then "prop_tree_pine" else "prop_tree_oak"
		local treePalette = if usePine then PINE_COLORS else OAK_COLORS
		local treeFallback = if usePine then Vector3.new(2.0, 3.8, 2.0) else Vector3.new(2.6, 4.2, 2.6)

		local function treeSpotOk(sx: number, sz: number): boolean
			if not inside(id, sx, sz) then
				return false
			end
			if layout.townCenter then
				local dx, dz = sx - layout.townCenter.X, sz - layout.townCenter.Z
				if dx * dx + dz * dz < townExclSq then
					return false
				end
			end
			for _, slot in layout.unitSlots do
				local dx, dz = sx - slot.X, sz - slot.Z
				if dx * dx + dz * dz < unitExclSq then
					return false
				end
			end
			local air = airfieldAt[id]
			if air then
				local dx, dz = sx - air.X, sz - air.Z
				if dx * dx + dz * dz < AIRFIELD_CLEAR * AIRFIELD_CLEAR then
					return false
				end
			end
			return not nearLine(sx, sz)
		end

		-- Trees where MapForest says there are woods (the painted dark canopy underneath), on a
		-- jittered grid, so forests read as forests from the tilted camera.
		local spacing = cfg.TreeSpacing
		local x0, z0 = b[1] * spp, b[2] * spp
		local nx = math.max(1, math.floor((b[3] - b[1]) * spp / spacing))
		local nz = math.max(1, math.floor((b[4] - b[2]) * spp / spacing))
		local placed = 0
		for iz = 0, nz - 1 do
			for ix = 0, nx - 1 do
				if placed >= cfg.TreesPerProvince then
					return
				end
				local x = x0 + (ix + 0.15 + random() * 0.7) * spacing
				local z = z0 + (iz + 0.15 + random() * 0.7) * spacing
				local wood = MapForest.density(ctx.relief, x / spp, z / spp, p.terrain)
				if wood > 0.05 and random() < wood and treeSpotOk(x, z) then
					placed += 1
					local gy = ctx:groundY(x, z)
					local scale = 0.85 + random() * 0.5
					local tree = placeProp(
						model,
						treeMesh,
						CFrame.new(x, gy, z) * CFrame.Angles(0, random() * math.pi * 2, 0),
						treePalette[1 + math.floor(random() * #treePalette)],
						treeFallback * scale,
						Enum.PartType.Ball
					)
					if tree:IsA("MeshPart") then
						local pivot = tree:GetPivot()
						local offset = tree.PivotOffset
						tree.Size *= scale
						tree.PivotOffset = offset.Rotation + offset.Position * scale
						tree:PivotTo(pivot)
					end
				end
			end
		end
	end

	type Mover = {
		parts: { BasePart },
		offsets: { CFrame },
		link: MapLinks.Link,
		tMin: number,
		tMax: number,
		t: number,
		speed: number,
	}
	local movers: { [Model]: { Mover } } = {}

	local function buildTrain(
		model: Model,
		link: MapLinks.Link,
		tMin: number,
		tMax: number,
		lengthStuds: number,
		random: () -> number
	): Mover
		local x0, y0 = MapLinks.evalBezier(link, tMin)
		local startCF = CFrame.new(x0 * spp, ctx:groundY(x0 * spp, y0 * spp), y0 * spp)
		local loco = placeProp(model, "prop_locomotive", startCF, LOCO_COLOR, Vector3.new(1.0, 1.45, 2.2))
		attachSmokePuff(loco, 3.0, 1.4, 0.55)
		local w1 = placeProp(model, "prop_wagon", startCF, WAGON_COLOR, Vector3.new(0.95, 1.2, 1.9))
		local w2 = placeProp(model, "prop_wagon", startCF, WAGON_COLOR, Vector3.new(0.95, 1.2, 1.9))
		return {
			parts = { loco, w1, w2 },
			offsets = { CFrame.new(0, 0.05, 0), CFrame.new(0, 0.05, 2.35), CFrame.new(0, 0.05, 4.55) },
			link = link,
			tMin = tMin,
			tMax = tMax,
			t = random() * 2,
			speed = cfg.TrainSpeed / math.max(lengthStuds, 1),
		}
	end

	local function buildRoadTruck(
		model: Model,
		link: MapLinks.Link,
		tMin: number,
		tMax: number,
		lengthStuds: number,
		random: () -> number
	): Mover
		local x0, y0 = MapLinks.evalBezier(link, tMin)
		local startCF = CFrame.new(x0 * spp, ctx:groundY(x0 * spp, y0 * spp), y0 * spp)
		local truck = placeProp(model, "unit_truck", startCF, TRUCK_COLOR, Vector3.new(1.5, 1.65, 3.1))
		return {
			parts = { truck },
			offsets = { CFrame.new(0, 0.05, 0) },
			link = link,
			tMin = tMin,
			tMax = tMax,
			t = random() * 2,
			speed = cfg.TruckSpeed / math.max(lengthStuds, 1),
		}
	end

	local NO_LINKS: { MapLinks.Link } = {}
	local function buildLinks(model: Model, id: number, random: () -> number): { Mover }
		local list: { Mover } = {}
		local own: { MapLinks.Link } = links.byProvince[id] or NO_LINKS
		for _, link in own do
			local len1 = math.sqrt((link.p1x - link.p0x) ^ 2 + (link.p1y - link.p0y) ^ 2)
			local len2 = math.sqrt((link.p2x - link.p1x) ^ 2 + (link.p2y - link.p1y) ^ 2)
			local totalStuds = math.max((len1 + len2) * spp, 1)
			local radA = ProvinceLayout.get(ctx, link.a).townRadius
			local radB = ProvinceLayout.get(ctx, link.b).townRadius
			local tMin = math.clamp(radA / totalStuds, 0.02, 0.35)
			local tMax = math.clamp(1 - radB / totalStuds, 0.65, 0.98)
			local activeLen = totalStuds * math.max(tMax - tMin, 0.1)
			if link.rail then
				if random() < cfg.TrainChance then
					table.insert(list, buildTrain(model, link, tMin, tMax, activeLen, random))
				end
			elseif random() < cfg.TruckChance then
				table.insert(list, buildRoadTruck(model, link, tMin, tMax, activeLen, random))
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
		if p.slots.port > 0 or p.slots.fort > 0 then
			buildPortAndForts(model, id)
		end
		-- Cosmetic until the air game exists: the world map has no air base slots yet, so cities of
		-- 5+ victory points get an airfield too.
		if p.slots.airBase > 0 or p.victoryPoints >= 5 then
			buildAirfield(model, id, random)
		end
		buildForest(model, id, random)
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
			airfieldAt[id] = nil
		end
	end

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
		local wanted: { [number]: number } = {}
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
				local rawU = if forward then m.t else 2 - m.t
				local u = m.tMin + (m.tMax - m.tMin) * rawU
				local px, py = MapLinks.evalBezier(m.link, u)
				local tx, ty = MapLinks.bezierTangent(m.link, u)
				if not forward then
					tx, ty = -tx, -ty
				end
				local wx, wz = px * spp, py * spp
				local wy = ctx:groundY(wx, wz)
				local position = Vector3.new(wx, wy, wz)
				local dir = Vector3.new(tx, 0, ty)
				local base = if dir.Magnitude > 1e-4
					then CFrame.lookAt(position, position + dir)
					else CFrame.new(position)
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
