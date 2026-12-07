--!nocheck
-- Land simulation: unit data, movement, combat, supply, capture, capitulation (#23 to #27).
return function(t, loader)
	local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")
	local Divisions = loader.get("ServerScriptService.Server.Sim.Divisions")
	local Combat = loader.get("ServerScriptService.Server.Sim.Combat")
	local Pathing = loader.get("ServerScriptService.Server.Sim.Pathing")
	local Supply = loader.get("ServerScriptService.Server.Sim.Supply")
	local World = loader.get("ServerScriptService.Server.Sim.World")
	local ProvinceState = loader.get("ServerScriptService.Server.ProvinceState")

	local function newWorld(scenarioId)
		local index = Scenario.index(ww2.scenarios[scenarioId])
		local state = ProvinceState.new(index.startOwners, #index.nations)
		return World.new(index, ww2, state), index, state
	end

	local function division(id, templateId)
		local stats = Divisions.stats(ww2.templates[templateId], ww2.brigades)
		return Divisions.new(id, 1, templateId, stats, 1)
	end

	t.test("templates have 1 to 5 known brigades", function()
		for id, template in ww2.templates do
			t.ok(#template.brigades >= 1 and #template.brigades <= 5, id)
			local stats = Divisions.stats(template, ww2.brigades)
			t.ok(stats.maxStrength > 0 and stats.width > 0, id)
		end
	end)

	t.test("division stats combine brigades", function()
		local s = Divisions.stats(ww2.templates.infantry, ww2.brigades)
		local inf, art = ww2.brigades.infantry, ww2.brigades.artillery
		t.eq(s.speed, art.speed, "slowest brigade sets speed")
		t.eq(s.softAttack, 4 * inf.softAttack + art.softAttack)
		t.eq(s.cost, 4 * inf.cost + art.cost)
		t.eq(s.width, 4 * inf.width + art.width)
		local armored = Divisions.stats(ww2.templates.armored, ww2.brigades)
		t.ok(armored.armor > ww2.brigades.infantry.piercing, "armored division out-armors infantry piercing")
		t.ok(armored.hardness > 0.3, "armored division is hard")
	end)

	t.test("faster divisions arrive sooner; rivers and terrain slow movement", function()
		local index = Scenario.index(ww2.scenarios.sample)
		local slow = Pathing.stepHours(index, ww2.landRules, 1, 2, 1.0)
		local fast = Pathing.stepHours(index, ww2.landRules, 1, 2, 2.0)
		t.ok(math.abs(slow - 2 * fast) < 1e-9, "double speed halves the time")
		-- 1 -> 3 crosses a river into plains; 3 -> 4 enters marsh.
		t.ok(Pathing.riverBetween(index, 1, 3), "river between 1 and 3")
		local path, hours = Pathing.find(index, ww2.landRules, 1, 4, 1.0, function()
			return true
		end)
		t.ok(path and #path >= 2 and path[#path] == 4, "path ends at the target")
		t.ok(hours > 0, "takes time")
		local none = Pathing.find(index, ww2.landRules, 1, 4, 1.0, function(p)
			return p == 1
		end)
		t.eq(none, nil, "no path when blocked")
	end)

	t.test("hits: attacks covered by defense hit less", function()
		local rules = ww2.landRules
		t.eq(Combat.hits(rules, 10, 100), 10 * rules.hitChanceBelowDefense)
		t.eq(Combat.hits(rules, 100, 10), 10 * rules.hitChanceBelowDefense + 90 * rules.hitChanceAboveDefense)
	end)

	local function fight(attackerTemplate, defenderTemplate, terrain, hours, attackers, defenders)
		local a, d = {}, {}
		for i = 1, attackers or 1 do
			table.insert(a, { division = division(i, attackerTemplate), river = false, strained = false })
		end
		for i = 1, defenders or 1 do
			table.insert(
				d,
				{ division = division(100 + i, defenderTemplate), river = false, strained = false }
			)
		end
		for _ = 1, hours do
			Combat.resolveHour(ww2.landRules, terrain, a, d)
		end
		return a[1].division, d[1].division
	end

	t.test("infantry defending infantry on plains holds", function()
		local attacker, defender = fight("infantry", "infantry", "plains", 24)
		t.ok(
			attacker.organization / attacker.stats.maxOrganization
				< defender.organization / defender.stats.maxOrganization,
			"attacker loses organization faster"
		)
	end)

	t.test("armored division beats infantry on plains, less so in mountains", function()
		local _, onPlains = fight("armored", "infantry", "plains", 12)
		local _, inMountains = fight("armored", "infantry", "mountain", 12)
		t.ok(onPlains.organization < inMountains.organization, "mountains protect the defender")
	end)

	t.test("armor that beats piercing takes less damage", function()
		local function orgLost(armor)
			local target = division(2, "armored")
			target.stats.armor = armor
			local attacker = { { division = division(1, "infantry"), river = false, strained = false } }
			Combat.resolveHour(
				ww2.landRules,
				"plains",
				attacker,
				{ { division = target, river = false, strained = false } }
			)
			return target.stats.maxOrganization - target.organization
		end
		local armored, unarmored = orgLost(40), orgLost(0)
		t.ok(armored > 0, "still takes some damage")
		t.ok(
			math.abs(armored - unarmored * ww2.landRules.armorDamageTaken) < 1e-9,
			"damage scaled by armorDamageTaken"
		)
	end)

	t.test("supply: hubs supply connected land, isolated land is cut", function()
		local index = Scenario.index(ww2.scenarios.sample)
		local owners = { 1, 1, 2, 2, 0 }
		local status = Supply.compute(index, ww2.landRules, 1, owners, { 1, 1, 2, 2, 0 })
		t.eq(status[1], "supplied", "capital")
		t.eq(status[2], "supplied", "next to capital")
		-- Nation 1 holds province 4 but not 2 or 3: 4 has no path to a hub.
		local cut = Supply.compute(index, ww2.landRules, 1, owners, { 1, 2, 2, 1, 0 })
		t.eq(cut[4], "cut")
	end)

	t.test("moving into an undefended enemy province captures it", function()
		local world = newWorld("sample")
		World.declareWar(world, 1, 2)
		local d = World.spawn(world, 1, "motorized", 2)
		t.ok(World.order(world, d.id, 4), "route to 4")
		for _ = 1, 200 do
			World.step(world)
			if world.state.controllers[4] == 1 then
				break
			end
		end
		t.eq(world.state.controllers[4], 1, "province 4 captured")
		t.eq(world.state.owners[4], 2, "ownership does not change on capture")
		t.eq(d.location, 4)
	end)

	t.test("cannot enter provinces of nations not at war", function()
		local world = newWorld("sample")
		local d = World.spawn(world, 1, "infantry", 2)
		t.ok(not World.order(world, d.id, 4), "no war, no route")
	end)

	t.test("losing most victory points forces capitulation", function()
		local world = newWorld("sample")
		World.declareWar(world, 1, 2)
		local d = World.spawn(world, 1, "motorized", 1)
		World.order(world, d.id, 3) -- South Field, 5 VP: all of nation 2's victory points
		for _ = 1, 300 do
			World.step(world)
			if world.capitulated[2] then
				break
			end
		end
		t.ok(world.capitulated[2], "nation 2 capitulated")
		local found = false
		for _, e in world.events do
			if e.kind == "capitulated" and e.nation == 2 then
				found = true
			end
		end
		t.ok(found, "capitulation event")
	end)

	t.test("a defended province is attacked, and a broken defender retreats or dies", function()
		local world, index = newWorld("test")
		local red, blu = index.nationIndexByTag.RED, index.nationIndexByTag.BLU
		World.declareWar(world, red, blu)
		-- Find a RED-BLU land border.
		local from, to
		for _, a in index.map.adjacencies do
			local oa, ob = world.state.owners[a.a], world.state.owners[a.b]
			if oa == red and ob == blu then
				from, to = a.a, a.b
				break
			elseif oa == blu and ob == red then
				from, to = a.b, a.a
				break
			end
		end
		t.ok(from and to, "border found")
		local attackers = {}
		for _ = 1, 3 do
			table.insert(attackers, World.spawn(world, red, "armored", from))
		end
		local defender = World.spawn(world, blu, "lineInfantry", to)
		for _, a in attackers do
			World.order(world, a.id, to)
		end
		local fought = false
		for _ = 1, 400 do
			World.step(world)
			if next(world.inBattle) then
				fought = true
			end
			if world.state.controllers[to] == red then
				break
			end
		end
		t.ok(fought, "a battle happened")
		t.eq(world.state.controllers[to], red, "attackers took the province")
		t.ok(
			world.divisions[defender.id] == nil or world.divisions[defender.id].location ~= to,
			"defender left or died"
		)
	end)

	t.test("scores: own VP in full, puppets in full, allies at a share", function()
		local world = newWorld("sample")
		t.eq(World.score(world, 1), 5, "North Hill")
		t.eq(World.score(world, 2), 5, "South Field")
		World.setAllied(world, 1, 2)
		t.eq(World.score(world, 1), 5 + 5 * ww2.landRules.allyScoreShare)
		local puppetWorld = newWorld("sample")
		World.setPuppet(puppetWorld, 2, 1)
		t.eq(World.score(puppetWorld, 1), 10)
	end)

	t.test("no winner at the start; the match ends when every war is over", function()
		local world, index = newWorld("test")
		local red, blu = index.nationIndexByTag.RED, index.nationIndexByTag.BLU
		World.declareWar(world, red, blu)
		t.eq(World.matchResult(world), nil, "no winner at the start")
		world.capitulated[blu] = true
		local result = World.matchResult(world)
		t.ok(result, "match over")
		t.eq(result.reason, "wars over")
		t.ok(not world.capitulated[result.winner], "winner still standing")
	end)

	t.test("one war ending does not end the match while another goes on", function()
		local world, index = newWorld("test")
		local n = index.nationIndexByTag
		World.declareWar(world, n.RED, n.BLU)
		World.declareWar(world, n.GRN, n.YEL)
		world.capitulated[n.YEL] = true
		t.eq(World.matchResult(world), nil, "RED and BLU still fighting")
		world.capitulated[n.BLU] = true
		t.ok(World.matchResult(world), "all wars over")
	end)

	t.test("conquest on the sample map wins the match", function()
		local world = newWorld("sample")
		World.declareWar(world, 1, 2)
		local d = World.spawn(world, 1, "motorized", 1)
		World.order(world, d.id, 3)
		for _ = 1, 300 do
			World.step(world)
			if world.capitulated[2] then
				break
			end
		end
		local result = World.matchResult(world)
		t.ok(result, "match over")
		t.eq(result.winner, 1)
		-- Nation 1 now holds all 10 VP, which also crosses the score threshold.
		t.eq(result.reason, "score")
	end)
end
