--!strict
-- Match start: starting armies and which nations players control (issue #29).
-- No Roblox APIs, so it runs headless in Lune.

local Armies = require(script.Parent.Armies)
local World = require(script.Parent.World)

local Setup = {}

-- One division per `provincesPerDivision` land provinces a nation controls, cycling through the
-- era's starting army, spread over the country with the capital first.
-- `counts` (scenario.startingDivisions, by tag) sets the number for some nations instead; those
-- fill the provinces nearest their capital, so an empire's army starts at home, not in colonies.
function Setup.startingArmies(
	world: World.World,
	provincesPerDivision: number?,
	counts: { [string]: number }?
)
	local per = provincesPerDivision or 2
	local index = world.index
	local fixed = counts or {}
	for nation, n in index.nations do
		local provinces = {}
		for id, p in index.map.provinces do
			if p.kind == "land" and world.state.controllers[id] == nation then
				table.insert(provinces, id)
			end
		end
		-- Border provinces (used for the home area of fixed-size armies).
		local function border(id: number): boolean
			for _, other in index.neighbors[id] do
				local c = world.state.controllers[other]
				if index.map.provinces[other].kind == "land" and c ~= 0 and c ~= nation then
					return true
				end
			end
			return false
		end
		table.sort(provinces)
		local army = world.era.startingArmy
		local count = fixed[n.tag]
		if count and #provinces > 0 then
			local capital = index.map.provinces[n.capital] or index.map.provinces[provinces[1]]
			local cx, cy = capital.center[1], capital.center[2]
			local function distance(id: number): number
				local c = index.map.provinces[id].center
				return (c[1] - cx) ^ 2 + (c[2] - cy) ^ 2
			end
			table.sort(provinces, function(a, b)
				local da, db = distance(a), distance(b)
				if da ~= db then
					return da < db
				end
				return a < b
			end)
			-- Border provinces of that home area first, then the rest of it.
			local home = { table.unpack(provinces, 1, math.min(#provinces, count)) }
			table.sort(home, function(a, b)
				local ba, bb = border(a), border(b)
				if ba ~= bb then
					return ba
				end
				return distance(a) < distance(b)
			end)
			for i = 1, count do
				World.spawn(world, nation, army[(i - 1) % #army + 1], home[(i - 1) % #home + 1])
			end
		else
			-- Spread over the whole country (every per-th province by id, capital first), so there is
			-- depth behind the border. All on the border, a breakthrough met nothing behind it and
			-- small nations fell in days (playtest #32, D6).
			local spread = {}
			for _, id in provinces do
				if id ~= n.capital then
					table.insert(spread, id)
				end
			end
			table.sort(spread)
			local slots = { n.capital }
			for i = per, #spread, per do
				table.insert(slots, spread[i])
			end
			for i = 1, math.floor(#provinces / per) do
				World.spawn(world, nation, army[(i - 1) % #army + 1], slots[(i - 1) % #slots + 1])
			end
		end
	end
end

-- Declare the wars listed by nation tag, e.g. { { "RED", "BLU" } }. Unknown tags are skipped.
function Setup.wars(world: World.World, wars: { { string } })
	local byTag = world.index.nationIndexByTag
	for _, pair in wars do
		local a, b = byTag[pair[1]], byTag[pair[2]]
		if a and b then
			World.declareWar(world, a, b)
		end
	end
end

-- Seats: which player controls which nation. Players take the first free major nation, then
-- minors; nations without a player are run by the AI.
export type Seats = {
	byPlayer: { [any]: number },
	byNation: { [number]: any },
	preferred: { number }, -- nations offered first, in order (then majors, then minors)
}

-- `preferredTags`: nation tags to seat players in first (Scenario.seatOrder), e.g. the nations at
-- war at the start, so the first players get the action.
function Setup.newSeats(world: World.World?, preferredTags: { string }?): Seats
	local preferred = {}
	if world and preferredTags then
		for _, tag in preferredTags do
			local nation = world.index.nationIndexByTag[tag]
			if nation then
				table.insert(preferred, nation)
			end
		end
	end
	return { byPlayer = {}, byNation = {}, preferred = preferred }
end

function Setup.seat(world: World.World, seats: Seats, player: any): number?
	local existing = seats.byPlayer[player]
	if existing then
		return existing
	end
	for _, nation in seats.preferred do
		if seats.byNation[nation] == nil and not world.capitulated[nation] then
			seats.byNation[nation] = player
			seats.byPlayer[player] = nation
			return nation
		end
	end
	local order = {}
	for i, n in world.index.nations do
		if not world.capitulated[i] then
			table.insert(order, { index = i, major = n.major ~= false })
		end
	end
	table.sort(order, function(a, b)
		if a.major ~= b.major then
			return a.major
		end
		return a.index < b.index
	end)
	for _, entry in order do
		if seats.byNation[entry.index] == nil then
			seats.byNation[entry.index] = player
			seats.byPlayer[player] = entry.index
			return entry.index
		end
	end
	return nil -- every nation is taken: spectator
end

-- A player picks a nation themselves (nation picker, Config.Match.PickNation). Returns the
-- nation, or nil with a reason when the pick is refused: not a nation, taken, surrendered, or the
-- player already plays one (one pick per match). `nation` comes from a client, so it is checked.
function Setup.pick(world: World.World, seats: Seats, player: any, nation: unknown): (number?, string?)
	if seats.byPlayer[player] then
		return nil, "You already play a nation in this match."
	end
	if typeof(nation) ~= "number" or nation ~= math.floor(nation) or world.index.nations[nation] == nil then
		return nil, "That is not a nation."
	end
	local n = nation :: number
	if world.capitulated[n] then
		return nil, `{world.index.nations[n].name} has already surrendered.`
	end
	if seats.byNation[n] ~= nil then
		return nil, `{world.index.nations[n].name} is already taken by another player.`
	end
	seats.byNation[n] = player
	seats.byPlayer[player] = n
	return n, nil
end

function Setup.unseat(seats: Seats, player: any)
	local nation = seats.byPlayer[player]
	if nation then
		seats.byPlayer[player] = nil
		seats.byNation[nation] = nil
	end
end

-- A player's divisions start on a "hold front" plan against their first enemy (majors first),
-- so a nation whose player is idle or new still defends its border instead of standing still.
-- The player can give any other order at once. Returns the army, or nil when not at war.
function Setup.defaultFront(world: World.World, armies: Armies.Armies, nation: number): Armies.Army?
	local enemy, enemyMajor = 0, false
	for other, def in world.index.nations do
		if World.atWar(world, nation, other) and not world.capitulated[other] then
			local major = def.major ~= false
			if enemy == 0 or (major and not enemyMajor) then
				enemy, enemyMajor = other, major
			end
		end
	end
	if enemy == 0 then
		return nil
	end
	local ids = {}
	for id, d in world.divisions do
		if d.nation == nation and not d.retreating then
			table.insert(ids, id)
		end
	end
	if #ids == 0 then
		return nil
	end
	local army = Armies.assign(armies, nation, ids, enemy, 0)
	Armies.think(armies, world)
	return army
end

return Setup
