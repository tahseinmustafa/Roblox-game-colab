--!strict
-- Bright outline around the selected province (issue #14), drawn as world-space lines on top
-- of either renderer.

local Lines = require(script.Parent.Lines)
local MapContext = require(script.Parent.MapContext)
local MapStyle = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Map.MapStyle)

export type SelectionOutline = {
	select: (self: SelectionOutline, id: number) -> (),
	clear: (self: SelectionOutline) -> (),
	setGround: (self: SelectionOutline, on: boolean) -> (), -- thin line while walking
}

local SelectionOutline = {}

local HEIGHT = 0.3
local WIDTH = 2.5 -- map pixels
local GROUND_WIDTH = 0.6 -- studs, while walking on the map (a map-scale line is a wide band there)

function SelectionOutline.new(ctx: MapContext.MapContext): SelectionOutline
	local folder = Instance.new("Folder")
	folder.Name = "Selection"
	folder.Parent = ctx.root
	local color = MapContext.color3(MapStyle.SELECTED)

	local self = {}
	local current = 0
	local ground = false
	function self.clear(_: any)
		current = 0
		folder:ClearAllChildren()
	end
	function self.select(_: any, id: number)
		current = id
		folder:ClearAllChildren()
		local adjacencies = ctx.index.adjacenciesOf[id]
		if not adjacencies then
			return
		end
		for _, adjacency in adjacencies do
			for _, line in adjacency.border do
				Lines.draw(
					line,
					ctx.studsPerPixel,
					HEIGHT,
					if ground then GROUND_WIDTH else WIDTH * ctx.studsPerPixel,
					color,
					folder,
					Enum.Material.Neon
				)
			end
		end
	end
	function self.setGround(_: any, on: boolean)
		if on ~= ground then
			ground = on
			if current ~= 0 then
				self.select(self, current)
			end
		end
	end
	return self :: any
end

return SelectionOutline
