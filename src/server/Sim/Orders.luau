--!strict
-- Validates order intents from clients before they touch the World (issue #29). Everything a
-- client sends is untrusted: wrong types, other nations' divisions and impossible targets are
-- dropped. No Roblox APIs, so it runs headless in Lune.

local World = require(script.Parent.World)

local Orders = {}

Orders.MAX_DIVISIONS_PER_ORDER = 64

-- Move `ids` (divisions of `nation`) to `target`, or hold them in place when `target` is 0.
-- Returns how many divisions took the order.
function Orders.move(world: World.World, nation: number, ids: unknown, target: unknown): number
	if typeof(ids) ~= "table" or typeof(target) ~= "number" then
		return 0
	end
	local list = ids :: { [unknown]: unknown }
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
	local seen: { [number]: boolean } = {}
	local count, accepted = 0, 0
	for _, raw in list do
		count += 1
		if count > Orders.MAX_DIVISIONS_PER_ORDER then
			break
		end
		if typeof(raw) == "number" and not seen[raw :: number] then
			local id = raw :: number
			seen[id] = true
			local d = world.divisions[id]
			if d and d.nation == nation then
				if targetId == 0 then
					if not d.retreating then
						World.hold(world, id)
						accepted += 1
					end
				elseif targetId == d.location then
					World.hold(world, id)
					accepted += 1
				elseif World.order(world, id, targetId) then
					accepted += 1
				end
			end
		end
	end
	return accepted
end

return Orders
