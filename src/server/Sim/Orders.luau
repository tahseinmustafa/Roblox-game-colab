--!strict
-- Validates order intents from clients before they touch the World (issue #29). Everything a
-- client sends is untrusted: wrong types, other nations' divisions and impossible targets are
-- dropped. No Roblox APIs, so it runs headless in Lune.

local Armies = require(script.Parent.Armies)
local World = require(script.Parent.World)

local Orders = {}

Orders.MAX_DIVISIONS_PER_ORDER = 64

-- Up to MAX_DIVISIONS_PER_ORDER distinct ids of `nation`'s divisions that are not retreating.
local function ownDivisions(world: World.World, nation: number, ids: unknown): { number }
	local result = {}
	if typeof(ids) ~= "table" then
		return result
	end
	local seen: { [number]: boolean } = {}
	local count = 0
	for _, raw in ids :: { [unknown]: unknown } do
		count += 1
		if count > Orders.MAX_DIVISIONS_PER_ORDER then
			break
		end
		if typeof(raw) == "number" and not seen[raw :: number] then
			local id = raw :: number
			seen[id] = true
			local d = world.divisions[id]
			if d and d.nation == nation and not d.retreating then
				table.insert(result, id)
			end
		end
	end
	table.sort(result)
	return result
end

-- Move `ids` (divisions of `nation`) to `target`, or hold them in place when `target` is 0.
-- A manual order takes the divisions out of their army. Returns how many took the order.
function Orders.move(
	world: World.World,
	nation: number,
	ids: unknown,
	target: unknown,
	armies: Armies.Armies?
): number
	if typeof(ids) ~= "table" or typeof(target) ~= "number" then
		return 0
	end
	local targetId = target :: number
	if targetId ~= 0 then
		local province = world.index.map.provinces[targetId]
		if not province or province.kind ~= "land" then
			return 0
		end
	end
	if world.capitulated[nation] then
		return 0
	end
	local accepted = 0
	for _, id in ownDivisions(world, nation, ids) do
		local ok = true
		if targetId == 0 or targetId == world.divisions[id].location then
			World.hold(world, id)
		else
			ok = World.order(world, id, targetId)
		end
		if ok then
			accepted += 1
			if armies then
				Armies.release(armies, { id })
			end
		end
	end
	return accepted
end

-- Battle plan intent (#30): kind "front" holds the line against the enemy controlling `province`;
-- kind "offensive" also draws an arrow to `province`. Returns the new army, or nil if rejected.
function Orders.army(
	world: World.World,
	armies: Armies.Armies,
	nation: number,
	ids: unknown,
	kind: unknown,
	province: unknown
): Armies.Army?
	if (kind ~= "front" and kind ~= "offensive") or typeof(province) ~= "number" then
		return nil
	end
	local p = world.index.map.provinces[province :: number]
	if not p or p.kind ~= "land" or world.capitulated[nation] then
		return nil
	end
	local enemy = world.state.controllers[province :: number]
	if not World.atWar(world, nation, enemy) then
		return nil
	end
	local own = ownDivisions(world, nation, ids)
	if #own == 0 then
		return nil
	end
	local army =
		Armies.assign(armies, nation, own, enemy, if kind == "offensive" then province :: number else 0)
	Armies.think(armies, world)
	return army
end

return Orders
