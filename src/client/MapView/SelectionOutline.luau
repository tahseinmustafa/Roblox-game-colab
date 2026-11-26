--!strict
-- Bright outline around the selected province (issue #14), drawn as world-space lines on top
-- of either renderer.

local Lines = require(script.Parent.Lines)
local MapContext = require(script.Parent.MapContext)
local MapStyle = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Map.MapStyle)

export type SelectionOutline = {
	select: (self: SelectionOutline, id: number) -> (),
	clear: (self: SelectionOutline) -> (),
}

local SelectionOutline = {}

local HEIGHT = 0.3
local WIDTH = 2.5 -- map pixels

function SelectionOutline.new(ctx: MapContext.MapContext): SelectionOutline
	local folder = Instance.new("Folder")
	folder.Name = "Selection"
	folder.Parent = ctx.root
	local color = MapContext.color3(MapStyle.SELECTED)

	local self = {}
	function self.clear(_: any)
		folder:ClearAllChildren()
	end
	function self.select(_: any, id: number)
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
					WIDTH * ctx.studsPerPixel,
					color,
					folder,
					Enum.Material.Neon
				)
			end
		end
	end
	return self :: any
end

return SelectionOutline
