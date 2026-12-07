--!nocheck
-- Fronts and offensive arrows (#30).
return function(t, loader)
	local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
	local Fronts = loader.get("ReplicatedStorage.Shared.Map.Fronts")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")
	local World = loader.get("ServerScriptService.Server.Sim.World")
	local Armies = loader.get("ServerScriptService.Server.Sim.Armies")
	local Orders = loader.get("ServerScriptService.Server.Sim.Orders")
	local ProvinceState = loader.get("ServerScriptService.Server.ProvinceState")

	local function setup()
		local index = Scenario.index(ww2.scenarios.test)
		local state = ProvinceState.new(index.startOwners, #index.nations)
		local world = World.new(index, ww2, state)
		local red, blu = index.nationIndexByTag.RED, index.nationIndexByTag.BLU
		World.declareWar(world, red, blu)
		return world, index, red, blu
	end

	local function spawnArmy(world, nation, template, count)
		local ids = {}
		local capital = world.index.nations[nation].capital
		for _ = 1, count do
			table.insert(ids, World.spawn(world, nation, template, capital).id)
		end
		return ids
	end

	local function run(world, armies, hours)
		for hour = 0, hours - 1 do
			if hour % 2 == 0 then
				Armies.think(armies, world)
			end
			World.step(world)
		end
	end

	t.test("front provinces and edges follow control", function()
		local world, index, red, blu = setup()
		local front = Fronts.provinces(index, world.state.controllers, red, blu)
		t.ok(#front > 0, "RED borders BLU")
		for _, id in front do
			t.eq(world.state.controllers[id], red)
		end
		local edges = Fronts.edges(index, world.state.controllers, red, blu)
		t.ok(#edges >= #front, "every front province has a border edge")
		local blue = Fronts.provinces(index, world.state.controllers, blu, red)
		t.ok(#blue > 0, "BLU's side of the same front")
	end)

	t.test("an army on a front spreads along it", function()
		local world, index, red, blu = setup()
		local front = Fronts.provinces(index, world.state.controllers, red, blu)
		local count = math.min(#front, 6)
		local ids = spawnArmy(world, red, "infantry", count)
		local armies = Armies.new()
		local anyBlu
		for id, p in index.map.provinces do
			if p.kind == "land" and world.state.controllers[id] == blu then
				anyBlu = id
				break
			end
		end
		t.ok(Orders.army(world, armies, red, ids, "front", anyBlu), "front order accepted")
		run(world, armies, 24 * 6)
		local onFront, distinct = 0, {}
		local isFront = {}
		for _, id in Fronts.provinces(index, world.state.controllers, red, blu) do
			isFront[id] = true
		end
		for _, id in ids do
			local d = world.divisions[id]
			if isFront[d.location] then
				onFront += 1
				distinct[d.location] = true
			end
		end
		local spread = 0
		for _ in distinct do
			spread += 1
		end
		t.eq(onFront, count, "every division stands on the front")
		t.eq(spread, count, "one division per front province")
		for _, e in world.events do
			t.ok(e.kind ~= "captured", "a front order holds; it does not attack")
		end
	end)

	t.test("an offensive arrow attacks along its axis and takes the target", function()
		local world, index, red, blu = setup()
		local front = Fronts.provinces(index, world.state.controllers, red, blu)
		-- Target: a BLU province 3 land hops from RED's nearest front province.
		local target, startHops
		for id, p in index.map.provinces do
			if p.kind == "land" and world.state.controllers[id] == blu then
				local hops = Fronts.hopsTo(index, id)
				local nearest = math.huge
				for _, f in front do
					nearest = math.min(nearest, hops[f] or math.huge)
				end
				if nearest == 3 then
					target, startHops = id, hops
					break
				end
			end
		end
		t.ok(target, "found a target three hops in")
		local nearest = math.huge
		for _, f in front do
			nearest = math.min(nearest, startHops[f] or math.huge)
		end
		local defender = World.spawn(world, blu, "infantry", target)
		local ids = spawnArmy(world, red, "armored", 6)
		local armies = Armies.new()
		local army = Orders.army(world, armies, red, ids, "offensive", target)
		t.ok(army and army.target == target, "arrow to the target")
		local arrow = Fronts.arrow(index, world.state.controllers, red, blu, target)
		t.ok(arrow and arrow[#arrow] == target and #arrow == nearest + 1, "arrow chain reaches the target")
		run(world, armies, 24 * 12)
		t.eq(world.state.controllers[target], red, "target taken")
		local captures = 0
		for _, e in world.events do
			if e.kind == "captured" and e.nation == red then
				captures += 1
				t.ok(startHops[e.province] < nearest + 1, `capture {e.province} is on the axis`)
			end
		end
		t.ok(captures >= 3, "fought its way in")
		t.eq(army.target, 0, "arrow done; the army holds the new front")
		t.ok(
			world.divisions[defender.id] == nil or world.divisions[defender.id].location ~= target,
			"defender gone"
		)
	end)

	t.test("a manual order takes a division out of its army", function()
		local world, index, red, blu = setup()
		local ids = spawnArmy(world, red, "infantry", 2)
		local armies = Armies.new()
		local bluProvince = index.nations[blu].capital
		local army = Orders.army(world, armies, red, ids, "front", bluProvince)
		t.ok(army, "army")
		Orders.move(world, red, { ids[1] }, index.nations[red].capital, armies)
		t.eq(armies.byDivision[ids[1]], nil, "released")
		t.eq(army.divisions, { ids[2] })
		t.eq(Orders.army(world, armies, red, ids, "sideways", bluProvince), nil, "unknown kind")
		t.eq(Orders.army(world, armies, red, ids, "front", index.nations[red].capital), nil, "not an enemy")
	end)
end
