--!strict
-- Armies with battle plans (issue #30, docs/design/03-land-combat.md#orders).
-- A front order holds the line against one enemy: the army spreads its divisions along every
-- province that borders that enemy. An offensive arrow adds a target: divisions mass on the front
-- provinces nearest the target and attack the neighbor that brings them closest to it. When the
-- target falls the arrow is done and the army holds the new front. Runs headless in Lune.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fronts = require(ReplicatedStorage.Shared.Map.Fronts)
local Divisions = require(script.Parent.Divisions)
local Pathing = require(script.Parent.Pathing)
local World = require(script.Parent.World)

export type Army = {
	id: number,
	nation: number,
	enemy: number,
	target: number, -- offensive arrow target province, 0 = hold the front
	divisions: { number }, -- division ids, sorted
}

export type Armies = {
	list: { [number]: Army },
	byDivision: { [number]: number }, -- division id -> army id
	nextId: number,
	version: { [number]: number }, -- per nation, bumped on every change clients should see
}

local Armies = {}

-- Divisions attack once they have this share of their organization back.
Armies.ATTACK_ORGANIZATION = 0.6
-- Offensive armies mass on this share of the front provinces nearest the target (at least one).
Armies.AXIS_SHARE = 0.4

function Armies.new(): Armies
	return { list = {}, byDivision = {}, nextId = 1, version = {} }
end

local function bump(armies: Armies, nation: number)
	armies.version[nation] = (armies.version[nation] or 0) + 1
end

local function removeArmy(armies: Armies, army: Army)
	for _, id in army.divisions do
		if armies.byDivision[id] == army.id then
			armies.byDivision[id] = nil
		end
	end
	armies.list[army.id] = nil
	bump(armies, army.nation)
end

-- Take divisions out of whatever army they are in (a manual order overrides the plan).
function Armies.release(armies: Armies, ids: { number })
	for _, id in ids do
		local armyId = armies.byDivision[id]
		local army = if armyId then armies.list[armyId] else nil
		if army then
			armies.byDivision[id] = nil
			local i = table.find(army.divisions, id)
			if i then
				table.remove(army.divisions, i)
			end
			bump(armies, army.nation)
			if #army.divisions == 0 then
				removeArmy(armies, army)
			end
		end
	end
end

-- Form an army from `ids` (already validated as `nation`'s divisions) against `enemy`.
function Armies.assign(armies: Armies, nation: number, ids: { number }, enemy: number, target: number): Army
	Armies.release(armies, ids)
	local sorted = table.clone(ids)
	table.sort(sorted)
	local army: Army = {
		id = armies.nextId,
		nation = nation,
		enemy = enemy,
		target = target,
		divisions = sorted,
	}
	armies.nextId += 1
	armies.list[army.id] = army
	for _, id in sorted do
		armies.byDivision[id] = army.id
	end
	bump(armies, nation)
	return army
end

function Armies.ofNation(armies: Armies, nation: number): { Army }
	local result = {}
	for _, army in armies.list do
		if army.nation == nation then
			table.insert(result, army)
		end
	end
	table.sort(result, function(a, b)
		return a.id < b.id
	end)
	return result
end

-- Balanced slots: every province gets floor(k / m) divisions, the first k % m get one more.
local function slots(provinces: { number }, k: number): { [number]: number }
	local capacity: { [number]: number } = {}
	local m = #provinces
	for i, id in provinces do
		capacity[id] = (k // m) + (if i <= k % m then 1 else 0)
	end
	return capacity
end

-- Send each division to a slot, nearest first, keeping divisions that already stand or head there.
local function spread(
	world: World.World,
	army: Army,
	divisions: { Divisions.Division },
	provinces: { number }
)
	if #provinces == 0 or #divisions == 0 then
		return
	end
	local capacity = slots(provinces, #divisions)
	local pairs_ = {}
	for _, d in divisions do
		local hours = Pathing.hoursFrom(
			world.index,
			world.rules,
			d.location,
			d.stats.speed,
			function(p: number)
				return world.state.controllers[p] == army.nation
			end
		)
		local heading = d.path[#d.path] or d.location
		for _, province in provinces do
			local h = hours[province]
			if h then
				-- Prefer the slot it is already at or walking to, so the line does not reshuffle.
				table.insert(
					pairs_,
					{ d = d, province = province, hours = if province == heading then -1 else h }
				)
			end
		end
	end
	table.sort(pairs_, function(a, b)
		if a.hours ~= b.hours then
			return a.hours < b.hours
		end
		if a.d.id ~= b.d.id then
			return a.d.id < b.d.id
		end
		return a.province < b.province
	end)
	local placed: { [number]: boolean } = {}
	for _, pair in pairs_ do
		local d, province = pair.d, pair.province
		if not placed[d.id] and capacity[province] > 0 then
			placed[d.id] = true
			capacity[province] -= 1
			local heading = d.path[#d.path] or d.location
			if heading ~= province then
				World.order(world, d.id, province)
			end
		end
	end
end

local function idle(d: Divisions.Division): boolean
	return not d.retreating and d.attacking == 0
end

local function thinkArmy(world: World.World, armies: Armies, army: Army)
	-- Drop divisions that died or changed hands; disband an empty army or one whose war is over.
	local alive = {}
	for _, id in army.divisions do
		local d = world.divisions[id]
		if d and d.nation == army.nation then
			table.insert(alive, id)
		else
			armies.byDivision[id] = nil
		end
	end
	if #alive ~= #army.divisions then
		army.divisions = alive
		bump(armies, army.nation)
	end
	if #alive == 0 or world.capitulated[army.enemy] or not World.atWar(world, army.nation, army.enemy) then
		removeArmy(armies, army)
		return
	end
	-- The arrow is done once its target is no longer the enemy's.
	if army.target ~= 0 and world.state.controllers[army.target] ~= army.enemy then
		army.target = 0
		bump(armies, army.nation)
	end

	local index, controllers = world.index, world.state.controllers
	local front = Fronts.provinces(index, controllers, army.nation, army.enemy)
	if #front == 0 then
		return
	end
	-- Leave divisions alone while they retreat, fight, or advance into enemy land.
	local divisions: { Divisions.Division } = {}
	for _, id in alive do
		local d = world.divisions[id]
		local advancing = #d.path > 0 and controllers[d.path[#d.path]] == army.enemy
		if idle(d) and not advancing then
			table.insert(divisions, d)
		end
	end

	if army.target == 0 then
		spread(world, army, divisions, front)
		return
	end

	-- Offensive: attack along the axis from front provinces next to it, mass the rest there.
	local hops = Fronts.hopsTo(index, army.target)
	table.sort(front, function(a, b)
		local ha, hb = hops[a] or math.huge, hops[b] or math.huge
		if ha ~= hb then
			return ha < hb
		end
		return a < b
	end)
	local axisCount = math.max(1, math.ceil(#front * Armies.AXIS_SHARE))
	local axis: { number } = table.move(front, 1, math.min(axisCount, #front), 1, {})
	local onAxis: { [number]: boolean } = {}
	for _, id in axis do
		onAxis[id] = true
	end
	local waiting: { Divisions.Division } = {}
	for _, d in divisions do
		local attacked = false
		local here = hops[d.location]
		if
			onAxis[d.location]
			and #d.path == 0
			and here
			and d.organization >= Armies.ATTACK_ORGANIZATION * d.stats.maxOrganization
		then
			local best, bestHops = nil, here
			for _, n in index.neighbors[d.location] do
				local h = hops[n]
				if h and h < bestHops and controllers[n] == army.enemy then
					best, bestHops = n, h
				end
			end
			if best then
				World.order(world, d.id, best)
				attacked = true
			end
		end
		if not attacked then
			table.insert(waiting, d)
		end
	end
	-- Resting divisions on the axis stay put; the others move up to it.
	local moving = {}
	for _, d in waiting do
		if not (onAxis[d.location] and #d.path == 0) then
			table.insert(moving, d)
		end
	end
	spread(world, army, moving, axis)
end

-- Re-plan every army. Call every few in-game hours.
function Armies.think(armies: Armies, world: World.World)
	local ids = {}
	for id in armies.list do
		table.insert(ids, id)
	end
	table.sort(ids)
	for _, id in ids do
		local army = armies.list[id]
		if army then
			thinkArmy(world, armies, army)
		end
	end
end

return Armies
