--!strict
-- Skin-aware 3D kit prototype cache (docs/design/20-hoi4-map-and-models.md#24).
-- Uses Roblox's FixedSize EditableMesh pattern:
--   1. Build vertices, hard-edge face normals, and vertex colors on a temporary EditableMesh
--   2. Bake into a tiny immutable FixedSize EditableMesh via CreateEditableMeshAsync({ FixedSize = true })
--   3. Destroy the heavy unfixed EditableMesh immediately (stays well under the memory budget!)
--   4. Create the shared MeshPart via CreateMeshPartAsync(Content.fromObject(fixedMesh)) and :Clone() it

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Assets = require(ReplicatedStorage:WaitForChild("Shared").Assets)
local GeneratedKitData = require(script.Parent.GeneratedKitData)

export type MeshData = {
	scale: number,
	verts: { number },
	colors: { number },
	tris: { number },
}

local KitRegistry = {}

local templates: { [string]: MeshPart } = {}
local fixedMeshes: { [string]: EditableMesh } = {}
local building: { [string]: boolean } = {}
local failed: { [string]: boolean } = {}

local function buildFromData(id: string, data: MeshData): (MeshPart?, EditableMesh?)
	local okRaw, rawResult = pcall(function()
		return AssetService:CreateEditableMesh()
	end)
	if not okRaw or not rawResult then
		warn(`[kit] could not create EditableMesh for {id}: {rawResult}`)
		return nil, nil
	end
	local rawMesh = rawResult :: EditableMesh
	local scale = data.scale or 0.001
	local verts = data.verts
	local colors = data.colors
	local tris = data.tris

	local vCount = #verts // 3
	local vIds = table.create(vCount, 0)
	local cIds = table.create(vCount, 0)
	local positions = table.create(vCount)
	local minX, maxX = math.huge, -math.huge
	local minY, maxY = math.huge, -math.huge
	local minZ, maxZ = math.huge, -math.huge

	for i = 1, vCount do
		local o = (i - 1) * 3
		local vx, vy, vz = verts[o + 1] * scale, verts[o + 2] * scale, verts[o + 3] * scale
		if vx < minX then
			minX = vx
		end
		if vx > maxX then
			maxX = vx
		end
		if vy < minY then
			minY = vy
		end
		if vy > maxY then
			maxY = vy
		end
		if vz < minZ then
			minZ = vz
		end
		if vz > maxZ then
			maxZ = vz
		end
		local pos = Vector3.new(vx, vy, vz)
		positions[i] = pos
		vIds[i] = rawMesh:AddVertex(pos)
		cIds[i] = rawMesh:AddColor(Color3.fromRGB(colors[o + 1], colors[o + 2], colors[o + 3]), 1)
	end

	-- Add triangles with explicit hard-edge normals + vertex colors.
	local tCount = #tris // 3
	for i = 1, tCount do
		local o = (i - 1) * 3
		local a, b, c = tris[o + 1], tris[o + 2], tris[o + 3]
		local fid = rawMesh:AddTriangle(vIds[a], vIds[b], vIds[c])
		rawMesh:SetFaceColors(fid, { cIds[a], cIds[b], cIds[c] })
		local e1 = positions[b] - positions[a]
		local e2 = positions[c] - positions[a]
		local cross = e1:Cross(e2)
		local nVec = if cross.Magnitude > 1e-6 then cross.Unit else Vector3.new(0, 1, 0)
		local nId = rawMesh:AddNormal(nVec)
		rawMesh:SetFaceNormals(fid, { nId, nId, nId })
	end

	-- Bake into a compact FixedSize EditableMesh so we free the heavy dynamic topology buffers.
	local okFixed, fixedResult = pcall(function()
		return AssetService:CreateEditableMeshAsync(Content.fromObject(rawMesh), {
			FixedSize = true,
		})
	end)
	rawMesh:Destroy()
	if not okFixed or not fixedResult then
		warn(`[kit] could not bake FixedSize EditableMesh for {id}: {fixedResult}`)
		return nil, nil
	end
	local fixedMesh = fixedResult :: EditableMesh

	local okPart, partResult = pcall(function()
		return AssetService:CreateMeshPartAsync(Content.fromObject(fixedMesh), {
			CollisionFidelity = Enum.CollisionFidelity.Box,
		})
	end)
	if not okPart or not partResult then
		warn(`[kit] could not create MeshPart for {id}: {partResult}`)
		fixedMesh:Destroy()
		return nil, nil
	end

	local mp = partResult :: MeshPart
	mp.Name = id
	mp.Anchored = true
	mp.CanCollide = false
	mp.CanQuery = false
	mp.CanTouch = false
	mp.CastShadow = true
	mp.DoubleSided = true
	mp.Material = Enum.Material.SmoothPlastic
	-- CreateMeshPartAsync centers geometry at its bounding box midpoint; shift PivotOffset back
	-- to the original (0, 0, 0) origin so PivotTo places boots/ground/turret ring flush!
	mp.PivotOffset = CFrame.new(-(minX + maxX) * 0.5, -(minY + maxY) * 0.5, -(minZ + maxZ) * 0.5)
	return mp, fixedMesh
end

local function buildFromAssetId(id: string, assetId: string): MeshPart?
	local ok, partResult = pcall(function()
		return AssetService:CreateMeshPartAsync(Content.fromUri(assetId), {
			CollisionFidelity = Enum.CollisionFidelity.Box,
		})
	end)
	if not ok or not partResult then
		return nil
	end
	local mp = partResult :: MeshPart
	mp.Name = id
	mp.Anchored = true
	mp.CanCollide = false
	mp.CanQuery = false
	mp.CanTouch = false
	mp.CastShadow = true
	mp.DoubleSided = true
	mp.Material = Enum.Material.SmoothPlastic
	return mp
end

local function ensureAsync(id: string, skinId: string?, cacheKey: string)
	if templates[cacheKey] or failed[cacheKey] or building[cacheKey] then
		return
	end
	building[cacheKey] = true
	local resolved = Assets.resolveMesh(id, skinId)
	local tmpl: MeshPart? = nil
	local bakedMesh: EditableMesh? = nil
	if resolved ~= "" then
		tmpl = buildFromAssetId(id, resolved)
	end
	if not tmpl then
		local data = (GeneratedKitData :: any)[id] :: MeshData?
		if data then
			tmpl, bakedMesh = buildFromData(id, data)
		end
	end
	building[cacheKey] = nil
	if tmpl then
		templates[cacheKey] = tmpl
		if bakedMesh then
			fixedMeshes[cacheKey] = bakedMesh
		end
	else
		failed[cacheKey] = true
	end
end

-- Pre-bake all 16 low-poly WW2 kit templates in a background task at startup so
-- RenderStepped / Heartbeat callers (UnitModels, MapProps) never yield!
function KitRegistry.preload()
	task.spawn(function()
		local count = 0
		for id in Assets.Meshes do
			ensureAsync(id, nil, id)
			if templates[id] then
				count += 1
			end
		end
		print(`[kit] preloaded {count} FixedSize WW2 meshes`)
	end)
end

-- Synchronous, non-yielding lookup: returns a cloned MeshPart for `id` (optionally skinned by
-- `skinId`), tinted to `color` if given, or kicks off async build and returns nil if not ready yet.
function KitRegistry.get(id: string, skinId: string?, color: Color3?): MeshPart?
	local cacheKey = if skinId and skinId ~= "" and skinId ~= "default" then `{skinId}:{id}` else id
	local tmpl = templates[cacheKey]
	if not tmpl then
		if not failed[cacheKey] and not building[cacheKey] then
			task.spawn(ensureAsync, id, skinId, cacheKey)
		end
		return nil
	end
	local clone = tmpl:Clone()
	if color then
		clone.Color = color
	end
	return clone
end

function KitRegistry.destroy()
	for _, tmpl in templates do
		tmpl:Destroy()
	end
	table.clear(templates)
	for _, m in fixedMeshes do
		m:Destroy()
	end
	table.clear(fixedMeshes)
	table.clear(building)
	table.clear(failed)
end

return KitRegistry
