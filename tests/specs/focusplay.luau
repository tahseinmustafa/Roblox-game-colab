--!nocheck
-- Focus progress on the server: one slot, real-time durations, locks, cancel, party, effects.
return function(t, loader)
	local Scenario = loader.get("ReplicatedStorage.Shared.Map.Scenario")
	local ww2 = loader.get("ReplicatedStorage.Data.ww2")
	local pack = loader.get("ReplicatedStorage.Data.ww2.focus")
	local Focus = loader.get("ServerScriptService.Server.Sim.Focus")
	local World = loader.get("ServerScriptService.Server.Sim.World")
	local ProvinceState = loader.get("ServerScriptService.Server.ProvinceState")

	local function worldFor(scenarioId)
		local index = Scenario.index(ww2.scenarios[scenarioId])
		local state = ProvinceState.new(index.startOwners, #index.nations)
		local world = World.new(index, ww2, state)
		local tags = {}
		for i, n in index.nations do
			tags[i] = n.tag
		end
		return world, Focus.new(pack, tags), index
	end

	local function nationIndex(index, tag)
		for i, n in index.nations do
			if n.tag == tag then
				return i
			end
		end
		return nil
	end

	t.test("world map Germany gets its flavor tree and party through the tag alias", function()
		local _, focuses, index = worldFor("world")
		local ger = nationIndex(index, "GER")
		t.eq(focuses.nations[ger].party, "fascist")
		local hasFlavor = false
		for _, f in focuses.lists[ger] do
			hasFlavor = hasFlavor or f.id == "deu_treaty_limits"
		end
		t.ok(hasFlavor, "GER sees the DEU tree")
		t.eq(focuses.nations[nationIndex(index, "SOV")].party, "communist")
	end)

	t.test("one slot: a focus runs for its minutes, then the next can start", function()
		local _, focuses = worldFor("test")
		t.ok(Focus.start(focuses, 1, "sh_cabinet_formed"))
		local ok, reason = Focus.start(focuses, 1, "sh_factory_census")
		t.ok(not ok and reason == "busy", "second focus while busy")
		t.eq(#Focus.tick(focuses, 59), 0)
		local done = Focus.tick(focuses, 1)
		t.eq(#done, 1)
		t.eq(done[1].focus.id, "sh_cabinet_formed")
		t.ok(focuses.nations[1].done.sh_cabinet_formed)
		local again = Focus.start(focuses, 1, "sh_cabinet_formed")
		t.ok(not again, "a done focus cannot start again")
	end)

	t.test("cancel keeps half the progress", function()
		local _, focuses = worldFor("test")
		Focus.start(focuses, 1, "sh_cabinet_formed")
		Focus.tick(focuses, 40)
		Focus.cancel(focuses, 1)
		t.eq(focuses.nations[1].current, nil)
		Focus.start(focuses, 1, "sh_cabinet_formed")
		t.eq(focuses.nations[1].progress, 20)
	end)

	t.test("a player taking over keeps the AI's focus progress but the slot is free", function()
		local _, focuses = worldFor("test")
		Focus.start(focuses, 1, "sh_cabinet_formed")
		Focus.tick(focuses, 30)
		Focus.handOver(focuses, 1)
		t.eq(focuses.nations[1].current, nil)
		Focus.start(focuses, 1, "sh_cabinet_formed")
		t.eq(focuses.nations[1].progress, 30)
	end)

	t.test("party can change only before the first focus", function()
		local _, focuses = worldFor("test")
		t.ok(Focus.setParty(focuses, 1, "communist"))
		t.ok(not Focus.setParty(focuses, 1, "nonsense"), "unknown party")
		Focus.start(focuses, 1, "sh_cabinet_formed")
		t.ok(not Focus.setParty(focuses, 1, "democratic"), "locked once a focus runs")
		t.eq(Focus.view(focuses, 1).partyLocked, true)
	end)

	t.test("the AI plan completes the shared tree in order", function()
		local _, focuses = worldFor("test")
		local count = 0
		for _ = 1, 40 do
			local id = Focus.pickFor(focuses, 2, { at_war_with_major = true })
			if not id then
				break
			end
			Focus.start(focuses, 2, id)
			count += #Focus.tick(focuses, 10 * 60)
		end
		t.ok(count >= 12, `completed {count}`)
	end)

	t.test("free division effects spawn at the capital; others are counted as not live", function()
		local world, _, index = worldFor("world")
		local ger = nationIndex(index, "GER")
		local before = 0
		for _, d in world.divisions do
			before += if d.nation == ger then 1 else 0
		end
		local f = {
			id = "probe",
			effects = {
				{ kind = "units", unit = "armor", size = "division", amount = 2, at = "capital" },
				{ kind = "modifier", stat = "factory_output", amount = 10 },
			},
		}
		local applied, skipped = Focus.apply(world, ger, f, pack)
		t.eq(applied, 1)
		t.eq(skipped, 1)
		local after = 0
		for _, d in world.divisions do
			if d.nation == ger then
				after += 1
				if d.template == "armored" then
					t.eq(d.location, index.nations[ger].capital)
				end
			end
		end
		t.eq(after, before + 2)
	end)
end
