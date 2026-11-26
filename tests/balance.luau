--!nocheck
-- Headless balance report (issue #28): lune run tests/balance.luau
-- Checks the balance targets in docs/design/03-land-combat.md#balance-targets with the current
-- WW2 unit data and rules, then runs a 30-day AI war on the test theater. Prints a report.

local Loader = require("./loader")
local loader = Loader.new()

local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
local ww2 = loader.get("ReplicatedStorage.Data.ww2")
local Divisions = loader.get("ServerScriptService.Server.Sim.Divisions")
local Combat = loader.get("ServerScriptService.Server.Sim.Combat")
local Pathing = loader.get("ServerScriptService.Server.Sim.Pathing")
local World = loader.get("ServerScriptService.Server.Sim.World")
local SimpleAI = loader.get("ServerScriptService.Server.Sim.SimpleAI")
local ProvinceState = loader.get("ServerScriptService.Server.ProvinceState")

local BUDGET = 40 -- industry points per side in duels
local MAX_HOURS = 240

local function army(templateId, firstId)
	local template = ww2.templates[templateId]
	local stats = Divisions.stats(template, ww2.brigades)
	local count = math.max(1, math.floor(BUDGET / stats.cost))
	local list = {}
	for i = 1, count do
		local d = Divisions.new(firstId + i, 1, templateId, Divisions.stats(template, ww2.brigades), 1)
		table.insert(list, { division = d, river = false, strained = false })
	end
	return list, count
end

local function organizationShare(side)
	local org, max = 0, 0
	for _, p in side do
		org += p.division.organization
		max += p.division.stats.maxOrganization
	end
	return org / max
end

-- Attack until one side has no division left able to fight. Defenders recover nothing (worst case).
local function duel(attackerTemplate, defenderTemplate, terrain)
	local a, na = army(attackerTemplate, 0)
	local d, nd = army(defenderTemplate, 1000)
	for hour = 1, MAX_HOURS do
		local af, df = Combat.resolveHour(ww2.landRules, terrain, a, d)
		if #df == 0 then
			return "attacker", hour, na, nd, organizationShare(a)
		elseif #af == 0 then
			return "defender", hour, na, nd, organizationShare(d)
		end
	end
	return "stalemate", MAX_HOURS, na, nd, 0
end

local function row(cells)
	print("| " .. table.concat(cells, " | ") .. " |")
end

print(
	`# Balance report\n\nDuels at equal cost ({BUDGET} IP per side). Attacker attacks until one side cannot fight.\n`
)
row({ "Attacker", "Defender", "Terrain", "Divisions", "Winner", "Hours", "Winner org left" })
row({ "---", "---", "---", "---", "---", "---", "---" })
local results = {}
local orgLeft = {}
local cases = {
	{ "lineInfantry", "lineInfantry", "plains" },
	{ "infantry", "lineInfantry", "plains" },
	{ "infantryTank", "lineInfantry", "plains" },
	{ "infantryTank", "lineInfantry", "forest" },
	{ "infantryTank", "lineInfantry", "mountain" },
	{ "infantryTank", "lineInfantry", "marsh" },
	{ "infantryTank", "lineInfantry", "urban" },
	{ "armored", "lineInfantry", "plains" },
	{ "armored", "lineInfantry", "mountain" },
	{ "motorized", "lineInfantry", "plains" },
	{ "lineInfantry", "motorized", "plains" },
	{ "mountain", "lineInfantry", "mountain" },
}
for _, c in cases do
	local winner, hours, na, nd, org = duel(c[1], c[2], c[3])
	results[`{c[1]}>{c[2]}@{c[3]}`] = winner
	orgLeft[`{c[1]}>{c[2]}@{c[3]}`] = org
	row({ c[1], c[2], c[3], `{na} vs {nd}`, winner, tostring(hours), string.format("%d%%", org * 100) })
end

-- Pursuit speed: hours to march between two capitals.
local index = Scenario.index(ww2.scenarios.test)
local FROM, TO =
	index.nations[index.nationIndexByTag.BLU].capital, index.nations[index.nationIndexByTag.YEL].capital
local function pathHours(speed)
	local _, hours = Pathing.find(index, ww2.landRules, FROM, TO, speed, function()
		return true
	end)
	return hours
end
print(`\nPursuit: hours to march from the Bluehaven capital to the Goldfield capital\n`)
row({ "Division", "Hours" })
row({ "---", "---" })
for _, templateId in { "infantry", "lineInfantry", "motorized", "armored" } do
	local stats = Divisions.stats(ww2.templates[templateId], ww2.brigades)
	row({ templateId, string.format("%.0f", pathHours(stats.speed)) })
end

-- Balance targets.
local function check(label, ok)
	print(`- [{if ok then "x" else " "}] {label}`)
end
print("\nTargets (docs/design/03-land-combat.md#balance-targets)\n")
check(
	"Infantry attacking equal infantry on plains fails",
	results["lineInfantry>lineInfantry@plains"] == "defender"
)
check(
	"Combined arms (4 inf + 1 armor) breaks pure infantry on plains",
	results["infantryTank>lineInfantry@plains"] == "attacker"
)
check(
	"Armor loses its edge in mountains, marsh and cities",
	results["infantryTank>lineInfantry@mountain"] ~= "attacker"
		and results["infantryTank>lineInfantry@marsh"] ~= "attacker"
		and results["infantryTank>lineInfantry@urban"] ~= "attacker"
)
-- The original complaint: motorized is too weak. Target: roughly even with infantry at equal cost.
check(
	"Motorized holds against infantry at equal cost (plains)",
	results["lineInfantry>motorized@plains"] == "defender"
)
check(
	"Motorized attacks infantry at least as well as infantry does (defender left with no more organization)",
	results["motorized>lineInfantry@plains"] == "attacker"
		or orgLeft["motorized>lineInfantry@plains"] <= orgLeft["lineInfantry>lineInfantry@plains"]
)
check(
	"Motorized wins the race to close a pocket",
	pathHours(Divisions.stats(ww2.templates.motorized, ww2.brigades).speed)
		< pathHours(Divisions.stats(ww2.templates.lineInfantry, ww2.brigades).speed)
)

-- 30-day AI war on the test theater: RED vs BLU, GRN vs YEL.
local state = ProvinceState.new(index.startOwners, #index.nations)
local world = World.new(index, ww2, state)
local RED, BLU, GRN, YEL =
	index.nationIndexByTag.RED,
	index.nationIndexByTag.BLU,
	index.nationIndexByTag.GRN,
	index.nationIndexByTag.YEL
World.declareWar(world, RED, BLU)
World.declareWar(world, GRN, YEL)
local armies = {
	[RED] = { "armored", "infantryTank", "infantry", "infantry", "motorized" },
	[BLU] = { "lineInfantry", "infantry", "lineInfantry", "infantry", "infantry" },
	[GRN] = { "infantry", "infantry", "motorized", "infantryTank", "infantry" },
	[YEL] = { "infantry", "mountain", "infantry", "infantry", "infantryTank" },
}
local spawned = {}
for nation, templates in armies do
	-- One division per two provinces, spread over the nation's provinces.
	local provinces = {}
	for id, p in index.map.provinces do
		if p.kind == "land" and state.owners[id] == nation then
			table.insert(provinces, id)
		end
	end
	for i = 1, math.floor(#provinces / 2) do
		World.spawn(world, nation, templates[(i - 1) % #templates + 1], provinces[i * 2 - 1])
	end
	spawned[nation] = math.floor(#provinces / 2)
end

local started = os.clock()
local HOURS = 30 * 24
for hour = 0, HOURS - 1 do
	if hour % 6 == 0 then
		for nation = 1, #index.nations do
			SimpleAI.think(world, nation)
		end
	end
	World.step(world)
end
local elapsed = os.clock() - started

local counts = { captured = {}, destroyed = {}, overrun = {}, encircled = {}, retreat = {} }
local capitulations = {}
for _, e in world.events do
	if e.kind == "capitulated" then
		table.insert(capitulations, `{index.nations[e.nation].name} on day {e.hour // 24}`)
	elseif counts[e.kind] then
		counts[e.kind][e.nation] = (counts[e.kind][e.nation] or 0) + 1
	end
end
print(`\n30-day AI war on the test theater (RED vs BLU, GRN vs YEL)\n`)
row({
	"Nation",
	"Divisions start",
	"Divisions left",
	"Captures",
	"Lost (destroyed/overrun/encircled)",
	"Surrender",
})
row({ "---", "---", "---", "---", "---", "---" })
for nation, n in index.nations do
	local left = 0
	for _, d in world.divisions do
		if d.nation == nation then
			left += 1
		end
	end
	local lost = (counts.destroyed[nation] or 0)
		+ (counts.overrun[nation] or 0)
		+ (counts.encircled[nation] or 0)
	row({
		n.name,
		tostring(spawned[nation]),
		tostring(left),
		tostring(counts.captured[nation] or 0),
		`{lost} ({counts.destroyed[nation] or 0}/{counts.overrun[nation] or 0}/{counts.encircled[nation] or 0})`,
		string.format("%d%%", World.surrender(world, nation) * 100),
	})
end
print(`\nCapitulations: {if #capitulations > 0 then table.concat(capitulations, ", ") else "none"}`)
local result = World.matchResult(world)
local scoreText = {}
for nation, n in index.nations do
	table.insert(scoreText, `{n.name} {World.score(world, nation)}`)
end
print(`Victory-point scores: {table.concat(scoreText, ", ")}`)
print(
	`Match: {if result
		then `won by {index.nations[result.winner].name} ({result.reason})`
		else "still running"}`
)
print(
	string.format(
		"Simulation cost: %.2f ms per in-game hour (%d hours); at 8 hours per real second that is %.1f ms per second",
		elapsed * 1000 / HOURS,
		HOURS,
		elapsed * 1000 / HOURS * 8
	)
)
