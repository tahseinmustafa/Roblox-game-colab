--!strict
-- Match server: loads the scenario, owns province state, replicates it to clients.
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

-- A strategy map has no avatars.
Players.CharacterAutoLoads = false

local eraPack = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild(Config.EraId)) :: any
local scenario = eraPack.scenarios[Config.ScenarioId]
assert(scenario, `scenario {Config.ScenarioId} not found in era {Config.EraId}`)
local index = Scenario.index(scenario)
local state = ProvinceState.new(index.startOwners, #index.nations)
local remotes = Remotes.get()

print(
	`[server] {eraPack.name} / {scenario.name}: {#index.map.provinces} provinces, {#index.nations} nations, {Config.TickRate} ticks/s`
)

local serverTick = 0

remotes.ClientReady.OnServerEvent:Connect(function(player: Player)
	remotes.Snapshot:FireClient(
		player,
		ProvinceCodec.encodeSnapshot(serverTick, state.owners, state.controllers)
	)
end)

-- Studio-only debug intent: change a province's owner. Validated like any other intent.
local lastDevRequest: { [Player]: number } = {}
remotes.DevSetOwner.OnServerEvent:Connect(function(player: Player, id: unknown, nation: unknown)
	if not RunService:IsStudio() then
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
end)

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
	if not (Config.Dev.RandomOwnerChanges and RunService:IsStudio()) or os.clock() < nextRandomChange then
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
		local changes = state:takeChanges()
		if #changes > 0 then
			remotes.Deltas:FireAllClients(ProvinceCodec.encodeDeltas(serverTick, changes))
		end
	end
end)
