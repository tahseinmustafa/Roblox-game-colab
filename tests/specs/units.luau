--!nocheck
-- Unit replication, order validation, starting armies and seats (#29).
return function(t, loader)
	local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
	local UnitCodec = loader.get("ReplicatedStorage.Shared.Net.UnitCodec")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")
	local World = loader.get("ServerScriptService.Server.Sim.World")
	local Orders = loader.get("ServerScriptService.Server.Sim.Orders")
	local Setup = loader.get("ServerScriptService.Server.Sim.Setup")
	local SimpleAI = loader.get("ServerScriptService.Server.Sim.SimpleAI")
	local UnitReplicator = loader.get("ServerScriptService.Server.Sim.UnitReplicator")
	local ProvinceState = loader.get("ServerScriptService.Server.ProvinceState")

	local function newWorld(scenarioId)
		local index = Scenario.index(ww2.scenarios[scenarioId])
		local state = ProvinceState.new(index.startOwners, #index.nations)
		return World.new(index, ww2, state), index
	end

	-- A client mirror, as UnitClient applies messages.
	local function mirror()
		local m = { units = {}, hour = 0, ready = false }
		function m.apply(payload)
			local message = UnitCodec.decode(payload)
			if message.snapshot then
				table.clear(m.units)
				m.ready = true
			elseif not m.ready then
				return
			end
			for _, u in message.units do
				m.units[u.id] = u
			end
			for _, id in message.removed do
				m.units[id] = nil
			end
			m.hour = message.hour
		end
		return m
	end

	local function serverView(replicator)
		local result = {}
		for id, d in replicator.world.divisions do
			result[id] = UnitCodec.quantize(replicator:view(d))
		end
		return result
	end

	t.test("unit message round trip", function()
		local unit = {
			id = 513,
			nation = 3,
			template = 2,
			location = 77,
			nextProvince = 78,
			target = 90,
			progress = 0.5,
			strength = 1,
			organization = 0.25,
			retreating = false,
			inBattle = true,
			attacking = true,
			battle = 78,
		}
		local b = UnitCodec.encode({ snapshot = false, hour = 1234, units = { unit }, removed = { 4, 9 } })
		t.eq(buffer.len(b), 7 + UnitCodec.RECORD_BYTES + 2 + 2 * 2)
		local m = UnitCodec.decode(b)
		t.eq(m.snapshot, false)
		t.eq(m.hour, 1234)
		t.eq(m.removed, { 4, 9 })
		t.ok(UnitCodec.same(m.units[1], unit), "record survives the wire")
		t.eq(m.units[1].battle, 78)
		t.eq(m.units[1].retreating, false)
	end)

	t.test("template ids have a stable order", function()
		local ids = UnitCodec.templateIds(ww2.templates)
		t.eq(ids, UnitCodec.templateIds(ww2.templates))
		for i = 2, #ids do
			t.ok(ids[i - 1] < ids[i], "sorted")
		end
		for _, id in ids do
			t.ok(ww2.templates[id].symbol, `{id} has a counter symbol`)
		end
	end)

	t.test("deltas carry only what changed", function()
		local world, index = newWorld("sample")
		World.declareWar(world, 1, 2)
		local a = World.spawn(world, 1, "infantry", 1)
		World.spawn(world, 1, "infantry", 2)
		local replicator = UnitReplicator.new(world)
		local first = UnitCodec.decode(replicator:takeDeltas())
		t.eq(#first.units, 2, "first delta has every unit")
		t.eq(replicator:takeDeltas(), nil, "nothing changed")
		t.ok(World.order(world, a.id, 3), "order")
		local moved = UnitCodec.decode(replicator:takeDeltas())
		t.eq(#moved.units, 1, "only the ordered unit")
		t.eq(moved.units[1].id, a.id)
		t.eq(moved.units[1].nextProvince, world.divisions[a.id].path[1])
		t.eq(moved.units[1].target, 3)
		world.divisions[a.id] = nil
		local removed = UnitCodec.decode(replicator:takeDeltas())
		t.eq(removed.removed, { a.id })
		t.ok(index, "index")
	end)

	t.test("two clients see the same divisions move and fight", function()
		local world = newWorld("test")
		Setup.wars(world, { { "RED", "BLU" }, { "GRN", "YEL" } })
		Setup.startingArmies(world, 2)
		local replicator = UnitReplicator.new(world)
		local early, late = mirror(), mirror()
		early.apply(replicator:snapshot())
		late.apply(replicator:takeDeltas()) -- a delta before its snapshot is ignored
		t.eq(next(late.units), nil, "late client ignores deltas before its snapshot")
		local fought = false
		for hour = 0, 24 * 5 - 1 do
			if hour % 6 == 0 then
				for nation = 1, #world.index.nations do
					SimpleAI.think(world, nation)
				end
			end
			World.step(world)
			if hour == 48 then
				late.apply(replicator:snapshot()) -- joins mid-match
			end
			local deltas = replicator:takeDeltas()
			if deltas then
				early.apply(deltas)
				late.apply(deltas)
			end
			for _, u in early.units do
				fought = fought or u.inBattle
			end
		end
		local truth = serverView(replicator)
		t.eq(early.units, truth, "early client matches the server")
		t.eq(late.units, truth, "late client matches the server")
		t.eq(early.hour, world.hour)
		t.ok(fought, "clients saw a battle")
	end)

	t.test("orders: only your own divisions, only to land", function()
		local world, index = newWorld("sample")
		World.declareWar(world, 1, 2)
		local mine = World.spawn(world, 1, "infantry", 1)
		local theirs = World.spawn(world, 2, "infantry", 3)
		t.eq(Orders.move(world, 1, { theirs.id }, 1), 0, "not your division")
		t.eq(Orders.move(world, 1, "nope", 3), 0, "ids must be a table")
		t.eq(Orders.move(world, 1, { mine.id }, "3"), 0, "target must be a number")
		t.eq(Orders.move(world, 1, { mine.id }, 9999), 0, "unknown province")
		local sea
		for id, p in index.map.provinces do
			if p.kind == "sea" then
				sea = id
			end
		end
		t.eq(Orders.move(world, 1, { mine.id }, sea), 0, "sea target")
		t.eq(Orders.move(world, 1, { mine.id, mine.id, "x", theirs.id }, 4), 1, "duplicates and junk skipped")
		t.eq(world.divisions[mine.id].path[#world.divisions[mine.id].path], 4)
		t.eq(Orders.move(world, 1, { mine.id }, 0), 1, "hold")
		t.eq(#world.divisions[mine.id].path, 0)
		local many = {}
		for i = 1, 200 do
			many[i] = mine.id
		end
		t.eq(Orders.move(world, 1, many, 4), 1, "long lists are cut, not rejected")
	end)

	t.test("starting armies: one division per two provinces, capital first", function()
		local world, index = newWorld("test")
		Setup.startingArmies(world, 2)
		for nation, n in index.nations do
			local provinces, divisions, atCapital = 0, 0, false
			for id, p in index.map.provinces do
				if p.kind == "land" and world.state.controllers[id] == nation then
					provinces += 1
				end
			end
			for _, d in world.divisions do
				if d.nation == nation then
					divisions += 1
					atCapital = atCapital or d.location == n.capital
				end
			end
			t.eq(divisions, math.floor(provinces / 2), n.name)
			t.ok(atCapital, `{n.name} defends its capital`)
		end
	end)

	t.test("seats: players take free majors; unseated nations stay with the AI", function()
		local world, index = newWorld("test")
		local seats = Setup.newSeats()
		local a = Setup.seat(world, seats, "alice")
		local b = Setup.seat(world, seats, "bob")
		t.ok(a and b and a ~= b, "different nations")
		t.eq(Setup.seat(world, seats, "alice"), a, "seating twice keeps the nation")
		Setup.unseat(seats, "alice")
		t.eq(seats.byNation[a], nil, "freed")
		t.eq(Setup.seat(world, seats, "carol"), a, "next player takes the freed nation")
		for i = 1, #index.nations do
			Setup.seat(world, seats, `p{i}`)
		end
		t.eq(Setup.seat(world, seats, "late"), nil, "spectator when every nation is taken")
	end)

	t.test(
		"nation picker: a player picks a free nation; taken, surrendered and bad picks are refused",
		function()
			local world, index = newWorld("test")
			local seats = Setup.newSeats()
			local red, blu = index.nationIndexByTag.RED, index.nationIndexByTag.BLU
			t.eq(Setup.pick(world, seats, "alice", red), red, "alice picks Red")
			t.eq(seats.byPlayer.alice, red, "seated")
			local none, why = Setup.pick(world, seats, "bob", red)
			t.eq(none, nil, "Red is taken")
			t.ok(type(why) == "string", "with a reason")
			t.eq(Setup.pick(world, seats, "alice", blu), nil, "one pick per match")
			t.eq(Setup.pick(world, seats, "bob", 0), nil, "index 0 is not a nation")
			t.eq(Setup.pick(world, seats, "bob", 1.5), nil, "fractions are not nations")
			t.eq(Setup.pick(world, seats, "bob", "RED"), nil, "tags are not indexes")
			t.eq(Setup.pick(world, seats, "bob", #index.nations + 1), nil, "out of range")
			world.capitulated[blu] = true
			t.eq(Setup.pick(world, seats, "bob", blu), nil, "surrendered nations can't be picked")
			local grn = index.nationIndexByTag.GRN
			t.eq(Setup.pick(world, seats, "bob", grn), grn, "bob picks Green")
			Setup.unseat(seats, "alice")
			t.eq(Setup.pick(world, seats, "carol", red), red, "a freed nation can be picked again")
		end
	)

	t.test("a seated player starts on a hold-front plan and still defends when idle", function()
		local world, index = newWorld("test")
		local Armies = loader.get("ServerScriptService.Server.Sim.Armies")
		Setup.wars(world, { { "RED", "BLU" }, { "GRN", "YEL" } })
		Setup.startingArmies(world, 2)
		local seats, armies = Setup.newSeats(), Armies.new()
		local me = Setup.seat(world, seats, "idle")
		local army = Setup.defaultFront(world, armies, me)
		t.ok(army, "front army created")
		local mine = 0
		for _, d in world.divisions do
			if d.nation == me then
				mine += 1
			end
		end
		t.eq(#army.divisions, mine, "every division is on the front")
		t.ok(World.atWar(world, me, army.enemy), "against an enemy")
		-- Ten days with the AI on every other nation and no input from the player.
		local survivedTo = 0
		for hour = 0, 10 * 24 - 1 do
			if hour % 6 == 0 then
				for nation = 1, #index.nations do
					if nation ~= me then
						SimpleAI.think(world, nation)
					end
				end
			end
			if hour % 2 == 0 then
				Armies.think(armies, world)
			end
			World.step(world)
			if world.capitulated[me] then
				break
			end
			survivedTo = hour
		end
		t.ok(
			not world.capitulated[me],
			`idle player's nation still standing after 10 days (fell at hour {survivedTo})`
		)
		local peace = Setup.newSeats()
		local calm = newWorld("test")
		t.eq(
			Setup.defaultFront(calm, Armies.new(), Setup.seat(calm, peace, "x")),
			nil,
			"no plan when not at war"
		)
	end)
end
