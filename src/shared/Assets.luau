--!strict
-- Asset ID registry for the low-poly WW2 unit & living-map prop kit (docs/design/20-hoi4-map-and-models.md#24).
-- Pure Luau so tests and client share it.
-- When an entry is "", KitRegistry builds a shared EditableMesh -> MeshPart prototype from
-- src/client/MapView/GeneratedKitData.luau so pressing Play (F5) renders the Blender kit immediately.
-- After optional bulk upload to Creator Hub, paste rbxassetid:// IDs here (zero code changes needed).

local Assets = {}

Assets.Meshes = {
	-- Unit miniatures
	unit_infantry = "",
	unit_tank_hull = "",
	unit_tank_turret = "",
	unit_truck = "",
	unit_halftrack = "",
	unit_field_gun = "",
	-- Living-map props
	prop_house_a = "",
	prop_house_b = "",
	prop_factory = "",
	prop_capitol = "",
	prop_port = "",
	prop_bunker = "",
	prop_tree_pine = "",
	prop_tree_oak = "",
	prop_locomotive = "",
	prop_wagon = "",
} :: { [string]: string }

-- Cosmetic Unit & Landmark Skin packs (zero pay-to-win; publicly visible to every player in match).
-- Each skin maps base mesh ID -> override rbxassetid:// or alternate kit mesh ID.
Assets.Skins = {
	default = {},
} :: { [string]: { [string]: string } }

function Assets.resolveMesh(id: string, skinId: string?): string
	if skinId and Assets.Skins[skinId] then
		local override = Assets.Skins[skinId][id]
		if override and override ~= "" then
			return override
		end
	end
	return Assets.Meshes[id] or ""
end

return Assets
