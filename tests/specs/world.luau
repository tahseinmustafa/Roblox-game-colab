--!nocheck
-- The 1939 world scenario (data/ww2/world): data sanity, starting wars and seats.
return function(t, loader)
	local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")
	local World = loader.get("ServerScriptService.Server.Sim.World")
	local Setup = loader.get("ServerScriptService.Server.Sim.Setup")
	local ProvinceState = loader.get("ServerScriptService.Server.ProvinceState")

	local scenario = ww2.scenarios.world
	local index = Scenario.index(scenario)

	t.test("world map: every nation owns its capital; majors are the 1939 great powers", function()
		local majors = {}
		for nation, n in index.nations do
			t.eq(index.map.provinces[n.capital].kind, "land", `{n.tag} capital on land`)
			t.eq(index.startOwners[n.capital], nation, `{n.tag} owns its capital`)
			if n.major ~= false then
				table.insert(majors, n.tag)
			end
		end
		table.sort(majors)
		t.eq(table.concat(majors, ","), "CHI,ENG,FRA,GER,ITA,JAP,SOV,USA")
	end)

	t.test("world map: starting wars and seat order name real nations", function()
		for _, pair in scenario.wars do
			t.ok(index.nationIndexByTag[pair[1]] and index.nationIndexByTag[pair[2]], `{pair[1]}-{pair[2]}`)
		end
		for _, tag in scenario.seatOrder do
			t.ok(index.nationIndexByTag[tag], tag)
		end
		local world = World.new(index, ww2, ProvinceState.new(index.startOwners, #index.nations))
		Setup.wars(world, scenario.wars)
		local n = index.nationIndexByTag
		t.ok(World.atWar(world, n.GER, n.POL), "Germany and Poland at war")
		t.ok(World.atWar(world, n.ENG, n.GER), "Britain and Germany at war")
		t.ok(not World.atWar(world, n.SOV, n.GER), "Soviet Union neutral")
		local seats = Setup.newSeats(world, scenario.seatOrder)
		t.eq(Setup.seat(world, seats, "first"), n.GER, "first player plays Germany")
		t.eq(Setup.seat(world, seats, "second"), n.ENG, "second player plays Britain")
	end)
	t.test("world map: majors start with their scenario armies, at home", function()
		local state = ProvinceState.new(index.startOwners, #index.nations)
		local world = World.new(index, ww2, state)
		Setup.startingArmies(world, 2, scenario.startingDivisions)
		local count, far = {}, {}
		for _, d in world.divisions do
			count[d.nation] = (count[d.nation] or 0) + 1
			local capital = index.map.provinces[index.nations[d.nation].capital].center
			local c = index.map.provinces[d.location].center
			if math.abs(c[1] - capital[1]) + math.abs(c[2] - capital[2]) > 400 then
				far[d.nation] = (far[d.nation] or 0) + 1
			end
		end
		for tag, n in scenario.startingDivisions do
			local nation = index.nationIndexByTag[tag]
			t.eq(count[nation], n, `{tag} division count`)
		end
		-- France's army starts in Europe, not spread over its colonies.
		t.eq(far[index.nationIndexByTag.FRA] or 0, 0, "French divisions far from Paris")
	end)
end
