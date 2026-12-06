--!strict
-- Match server: loads the scenario, owns province state and the land simulation, replicates
-- both to clients.
-- Clients send intents only; the server validates and decides (docs/design/13-tech-architecture.md).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Scenario = require(Shared.Map.Scenario)
local ProvinceCodec = require(Shared.Net.ProvinceCodec)
local Remotes = require(Shared.Net.Remotes)
local ProvinceState = require(script.ProvinceState)
local Armies = require(script.Sim.Armies)
local Avatars = require(script.Avatars)
local Focus = require(script.Sim.Focus)
local PlayerSettings = require(script.PlayerSettings)
local Orders = require(script.Sim.Orders)
local Setup = require(script.Sim.Setup)
local SimpleAI = require(script.Sim.SimpleAI)
local UnitReplicator = require(script.Sim.UnitReplicator)
local World = require(script.Sim.World)

-- A strategy map has no avatars.
Players.CharacterAutoLoads = false

local eraFolder = ReplicatedStorage:WaitForChild("Data"):WaitForChild(Config.EraId)
local eraPack = require(eraFolder) :: any
local scenario = eraPack.scenarios[Config.ScenarioId]
assert(scenario, `scenario {Config.ScenarioId} not found in era {Config.EraId}`)
local index = Scenario.index(scenario)
local state = ProvinceState.new(index.startOwners, #index.nations)
local remotes = Remotes.get()

-- Land simulation (issues #23 to #29).
local world = World.new(index, eraPack, state)
Setup.wars(world, scenario.wars or Config.Match.StartWars)
Setup.startingArmies(world, Config.Match.ProvincesPerDivision, scenario.startingDivisions)
local units = UnitReplicator.new(world)
local seats = Setup.newSeats(world, scenario.seatOrder)
local armies = Armies.new()
local matchOver = false
local result: World.MatchResult? = nil
local speed = Config.Match.Speed
local paused = false
local SURRENDERED = "Your nation has surrendered. You can watch the rest of the match."

-- National focus (docs/design/15): one slot per nation, real-time durations. An era without a
-- focus pack simply has no focuses.
local focusModule = eraFolder:FindFirstChild("focus")
local focuses: Focus.Focuses? = nil
if focusModule and focusModule:IsA("ModuleScript") then
	local tags = {}
	for i, n in index.nations do
		tags[i] = n.tag
	end
	focuses = Focus.new(require(focusModule) :: any, tags)
end
local focusSent: { [Player]: number } = {}
local function sendFocus(player: Player)
	local nation = seats.byPlayer[player]
	if not focuses or not nation then
		return
	end
	focusSent[player] = focuses.nations[nation].version
	local view = Focus.view(focuses, nation)
	if not view then
		return
	end
	view.running = not (matchOver or paused)
	remotes.Focus:FireClient(player, view)
end

PlayerSettings.start(remotes.Settings)

-- Total victory points on the map, for the "wins at" line on the scoreboard.
local totalVictoryPoints = 0
for _, p in index.map.provinces do
	totalVictoryPoints += p.victoryPoints
end

print(
	`[server] {eraPack.name} / {scenario.name}: {#index.map.provinces} provinces, {#index.nations} nations, {Config.TickRate} ticks/s`
)

local serverTick = 0

-- Battle plans go only to the nation that made them (#30). Armies change rarely, so plain tables.
local plansSent: { [Player]: number } = {}
local function sendPlans(player: Player)
	local nation = seats.byPlayer[player]
	local plans = {}
	if nation then
		for _, army in Armies.ofNation(armies, nation) do
			table.insert(
				plans,
				{ id = army.id, enemy = army.enemy, target = army.target, divisions = army.divisions }
			)
		end
	end
	plansSent[player] = if nation then armies.version[nation] or 0 else 0
	remotes.Plans:FireClient(player, plans)
end

-- Scoreboard, clock speed and result for everyone (#27). Small table; sent every few game hours.
local function matchInfo()
	local wars = {}
	for a = 1, #index.nations do
		for b = a + 1, #index.nations do
			if World.atWar(world, a, b) then
				table.insert(wars, { a, b })
			end
		end
	end
	local scores = {}
	for nation = 1, #index.nations do
		scores[nation] = if world.capitulated[nation] then 0 else World.score(world, nation)
	end
	local capitulated = {}
	for nation = 1, #index.nations do
		capitulated[nation] = world.capitulated[nation] == true
	end
	return {
		hour = world.hour,
		speed = speed,
		paused = paused,
		scores = scores,
		capitulated = capitulated,
		winAt = world.rules.winScoreShare * totalVictoryPoints,
		winner = if result then result.winner else 0,
		reason = if result then result.reason else "",
		wars = wars,
	}
end
local infoDirty = true
local lastInfoHour = -1

-- PvP with many players per server: no pausing or speed changes in live matches, ever
-- (docs/design/09). Pause and speed exist only in Studio, as test tools.
-- Developer tools (Config.Dev) work only in Studio and only when switched on.
local devTools = RunService:IsStudio() and Config.Dev.Enabled
local function canControlClock(_player: Player): boolean
	return devTools and Config.Dev.ClockControls
end

remotes.SetSpeed.OnServerEvent:Connect(function(player: Player, value: unknown)
	if not canControlClock(player) or matchOver or typeof(value) ~= "number" then
		return
	end
	if value == 0 then
		paused = not paused
	elseif table.find(Config.Clock.SpeedOptions, value :: number) then
		speed = value :: number
		paused = false
	else
		return
	end
	infoDirty = true
	-- Focus progress stops with the clock: tell panels so their countdown stops too (#32, I6).
	for _, p in Players:GetPlayers() do
		sendFocus(p)
	end
end)

-- Ground view: walking avatars on the map floor (docs/design/19-ground-view.md).
local studsPerPixel = Config.studsPerPixel()
Avatars.start(remotes.Avatar, {
	widthStuds = index.map.width * studsPerPixel,
	depthStuds = index.map.height * studsPerPixel,
	spawnFor = function(player: Player): Vector3
		local nation = seats.byPlayer[player]
		local id = if nation then index.nations[nation].capital else 0
		local p = index.map.provinces[id]
		local c = if p then p.center else { index.map.width / 2, index.map.height / 2 }
		return Vector3.new(c[1] * studsPerPixel, 0, c[2] * studsPerPixel)
	end,
})

-- AI assist: the AI keeps commanding a player's army until their first order, so a new or idle
-- player fights like an AI nation instead of collapsing in days (playtest #32, round 2).
local aiAssist: { [number]: boolean } = {}
local function endAssist(player: Player, nation: number)
	if aiAssist[nation] then
		aiAssist[nation] = nil
		player:SetAttribute("AIAssist", false)
	end
end

-- Each player picks a free nation (Config.Match.PickNation) or is given one; the AI runs every
-- nation nobody plays (issue #22). Clients read the "Nation" attribute (0 = none yet) and
-- "PickingNation" (true while the nation picker should show).
local function seated(player: Player, nation: number)
	player:SetAttribute("PickingNation", false)
	player:SetAttribute("Nation", nation)
	print(`[server] {player.Name} plays {index.nations[nation].name}`)
	if #Armies.ofNation(armies, nation) == 0 then
		aiAssist[nation] = true
		player:SetAttribute("AIAssist", true)
	end
	if focuses then
		Focus.handOver(focuses, nation)
	end
	sendFocus(player)
end

local function seat(player: Player)
	if Config.Match.PickNation then
		player:SetAttribute("Nation", 0)
		player:SetAttribute("PickingNation", true)
		return
	end
	local nation = Setup.seat(world, seats, player)
	player:SetAttribute("Nation", nation or 0)
	if nation then
		seated(player, nation)
	end
end
Players.PlayerAdded:Connect(seat)
for _, player in Players:GetPlayers() do
	seat(player)
end

local lastPick: { [Player]: number } = {}
remotes.PickNation.OnServerEvent:Connect(function(player: Player, nation: unknown)
	if not Config.Match.PickNation or matchOver then
		return
	end
	local now = os.clock()
	if now - (lastPick[player] or 0) < 0.5 then
		return
	end
	lastPick[player] = now
	local picked, why = Setup.pick(world, seats, player, nation)
	if picked then
		seated(player, picked)
	elseif why then
		remotes.Notice:FireClient(player, why)
	end
end)

remotes.ClientReady.OnServerEvent:Connect(function(player: Player)
	remotes.Snapshot:FireClient(
		player,
		ProvinceCodec.encodeSnapshot(serverTick, state.owners, state.controllers)
	)
	remotes.Units:FireClient(player, units:snapshot())
	sendPlans(player)
	sendFocus(player)
	remotes.MatchInfo:FireClient(player, matchInfo())
end)

-- Focus intents: start, cancel, or pick the party before the first focus.
local lastFocusOrder: { [Player]: number } = {}
remotes.FocusOrder.OnServerEvent:Connect(function(player: Player, kind: unknown, id: unknown)
	local nation = seats.byPlayer[player]
	if not focuses or not nation or matchOver then
		return
	end
	if world.capitulated[nation] then
		remotes.Notice:FireClient(player, SURRENDERED)
		return
	end
	local now = os.clock()
	if now - (lastFocusOrder[player] or 0) < Config.Match.OrderInterval then
		return
	end
	lastFocusOrder[player] = now
	if kind == "start" and typeof(id) == "string" then
		Focus.start(focuses, nation, id, Focus.conditions(world, nation))
	elseif kind == "cancel" then
		Focus.cancel(focuses, nation)
	elseif kind == "party" and typeof(id) == "string" then
		Focus.setParty(focuses, nation, id)
	end
	sendFocus(player)
end)

-- Move intents. Orders validates types, ownership and targets. A rejected order gets a notice,
-- so the player knows why nothing moved.
local lastOrder: { [Player]: number } = {}
remotes.OrderMove.OnServerEvent:Connect(function(player: Player, ids: unknown, target: unknown)
	local nation = seats.byPlayer[player]
	if not nation or matchOver then
		return
	end
	local now = os.clock()
	if now - (lastOrder[player] or 0) < Config.Match.OrderInterval then
		return
	end
	lastOrder[player] = now
	endAssist(player, nation)
	if world.capitulated[nation] then
		remotes.Notice:FireClient(player, SURRENDERED)
	elseif Orders.move(world, nation, ids, target, armies) == 0 and target ~= 0 then
		-- Paths only cross own land and land of nations at war with you (playtest #32, H13).
		remotes.Notice:FireClient(player, "No route there: units cross only your land and enemy land.")
	end
end)

remotes.OrderArmy.OnServerEvent:Connect(
	function(player: Player, ids: unknown, kind: unknown, province: unknown)
		local nation = seats.byPlayer[player]
		if not nation or matchOver then
			return
		end
		local now = os.clock()
		if now - (lastOrder[player] or 0) < Config.Match.OrderInterval then
			return
		end
		lastOrder[player] = now
		endAssist(player, nation)
		if world.capitulated[nation] then
			remotes.Notice:FireClient(player, SURRENDERED)
		elseif not Orders.army(world, armies, nation, ids, kind, province) then
			remotes.Notice:FireClient(
				player,
				"That plan needs your divisions and land of a nation at war with you."
			)
		end
	end
)

-- Studio-only debug intent: change a province's owner. Validated like any other intent.
local lastDevRequest: { [Player]: number } = {}
remotes.DevSetOwner.OnServerEvent:Connect(function(player: Player, id: unknown, nation: unknown)
	if not (devTools and Config.Dev.DebugButtons) then
		return
	end
	if typeof(id) ~= "number" or typeof(nation) ~= "number" then
		return
	end
	local now = os.clock()
	if now - (lastDevRequest[player] or 0) < 0.1 then
		return
	end
	lastDevRequest[player] = now
	local province = index.map.provinces[id]
	if not province or province.kind ~= "land" or nation < 1 then
		return
	end
	state:setOwner(id, nation)
end)

Players.PlayerRemoving:Connect(function(player)
	lastDevRequest[player] = nil
	lastOrder[player] = nil
	plansSent[player] = nil
	focusSent[player] = nil
	lastFocusOrder[player] = nil
	lastPick[player] = nil
	local nation = seats.byPlayer[player]
	if nation then
		aiAssist[nation] = nil
		-- The AI takes over: drop the player's battle plans so SimpleAI has free hands.
		for _, army in Armies.ofNation(armies, nation) do
			Armies.release(armies, table.clone(army.divisions))
		end
	end
	Setup.unseat(seats, player)
end)

-- Game clock: Config.Clock.HoursPerSecond in-game hours per real second at speed 1. The clock
-- runs only while someone is connected.
local pendingHours = 0
local function simulate(seconds: number)
	if matchOver or paused or #Players:GetPlayers() == 0 then
		return
	end
	pendingHours += seconds * Config.Clock.HoursPerSecond * speed
	while pendingHours >= 1 do
		pendingHours -= 1
		if world.hour % Config.Match.AIThinkHours == 0 then
			for nation = 1, #index.nations do
				if seats.byNation[nation] == nil or aiAssist[nation] then
					SimpleAI.think(world, nation)
				end
			end
		end
		if world.hour % Config.Match.ArmyThinkHours == 0 then
			Armies.think(armies, world)
		end
		World.step(world)
		local outcome = World.matchResult(world)
		if outcome then
			result = outcome
			matchOver = true
			infoDirty = true
			print(`[server] match won by {index.nations[outcome.winner].name} ({outcome.reason})`)
			for _, p in Players:GetPlayers() do
				sendFocus(p) -- focus progress stops with the match
			end
			break
		end
	end
end

-- Focus clock: real seconds, stopped with the game clock (match over, Studio pause, empty server).
-- AI majors keep their slot busy with the first focus they can start.
local nextFocusThink = 0
local function stepFocuses(seconds: number)
	if not focuses or matchOver or paused or #Players:GetPlayers() == 0 then
		return
	end
	for _, done in Focus.tick(focuses, seconds) do
		if not world.capitulated[done.nation] then
			local applied, skipped = Focus.apply(world, done.nation, done.focus, focuses.pack)
			if seats.byNation[done.nation] then
				print(
					`[server] {index.nations[done.nation].name} completed {done.focus.name} ({applied} effects applied, {skipped} not in this build)`
				)
			end
		end
	end
	if os.clock() >= nextFocusThink then
		nextFocusThink = os.clock() + 2
		for nation, n in index.nations do
			local state_ = focuses.nations[nation]
			if
				n.major ~= false
				and seats.byNation[nation] == nil
				and not world.capitulated[nation]
				and state_.current == nil
			then
				local conditions = Focus.conditions(world, nation)
				local id = Focus.pickFor(focuses, nation, conditions)
				if id then
					Focus.start(focuses, nation, id, conditions)
				end
			end
		end
	end
end

-- Dev option: random border flips so two test clients can compare replication.
local landBorders: { { number } } = {}
for _, adjacency in index.map.adjacencies do
	local a, b = index.map.provinces[adjacency.a], index.map.provinces[adjacency.b]
	if a.kind == "land" and b.kind == "land" then
		table.insert(landBorders, { adjacency.a, adjacency.b })
	end
end
local rng = Random.new()
local nextRandomChange = os.clock() + Config.Dev.RandomOwnerInterval

local function devRandomChange()
	if not (devTools and Config.Dev.RandomOwnerChanges) or os.clock() < nextRandomChange then
		return
	end
	nextRandomChange = os.clock() + Config.Dev.RandomOwnerInterval
	for _ = 1, 20 do
		local pair = landBorders[rng:NextInteger(1, #landBorders)]
		local ownerA, ownerB = state.owners[pair[1]], state.owners[pair[2]]
		if ownerA ~= ownerB and ownerA ~= 0 then
			state:setOwner(pair[2], ownerA)
			return
		end
	end
end

-- Fixed-rate tick: run systems, then send one batched delta to everyone.
local tickLength = 1 / Config.TickRate
local accumulator = 0
RunService.Heartbeat:Connect(function(dt: number)
	accumulator += dt
	while accumulator >= tickLength do
		accumulator -= tickLength
		serverTick += 1
		devRandomChange()
		simulate(tickLength)
		stepFocuses(tickLength)
		local changes = state:takeChanges()
		if #changes > 0 then
			remotes.Deltas:FireAllClients(ProvinceCodec.encodeDeltas(serverTick, changes))
		end
		local unitDeltas = units:takeDeltas()
		if unitDeltas then
			remotes.Units:FireAllClients(unitDeltas)
		end
		for player, nation in seats.byPlayer do
			-- A surrendered nation: the AI no longer commands anything, so the hint says so instead
			-- of "the AI commands your army" (playtest #32 round 4).
			if world.capitulated[nation] and player:GetAttribute("Surrendered") ~= true then
				endAssist(player, nation)
				player:SetAttribute("Surrendered", true)
			end
			if plansSent[player] ~= (armies.version[nation] or 0) then
				sendPlans(player)
			end
			if focuses and focusSent[player] ~= focuses.nations[nation].version then
				sendFocus(player)
			end
		end
		if infoDirty or world.hour - lastInfoHour >= 6 then
			infoDirty = false
			lastInfoHour = world.hour
			remotes.MatchInfo:FireAllClients(matchInfo())
		end
	end
end)
