--!strict
-- Rendering prototype A (issue #11): each province is a set of flat triangles built from
-- WedgeParts, using the triangles the map pipeline precomputed. Borders are thin parts.
-- Recoloring a province sets the Color of its parts.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)
local Lines = require(script.Parent.Lines)
local MapContext = require(script.Parent.MapContext)
local RendererTypes = require(script.Parent.RendererTypes)

local RendererMeshes = {}

local THICKNESS = 0.2
local BORDER_HEIGHT = 0.15

local wedgeTemplate = Instance.new("WedgePart")
wedgeTemplate.Anchored = true
wedgeTemplate.CanCollide = false
wedgeTemplate.CanQuery = false
wedgeTemplate.CanTouch = false
wedgeTemplate.CastShadow = false
wedgeTemplate.Material = Enum.Material.SmoothPlastic
wedgeTemplate.TopSurface = Enum.SurfaceType.Smooth
wedgeTemplate.BottomSurface = Enum.SurfaceType.Smooth

-- Flat triangle from two right-angle wedges. Standard technique: split the triangle along the
-- altitude onto its longest edge; each half is a right triangle, which is a WedgePart's profile.
local function drawTriangle(
	a: Vector3,
	b: Vector3,
	c: Vector3,
	color: Color3,
	parent: Instance,
	out: { BasePart }
)
	local ab, ac, bc = b - a, c - a, c - b
	local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
	-- Make bc the longest edge, so a is opposite it.
	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b
	local normal = ac:Cross(ab)
	if normal.Magnitude < 1e-6 then
		return -- degenerate
	end
	local right = normal.Unit
	local up = bc:Cross(right).Unit
	local back = bc.Unit
	local height = math.abs(ab:Dot(up))

	local w1 = wedgeTemplate:Clone()
	w1.Size = Vector3.new(THICKNESS, height, math.abs(ab:Dot(back)))
	w1.CFrame = CFrame.fromMatrix((a + b) / 2, right, up, back)
	w1.Color = color
	w1.Parent = parent
	table.insert(out, w1)

	local w2 = wedgeTemplate:Clone()
	w2.Size = Vector3.new(THICKNESS, height, math.abs(ac:Dot(back)))
	w2.CFrame = CFrame.fromMatrix((a + c) / 2, -right, up, -back)
	w2.Color = color
	w2.Parent = parent
	table.insert(out, w2)
end

function RendererMeshes.new(ctx: MapContext.MapContext): RendererTypes.Renderer
	local folder = Instance.new("Folder")
	folder.Name = "MeshesRenderer"

	local spp = ctx.studsPerPixel
	local provinceParts: { { BasePart } } = {}
	local count = 0

	for id, province in ctx.map.provinces do
		local model = Instance.new("Folder")
		model.Name = tostring(id)
		local parts: { BasePart } = {}
		local color = MapContext.color3(ctx:fill(id))
		local t = province.triangles
		for i = 1, #t, 6 do
			drawTriangle(
				Vector3.new(t[i] * spp, 0, t[i + 1] * spp),
				Vector3.new(t[i + 2] * spp, 0, t[i + 3] * spp),
				Vector3.new(t[i + 4] * spp, 0, t[i + 5] * spp),
				color,
				model,
				parts
			)
		end
		model.Parent = folder
		provinceParts[id] = parts
		count += #parts + 1
	end

	local borderFolder = Instance.new("Folder")
	borderFolder.Name = "Borders"
	borderFolder.Parent = folder
	local borderParts: { [number]: { BasePart } } = {} -- by adjacency index
	local adjacencyIndex: { [any]: number } = {}
	for i, adjacency in ctx.map.adjacencies do
		adjacencyIndex[adjacency] = i
		local style = ctx:borderStyle(adjacency)
		local parts: { BasePart } = {}
		for _, line in adjacency.border do
			local drawn = Lines.draw(
				line,
				spp,
				BORDER_HEIGHT,
				style.width * spp * Config.Map.BorderWidthScale,
				MapContext.color3(style.color),
				borderFolder
			)
			table.move(drawn, 1, #drawn, #parts + 1, parts)
		end
		borderParts[i] = parts
		count += #parts
	end
	for _, line in ctx.map.edgeBorders do
		local drawn =
			Lines.draw(line, spp, BORDER_HEIGHT, 1.4 * spp, Color3.fromRGB(40, 46, 52), borderFolder)
		count += #drawn
	end
	count += 2

	folder.Parent = ctx.root

	local renderer = {
		name = "meshes (A)",
	}

	function renderer.refresh(_: any, ids: { number })
		local touched: { [number]: boolean } = {}
		for _, id in ids do
			local color = MapContext.color3(ctx:fill(id))
			for _, part in provinceParts[id] do
				part.Color = color
			end
			for _, adjacency in ctx.index.adjacenciesOf[id] do
				touched[adjacencyIndex[adjacency]] = true
			end
		end
		for i in touched do
			local style = ctx:borderStyle(ctx.map.adjacencies[i])
			Lines.style(
				borderParts[i],
				style.width * spp * Config.Map.BorderWidthScale,
				MapContext.color3(style.color)
			)
		end
	end

	function renderer.instanceCount(_: any): number
		return count
	end

	function renderer.destroy(_: any)
		folder:Destroy()
	end

	function renderer.alive(_: any): (boolean, string?)
		if not folder:IsDescendantOf(workspace) then
			return false, "renderer folder left the workspace"
		end
		local first = provinceParts[1] and provinceParts[1][1]
		if first and not first:IsDescendantOf(folder) then
			return false, "province parts were removed"
		end
		return true, nil
	end

	return renderer :: any
end

return RendererMeshes
