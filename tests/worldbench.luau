--!nocheck
-- Headless world-map benchmark: lune run tests/worldbench.luau [days]
-- Runs the 1939 world scenario with the AI playing every nation, like a server with no players
-- seated, and prints the server cost per in-game hour and the starting army size.

local Loader = require("./loader")
local loader = Loader.new()

local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
local ww2 = loader.get("ReplicatedStorage.Data.ww2")
local Config = loader.get("ReplicatedStorage.Shared.Config")
local World = loader.get("ServerScriptService.Server.Sim.World")
local Setup = loader.get("ServerScriptService.Server.Sim.Setup")
local SimpleAI = loader.get("ServerScriptService.Server.Sim.SimpleAI")
local UnitReplicator = loader.get("ServerScriptService.Server.Sim.UnitReplicator")
local ProvinceState = loader.get("ServerScriptService.Server.ProvinceState")
local process = require("@lune/process")

local days = tonumber(process.args[1]) or 10
local scenario = ww2.scenarios.world

local t0 = os.clock()
local index = Scenario.index(scenario)
local tIndex = os.clock() - t0
local state = ProvinceState.new(index.startOwners, #index.nations)
local world = World.new(index, ww2, state)
Setup.wars(world, scenario.wars)
t0 = os.clock()
Setup.startingArmies(world, Config.Match.ProvincesPerDivision, scenario.startingDivisions)
local tArmies = os.clock() - t0
local units = UnitReplicator.new(world)

local divisions = 0
for _ in world.divisions do
	divisions += 1
end
print(`provinces {#index.map.provinces}, nations {#index.nations}, divisions {divisions}`)
print(`index {math.floor(tIndex * 1000)} ms, starting armies {math.floor(tArmies * 1000)} ms`)
print(`unit snapshot {buffer.len(units:snapshot())} bytes`)

local worstAI, worstStep, totalAI, totalStep, deltaBytes = 0, 0, 0, 0, 0
for hour = 0, days * 24 - 1 do
	if hour % Config.Match.AIThinkHours == 0 then
		local s = os.clock()
		for nation = 1, #index.nations do
			SimpleAI.think(world, nation)
		end
		local dt = os.clock() - s
		totalAI += dt
		worstAI = math.max(worstAI, dt)
	end
	local s = os.clock()
	World.step(world)
	local dt = os.clock() - s
	totalStep += dt
	worstStep = math.max(worstStep, dt)
	local deltas = units:takeDeltas()
	if deltas then
		deltaBytes += buffer.len(deltas)
	end
end
local hours = days * 24
print(
	`{days} days: step avg {string.format("%.2f", totalStep / hours * 1000)} ms, worst {string.format(
		"%.1f",
		worstStep * 1000
	)} ms`
)
print(
	`AI pass (all nations) avg {string.format("%.1f", totalAI / (hours / Config.Match.AIThinkHours) * 1000)} ms, worst {string.format(
		"%.1f",
		worstAI * 1000
	)} ms`
)
print(`unit deltas avg {math.floor(deltaBytes / hours)} bytes per game hour`)
local fallen = {}
for nation, n in index.nations do
	if world.capitulated[nation] then
		table.insert(fallen, n.tag)
	end
end
print(`capitulated: {table.concat(fallen, ", ")}`)
