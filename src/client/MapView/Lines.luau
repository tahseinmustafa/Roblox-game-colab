--!strict
-- Draws map polylines (borders, selection outline) as thin flat parts lying on the map.

local Lines = {}

local template = Instance.new("Part")
template.Anchored = true
template.CanCollide = false
template.CanQuery = false
template.CanTouch = false
template.CastShadow = false
template.Material = Enum.Material.SmoothPlastic
template.TopSurface = Enum.SurfaceType.Smooth
template.BottomSurface = Enum.SurfaceType.Smooth

local THICKNESS = 0.05

-- points: flat {x1, y1, x2, y2, ...} in map pixels. Returns the created parts.
function Lines.draw(
	points: { number },
	studsPerPixel: number,
	height: number,
	width: number,
	color: Color3,
	parent: Instance,
	material: Enum.Material?
): { BasePart }
	local parts: { BasePart } = {}
	for i = 1, #points - 3, 2 do
		local a = Vector3.new(points[i] * studsPerPixel, height, points[i + 1] * studsPerPixel)
		local b = Vector3.new(points[i + 2] * studsPerPixel, height, points[i + 3] * studsPerPixel)
		local length = (b - a).Magnitude
		if length > 1e-3 then
			local part = template:Clone()
			-- Extend by the width so joints between segments have no gaps.
			part.Size = Vector3.new(width, THICKNESS, length + width)
			part.CFrame = CFrame.lookAt((a + b) / 2, b)
			part.Color = color
			if material then
				part.Material = material
			end
			part.Parent = parent
			table.insert(parts, part)
		end
	end
	return parts
end

-- Restyle parts made by Lines.draw.
function Lines.style(parts: { BasePart }, width: number, color: Color3)
	for _, part in parts do
		local size = part.Size
		local length = size.Z - size.X
		part.Size = Vector3.new(width, size.Y, length + width)
		part.Color = color
	end
end

return Lines
