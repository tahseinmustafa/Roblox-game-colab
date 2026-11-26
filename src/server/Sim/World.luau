--!strict
-- Land simulation for one match: divisions, orders, battles, movement, capture, supply,
-- encirclement and capitulation (issues #24 to #27). One `step` = one in-game hour.
-- No Roblox APIs beyond module requires, so it runs headless in Lune (tests/, issue #28).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Scenario = require(ReplicatedStorage.Shared.Map.Scenario)
local Schema = require(ReplicatedStorage.Shared.Schema)
local Combat = require(script.Parent.Combat)
local Divisions = require(script.Parent.Divisions)
local Pathing = require(script.Parent.Pathing)
local Supply = require(script.Parent.Supply)
local ProvinceState = require(script.Parent.Parent.ProvinceState)

export type Event = {
	hour: number,
	kind: "captured" | "retreat" | "destroyed" | "overrun" | "encircled" | "capitulated",
	province: number?,
	nation: number?,
	division: number?,
}

export type World = {
	index: Scenario.Index,
	era: Schema.EraPack,
	rules: Schema.LandRules,
	state: ProvinceState.ProvinceState,
	hour: number,
	divisions: { [number]: Divisions.Division },
	nextDivisionId: number,
	war: { [number]: { [number]: boolean } },
	allies: { [number]: { [number]: boolean } },
	overlord: { [number]: number }, -- puppet nation -> overlord nation
	capitulated: { [number]: boolean },
	supply: { [number]: { [number]: Supply.Status } },
	supplyDirty: boolean, -- recompute every nation's supply
	supplyDirtyNations: { [number]: boolean }, -- recompute only these
	startVictoryPoints: { number },
	events: { Event },
	inBattle: { [number]: number }, -- division id -> province of its battle this hour
	-- Divisions by province, sorted by id. Only set while World.step or World.withLocations
	-- runs (code outside may change world.divisions directly); nil means scan.
	at: { [number]: { Divisions.Division } }?,
}

local World = {}

function World.new(index: Scenario.Index, era: Schema.EraPack, state: ProvinceState.ProvinceState): World
	local startVictoryPoints = table.create(#index.nations, 0)
	for id, p in index.map.provinces do
		local owner = state.owners[id]
		if owner > 0 then
			startVictoryPoints[owner] += p.victoryPoints
		end
	end
	local war, allies = {}, {}
	for i = 1, #index.nations do
		war[i] = {}
		allies[i] = {}
	end
	return {
		index = index,
		era = era,
		rules = era.landRules,
		state = state,
		hour = 0,
		divisions = {},
		nextDivisionId = 1,
		war = war,
		allies = allies,
		overlord = {},
		capitulated = {},
		supply = {},
		supplyDirty = true,
		supplyDirtyNations = {},
		startVictoryPoints = startVictoryPoints,
		events = {},
		inBattle = {},
		at = nil,
	}
end

function World.declareWar(world: World, a: number, b: number)
	world.war[a][b] = true
	world.war[b][a] = true
end

function World.setAllied(world: World, a: number, b: number)
	world.allies[a][b] = true
	world.allies[b][a] = true
end

function World.setPuppet(world: World, puppet: number, overlord: number)
	world.overlord[puppet] = overlord
end

function World.atWar(world: World, a: number, b: number): boolean
	return a ~= b and world.war[a] ~= nil and world.war[a][b] == true
end

local function log(world: World, event: Event)
	table.insert(world.events, event)
end

-- True if `province` is controlled by a nation at war with `nation`.
local function hostile(world: World, nation: number, province: number): boolean
	local controller = world.state.controllers[province]
	return controller ~= 0 and World.atWar(world, nation, controller)
end
World.hostile = hostile

local EMPTY: { Divisions.Division } = table.freeze({})

local function byId(a: Divisions.Division, b: Divisions.Division): boolean
	return a.id < b.id
end

local function buildLocations(world: World): { [number]: { Divisions.Division } }
	local at: { [number]: { Divisions.Division } } = {}
	for _, d in world.divisions do
		local list = at[d.location]
		if not list then
			list = {}
			at[d.location] = list
		end
		table.insert(list, d)
	end
	for _, list in at do
		table.sort(list, byId)
	end
	return at
end

local function unplace(world: World, d: Divisions.Division)
	local list = if world.at then world.at[d.location] else nil
	if list then
		local i = table.find(list, d)
		if i then
			table.remove(list, i)
		end
	end
end

local function place(world: World, d: Divisions.Division)
	local at = world.at
	if not at then
		return
	end
	local list = at[d.location]
	if not list then
		list = {}
		at[d.location] = list
	end
	local i = #list + 1
	while i > 1 and list[i - 1].id > d.id do
		i -= 1
	end
	table.insert(list, i, d)
end

-- Run `f` with the by-province index on (for callers that look up many provinces, like the AI).
function World.withLocations(world: World, f: () -> ())
	if world.at then
		f()
		return
	end
	world.at = buildLocations(world)
	local ok, err = pcall(f :: any)
	world.at = nil
	if not ok then
		error(err, 0)
	end
end

function World.divisionsAt(world: World, province: number): { Divisions.Division }
	if world.at then
		local list = world.at[province]
		return if list then table.clone(list) else EMPTY
	end
	local result = {}
	for _, d in world.divisions do
		if d.location == province then
			table.insert(result, d)
		end
	end
	table.sort(result, function(a, b)
		return a.id < b.id
	end)
	return result
end

-- Enemy divisions at `province` that would fight `nation` (not retreating).
local function defendersAgainst(world: World, nation: number, province: number): { Divisions.Division }
	local result = {}
	for _, d in World.divisionsAt(world, province) do
		if not d.retreating and World.atWar(world, nation, d.nation) then
			table.insert(result, d)
		end
	end
	return result
end
World.defendersAgainst = defendersAgainst

function World.spawn(world: World, nation: number, templateId: string, province: number): Divisions.Division
	local template = world.era.templates[templateId]
	assert(template, `unknown template {templateId}`)
	local p = world.index.map.provinces[province]
	assert(p and p.kind == "land", "divisions spawn on land")
	assert(world.state.controllers[province] == nation, "divisions spawn in provinces their nation controls")
	local division = Divisions.new(
		world.nextDivisionId,
		nation,
		templateId,
		Divisions.stats(template, world.era.brigades),
		province
	)
	world.divisions[division.id] = division
	place(world, division)
	world.nextDivisionId += 1
	return division
end

function World.supplyStatus(world: World, division: Divisions.Division): Supply.Status
	local bySide = world.supply[division.nation]
	return if bySide then bySide[division.location] or "cut" else "cut"
end

local function refreshSupply(world: World)
	local only = world.supplyDirtyNations
	if not world.supplyDirty and next(only) == nil then
		return
	end
	for nation = 1, #world.index.nations do
		if not world.capitulated[nation] and (world.supplyDirty or only[nation]) then
			world.supply[nation] =
				Supply.compute(world.index, world.rules, nation, world.state.owners, world.state.controllers)
		end
	end
	world.supplyDirty = false
	table.clear(only)
end

-- Order a division to move to `target`. Paths may cross provinces of nations at war with it;
-- each one is fought for or captured on the way. Returns false if no route exists.
function World.order(world: World, divisionId: number, target: number): boolean
	local d = world.divisions[divisionId]
	if not d or d.retreating then
		return false
	end
	local path = Pathing.find(world.index, world.rules, d.location, target, d.stats.speed, function(p: number)
		local c = world.state.controllers[p]
		return c == d.nation or hostile(world, d.nation, p)
	end)
	if not path then
		return false
	end
	d.path = path
	d.progress = 0
	return true
end

function World.hold(world: World, divisionId: number)
	local d = world.divisions[divisionId]
	if d and not d.retreating then
		d.path = {}
		d.progress = 0
	end
end

local function destroy(world: World, d: Divisions.Division, kind: "destroyed" | "overrun" | "encircled")
	unplace(world, d)
	world.divisions[d.id] = nil
	log(world, { hour = world.hour, kind = kind, division = d.id, nation = d.nation, province = d.location })
end

-- Pick where a broken defender falls back to: an adjacent province its nation controls with no
-- enemy troops, best supplied first. Nil means it is trapped.
local function retreatTarget(world: World, d: Divisions.Division): number?
	local best, bestScore = nil, -math.huge
	local status = world.supply[d.nation] or {}
	for _, n in world.index.neighbors[d.location] do
		local p = world.index.map.provinces[n]
		if
			p.kind == "land"
			and world.state.controllers[n] == d.nation
			and #defendersAgainst(world, d.nation, n) == 0
		then
			local s = status[n]
			local score = (if s == "supplied" then 2 elseif s == "strained" then 1 else 0) * 1000 - n * 1e-3
			if score > bestScore then
				best, bestScore = n, score
			end
		end
	end
	return best
end

-- Share (0 to 1) of a nation's starting victory points that enemies now hold.
function World.surrender(world: World, nation: number): number
	local total = world.startVictoryPoints[nation]
	if total <= 0 then
		return 0
	end
	local held = 0
	for id, p in world.index.map.provinces do
		if world.state.owners[id] == nation and hostile(world, nation, id) then
			held += p.victoryPoints
		end
	end
	return held / total
end

-- Victory-point score: VP a nation holds, plus its puppets' in full and its allies' in part
-- (docs/design/01-overview-and-eras.md#match-phases). "Holds" means controls, so captures count
-- during the war.
function World.score(world: World, nation: number): number
	local rules = world.rules
	local score = 0
	for id, p in world.index.map.provinces do
		local holder = world.state.controllers[id]
		if p.victoryPoints > 0 and holder ~= 0 then
			if holder == nation then
				score += p.victoryPoints
			elseif world.overlord[holder] == nation then
				score += p.victoryPoints * rules.puppetScoreShare
			elseif world.allies[nation][holder] then
				score += p.victoryPoints * rules.allyScoreShare
			end
		end
	end
	return score
end

export type MatchResult = { winner: number, reason: "score" | "wars over", scores: { number } }

-- Returns the result once a nation has won, or nil while the match goes on.
function World.matchResult(world: World): MatchResult?
	local total = 0
	for _, p in world.index.map.provinces do
		total += p.victoryPoints
	end
	local scores: { number } = {}
	local best, bestScore = 0, -1
	for nation = 1, #world.index.nations do
		scores[nation] = if world.capitulated[nation] then 0 else World.score(world, nation)
		if scores[nation] > bestScore then
			best, bestScore = nation, scores[nation]
		end
	end
	if total > 0 and bestScore >= world.rules.winScoreShare * total then
		return { winner = best, reason = "score", scores = scores }
	end
	-- Otherwise the match ends once some nation has capitulated and no war is left between
	-- nations still standing: one war ending while another goes on does not end the match
	-- (playtest #32). The highest score among standing nations wins.
	local anyCapitulated = false
	for nation = 1, #world.index.nations do
		if world.capitulated[nation] then
			anyCapitulated = true
			break
		end
	end
	if not anyCapitulated then
		return nil
	end
	local winner, winnerScore = 0, -1
	for nation = 1, #world.index.nations do
		if not world.capitulated[nation] then
			for other = nation + 1, #world.index.nations do
				if not world.capitulated[other] and World.atWar(world, nation, other) then
					return nil -- a war is still being fought
				end
			end
			if world.overlord[nation] == nil and scores[nation] > winnerScore then
				winner, winnerScore = nation, scores[nation]
			end
		end
	end
	if winner > 0 then
		return { winner = winner, reason = "wars over", scores = scores }
	end
	return nil
end

local function capitulate(world: World, nation: number)
	world.capitulated[nation] = true
	for _, d in world.divisions do
		if d.nation == nation then
			unplace(world, d)
			world.divisions[d.id] = nil
		end
	end
	log(world, { hour = world.hour, kind = "capitulated", nation = nation })
end

local function sortedDivisions(world: World): { Divisions.Division }
	local list = {}
	for _, d in world.divisions do
		table.insert(list, d)
	end
	table.sort(list, function(a, b)
		return a.id < b.id
	end)
	return list
end

function World.step(world: World)
	World.withLocations(world, function()
		World._step(world)
	end)
end

function World._step(world: World)
	local rules = world.rules
	local index = world.index
	refreshSupply(world)
	table.clear(world.inBattle)

	-- 1. Battles: a division whose next step is a defended enemy province attacks it.
	local battles: { [number]: { Combat.Participant } } = {}
	local battleOrder: { number } = {}
	for _, d in sortedDivisions(world) do
		d.attacking = 0
		local nextProvince = d.path[1]
		if
			nextProvince
			and not d.retreating
			and hostile(world, d.nation, nextProvince)
			and #defendersAgainst(world, d.nation, nextProvince) > 0
		then
			d.attacking = nextProvince
			if not battles[nextProvince] then
				battles[nextProvince] = {}
				table.insert(battleOrder, nextProvince)
			end
			table.insert(battles[nextProvince], {
				division = d,
				river = Pathing.riverBetween(index, d.location, nextProvince),
				strained = World.supplyStatus(world, d) == "strained",
			})
		end
	end

	local defendedThisHour: { [number]: boolean } = {}
	for _, province in battleOrder do
		local attackers = battles[province]
		local defenders: { Combat.Participant } = {}
		for _, d in defendersAgainst(world, attackers[1].division.nation, province) do
			table.insert(
				defenders,
				{ division = d, river = false, strained = World.supplyStatus(world, d) == "strained" }
			)
		end
		local terrain: Schema.Terrain = index.map.provinces[province].terrain :: Schema.Terrain
		local attackFront, defendFront = Combat.resolveHour(rules, terrain, attackers, defenders)
		for _, p in attackFront do
			world.inBattle[p.division.id] = province
		end
		for _, p in defendFront do
			world.inBattle[p.division.id] = province
			defendedThisHour[p.division.id] = true
		end
	end

	-- 2. Aftermath: destroyed units, broken defenders retreat (or die if trapped), broken attackers stop.
	for _, d in sortedDivisions(world) do
		if d.strength <= 0 then
			destroy(world, d, "destroyed")
		elseif d.organization <= 0 and defendedThisHour[d.id] then
			-- Encircled units cannot retreat (docs/design/03-land-combat.md).
			local target = if World.supplyStatus(world, d) == "cut" then nil else retreatTarget(world, d)
			if target then
				d.retreating = true
				d.path = { target }
				d.progress = 0
				log(world, {
					hour = world.hour,
					kind = "retreat",
					division = d.id,
					nation = d.nation,
					province = d.location,
				})
			else
				destroy(world, d, "encircled")
			end
		elseif d.organization <= 0 and d.attacking ~= 0 then
			d.path = {}
			d.progress = 0
			d.attacking = 0
		end
	end

	-- 3. Movement. Retreating units move first, so a tie lets them escape.
	local movers = sortedDivisions(world)
	table.sort(movers, function(a, b)
		if a.retreating ~= b.retreating then
			return a.retreating
		end
		return a.id < b.id
	end)
	for _, d in movers do
		if world.divisions[d.id] and d.attacking == 0 and #d.path > 0 then
			local nextProvince = d.path[1]
			local blocked = not d.retreating and #defendersAgainst(world, d.nation, nextProvince) > 0
			if not blocked then
				d.progress += 1
				local need = Pathing.stepHours(index, rules, d.location, nextProvince, d.stats.speed)
				if d.retreating then
					need *= 0.5
				end
				if d.progress >= need then
					unplace(world, d)
					d.location = nextProvince
					place(world, d)
					table.remove(d.path, 1)
					d.progress = 0
					if d.retreating then
						d.retreating = #d.path > 0
						if hostile(world, d.nation, nextProvince) then
							destroy(world, d, "encircled") -- the fallback position fell first
							continue
						end
					elseif hostile(world, d.nation, nextProvince) then
						-- Only the nations touching this province need new supply.
						local dirty = world.supplyDirtyNations
						dirty[world.state.controllers[nextProvince]] = true
						dirty[world.state.owners[nextProvince]] = true
						dirty[d.nation] = true
						world.state:setController(nextProvince, d.nation)
						log(world, {
							hour = world.hour,
							kind = "captured",
							province = nextProvince,
							nation = d.nation,
							division = d.id,
						})
					end
					-- Overrun: fast units destroy broken enemies they catch.
					if not d.retreating and d.stats.speed >= rules.overrunMinSpeed then
						for _, e in World.divisionsAt(world, nextProvince) do
							if
								World.atWar(world, d.nation, e.nation)
								and (
									e.retreating
									or e.organization
										< rules.overrunOrganization * e.stats.maxOrganization
								)
							then
								destroy(world, e, "overrun")
							end
						end
					end
				end
			end
		end
	end

	-- 4. Recovery and attrition.
	refreshSupply(world)
	for _, d in world.divisions do
		local status = World.supplyStatus(world, d)
		local s = d.stats
		if status == "cut" then
			d.organization = math.max(0, d.organization - rules.cutOrganizationLoss * s.maxOrganization)
		elseif not world.inBattle[d.id] and not d.retreating then
			local rate = if status == "strained" then 0.5 else 1
			d.organization = math.min(
				s.maxOrganization,
				d.organization + rules.organizationRecovery * rate * s.maxOrganization
			)
			if status == "supplied" then
				d.strength = math.min(s.maxStrength, d.strength + rules.reinforcement * s.maxStrength)
			end
		end
	end

	-- 5. Capitulation. One pass over provinces for every nation at war (same as World.surrender).
	local occupied: { [number]: number } = {}
	for id, p in index.map.provinces do
		local owner = world.state.owners[id]
		if p.victoryPoints > 0 and owner > 0 and hostile(world, owner, id) then
			occupied[owner] = (occupied[owner] or 0) + p.victoryPoints
		end
	end
	for nation = 1, #index.nations do
		local held = occupied[nation] or 0
		local total = world.startVictoryPoints[nation]
		if
			held > 0
			and not world.capitulated[nation]
			and total > 0
			and held / total >= rules.capitulationThreshold
		then
			capitulate(world, nation)
		end
	end

	world.hour += 1
end

return World
