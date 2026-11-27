--!strict
-- Living map props (user's living-map notes, 2026-11-27): small towns at victory-point and urban
-- provinces and tree clumps in forest provinces, built only near the camera while the 3D map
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
		if p.kind == "land" and (p.victoryPoints > 0 or p.terrain == "urban" or p.terrain == "forest") then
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
		parts += #model:GetChildren()
		model.Parent = folder
		built[id] = model
	end
	local function unbuild(id: number)
		local model = built[id]
		if model then
			parts -= #model:GetChildren()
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

	local self = {}
	function self.setActive(_: MapProps, on: boolean)
		active = on and cfg.Enabled
	end
	function self.instanceCount(_: MapProps): number
		return parts
	end
	function self.destroy(_: MapProps)
		connection:Disconnect()
		folder:Destroy()
		table.clear(built)
	end
	return self :: any
end

return MapProps
